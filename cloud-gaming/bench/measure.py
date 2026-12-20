"""Drive isolated LAN Selkies/Godot slots on a Linux host from a Chrome client."""
import argparse
from ipaddress import IPv4Address
import json
from pathlib import Path
import re
import shlex
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
BOOTSTRAP = """import json, os, pathlib, runpy, sys, tempfile
with tempfile.TemporaryDirectory() as tmp:
    root = pathlib.Path(tmp)
    for key in list(os.environ):
        if key.startswith("LD_CLOUD_"):
            del os.environ[key]
    for name, source in json.loads(sys.stdin.readline()).items():
        path = root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(source)
    os.environ["LD_CLOUD_STATE_DIR"] = str(root / "private-state")
    os.environ["LD_CLOUD_ADMIN_PASSWORD_FILE"] = str(root / "no-admin")
    os.environ["LD_CLOUD_EXPERIMENTAL_PROFILES"] = "true"
    sys.path[:0] = [str(root / "bench"), str(root / "orchestrator")]
    runpy.run_module("resume" if (root / "bench/resume.py").exists() else "fixture", run_name="__main__")
"""


def check_route(cfg, server, client):
    if len(client) != cfg["sessions"] or len(server["slots"]) != cfg["sessions"]:
        raise RuntimeError("Missing camera slot")
    for stream, slot in zip(client, server["slots"], strict=True):
        print(stream["result"], {k: slot["game"][k] for k in ("fps", "p50", "p95", "p99", "max")})
        if slot["presses"] != slot["releases"] or slot["presses"] != stream["result"]["count"]:
            raise RuntimeError("Unmatched input edges")
        if slot["cap"] != cfg["fps"] or slot["game"]["scenario"] != "client_turn" or slot["game"]["occluded_frames"]:
            raise RuntimeError("Unexpected frame cap, scene or occluded frames")
        if slot["shared_sky"] != cfg["shared_gpu"] or abs(slot["scale"] - (.85 if cfg["shared_gpu"] else 1)) > .001:
            raise RuntimeError("Unexpected 3D budget in the game viewport")
        if not any("[LITTER] cache hit" in line for line in slot["startup"]) or not any(
                "LastDayNav=true" in line for line in slot["startup"]):
            raise RuntimeError("Missing litter cache or native navigation")
        if cfg["h264_only"] and stream["result"]["codec"].lower() != "video/h264":
            raise RuntimeError("H.264 fallback not negotiated")
        if cfg["check_hud"]:
            hud = slot["hud"]
            print("HUD:", hud)
            if abs(hud["menu_yaw"]) > .001 or not .05 < abs(hud["turn_yaw"]) < .5 or hud["distance"] < .2:
                raise RuntimeError("Unexpected camera or sprint response")


