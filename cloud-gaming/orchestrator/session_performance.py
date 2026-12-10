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
    lines = raw.decode(errors="replace").splitlines()
    for line in lines:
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
    out.update(webrtc_summary(lines))
    return out or None


def webrtc_summary(lines):
    """Distill the flattened client WebRTC statistics of the last report.

    Selkies embeds the browser's RTCStatsReport in the labels of a single
    webrtc_statistics_info metric, flattened as "<type>[-<id>].<field>" keys.
    The report survives the client disconnecting, so the teardown scrape still
    sees it; loss and frame counts are cumulative over the session, the round
    trip time is the final sample plus whatever mean the pair accumulated.
    """
    line = next((l for l in lines if l.startswith("webrtc_statistics_info{")), "")
    if not line or "}" not in line:
        return {}
    inner = line[line.index("{") + 1:line.rindex("}")]
    objects = {}
    for key, value in re.findall(r'([A-Za-z0-9_.-]+)="((?:[^"\\]|\\.)*)"', inner):
        m = re.match(r"^([a-z-]+?)(?:-([A-Z][A-Za-z0-9_]*))?\.(\w+)$", key)
        if not m:
            continue
        typ, oid, field = m.groups()
        objects.setdefault((typ, oid or ""), {})[field] = value

    def number(text):
        try:
            n = float(text)
        except (TypeError, ValueError):
            return None
        return n if math.isfinite(n) and n >= 0 else None

    out = {}
    videos = [o for (t, _), o in objects.items() if t == "inbound-rtp" and o.get("kind") == "video"]
    if videos:
        stream = max(videos, key=lambda o: number(o.get("bytesReceived")) or 0)
        for field, key in (("bytesReceived", "webrtc_video_bytes"), ("packetsReceived", "webrtc_packets_received"),
                           ("packetsLost", "webrtc_packets_lost"), ("framesReceived", "webrtc_frames_received"),
                           ("framesDecoded", "webrtc_frames_decoded"), ("framesDropped", "webrtc_frames_dropped"),
                           ("framesPerSecond", "webrtc_frames_per_second")):
            n = number(stream.get(field))
            if n is not None:
                out[key] = n
        jitter = number(stream.get("jitter"))
        if jitter is not None:
            out["webrtc_jitter_ms"] = round(jitter * 1000, 2)
        lost, received = number(stream.get("packetsLost")), number(stream.get("packetsReceived"))
        if lost is not None and received is not None and received + lost > 0:
            out["webrtc_packet_loss_percent"] = round(100 * lost / (received + lost), 2)
        if stream.get("decoderImplementation"):
            out["webrtc_decoder"] = stream["decoderImplementation"][:64]
    for (t, _), o in objects.items():
        if t == "codec" and str(o.get("mimeType", "")).startswith("video/") and "webrtc_codec" not in out:
            out["webrtc_codec"] = o["mimeType"].split("/", 1)[1][:32]
    # While the client is connected its nominated pair carries the traffic
    # counters; the final report after a disconnect zeroes them and drops the
    # nomination, so fall back to the worst round trip of any working pair.
    pairs = [o for (t, _), o in objects.items() if t == "candidate-pair" and o.get("state") == "succeeded"]
    if pairs:
        pair = max(pairs, key=lambda o: number(o.get("bytesReceived")) or 0)
        rtts = [n for n in (number(o.get("currentRoundTripTime")) for o in pairs) if n is not None]
        rtt = number(pair.get("currentRoundTripTime"))
        if rtts and (rtt is None or not (number(pair.get("bytesReceived")) or 0)):
            # No traffic anywhere means the media pair can no longer be told
            # apart; the worst working round trip is the honest upper bound.
            rtt = max(rtts)
        if rtt is not None:
            out["webrtc_rtt_ms_last"] = round(rtt * 1000, 1)
        total, count = number(pair.get("totalRoundTripTime")), number(pair.get("responsesReceived"))
        if total is not None and count:
            out["webrtc_rtt_ms_mean"] = round(1000 * total / count, 1)
    return out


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
