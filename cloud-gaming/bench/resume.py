"""Run the real session proxy and release client in the SSH fixture's empty state."""
import asyncio
from collections import Counter
import json
import os
from pathlib import Path
import subprocess
import sys
import time

from aiohttp import web
import cloud_orchestrator as cloud
from fixture import BASE, IMAGE, check_idle, counters, docker, local_ice
from session_performance import gameplay
from turn_relay import _lan_ice_args


def start_world(container, check_death):
    # Share only the test client's network namespace. The dedicated server
    # binds loopback there, with a fresh filesystem and no published game port.
    check_idle()
    mounts, command = [], ["./LastDay.x86_64"]
    if check_death:
        mounts = ["-v", "/opt/godot:/opt/godot:ro", "-v", f"{cloud.ROOT}/bench/private_world.gd:/probe.gd:ro"]
        command = ["/opt/godot/godot", "--main-pack", "/opt/lastday/LastDay.x86_64", "--script", "/probe.gd"]
    return docker("run", "--rm", "-d", "--init", "--pull=never", "--no-healthcheck",
                  "--network=container:" + container, "--cap-drop=ALL", "--security-opt=no-new-privileges",
                  "--cpus=2", "--memory=3g", "--user", f"{os.getuid()}:{os.getgid()}",
                  "-e", "HOME=/tmp/world", "-v", f"{cloud.GAME_DIR}:/opt/lastday:ro", "-w", "/opt/lastday",
                  *mounts, "--entrypoint=/usr/bin/stdbuf", cloud.IMAGE, "-oL", *command, "--headless",
                  "--", "--server-public", "--server-bind", "127.0.0.1")


def stop_world(world):
    # Prefer the normal snapshot and quit path. On a failed startup the
    # server may never have reached the loop that checks this flag.
    try:
        docker("exec", world, "touch", f"/tmp/world/{cloud.USERDATA}/stop_server.flag")
        if docker("wait", world) != "0":
            raise RuntimeError("Private world shutdown failed")
    except subprocess.SubprocessError:
        subprocess.run(["docker", "stop", "-t", "2", world], stdout=subprocess.DEVNULL, timeout=12)
        raise