def run():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("host", help="user@private-ipv4")
    parser.add_argument("output", type=Path)
    parser.add_argument("--game", default="game", help="read-only directory under ~/lastday-cloud")
    parser.add_argument("--render-cache", help="prewarm from an offline qa-.../render-cache.zip")
    parser.add_argument("--cache-part", choices=("shaders", "pipelines"), help="isolate one part of the prewarm")
    parser.add_argument("--save-render-cache", help="write an unused qa-.../render-cache.zip")
    parser.add_argument("--height", type=int, choices=(720, 900, 1080), default=900)
    parser.add_argument("--fps", type=int, choices=(30, 45, 60), default=30)
    parser.add_argument("--sessions", type=int, choices=(1, 2), default=1)
    parser.add_argument("--codec", choices=("auto", "h264-first", "av1", "h264"), default="auto",
                        help="allow both codecs in preference order, or pin one encoder for comparison")
    parser.add_argument("--max-kbps", type=int, help="lower the adaptive video ceiling for a bandwidth comparison")
    parser.add_argument("--h264-only", action="store_true", help="answer an AV1-first offer with H.264 only")
    parser.add_argument("--check-hud", action="store_true", help="exercise the real inventory, camera and sprint before the turn")
    parser.add_argument("--session-vsync", action="store_true", help="restore the menu VSync setting before the camera turn")
    parser.add_argument("--shared-gpu", action="store_true",
                        help="apply the shared 3D budget to both camera slots instead of measuring the reference")
    parser.add_argument("--reconnect", choices=("webrtc", "websockets"),
                        help="instead of the camera route, run an isolated 720p30 session handoff")
    parser.add_argument("--world", action="store_true",
                        help="start the handoff from the web and native menus with a temporary loopback world")
    parser.add_argument("--check-death", action="store_true",
                        help="verify movement and end the temporary world test via a server death and the real reaper")
    parser.add_argument("--check-backlog", action="store_true",
                        help="force a delayed WebRTC receiver in the temporary world, then verify live 720p recovery")
    parser.add_argument("--seconds", type=int, default=60)
    parser.add_argument("--cpus", type=float, default=3)
    parser.add_argument("--cpuset", default="0-11")
    args = parser.parse_args()
    ip = args.host.partition("@")[2]
    if not re.fullmatch(r"[\w.][\w.-]*@[0-9.]+", args.host) or not IPv4Address(ip).is_private:
        parser.error("Use a private LAN host")
    if not re.fullmatch(r"game|qa-[\w-]+(?:/[\w-]+)*", args.game) or args.output.exists():
        parser.error("Use game or qa-... and an unused result path")
    for folder in (args.render_cache, args.save_render_cache):
        if folder is not None and not re.fullmatch(r"qa-[\w-]+(?:/[\w-]+)*", folder):
            parser.error("Supply a qa-... folder for render caches")
    if not (15 <= args.seconds <= 300 and 1 <= args.cpus <= 6 and re.fullmatch(r"[0-9,-]+", args.cpuset)):
        parser.error("Invalid duration or CPU budget")
    if args.world and (not args.reconnect or args.game == "game"):
        parser.error("--world requires --reconnect and a private qa-... client")
    if args.check_death and not args.world:
        parser.error("--check-death requires a temporary --world")
    if args.check_backlog and not (args.world and args.reconnect == "webrtc"):
        parser.error("--check-backlog requires --world --reconnect webrtc")
    if args.shared_gpu and args.sessions != 2:
        parser.error("--shared-gpu requires two camera slots")
    if args.reconnect and (args.sessions != 1 or args.height != 720 or args.save_render_cache):
        parser.error("Use --height 720 --sessions 1 and no --save-render-cache with --reconnect")
    if args.reconnect and not args.world and args.fps != 30:
        parser.error("Use --world for a handoff above 30 FPS")
    if args.reconnect and (args.cache_part or args.check_hud or args.max_kbps is not None or args.session_vsync):
        parser.error("Cache isolation, bitrate, VSync and HUD probes require the camera route")
    if args.reconnect and args.h264_only and not (args.world and args.reconnect == "webrtc"):
        parser.error("Receiver preferences require a WebRTC camera run or --world --reconnect webrtc")
    if args.cache_part and not args.render_cache:
        parser.error("--cache-part requires --render-cache")
    if args.h264_only and args.codec in ("h264", "h264-first"):
        parser.error("--h264-only tests negotiation with an AV1-first host")
    cfg = dict(vars(args))
    del cfg["host"], cfg["output"]
    cfg["encoders"] = {"auto": "av1enc,h264enc", "h264-first": "h264enc,av1enc"}.get(args.codec, args.codec + "enc")
    cfg["width"] = args.height * 16 // 9
    lo, hi = {720: (1500, 12000), 900: (2000, 16000), 1080: (2500, 20000)}[args.height]
    if (args.height, args.fps) == (1080, 60):
        lo, hi = 3000, 25000
    if args.max_kbps is not None:
        if not lo < args.max_kbps <= hi:
            parser.error(f"Expected {lo} < --max-kbps <= {hi}")
        hi = args.max_kbps
    cfg["bitrate"] = f"{hi},{lo}-{hi}"
    cmd = ["ssh", "-T", "-oBatchMode=yes", "-oExitOnForwardFailure=yes", "-oServerAliveInterval=10"]
    for port in range(18190, 18190 + args.sessions):
        cmd.extend(["-L", f"127.0.0.1:{port}:127.0.0.1:{port}"])
    files = [HERE / "fixture.py", HERE.parent / "config/session/60-lastday-output.conf"]
    python = "python3"
    if args.reconnect:
        python = '"$HOME/lastday-cloud/venv/bin/python"'
        files.extend([HERE / "resume.py", *sorted((HERE.parent / "orchestrator").glob("*.py")),
                      HERE.parent / "web/assets/game-controls.js", HERE.parent / "web/assets/tablet.js"])
        if args.world:
            files.extend(HERE.parent / name for name in ("web/index.html", "web/assets/style.css", "web/assets/app.js",
                                                        "config/session/autostart", "config/session/launch-lastday.sh"))
        if args.check_death:
            files.append(HERE / "private_world.gd")
    else:
        files.append(HERE.parent / "orchestrator/render_cache.py")
    cmd.extend([args.host, python + " -u -c " + shlex.quote(BOOTSTRAP)])
    with tempfile.TemporaryDirectory() as scratch, tempfile.TemporaryFile(mode="w+") as data, subprocess.Popen(
            cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True) as host:
        try:
            host.stdin.write(json.dumps({str(path.relative_to(HERE.parent)): path.read_text() for path in files}) + "\n")
            host.stdin.write(json.dumps({**cfg, "ip": ip, "route": (HERE / "route.gd").read_text(),
                                        "launcher": (HERE.parent / "config/session/launch-lastday.sh").read_text()}) + "\n")
            host.stdin.flush()
            ready = host.stdout.readline()
            if not ready:
                raise RuntimeError("Private fixture did not start")
            slots = json.loads(ready)
            print("Private slots started:", cfg, flush=True)
            driver = HERE / ("resume.cjs" if args.reconnect else "browser.cjs")
            with subprocess.Popen(["node", str(driver)], text=True,
                                  stdin=subprocess.PIPE, stdout=data) as browser:
                browser.stdin.write(json.dumps({**cfg, "slots": slots, "scratch": scratch}))
                browser.stdin.close()
                try:
                    while browser.poll() is None and host.poll() is None:
                        try:
                            browser.wait(timeout=1)
                        except subprocess.TimeoutExpired:
                            pass
                    if host.poll() not in (0, None) or browser.poll() not in (0, None):
                        raise RuntimeError("Measurement interrupted")
                    browser.wait(timeout=10)
                    data.seek(0)
                    client = json.load(data)
                    server = json.loads(host.stdout.readline())
                finally:
                    if browser.poll() is None:
                        browser.terminate()
        finally:
            host.stdin.close()
    if host.returncode or browser.returncode:
        raise RuntimeError("Benchmark failed")
    if args.reconnect:
        print(client, server["summary"])
    else:
        check_route(cfg, server, client)
    with args.output.open("x") as f:
        json.dump({"config": cfg, "host": server, "browser": client}, f, indent=2, allow_nan=False)


if __name__ == "__main__":
    run()
