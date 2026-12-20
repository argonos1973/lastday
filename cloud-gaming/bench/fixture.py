"""Linux side of the private LAN benchmark. Receives its files over SSH stdin."""
import base64
from contextlib import ExitStack
import json
import os
from pathlib import Path
import secrets
import select
import subprocess
import sys
import tempfile
import time
from urllib.request import Request, urlopen
from render_cache import USERDATA, bake_render_cache, render_key, seed_render_cache

BASE = Path.home() / "lastday-cloud"
IMAGE = "ghcr.io/selkies-project/selkies/base:main-ubuntu26.04"


def check_idle():
    with urlopen("http://127.0.0.1:8095/api/status", timeout=2) as response:
        public = json.load(response)
    if public["sessions_active"] or public["queue"]:
        raise RuntimeError("GPU reserved for players")
    memory = next(line for line in Path("/proc/meminfo").read_text().splitlines() if line.startswith("MemAvailable:"))
    if int(memory.split()[1]) < 512 * 1024:
        raise RuntimeError("Host memory pressure")
    if select.select([sys.stdin], [], [], 0)[0]:
        raise RuntimeError("Coordinator disconnected")


def docker(*args):
    return subprocess.check_output(["docker", *args], text=True, stderr=subprocess.STDOUT,
                                   timeout=15).strip()


def local_ice(home):
    # Selkies ignores world-readable ICE files, even an empty LAN-only list.
    path = home / ".config/ice.json"
    with path.open("x") as out:
        path.chmod(0o600)
        out.write('{"iceServers":[]}')


def counters(group):
    cpu = dict(line.split() for line in (group / "cpu.stat").read_text().splitlines())
    data = {k: int(cpu[k]) for k in ("usage_usec", "nr_periods", "nr_throttled", "throttled_usec")}
    data["memory_mib"] = int((group / "memory.current").read_text()) // 1048576
    data["swap_mib"] = int((group / "memory.swap.current").read_text()) // 1048576
    mem = dict(line.split() for line in (group / "memory.stat").read_text().splitlines())
    data["anon_mib"] = int(mem["anon"]) // 1048576
    data["file_mib"] = int(mem["file"]) // 1048576
    events = dict(line.split() for line in (group / "memory.events").read_text().splitlines())
    data["memory_max_events"] = int(events["max"])
    data["oom_kill"] = int(events["oom_kill"])
    data["t"] = time.monotonic()
    # i915 exposes engine time once per DRM client, shared by duplicate FDs.
    # Keep it separate from Godot's viewport timings and from GT frequency.
    seen = set()
    for pid in (group / "cgroup.procs").read_text().split():
        proc = Path("/proc") / pid
        try:
            name = (proc / "comm").read_text().strip()
            if name == "LastDay.x86_64":
                name = "godot"
            if name not in ("godot", "selkies", "Xvfb"):
                continue
            if name == "godot":
                if "godot_pid" in data:
                    raise RuntimeError("Multiple clients in the same QA slot")
                data["godot_pid"] = pid
            ticks = (proc / "stat").read_text().split()
            data[name + "_cpu_s"] = (int(ticks[13]) + int(ticks[14])) / os.sysconf("SC_CLK_TCK")
            for info in (proc / "fdinfo").iterdir():
                try:
                    fields = dict(line.split(":\t", 1) for line in info.read_text().splitlines() if ":\t" in line)
                except OSError:
                    continue
                client = fields.get("drm-client-id")
                if not client or client in seen:
                    continue
                seen.add(client)
                resident = fields.get("drm-resident-system0", "")
                if resident.endswith(" KiB"):
                    key = name + "_drm_resident_kib"
                    data[key] = data.get(key, 0) + int(resident.split()[0])
                for engine in ("render", "video", "copy"):
                    value = fields.get("drm-engine-" + engine, "")
                    if value.endswith(" ns"):
                        key = name + "_" + engine + "_ns"
                        data[key] = data.get(key, 0) + int(value.split()[0])
        except OSError:
            continue
    for sensor in Path("/sys/class/hwmon").glob("hwmon*/temp1_label"):
        if sensor.read_text().strip() == "Package id 0":
            data["package_c"] = int(sensor.with_name("temp1_input").read_text()) / 1000
    for freq in Path("/sys/class/drm").glob("card*/gt_act_freq_mhz"):
        data["gpu_mhz"] = int(freq.read_text())
    throttle = Path("/sys/devices/system/cpu/cpu0/thermal_throttle/package_throttle_count")
    if throttle.is_file():
        data["package_throttled"] = int(throttle.read_text())
    return data


