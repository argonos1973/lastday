"""Exercise cold starts, concurrent admission and two tabs on a private loopback proxy."""
import asyncio
import secrets
import importlib.util
from ipaddress import IPv4Address
import json
import socket
import subprocess
import sys
import tempfile
import threading
import unittest
from pathlib import Path
from unittest.mock import patch

from aiohttp import ClientSession, web, WSMsgType, WSServerHandshakeError
from aiohttp.test_utils import TestClient, TestServer, make_mocked_request

spec = importlib.util.spec_from_file_location("cloud", Path(__file__).resolve().parents[1] / "orchestrator/cloud_orchestrator.py")
cloud = importlib.util.module_from_spec(spec)
with patch.object(sys, "path", [str(Path(spec.origin).parent), *sys.path]):
    spec.loader.exec_module(cloud)


class SessionLifecycle(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        cloud.SESSIONS.clear()
        cloud.QUEUE.clear()
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.patch("STATE", Path(scratch.name))
        self.patch("PLAYERS_FILE", Path(scratch.name) / "players.json")
        self.patch("SECRET", b"test key")
        self.patch("ACCOUNTS", cloud.AccountStore(Path(scratch.name) / "accounts.sqlite3"))
        self.patch("ACCOUNTS_FILE", Path(scratch.name) / "accounts.sqlite3")
        cloud.AUTH_THROTTLE.clear()
        self.account_counter = 0
        self.patch("check_config", lambda: None)
        self.patch("PUBLIC_ACCESS", True)
        self.patch("MAX_SESSIONS", 2)
        self.patch("PORT_END", cloud.PORT_BASE + 1)
        self.patch("create_container", self.create)
        self.patch("docker", lambda *args: subprocess.CompletedProcess([], 0, "", ""))
        self.patch("inspect_container", lambda name: {"Running": True, "Health": {"Status": "starting"}})
        self.client = TestClient(TestServer(cloud.make_app()))
        await self.client.start_server()
        self.addAsyncCleanup(self.client.close)

    def patch(self, name, value):
        p = patch.object(cloud, name, value)
        p.start()
        self.addCleanup(p.stop)

    @staticmethod
    def create(s):
        (cloud.STATE / "homes" / s["id"]).mkdir(parents=True)
        s.update(state="starting", stream_password="fixture")
        return True

    async def register(self, username=None):
        self.account_counter += 1
        username = username or f"player{self.account_counter}"
        await self.client.get("/api/status")
        r = await self.client.post("/api/account/register",
                                   json={"username": username, "password": "un-test-password-very-long"})
        self.assertEqual(r.status, 200, await r.text())
        return username

    async def login(self, username):
        r = await self.client.post("/api/account/login",
                                   json={"username": username, "password": "un-test-password-very-long"})
        self.assertEqual(r.status, 200, await r.text())

    async def open(self):
        status = await (await self.client.get("/api/status")).json()
        if not status.get("account"):
            await self.register()
        r = await self.client.post("/api/session", json={"profile": "alto"})
        return await r.json()

    async def test_decoder_hint_only_applies_to_new_containers(self):
        await self.register()
        response = await self.client.post("/api/session", json={"prefer_h264": True})
        slot = cloud.SESSIONS[(await response.json())["session"]["id"]]
        self.assertTrue(slot.get("prefer_h264"))
        resumed = await self.open()
        self.assertTrue(resumed["resumed"])
        self.assertTrue(slot["prefer_h264"])
        self.client.session.cookie_jar.clear()
        await self.register()
        response = await self.client.post("/api/session", json={"prefer_h264": "otherenc"})
        other = cloud.SESSIONS[(await response.json())["session"]["id"]]
        self.assertFalse(other.get("prefer_h264"))

    async def test_stream_entry_is_fresh_after_a_transport_switch(self):
        self.patch("LOCAL_CONFIG", {"turn_key_file": "fixture"})
        slot = cloud.SESSIONS[(await self.open())["session"]["id"]]
        path = f"/s/{slot['id']}/"
        page = '<html><head><script type="module" src="selkies-core.js"></script></head><body></body></html>'

        async def entry(request):
            if "If-None-Match" in request.headers or "If-Modified-Since" in request.headers:
                return web.Response(status=304)
            return web.Response(text=page, content_type="text/html",
                                headers={"Cache-Control": "public, max-age=3600", "ETag": '"upstream"'})

        backend = web.Application()
        backend.router.add_get("/s/{id}/", entry)
        server = TestServer(backend)
        await server.start_server()
        self.addAsyncCleanup(server.close)
        slot.update(port=server.port, transport_offer="webrtc-dual")
        public = {"Host": "cloud.example", "X-Forwarded-Proto": "https"}
        for extra in ({}, {"If-None-Match": '"old-entry"'}, {"If-Modified-Since": "Thu, 01 Jan 2026 00:00:00 GMT"}):
            response = await self.client.get(path, headers={**public, **extra})
            self.assertEqual(response.status, 200)
            self.assertIn("no-store", response.headers["Cache-Control"])
            self.assertNotIn("ETag", response.headers)
            html = await response.text()
            self.assertNotIn("_turn_switch", html, "do not force TURN on public Internet paths")
            self.assertIn("game-controls.js", html)

    def test_lan_requires_the_configured_https_origin(self):
        self.patch("LAN_URL", "https://192.168.1.52:8443")
        req = make_mocked_request("GET", "/", headers={"Host": "192.168.1.52:8443", "X-Forwarded-Proto": "https"})
        self.assertFalse(cloud.lan_stream(req))
        self.assertTrue(cloud.lan_stream(req.clone(scheme="https")))
        self.assertFalse(cloud.lan_stream(req.clone(scheme="https", host="192.168.1.52:443")))
        self.assertFalse(cloud.lan_stream(req.clone(scheme="https", host="cloud.example")))
        self.assertFalse(cloud.lan_stream(req.clone(scheme="https", headers={**req.headers, "Origin": "https://cloud.example"})))

    async def test_public_signalling_keeps_a_single_turn_path_on_reconnect(self):
        self.patch("LAN_URL", "https://192.168.1.52:8443")
        self.patch("LOCAL_CONFIG", {"turn_key_file": "fixture"})
        slot = cloud.SESSIONS[(await self.open())["session"]["id"]]
        path = f"/s/{slot['id']}/api/webrtc/signaling/"
        lan, wan, remote = "192.168.1.52", "93.184.216.34", "8.8.4.4"
        host = f"candidate:1 1 udp 100 {lan} 18100 typ host"
        direct = f"candidate:2 1 udp 90 {wan} 4711 typ srflx raddr {lan} rport 18100"
        relay = f"candidate:3 1 udp 80 1.1.1.1 5500 typ relay raddr {lan} rport 18100"
        offer = f"v=0\r\nc=IN IP4 {lan}\r\na=mid:0\r\na={host}\r\na={direct}\r\n"
        received = []

        def trickle(candidate):
            return "peer " + json.dumps({"ice": {"candidate": candidate, "sdpMid": "0"}})

        async def config(request):
            if "If-None-Match" in request.headers:
                return web.Response(status=304)
            return web.json_response({"iceServers": [{"urls": "turn:example.invalid"}]},
                                     headers={"ETag": '"previous-viewer"'})

        async def signalling(request):
            ws = web.WebSocketResponse()
            await ws.prepare(request)
            await ws.send_str("peer " + json.dumps({"sdp": {"type": "offer", "sdp": offer}}))
            await ws.send_str(trickle(host))
            # A second connection may not get a server-side TURN allocation.
            await ws.send_str("end")
            async for msg in ws:
                if msg.data == "done":
                    await ws.send_str("ok")
                    break
                received.append(msg.data)
            return ws

        backend = web.Application()
        backend.router.add_get(path, signalling)
        config_path = f"/s/{slot['id']}/api/turn"
        backend.router.add_get(config_path, config)
        server = TestServer(backend)
        await server.start_server()
        self.addAsyncCleanup(server.close)
        slot.update(port=server.port, transport_offer="webrtc-dual", public_network=IPv4Address(wan))
        # Same container, two different controllers. Never trust forwarded TLS.
        for client in (wan, remote, wan):
            received.clear()
            headers = {"Host": "cloud.example", "CF-Connecting-IP": client, "X-Forwarded-Proto": "https"}
            response = await self.client.get(config_path, headers={**headers, "If-None-Match": '"previous-viewer"'})
            self.assertEqual(response.status, 200)
            self.assertIn("no-store", response.headers["Cache-Control"])
            self.assertNotIn("ETag", response.headers)
            config_data = await response.json()
            self.assertEqual(config_data["iceServers"][0]["urls"], "turn:example.invalid")
            self.assertEqual(config_data.get("iceTransportPolicy", "all"), "relay" if client == wan else "all")
            async with self.client.ws_connect(path, headers=headers) as ws:
                sdp = await ws.receive_str(timeout=1)
                self.assertIn("a=mid:0", sdp)
                self.assertNotIn(lan, sdp)
                self.assertIn(wan, sdp, "the browser relay must still reach Selkies via STUN")
                self.assertEqual(await ws.receive_str(timeout=1), "end")
                await ws.send_str(trickle(host.replace(lan, "device.local")))
                await ws.send_str(trickle(host.replace(lan, "fd00::b")))
                await ws.send_str(trickle(direct.replace(wan, client)))
                await ws.send_str(trickle(relay))
                await ws.send_str("done")
                self.assertEqual(await ws.receive_str(timeout=1), "ok")
                self.assertEqual(len(received), 2 if client == remote else 1)
                self.assertIn("typ relay", received[-1])
                self.assertEqual(remote in received[0], client == remote)
                self.assertNotIn(lan, "".join(received))
        cookies = self.client.session.cookie_jar.filter_cookies(self.client.make_url(config_path))
        lan_req = make_mocked_request("GET", config_path, app=self.client.app, match_info={"tail": "api/turn"},
                                      headers={"Host": "192.168.1.52:8443", "Cookie": cookies.output(header="", sep=";").strip()})
        lan_config = await cloud.proxy_session(lan_req.clone(scheme="https"))
        self.assertNotIn("iceTransportPolicy", json.loads(lan_config.body))
        slot["public_network"] = None
        response = await self.client.get(config_path, headers={"CF-Connecting-IP": remote})
        self.assertEqual((await response.json())["iceTransportPolicy"], "relay")

    async def test_teardown_archives_game_and_video_before_removing_home(self):
        sess = cloud.SESSIONS[(await self.open())["session"]["id"]]
        sess["render_cache_hit"] = True
        async def metrics(request):
            self.assertEqual(request.path, f"/s/{sess['id']}/api/metrics")
            self.assertEqual(request.headers["Authorization"], "Basic dWJ1bnR1OmZpeHR1cmU=")
            return web.Response(text='fps_hist_count 4\nfps 28\nwebsockets_gate_events{event="triggered",display="primary"} 2\n')
        backend = web.Application()
        backend.router.add_get("/s/{sid}/api/metrics", metrics)
        stream = TestServer(backend)
        await stream.start_server()
        self.addAsyncCleanup(stream.close)
        sess["port"] = stream.port
        home = cloud.STATE / "homes" / sess["id"]
        logs = home / ".local/share/godot/app_userdata/Un dia mas/logs"
        logs.mkdir(parents=True)
        row = ("[CLIENT_PROFILE] connected=true host=false fps=20.0 frame_p50/p95/p99/max=40/50/55/85ms "
               "spikes>50=3 spikes>100=0 render_cpu_p95/max=8/17ms render_gpu_p95=43ms private-player-data\n")
        (logs / "godot.log").write_text("[GEN] highmount=900ms\n[GEN] render_warmup=12000ms\n[GEN] private=7ms\n" + row +
            row.rstrip() + " frames=300 elapsed_ms=10000.00 cap_fps=30\n" +
            row.rstrip() + " frames=150 elapsed_ms=11000.00 cap_fps=30\n" +
            row.replace("connected=true", "connected=false"))
        await cloud.destroy_session(sess, remove_home=True, reason="idle")
        report = json.loads((cloud.STATE / "performance" / (sess["id"] + ".json")).read_text())
        self.assertFalse(home.exists())
        self.assertEqual(report["game"]["windows"], 3)
        self.assertEqual(report["game"]["frames_over_50ms"], 9)
        self.assertEqual(report["game"]["highmount_ms"], 900)
        self.assertEqual(report["game"]["render_warmup_ms"], 12000)
        self.assertNotIn("private_ms", report["game"])
        self.assertEqual(report["game"]["worst_window_frame_p99_ms"], 55)
        self.assertEqual(report["game"]["worst_window_render_cpu_p95_ms"], 8)
        self.assertEqual(report["game"]["mean_fps"], 21.43)
        self.assertEqual(report["game"]["slowest_window_fps"], 13.64)
        self.assertEqual(report["video"]["backpressure_episodes"], 2)
        self.assertTrue(report["render_cache_hit"])
        self.assertIs(report["prefer_h264"], False)
        self.assertEqual(report["reason"], "idle")
        self.assertNotIn("private-player-data", str(report))

    async def test_tabs_resume_and_close_only_their_own_slot_and_ports_are_reusable(self):
        alice = await self.register("alice")
        a = (await self.open())["session"]
        self.client.session.cookie_jar.clear()
        bob = await self.register("bob")
        b = (await self.open())["session"]
        self.assertNotEqual(a["id"], b["id"])
        self.assertNotEqual(a["port"], b["port"])
        # A foreign account cannot inspect or close another player's slot.
        r = await self.client.get(a["control_url"])
        self.assertEqual(r.status, 401)
        self.client.session.cookie_jar.clear()
        carol = await self.register("carol")
        r = await self.client.post("/api/session", json={"profile": "alto"})
        self.assertEqual(r.status, 202)
        ticket = await r.json()
        self.assertTrue(ticket["queued"])
        self.assertEqual(await self.open(), ticket, "a retry must not create another waiting player")
        status = await (await self.client.get("/api/status?waiting=1")).json()
        self.assertEqual(status["queue"], 1)
        self.assertTrue(status["waiting"])
        self.assertEqual(len(cloud.SESSIONS), 2)
        await self.login(bob)
        self.assertFalse((await (await self.client.get("/api/status?waiting=1")).json())["waiting"])
        # Logging in alone is not a controller lease. PLAY takes it over.
        self.assertEqual((await self.client.get(b["control_url"])).status, 401)
        resumed = await self.open()
        self.assertTrue(resumed["resumed"])
        self.assertEqual(resumed["session"]["id"], b["id"])
        r = await self.client.delete(b["control_url"])
        self.assertEqual((await r.json())["ended"], b["id"])
        await self.login(carol)
        retry = {"profile": "alto", "queue_id": ticket["queue_id"]}
        r = await self.client.post("/api/session", json=retry)
        self.assertEqual(r.status, 201)
        replacement = (await r.json())["session"]
        self.assertEqual(replacement["port"], b["port"])
        self.assertEqual((await (await self.client.get("/api/status")).json())["queue"], 0)
        late = await self.client.post("/api/session", json=retry)
        self.assertTrue((await late.json())["cancelled"], "an old queue poll must not take back the controls")
        self.assertEqual((await self.client.get(replacement["control_url"])).status, 200)
        await self.login(alice)
        resumed = await self.open()
        self.assertEqual(resumed["session"]["id"], a["id"])
        async with ClientSession() as stranger:
            response = await stranger.get(self.client.make_url(replacement["control_url"]))
            self.assertEqual(response.status, 401)

    async def test_new_tab_resumes_during_cold_start_without_losing_control(self):
        await self.register()
        entered = threading.Event()
        release = threading.Event()

        def cold_start(slot):
            entered.set()
            return release.wait(5) and self.create(slot)

        self.patch("create_container", cold_start)
        first = asyncio.create_task(self.open())
        try:
            self.assertTrue(await asyncio.to_thread(entered.wait, 2))
            # Two tabs share the browser's cookies, but not sessionStorage.
            second = await asyncio.wait_for(self.open(), 2)
            self.assertTrue(second["resumed"])
            url = second["session"]["control_url"]
            self.assertEqual((await self.client.get(url)).status, 200)
        finally:
            release.set()
            late = await first
        self.assertEqual(len(cloud.SESSIONS), 1)
        self.assertEqual((await self.client.get(url)).status, 200, "late creation overwrote the new tab's control")
        self.assertTrue(late.get("cancelled"))

    async def test_cross_browser_takes_over_same_survivor_without_second_container(self):
        await self.register("crossbrowser")
        a = (await self.open())["session"]
        self.assertEqual(len(cloud.SESSIONS), 1)
        browser_b = TestClient(TestServer(cloud.make_app()))
        await browser_b.start_server()
        self.addAsyncCleanup(browser_b.close)
        login = await browser_b.post("/api/account/login",
                                     json={"username": "crossbrowser", "password": "un-test-password-very-long"})
        self.assertEqual(login.status, 200)
        # Merely signing in from another browser must not steal control.
        self.assertEqual((await browser_b.get(a["control_url"])).status, 401)
        resumed = await browser_b.post("/api/session", json={"profile": "medio"})
        self.assertEqual(resumed.status, 200)
        payload = await resumed.json()
        self.assertTrue(payload["resumed"])
        self.assertEqual(payload["session"]["id"], a["id"])
        self.assertEqual(payload["session"]["profile"], a["profile"])
        self.assertEqual(len(cloud.SESSIONS), 1)
        self.assertEqual((await self.client.get(a["control_url"])).status, 401)
        self.assertEqual((await browser_b.get(a["control_url"])).status, 200)
        original_cid = cloud.SESSIONS[a["id"]]["client_id"]
        # The former browser can reclaim later, but still gets the SAME body.
        old = await self.client.post("/api/session", json={"profile": "alto"})
        self.assertTrue((await old.json())["resumed"])
        self.assertEqual(cloud.SESSIONS[a["id"]]["client_id"], original_cid)
        self.assertEqual((await browser_b.get(a["control_url"])).status, 401)

    async def test_migrating_legacy_link_preserves_existing_server_character(self):
        # The old browser owns a persistent client ID before accounts existed.
        old = await (await self.client.get("/api/status")).json()
        link = old["player_link"]
        self.assertEqual(link, "")  # no unbound legacy character yet
        # The signed link is generated by the current unauthenticated cookie.
        status_cookie = self.client.session.cookie_jar.filter_cookies(self.client.make_url("/")).get("ldc_player")
        self.assertIsNotNone(status_cookie)
        pid = cloud.player_token_pid(status_cookie.value)
        original_cid = "existing_character_948"
        cloud.save_players({pid: {"client_id": original_cid}})
        recovery = await (await self.client.get("/api/status")).json()
        self.assertIn("/p/", recovery["player_link"])
        browser_b = TestClient(TestServer(cloud.make_app()))
        await browser_b.start_server()
        self.addAsyncCleanup(browser_b.close)
        claimed = await browser_b.get(recovery["player_link"])
        self.assertEqual(claimed.status, 200)
        registration = await browser_b.post("/api/account/register",
                  json={"username":"legacyplayer","password":"un-test-password-very-long"})
        self.assertEqual(registration.status, 200, await registration.text())
        account = (await browser_b.get("/api/status"))
        self.assertEqual((await account.json())["account"]["username"], "legacyplayer")
        self.assertEqual(cloud.player_client_id(pid), original_cid)
        game = await browser_b.post("/api/session", json={"profile":"alto"})
        self.assertEqual((await game.json())["session"]["player_id"], pid)
        self.assertEqual(next(iter(cloud.SESSIONS.values()))["client_id"], original_cid)
        # Once the account exists, the legacy link can no longer be claimed.
        another = TestClient(TestServer(cloud.make_app()))
        await another.start_server()
        self.addAsyncCleanup(another.close)
        rejected = await another.get(recovery["player_link"])
        self.assertEqual(rejected.status, 200)
        self.assertEqual((await (await another.get("/api/status")).json())["account"], None)

    async def test_handoff_closes_previous_browsers_live_websocket(self):
        await self.register("sameidentity")
        a = (await self.open())["session"]
        async def upstream(request):
            ws = web.WebSocketResponse()
            await ws.prepare(request)
            async for msg in ws:
                if msg.type == WSMsgType.TEXT:
                    await ws.send_str(msg.data)
            return ws
        backend = web.Application()
        backend.router.add_get("/s/{id}/ws", upstream)
        server = TestServer(backend)
        await server.start_server()
        self.addAsyncCleanup(server.close)
        cloud.SESSIONS[a["id"]]["port"] = server.port
        ws_a = await self.client.ws_connect(f"/s/{a['id']}/ws")
        await ws_a.send_str("hello")
        self.assertEqual(await asyncio.wait_for(ws_a.receive_str(), 2), "hello")
        browser_b = TestClient(TestServer(cloud.make_app()))
        await browser_b.start_server()
        self.addAsyncCleanup(browser_b.close)
        login = await browser_b.post("/api/account/login",
                                     json={"username":"sameidentity","password":"un-test-password-very-long"})
        self.assertEqual(login.status, 200)
        transfer = await asyncio.wait_for(
            browser_b.post("/api/session", json={"profile":"alto"}), 5)
        self.assertTrue((await transfer.json())["resumed"])
        self.assertEqual(len(cloud.SESSIONS), 1)
        message = await asyncio.wait_for(ws_a.receive(), 5)
        self.assertIn(message.type, (WSMsgType.CLOSE, WSMsgType.CLOSING, WSMsgType.CLOSED))
        self.assertEqual((await self.client.get(a["control_url"])).status, 401)
        self.assertEqual((await browser_b.get(a["control_url"])).status, 200)
        await ws_a.close()

    async def test_quiet_signaling_keeps_both_proxy_connections_alive(self):
        self.patch("WS_HEARTBEAT_SECONDS", .05)
        session = cloud.SESSIONS[(await self.open())["session"]["id"]]
        upstream_pings = []

        async def echo(request):
            ws = web.WebSocketResponse(autoping=False)
            await ws.prepare(request)
            async for msg in ws:
                if msg.type == WSMsgType.PING:
                    upstream_pings.append(msg.data)
                    await ws.pong(msg.data)
                elif msg.type == WSMsgType.TEXT:
                    await ws.send_str(msg.data)
                elif msg.type == WSMsgType.BINARY:
                    await ws.send_bytes(msg.data)
            return ws

        backend = web.Application()
        backend.router.add_get("/s/{id}/ws", echo)
        server = TestServer(backend)
        await server.start_server()
        self.addAsyncCleanup(server.close)
        session["port"] = server.port
        # Chrome offers permessage-deflate. The proxy must negotiate the two
        # connections independently or a compressed upstream reply cuts the stream.
        ws = await self.client.ws_connect(f"/s/{session['id']}/ws", autoping=False, compress=15)
        self.addAsyncCleanup(ws.close)
        last_activity = session["last_activity"]
        for _ in range(3):
            msg = await asyncio.wait_for(ws.receive(), .5)
            self.assertEqual(msg.type, WSMsgType.PING)
            await ws.pong(msg.data)
        self.assertGreaterEqual(len(upstream_pings), 2)
        self.assertEqual(session["last_activity"], last_activity)
        for payload, message_type in (("signaling", WSMsgType.TEXT), (b"input", WSMsgType.BINARY)):
            if message_type == WSMsgType.TEXT:
                await ws.send_str(payload)
            else:
                await ws.send_bytes(payload)
            while True:
                msg = await asyncio.wait_for(ws.receive(), .5)
                if msg.type != WSMsgType.PING:
                    break
                await ws.pong(msg.data)
            self.assertEqual((msg.type, msg.data), (message_type, payload))

    async def test_missing_browser_pong_releases_its_upstream_connection(self):
        self.patch("WS_HEARTBEAT_SECONDS", .05)
        session = cloud.SESSIONS[(await self.open())["session"]["id"]]
        upstream_closed = asyncio.Event()

        async def upstream(request):
            ws = web.WebSocketResponse()
            await ws.prepare(request)
            async for _msg in ws:
                pass
            upstream_closed.set()
            return ws

        backend = web.Application()
        backend.router.add_get("/s/{id}/ws", upstream)
        server = TestServer(backend)
        await server.start_server()
        self.addAsyncCleanup(server.close)
        session["port"] = server.port
        ws = await self.client.ws_connect(f"/s/{session['id']}/ws", autoping=False)
        self.addAsyncCleanup(ws.close)
        self.assertEqual((await asyncio.wait_for(ws.receive(), .5)).type, WSMsgType.PING)
        closed = await asyncio.wait_for(ws.receive(), .5)
        self.assertIn(closed.type, (WSMsgType.CLOSE, WSMsgType.CLOSING, WSMsgType.CLOSED))
        await asyncio.wait_for(upstream_closed.wait(), .5)
        self.assertFalse(session["streams"])

    async def test_reset_during_last_video_frame_only_releases_that_socket(self):
        slot = cloud.SESSIONS[(await self.open())["session"]["id"]]
        path = f"/s/{slot['id']}/api/websockets"

        async def echo(request):
            ws = web.WebSocketResponse()
            await ws.prepare(request)
            async for msg in ws:
                await ws.send_bytes(msg.data)
            return ws

        backend = web.Application()
        backend.router.add_get(path, echo)
        server = TestServer(backend)
        await server.start_server()
        self.addAsyncCleanup(server.close)
        slot.update(port=server.port, state="running")
        with self.assertNoLogs("aiohttp.server", level="ERROR"):
            async with self.client.ws_connect(path) as old:
                await old.send_bytes(b"first")
                self.assertEqual(await old.receive_bytes(timeout=2), b"first")
                previous, = slot["streams"]
                async with self.client.ws_connect(path) as current:
                    # The browser leaves while a video packet is in flight.
                    with patch.object(previous, "send_bytes", side_effect=ConnectionResetError):
                        await old.send_bytes(b"last")
                        closed = await old.receive(timeout=2)
                        self.assertIn(closed.type, (WSMsgType.CLOSE, WSMsgType.CLOSED))
                    await current.send_bytes(b"next")
                    self.assertEqual(await current.receive_bytes(timeout=2), b"next")
                    self.assertNotIn(previous, slot["streams"])
                    self.assertEqual(len(slot["streams"]), 1)
                    self.assertFalse(slot.get("render_idle"))
                    self.assertEqual(cloud.occupied_slots(), 1)

    async def test_render_idle_needs_the_last_stream_and_resume_keeps_the_slot(self):
        self.patch("RENDER_IDLE_SECONDS", .08)
        session = cloud.SESSIONS[(await self.open())["session"]["id"]]
        sid = session["id"]
        home = cloud.STATE / "homes" / sid
        marker = home / ".cloud-stream-idle"
        client_id = session["client_id"]

        async def upstream(request):
            ws = web.WebSocketResponse()
            await ws.prepare(request)
            async for msg in ws:
                await ws.send_str(msg.data)
            return ws

        backend = web.Application()
        backend.router.add_get("/s/{id}/ws", upstream)
        server = TestServer(backend)
        await server.start_server()
        self.addAsyncCleanup(server.close)
        session["port"] = server.port

        async def connect():
            ws = await self.client.ws_connect(f"/s/{sid}/ws")
            self.addAsyncCleanup(ws.close)
            await ws.send_str("ready")
            self.assertEqual(await asyncio.wait_for(ws.receive_str(), 1), "ready")
            return ws

        a, b = await connect(), await connect()
        await a.close()
        await asyncio.sleep(cloud.RENDER_IDLE_SECONDS * 2)
        self.assertFalse(marker.exists())
        # WebRTC gameplay can run over UDP without a single signalling
        # message during the entire idle interval.
        session["last_activity"] = cloud.now() - cloud.IDLE_SECONDS - 5
        await cloud.reap_inactive_sessions()
        self.assertIn(session["state"], ("starting", "running"))
        await b.close()
        await cloud.reap_inactive_sessions()
        self.assertIn(session["state"], ("starting", "running"))
        c = await connect()
        await asyncio.sleep(cloud.RENDER_IDLE_SECONDS * 2)
        self.assertFalse(marker.exists(), "a transient reconnect must cancel standby")
        await c.close()
        async with asyncio.timeout(1):
            while not marker.exists():
                await asyncio.sleep(.01)
        self.assertEqual((await self.client.get(f"/api/session/{sid}")).status, 200)
        self.assertTrue(marker.exists(), "hidden-tab control polling is not a stream")
        d = await connect()
        self.assertFalse(marker.exists())
        self.assertEqual(list(cloud.SESSIONS), [sid])
        self.assertEqual(session["client_id"], client_id)
        (home / ".cloud-player-died").touch()
        await cloud.reap_inactive_sessions()
        self.assertEqual(session["state"], "ended")
        await d.close()

    async def test_two_drawing_clients_share_gpu_until_standby_or_exit(self):
        self.patch("RENDER_IDLE_SECONDS", .15)
        self.patch("SHARE_GPU", True)

        async def echo(request):
            ws = web.WebSocketResponse()
            await ws.prepare(request)
            async for msg in ws:
                await ws.send_str(msg.data)
            return ws

        backend = web.Application()
        backend.router.add_get("/s/{id}/ws", echo)
        server = TestServer(backend)
        await server.start_server()
        self.addAsyncCleanup(server.close)

        async def watch(sid):
            cloud.SESSIONS[sid]["port"] = server.port
            ws = await self.client.ws_connect(f"/s/{sid}/ws")
            self.addAsyncCleanup(ws.close)
            await ws.send_str("live")
            self.assertEqual(await ws.receive_str(timeout=1), "live")
            return ws

        first = (await self.open())["session"]
        await watch(first["id"])
        marker_a = cloud.STATE / "homes" / first["id"] / ".cloud-gpu-shared"
        self.assertFalse(marker_a.exists())
        self.client.session.cookie_jar.clear()
        second = (await self.open())["session"]
        marker_b = cloud.STATE / "homes" / second["id"] / ".cloud-gpu-shared"
        stream = await watch(second["id"])
        self.assertTrue(marker_a.exists() and marker_b.exists())
        self.assertTrue((await (await self.client.get(second["control_url"])).json())["session"]["shared_gpu"])
        await stream.close()
        self.assertTrue(marker_a.exists(), "do not oscillate on a short video reconnect")
        async with asyncio.timeout(2):
            while not (marker_b.parent / ".cloud-stream-idle").exists():
                await asyncio.sleep(.02)
        self.assertFalse(marker_a.exists() or marker_b.exists())
        await watch(second["id"])
        self.assertTrue(marker_a.exists() and marker_b.exists())
        await self.client.delete(second["control_url"])
        self.assertTrue(marker_b.parent.is_dir(), "a normal close retains the session home")
        self.assertFalse(marker_a.exists() or marker_b.exists())
        self.assertFalse(cloud.public_session(cloud.SESSIONS[second["id"]])["shared_gpu"])
        self.assertEqual(cloud.occupied_slots(), 1)

    async def test_disabled_gpu_sharing_leaves_two_sessions_at_full_quality(self):
        self.patch("SHARE_GPU", False)
        first = (await self.open())["session"]
        self.client.session.cookie_jar.clear()
        second = (await self.open())["session"]
        for session in (first, second):
            self.assertFalse(cloud.public_session(cloud.SESSIONS[session["id"]])["shared_gpu"])
            self.assertFalse((cloud.STATE / "homes" / session["id"] / ".cloud-gpu-shared").exists())

    async def test_abandoned_slot_expires_without_losing_its_survivor(self):
        session = cloud.SESSIONS[(await self.open())["session"]["id"]]
        session["last_activity"] = cloud.now() - cloud.IDLE_SECONDS - 5
        await cloud.reap_inactive_sessions()
        self.assertEqual(session["state"], "ended")
        self.assertNotIn("render_idle_timer", session)
        self.assertEqual(cloud.occupied_slots(), 0)
        next_session = cloud.SESSIONS[(await self.open())["session"]["id"]]
        self.assertNotEqual(next_session["id"], session["id"])
        self.assertEqual(next_session["client_id"], session["client_id"])

    async def test_status_reports_unbound_then_bound_survivor_identity(self):
        r = await self.client.get("/api/status")
        self.assertFalse((await r.json())["identity_bound"])
        r = await self.client.post("/api/session", json={"profile": "alto"})
        self.assertEqual(r.status, 401)
        self.assertEqual((await r.json())["error"], "account_required")
        self.assertEqual(len(cloud.SESSIONS), 0)
        await self.register()
        r = await self.client.get("/api/status")
        self.assertTrue((await r.json())["identity_bound"])

    async def test_cold_stream_retries_the_same_port_even_if_reported_running(self):
        async def page(_request):
            return web.Response(text="SELKIES", content_type="text/html")

        backend = web.Application()
        backend.router.add_get("/s/{id}/", page)
        server = TestServer(backend)
        s = (await self.open())["session"]
        sock = socket.socket()
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
        sock.close()
        server.port = port
        cloud.SESSIONS[s["id"]].update(port=port, state="running")
        path = f"/s/{s['id']}/"
        waiting = asyncio.create_task(self.client.get(path))
        await asyncio.sleep(.15)
        self.assertFalse(waiting.done())
        await server.start_server()
        self.addAsyncCleanup(server.close)
        response = await asyncio.wait_for(waiting, 4)
        self.assertEqual(await response.text(), "SELKIES")
        self.assertEqual(len(cloud.SESSIONS), 1)

    async def test_cold_websocket_keeps_retrying_after_the_html_is_ready(self):
        slot = cloud.SESSIONS[(await self.open())["session"]["id"]]
        path = f"/s/{slot['id']}/api/webrtc/signaling/"
        attempts = []

        async def signalling(request):
            attempts.append(request.path)
            if len(attempts) == 1:
                raise web.HTTPServiceUnavailable()
            ws = web.WebSocketResponse()
            await ws.prepare(request)
            await ws.send_str("HELLO")
            return ws

        backend = web.Application()
        backend.router.add_get(path, signalling)
        server = TestServer(backend)
        await server.start_server()
        self.addAsyncCleanup(server.close)
        slot.update(port=server.port, state="running", stream_ready=True)
        async with self.client.ws_connect(path) as ws:
            self.assertEqual(await ws.receive_str(timeout=2), "HELLO")
        self.assertEqual(attempts, [path, path])
        self.assertEqual(cloud.occupied_slots(), 1)

    async def test_late_webrtc_handshake_after_switch_does_not_break_websocket(self):
        slot = cloud.SESSIONS[(await self.open())["session"]["id"]]
        path = f"/s/{slot['id']}/api/"

        async def signalling(_request):
            raise web.HTTPServiceUnavailable(text="WebRTC is no longer active")

        async def video(request):
            ws = web.WebSocketResponse()
            await ws.prepare(request)
            await ws.send_bytes(await ws.receive_bytes())
            return ws

        backend = web.Application()
        backend.router.add_get(path + "webrtc/signaling/", signalling)
        backend.router.add_get(path + "websockets", video)
        server = TestServer(backend)
        await server.start_server()
        self.addAsyncCleanup(server.close)
        slot.update(port=server.port, state="running")
        async with self.client.ws_connect(path + "websockets") as ws:
            with self.assertRaises(WSServerHandshakeError) as error:
                await asyncio.wait_for(self.client.ws_connect(path + "webrtc/signaling/"), 2)
            self.assertEqual(error.exception.status, 503)
            self.assertEqual(len(slot["streams"]), 1)
            await ws.send_bytes(b"video")
            self.assertEqual(await ws.receive_bytes(timeout=1), b"video")
        self.assertEqual(cloud.occupied_slots(), 1)

    async def test_container_operations_leave_an_existing_stream_responsive(self):
        async def echo(request):
            ws = web.WebSocketResponse()
            await ws.prepare(request)
            async for msg in ws:
                await ws.send_str(msg.data)
            return ws

        backend = web.Application()
        backend.router.add_get("/s/{id}/ws", echo)
        server = TestServer(backend)
        await server.start_server()
        self.addAsyncCleanup(server.close)
        a = (await self.open())["session"]
        cloud.SESSIONS[a["id"]]["port"] = server.port
        ws = await self.client.ws_connect(f"/s/{a['id']}/ws")
        # The second admission must belong to another player cookie; otherwise
        # the orchestrator correctly resumes the first player's live session
        # instead of exercising concurrent container creation.
        self.client.session.cookie_jar.clear()
        await self.register("otherbrowser")
        slow = threading.Event()
        release = threading.Event()

        def starting(s):
            slow.set()
            release.wait(3)
            return self.create(s)

        self.patch("create_container", starting)
        creation = asyncio.create_task(self.open())
        try:
            self.assertTrue(await asyncio.to_thread(slow.wait, 2))
            r = await self.client.get("/api/status")
            self.assertEqual((await r.json())["sessions_available"], 0)
            await ws.send_str("frame")
            self.assertEqual(await asyncio.wait_for(ws.receive_str(), 1), "frame")
            self.assertFalse(creation.done())
        finally:
            release.set()
            await creation
            await ws.close()


if __name__ == "__main__":
    unittest.main()
