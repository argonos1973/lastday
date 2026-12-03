"""Bounded, operator-only summaries, collected off the relay thread at teardown."""
import base64
from contextlib import ExitStack
from http.client import HTTPConnection, HTTPException
import json
import math
import os
import re
import stat
import tempfile
import time

LOG_PATH = (".local", "share", "godot", "app_userdata", "Un dia mas", "logs")
LOG_LIMIT = 4 * 1024 * 1024
METRICS_LIMIT = 256 * 1024
NUMBER = r"\d{1,10}(?:\.\d{1,6})?"
FRAME = re.compile(
    rf"^\[CLIENT_PROFILE\] connected=true host=false fps=({NUMBER}) "
    rf"frame_p50/p95/p99/max={NUMBER}/{NUMBER}/{NUMBER}/({NUMBER})ms "
    rf"spikes>50=(\d{{1,6}}) spikes>100=(\d{{1,6}}) render_cpu_p95/max={NUMBER}/{NUMBER}ms "
    rf"render_gpu_p95=({NUMBER})ms "
)


def gameplay(state, sid):
    # Every component below homes/ is writable by the session. Never follow it
    # outside the mount or block teardown on a pipe pretending to be a log.
    flags = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW
    try:
        with ExitStack() as stack:
            fd = os.open(state / "homes", flags)
            stack.callback(os.close, fd)
            for part in (sid, *LOG_PATH):
                fd = os.open(part, flags, dir_fd=fd)
                stack.callback(os.close, fd)
            fd = os.open("godot.log", os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=fd)
            with os.fdopen(fd, "rb") as log:
                info = os.fstat(fd)
                if not stat.S_ISREG(info.st_mode):
                    return None
                offset = max(0, info.st_size - LOG_LIMIT)
                log.seek(offset)
                data = log.read(LOG_LIMIT).decode("utf-8", errors="replace")
    except OSError:
        return None
    result = {"windows": 0, "log_tail_only": bool(offset)}
    for line in data.splitlines():
        if m := re.fullmatch(r"\[GEN\] (litter|entry_to_control)=(\d{1,10})ms", line):
            result[m[1] + "_ms"] = int(m[2])
        elif m := FRAME.match(line):
            fps, worst, gpu = float(m[1]), float(m[2]), float(m[5])
            result["windows"] += 1
            result["min_fps"] = min(result.get("min_fps", fps), fps)
            result["max_frame_ms"] = max(result.get("max_frame_ms", worst), worst)
            result["worst_window_gpu_p95_ms"] = max(result.get("worst_window_gpu_p95_ms", gpu), gpu)
            for key, value in (("frames_over_50ms", m[3]), ("frames_over_100ms", m[4])):
                result[key] = result.get(key, 0) + int(value)
    return result


def video(sess):
    connection = HTTPConnection("127.0.0.1", sess["port"], timeout=1.5)
    try:
        auth = base64.b64encode(("ubuntu:" + sess["stream_password"]).encode()).decode()
        connection.request("GET", f"/s/{sess['id']}/api/metrics", headers={"Authorization": "Basic " + auth})
        response = connection.getresponse()
        if response.status != 200:
            return None
        raw = response.read(METRICS_LIMIT + 1)
    except (OSError, HTTPException, KeyError):
        return None
    finally:
        connection.close()
    if len(raw) > METRICS_LIMIT:
        return None
    fields = {"fps_hist_count": "browser_fps_samples", "fps": "last_browser_fps",
              "latency": "last_browser_latency_ms"}
    out = {}
    for line in raw.decode(errors="replace").splitlines():
        parts = line.split()
        if len(parts) != 2:
            continue
        name, value = parts
        key = fields.get(name)
        if name.startswith("websockets_") and 'display="primary"' in name:
            if name.startswith("websockets_gate_events{") and 'event="triggered"' in name:
                key = "backpressure_episodes"
            elif name.startswith("websockets_relay_runs{") and 'event="opened"' in name:
                key = "omitted_frame_runs"
        if key:
            try:
                number = float(value)
            except ValueError:
                continue
            if math.isfinite(number) and number >= 0:
                out[key] = number
    if not out.get("browser_fps_samples"):
        out.pop("last_browser_fps", None)
        out.pop("last_browser_latency_ms", None)
    return out or None


def archive(state, sess, reason):
    sid = sess["id"]
    if not re.fullmatch("[0-9a-f]{8}", sid):
        raise ValueError("Unexpected session id")
    report = {"session": sid, "profile": sess["profile"], "created": sess["created"],
              "collected": time.time(), "reason": reason,
              "game": gameplay(state, sid), "video": video(sess)}
    dest = state / "performance"
    dest.mkdir(mode=0o700, exist_ok=True)
    with tempfile.NamedTemporaryFile(mode="w", dir=dest, delete=False) as tmp:
        json.dump(report, tmp, allow_nan=False)
        tmp.write("\n")
    os.replace(tmp.name, dest / (sid + ".json"))