def launch(case, cfg, port, cleanup):
    check_idle()
    home = case / "home"
    wm = home / ".config/openbox"
    wm.mkdir(parents=True)
    if cfg["render_cache"]:
        target = case / "prewarm" if cfg["cache_part"] else home
        if not seed_render_cache(target, BASE / cfg["render_cache"] / "render-cache.zip", cfg["key"]):
            raise RuntimeError("Incompatible or missing render cache")
        if cfg["cache_part"]:
            folder = {"shaders": "shader_cache", "pipelines": "vulkan"}[cfg["cache_part"]]
            (home / USERDATA).mkdir(parents=True)
            (target / USERDATA / folder).rename(home / USERDATA / folder)
    local_ice(home)
    (case / "route.gd").write_text(cfg["route"])
    # Keep the session's X11/audio setup and graphics flags. The editor binary
    # accepts --script, unlike an export template. No world server is contacted.
    launch_sh = cfg["launcher"].replace("LOG=/tmp/lastday.log", "LOG=/out/game.log")
    launch_sh = launch_sh.replace("exec ./LastDay.x86_64", "exec stdbuf -oL /opt/godot/godot "
                                  "--main-pack /opt/lastday/LastDay.x86_64 --script /out/route.gd")
    launch_sh = launch_sh.replace("-- --cloud-mode", f"-- --client-visuals --noon --keep-window-size "
                                 f"--only=client_turn --secs={cfg['seconds']} --cloud-mode")
    if cfg["check_hud"]:
        launch_sh = launch_sh.replace("--only=client_turn", "--check-hud --only=client_turn")
    if cfg["session_vsync"]:
        launch_sh = launch_sh.replace("--only=client_turn", "--session-vsync --only=client_turn")
    if "--script /out/route.gd" not in launch_sh or "--client-visuals" not in launch_sh:
        raise RuntimeError("Unsupported launcher")
    (wm / "autostart").write_text(launch_sh)
    (wm / "autostart").chmod(0o755)
    password = secrets.token_urlsafe(24)
    env = {
        "SELKIES_PORT": "8080", "SELKIES_ENABLE_HTTPS": "false", "SELKIES_MODE": "webrtc",
        "SELKIES_ENABLE_BASIC_AUTH": "true", "SELKIES_BASIC_AUTH_USER": "ubuntu",
        "SELKIES_BASIC_AUTH_PASSWORD": password, "PASSWD": password,
        "SELKIES_RTC_CONFIG_JSON": "/home/ubuntu/.config/ice.json", "SELKIES_WEBRTC_ICE_LITE": "false",
        "SELKIES_WEBRTC_PUBLIC_IP": cfg["ip"], "SELKIES_WEBRTC_UDP_MUX_PORT": str(port),
        "SELKIES_WM": "true", "SELKIES_DESKTOP": "false|locked", "SELKIES_APP_RESTART": "false",
        "SELKIES_WM_MAXIMIZE": "true|locked", "SELKIES_WM_MENUS": "false",
        "SELKIES_WM_KEYBINDS": "false", "SELKIES_WM_DECORATIONS": "false",
        "DISPLAY_SIZEW": str(cfg["width"]), "DISPLAY_SIZEH": str(cfg["height"]),
        "SELKIES_FRAMERATE": str(cfg["fps"]), "LD_CLOUD_FPS": str(cfg["fps"]),
        "SELKIES_ENCODER": cfg["encoders"], "SELKIES_VIDEO_BITRATE": cfg["bitrate"],
        "SELKIES_RATE_CONTROL_MODE": "cbr", "SELKIES_CONGESTION_CONTROL": "true",
        "SELKIES_ENABLE_METRICS_HTTP": "true", "SELKIES_ENABLE_WEBRTC_STATISTICS": "true|locked",
        "SELKIES_ENABLE_SHARING": "false", "SELKIES_MICROPHONE_ON_START": "demand",
        "SELKIES_FILE_MANAGER_ENABLED": "false", "SELKIES_ENABLE_RESIZE": "true|locked",
        "LD_SERVER_URL": "ws://127.0.0.1:1", "LD_CLOUD_LITTER_CACHE": "/opt/lastday/forest-litter.cache",
        "LD_CLOUD_IDLE_FILE": "/home/ubuntu/.cloud-stream-idle",
    }
    if cfg["shared_gpu"]:
        (home / ".cloud-gpu-shared").touch()
        env["LD_CLOUD_SHARED_FILE"] = "/home/ubuntu/.cloud-gpu-shared"
    args = ["docker", "run", "--rm", "-d", "--init", "--pull=never", "--name", "ld-bench-" + secrets.token_hex(5),
            "--ulimit", "core=0", "--memory=6656m", f"--cpus={cfg['cpus']}", f"--cpuset-cpus={cfg['cpuset']}",
            "--shm-size=2g", "--pids-limit=512", "--cap-drop=ALL", "--security-opt=no-new-privileges",
            "--device=/dev/dri", "--group-add", str(os.stat("/dev/dri/renderD128").st_gid),
            "-p", f"127.0.0.1:{port}:8080", "-p", f"{cfg['ip']}:{port}:{port}/udp",
            "-v", f"{home}:/home/ubuntu", "-v", f"{case}:/out", "-v", "/opt/godot:/opt/godot:ro",
            "-v", f"{BASE / cfg['game']}:/opt/lastday:ro",
            "-v", f"{Path(__file__).resolve().parents[1]}/config/session/60-lastday-output.conf:"
                  "/etc/pipewire/pipewire-pulse.conf.d/60-lastday-output.conf:ro"]
    for key in env:
        args.extend(["-e", key])
    cid = subprocess.check_output([*args, cfg["image"]], env={**os.environ, **env}, text=True).strip()
    cleanup.callback(subprocess.run, ["docker", "stop", "-t", "2", cid], stdout=subprocess.DEVNULL, timeout=12)
    pid = docker("inspect", "-f", "{{.State.Pid}}", cid)
    group = Path("/sys/fs/cgroup") / Path(f"/proc/{pid}/cgroup").read_text().split("::")[1].strip().lstrip("/")
    return dict(case=case, cid=cid, group=group, port=port, password=password, samples=[])