async def run():
    cfg = json.loads(sys.stdin.readline())
    check_idle()
    if cloud.STATE != cloud.ROOT / "private-state" or cloud.STATE.exists() or not cloud.SUPPORT.is_dir():
        raise RuntimeError("Run only under measure.py's temporary bootstrap")
    cloud.GAME_DIR = BASE / cfg["game"]
    if not (cloud.GAME_DIR / "forest-litter.cache").is_file():
        raise RuntimeError("A baked client is required")
    cloud.GAME_SERVER_URL = "ws://127.0.0.1:8081" if cfg["world"] else "ws://127.0.0.1:1"
    cloud.IMAGE = docker("image", "inspect", "-f", "{{.Id}}", IMAGE)
    cloud.PORT_BASE = cloud.PORT_END = 18191
    cloud.MAX_SESSIONS = 1
    cloud.LOCAL_CONFIG.update(cpus=cfg["cpus"], cpuset=cfg["cpuset"],
                              encoder=cfg["encoders"] if cfg["codec"] != "auto" or cfg["h264_only"] else "",
                              render_cache=str(BASE / cfg["render_cache"] / "render-cache.zip")
                              if cfg["render_cache"] else "")
    if cfg["world"]:
        (cloud.SUPPORT / "launch-lastday.sh").chmod(0o755)
    else:
        launcher = cfg["launcher"].replace("LOG=/tmp/lastday.log", "LOG=/home/ubuntu/bench.log")
        launcher = launcher.replace("exec ./LastDay.x86_64", "exec stdbuf -oL ./LastDay.x86_64")
        launcher = launcher.replace("-- --cloud-mode", "-- --combat-profile --noon --client-visuals "
                                    "--keep-window-size --only=client_turn --secs=180 --cloud-mode")
        if "--combat-profile" not in launcher:
            raise RuntimeError("Unsupported launcher")
        with (cloud.SUPPORT / "autostart").open("x") as script:
            script.write(launcher)
    (cloud.SUPPORT / "autostart").chmod(0o755)

    # Only local ICE: no TURN service, public account or game server.
    def private_transport(_key, home, _lan_url, port):
        if cfg["reconnect"] == "websockets":
            return ["-e", "SELKIES_MODE=websockets", "-e", "SELKIES_ENABLE_DUAL_MODE=false"]
        local_ice(home)
        return ["-e", "SELKIES_MODE=webrtc", "-e", "SELKIES_WEBRTC_ICE_LITE=false",
                "-e", "SELKIES_RTC_CONFIG_JSON=/home/ubuntu/.config/ice.json",
                *_lan_ice_args("https://" + cfg["ip"], port)]

    ready = False
    serving_at = None
    world = None
    profile = None
    handoff = {}
    cache_signal_errors = None

    async def world_ready(request):
        if not cloud.verified_session(request):
            raise web.HTTPUnauthorized()
        counts = Counter(s["phase"] for s in samples)
        return web.json_response({"serving": serving_at is not None, "ready": ready,
                                  "connected": counts["connected"] >= 10, "standby": counts["standby"] >= 9,
                                  "resumed": counts["resumed"] >= 5})

    async def finish_world(request):
        # Only the private server sees this file. The unmodified game has to
        # notify the server, mark its own home and return via the real reaper.
        if not world or not ready or not cloud.verified_session(request):
            raise web.HTTPUnauthorized()
        await asyncio.to_thread(docker, "exec", world, "touch", "/tmp/qa-end")
        return web.json_response({})

    cloud.transport_args = private_transport
    app = cloud.make_app()
    app.router.add_get("/qa/ready", world_ready)
    if cfg["check_death"]:
        app.router.add_post("/qa/finish", finish_world)
    runner = web.AppRunner(app, shutdown_timeout=1)
    await runner.setup()
    samples = []
    client_id = None
    game_pid = None
    parked = False
    started = time.monotonic()
    try:
        await web.TCPSite(runner, "127.0.0.1", 18190).start()
        print(json.dumps([{"port": 18190}]), flush=True)
        while time.monotonic() - started < 560:
            await asyncio.to_thread(check_idle)
            if len(cloud.SESSIONS) > 1:
                raise RuntimeError("Handoff allocated another container")
            if cloud.SESSIONS:
                sess = next(iter(cloud.SESSIONS.values()))
                if sess["state"] == "ended":
                    if cfg["check_death"]:
                        report = json.loads((cloud.STATE / "performance" / (sess["id"] + ".json")).read_text())
                        logs = await asyncio.to_thread(docker, "logs", world)
                        handoff = next((json.loads(s.split("=", 1)[1]) for s in logs.splitlines()
                                        if s.startswith("QA_HANDOFF=")), {})
                        if not (handoff.get("same_body") and handoff["same_when_parked"] and handoff["same_loadout"]
                                and handoff["position_drift_m"] < .25 and handoff["server_travel_m"] >= .2):
                            raise RuntimeError(f"Server survivor check failed: {handoff}")
                        if report["reason"] != "player_died" or not (report["game"] or {}).get("windows"):
                            raise RuntimeError("Death reason or gameplay profile missing in teardown archive")
                        handoff["reason"] = report["reason"]
                        handoff["archived_windows"] = report["game"]["windows"]
                        handoff["archived_video"] = report["video"]
                        # Keep the control API alive for the modal's next 3 s poll.
                        await asyncio.sleep(5)
                    break
                if sess["state"] in ("running", "starting"):
                    home = cloud.STATE / "homes" / sess["id"]
                    if client_id is None:
                        if cfg["render_cache"] and not sess.get("render_cache_hit"):
                            raise RuntimeError("Missing Vulkan prewarm in the private session")
                        client_id = sess["client_id"]
                        pid = await asyncio.to_thread(docker, "inspect", "-f", "{{.State.Pid}}", sess["container"])
                        group = Path("/sys/fs/cgroup") / Path(f"/proc/{pid}/cgroup").read_text().split("::")[1].strip().lstrip("/")
                        if cfg["world"]:
                            world = await asyncio.to_thread(start_world, sess["container"], cfg["check_death"])
                    if world:
                        if serving_at is None:
                            if "[PERF] fps=" in await asyncio.to_thread(docker, "logs", world):
                                serving_at = time.monotonic()
                            elif time.monotonic() - started > 120:
                                raise TimeoutError("No tick from private dedicated server")
                        profile = await asyncio.to_thread(gameplay, cloud.STATE, sess["id"]) or profile
                        if serving_at and time.monotonic() - serving_at > 75 and not (profile or {}).get("relief_ms"):
                            raise TimeoutError("No native world entry after Play")
                        if not ready and profile and profile.get("entry_to_control_ms"):
                            log = (home / cloud.USERDATA / "logs/godot.log").read_text(errors="replace")
                            if "SCRIPT ERROR" in log or "[LITTER] cache hit" not in log:
                                raise RuntimeError("Invalid world entry or missing litter cache")
                            cache_signal_errors = sum(s.startswith("ERROR:") and "'tree_exited'" in s
                                                      for s in log.splitlines())
                            ready = True
                    elif not ready and (home / "bench.log").exists():
                        log = (home / "bench.log").read_text(errors="replace")
                        ready = "SCN_START client_turn" in log
                        if "SCRIPT ERROR" in log or (ready and "[LITTER] cache hit" not in log):
                            raise RuntimeError("Invalid client or missing litter cache")
                    if ready:
                        if (not client_id or sess["client_id"] != client_id or
                                (home / cloud.USERDATA / "client_id.txt").read_text().strip() != client_id):
                            raise RuntimeError("Survivor changed during handoff")
                        idle = (home / ".cloud-stream-idle").exists()
                        if sess["streams"] and idle:
                            raise RuntimeError("Render marker not cleared")
                        # The first browser has released sprint and the server
                        # has received at least two periodic inventory updates.
                        if cfg["check_death"] and len(samples) == 5 and sess["streams"]:
                            await asyncio.to_thread(docker, "exec", world, "touch", "/tmp/qa-connected")
                        if cfg["check_death"] and idle and not parked:
                            await asyncio.to_thread(docker, "exec", world, "touch", "/tmp/qa-parked")
                        parked |= idle
                        if sess["streams"]:
                            phase = "resumed" if parked else "connected"
                        else:
                            phase = "standby" if idle else "grace"
                        sample = await asyncio.to_thread(counters, group)
                        if not sample.get("godot_pid") or game_pid not in (None, sample["godot_pid"]):
                            raise RuntimeError("Godot process did not survive handoff")
                        game_pid = sample.pop("godot_pid")
                        samples.append({**sample, "phase": phase})
            await asyncio.sleep(1)
        else:
            raise TimeoutError("Handoff did not complete")
    finally:
        try:
            if world:
                await asyncio.to_thread(stop_world, world)
        finally:
            for session in cloud.SESSIONS.values():
                if session["state"] in ("starting", "running"):
                    await cloud.destroy_session(session)
            await runner.cleanup()
    summary = {"render_cache_hit": sess.get("render_cache_hit"), "same_client_id": True, "same_process": True}
    if world:
        if not profile or profile.get("cap_fps_last") != cfg["fps"]:
            raise RuntimeError("No connected gameplay profile at the selected cap")
        summary["game"] = profile
        summary["tree_exited_errors_at_entry"] = cache_signal_errors
        summary.update(handoff)
    for phase in ("connected", "grace", "standby", "resumed"):
        # Don't bridge the second disconnect for the separate wire-controls test.
        window = []
        for s in samples:
            if s["phase"] == phase:
                window.append(s)
            elif phase == "grace" and s["phase"] == "connected":
                # A brief receiver replacement is not the handoff to standby.
                window.clear()
            elif window:
                break
        if len(window) < 4:
            raise RuntimeError(f"Missing {phase} samples")
        a, b = window[1], window[-1]
        elapsed = b["t"] - a["t"]
        summary[phase] = {"seconds": elapsed, "cpu_cores": (b["usage_usec"] - a["usage_usec"]) / elapsed / 1e6,
                          "game_cpu_cores": (b["godot_cpu_s"] - a["godot_cpu_s"]) / elapsed}
        if "godot_render_ns" in a and "godot_render_ns" in b:
            summary[phase]["game_render_pct"] = (b["godot_render_ns"] - a["godot_render_ns"]) / elapsed / 1e7
    print(json.dumps({"image": cloud.IMAGE, "summary": summary, "samples": samples}))


if __name__ == "__main__":
    asyncio.run(run())
