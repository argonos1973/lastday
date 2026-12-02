"""Exercise cold starts, concurrent admission and two tabs on a private loopback proxy."""
import asyncio
import importlib.util
import socket
import subprocess
import threading
import unittest
from pathlib import Path
from unittest.mock import patch

from aiohttp import ClientSession, web
from aiohttp.test_utils import TestClient, TestServer

spec = importlib.util.spec_from_file_location("cloud", Path(__file__).resolve().parents[1] / "orchestrator/cloud_orchestrator.py")
cloud = importlib.util.module_from_spec(spec)
spec.loader.exec_module(cloud)


class SessionLifecycle(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        cloud.SESSIONS.clear()
        cloud.QUEUE.clear()
        self.patch("SECRET", b"test key")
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
        s.update(state="starting", stream_password="fixture")
        return True

    async def open(self):
        r = await self.client.post("/api/session", json={"profile": "alto"})
        return await r.json()

    async def test_tabs_resume_and_close_only_their_own_slot_and_ports_are_reusable(self):
        one, two, queued = await asyncio.gather(self.open(), self.open(), self.open())
        sessions = [r["session"] for r in (one, two, queued) if not r["queued"]]
        self.assertEqual(len(sessions), 2)
        a, b = sessions
        self.assertNotEqual(a["port"], b["port"])
        for s in sessions:
            r = await self.client.get(s["control_url"])
            self.assertEqual((await r.json())["session"]["id"], s["id"])
        r = await self.client.delete(b["control_url"])
        self.assertEqual((await r.json())["ended"], b["id"])
        self.assertEqual(cloud.SESSIONS[a["id"]]["state"], "starting")
        replacement = (await self.open())["session"]
        self.assertEqual(replacement["port"], b["port"])
        async with ClientSession() as stranger:
            response = await stranger.get(self.client.make_url(replacement["control_url"]))
            self.assertEqual(response.status, 401)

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