def pacer(slot):
    auth = base64.b64encode(("ubuntu:" + slot["password"]).encode()).decode()
    req = Request(f"http://127.0.0.1:{slot['port']}/api/metrics", headers={"Authorization": "Basic " + auth})
    with urlopen(req, timeout=3) as metrics:
        return [s for s in metrics.read(262144).decode().splitlines() if s.startswith("webrtc_pacer_")]


def evidence(slot):
    game = (slot["case"] / "game.log").read_text(errors="replace")
    stream = docker("logs", slot["cid"])
    route = json.loads((slot["case"] / "route.json").read_text())
    route["samples"] = slot["samples"]
    route["stream_health"] = slot["health"]
    route["startup"] = [s for s in game.splitlines() if s.startswith(
        ("Vulkan ", "[GEN]", "[LITTER]", "BENCH_READY", "COMBAT_PROFILE_READY"))]
    route["stream"] = [s for s in stream.splitlines() if s.startswith(("[X11] Encoder:", "[X11] Zero-copy",
                       "[X11] Stream settings active", "INFO:main:Selkies"))][-12:]
    route["pacer_start"] = slot["pacer_start"]
    route["pacer_turn"] = slot["pacer_turn"]
    route["pacer"] = pacer(slot)
    return route


def run():
    cfg = json.loads(sys.stdin.readline())
    check_idle()
    game = BASE / cfg["game"]
    if not all((game / f).is_file() for f in ("LastDay.x86_64", "forest-litter.cache")):
        raise RuntimeError("Missing read-only client or cache")
    cfg["image"] = docker("image", "inspect", "-f", "{{.Id}}", IMAGE)
    cfg["key"] = render_key(game, cfg["image"])
    with ExitStack() as cleanup:
        root = Path(cleanup.enter_context(tempfile.TemporaryDirectory(dir=BASE, prefix="qa-stream-")))
        slots = [launch(root / str(i), cfg, 18190 + i, cleanup) for i in range(cfg["sessions"])]
        deadline = time.monotonic() + 540
        live = announced = False
        while time.monotonic() < deadline:
            check_idle()
            logs = []
            for s in slots:
                p = s["case"] / "game.log"
                log = p.read_text(errors="replace") if p.exists() else ""
                if "SCRIPT ERROR" in log or "ERROR: Failed to load script" in log:
                    raise RuntimeError("Script error in private client")
                logs.append(log)
                sample = counters(s["group"])
                sample.pop("godot_pid", None)
                s["samples"].append({**sample, "live": live})
            if not announced and all(logs):
                print(json.dumps([{"port": s["port"], "password": s["password"]} for s in slots]), flush=True)
                announced = True
            if not live and all("BENCH_READY" in log for log in logs):
                time.sleep(1)
                check_idle()
                for s in slots:
                    s["pacer_start"] = pacer(s)
                    s["health"] = docker("inspect", "-f", "{{.State.Health.Status}}", s["cid"])
                for s in slots:
                    (s["case"] / "go").touch()
                live = True
                turn_started = time.monotonic()
                deadline = turn_started + cfg["seconds"] + 15
            if live and "pacer_turn" not in slots[0] and time.monotonic() - turn_started >= 3:
                # Separate keyframe recovery at the transition from steady motion.
                for s in slots:
                    s["pacer_turn"] = pacer(s)
            if all((s["case"] / "route.json").exists() for s in slots):
                results = [evidence(s) for s in slots]
                if cfg["save_render_cache"]:
                    target = BASE / cfg["save_render_cache"]
                    target.mkdir(parents=True, exist_ok=True)
                    bake_render_cache(slots[0]["case"] / "home", target / "render-cache.zip", cfg["key"])
                break
            time.sleep(1)
        else:
            raise TimeoutError("Private route did not finish")
    print(json.dumps({"image": cfg["image"], "slots": results}))


if __name__ == "__main__":
    run()
