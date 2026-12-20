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
    rf"frame_p50/p95/p99/max=({NUMBER})/({NUMBER})/({NUMBER})/({NUMBER})ms "
    rf"spikes>50=(\d{{1,6}}) spikes>100=(\d{{1,6}}) render_cpu_p95/max=({NUMBER})/{NUMBER}ms "
    rf"render_gpu_p95=({NUMBER})ms "
)
WINDOW = re.compile(rf" frames=(\d{{1,4}}) elapsed_ms=({NUMBER}) cap_fps=(\d{{1,4}})$")
GENERATION = re.compile(
    r"^\[GEN\] (relief|grass|rivers_roads|houses|farms|world_details|ground_clutter|fields|carpet|"
    r"dense_vegetation|forest|cityexp|highmount|objectives|litter|litter_index|floorcover|navigation_wildlife|"
    r"batches|player_hud|near_details_with_litter|combat_warmup|render_warmup|water_warmup|entry_to_control)=(\d{1,10})ms$"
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
        if m := GENERATION.fullmatch(line):
            result[m[1] + "_ms"] = int(m[2])
        elif m := FRAME.match(line):
            fps = float(m[1])
            result["windows"] += 1
            result["min_fps"] = min(result.get("min_fps", fps), fps)
            for key, value in (("worst_window_frame_p50_ms", m[2]), ("worst_window_frame_p95_ms", m[3]),
                               ("worst_window_frame_p99_ms", m[4]), ("max_frame_ms", m[5]),
                               ("worst_window_render_cpu_p95_ms", m[8]), ("worst_window_gpu_p95_ms", m[9])):
                result[key] = max(result.get(key, 0), float(value))
            for key, value in (("frames_over_50ms", m[6]), ("frames_over_100ms", m[7])):
                result[key] = result.get(key, 0) + int(value)
            if window := WINDOW.search(line):
                count, ms = int(window[1]), float(window[2])
                if count and ms > 0:
                    result["cap_fps_last"] = int(window[3])
                    result["frames"] = result.get("frames", 0) + count
                    result["sampled_ms"] = result.get("sampled_ms", 0) + ms
                    result["slowest_window_fps"] = min(result.get("slowest_window_fps", math.inf),
                                                       round(count * 1000 / ms, 2))
    if result.get("sampled_ms"):
        result["mean_fps"] = round(1000 * result["frames"] / result["sampled_ms"], 2)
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
    return summarize_video(raw.decode(errors="replace").splitlines())


def summarize_video(lines):
    """Prefer evidence of delivered video over the configured transport offer."""
    fields = {"fps_hist_count": "browser_fps_samples", "fps": "last_browser_fps",
              "latency": "last_browser_latency_ms"}
    out = {}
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
        elif name.startswith("webrtc_") and 'display="primary"' in name:
            if name.startswith("webrtc_pacer_events{"):
                event = re.search(r'event="(stale_resets|gop_resets|keyreqs|video_dropped)"', name)
                if event:
                    key = "pacer_" + event[1]
            elif name.startswith("webrtc_pacer_queue_bytes{") and 'kind="video"' in name:
                key = "pacer_video_queue_bytes_last"
            elif name.startswith("webrtc_bridge_dropped_frames{"):
                key = "bridge_dropped_frames"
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
    rtc = out.get("webrtc_video_bytes", 0) > 0 or out.get("webrtc_frames_decoded", 0) > 0
    ws = out.get("backpressure_episodes", 0) > 0 or out.get("omitted_frame_runs", 0) > 0
    if rtc or ws:
        out["transport_observed"] = "mixed" if rtc and ws else ("webrtc" if rtc else "websockets")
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
    # Browser report ids can contain characters outside Prometheus' usual
    # label-name alphabet. Parse the label boundary instead of guessing that
    # alphabet, then split the flattened key at its final dot. The object id is
    # also present as a field, so even the first (unsuffixed) object of a type
    # can still be matched back to candidate-pair local/remoteCandidateId.
    labels = re.findall(r'([^=]+?)="((?:[^"\\]|\\.)*)"(?:,|$)', inner)
    types = ("candidate-pair", "local-candidate", "remote-candidate", "inbound-rtp",
             "outbound-rtp", "data-channel", "codec", "transport")
    for key, value in labels:
        key = key.strip()
        base, dot, field = key.rpartition(".")
        if not dot or not base or not field:
            continue
        typ = oid = ""
        for candidate in types:
            if base == candidate:
                typ = candidate
                break
            if base.startswith(candidate + "-"):
                typ, oid = candidate, base[len(candidate) + 1:]
                break
        if typ:
            objects.setdefault((typ, oid), {})[field] = value

    def number(text):
        try:
            n = float(text)
        except (TypeError, ValueError):
            return None
        return n if math.isfinite(n) and n >= 0 else None

    def counter(text):
        n = number(text)
        return n if n is not None and n.is_integer() and n < 2**64 else None

    def milliseconds(key, seconds, samples=1, digits=2):
        # Even finite inputs may overflow on conversion to milliseconds.
        # A non-finite result would invalidate the entire strict JSON archive.
        if seconds is not None and samples:
            ms = seconds / samples * 1000
            if math.isfinite(ms):
                out[key] = round(ms, digits)

    out = {}
    videos = [o for (t, _), o in objects.items() if t == "inbound-rtp" and o.get("kind") == "video"]
    if not videos:
        return out
    stream = max(videos, key=lambda o: counter(o.get("bytesReceived")) or 0)
    codec_id = stream.get("codecId")
    transport_id = stream.get("transportId")
    for field, key in (("bytesReceived", "webrtc_video_bytes"), ("packetsReceived", "webrtc_packets_received"),
                       ("packetsLost", "webrtc_packets_lost"), ("framesReceived", "webrtc_frames_received"),
                       ("framesDecoded", "webrtc_frames_decoded"), ("framesDropped", "webrtc_frames_dropped"),
                       ("frameWidth", "webrtc_frame_width"), ("frameHeight", "webrtc_frame_height"),
                       ("framesPerSecond", "webrtc_frames_per_second"), ("freezeCount", "webrtc_freezes"),
                       ("totalFreezesDuration", "webrtc_freeze_seconds")):
        parse = number if field in ("framesPerSecond", "totalFreezesDuration") else counter
        n = parse(stream.get(field))
        if n is not None:
            out[key] = n
    # RTC totals cover the receiver's lifetime; audio counts are samples,
    # so only divide this video stream's totals by its own frame counts.
    for total, count, key in (
        ("jitterBufferDelay", "jitterBufferEmittedCount", "webrtc_jitter_buffer_ms_mean"),
        ("jitterBufferTargetDelay", "jitterBufferEmittedCount", "webrtc_jitter_buffer_target_ms_mean"),
        ("totalDecodeTime", "framesDecoded", "webrtc_decode_ms_mean"),
        ("totalProcessingDelay", "framesDecoded", "webrtc_processing_ms_mean"),
    ):
        milliseconds(key, number(stream.get(total)), counter(stream.get(count)))
    milliseconds("webrtc_jitter_ms", number(stream.get("jitter")))
    lost, received = out.get("webrtc_packets_lost"), out.get("webrtc_packets_received")
    if lost is not None and received is not None and received + lost > 0:
        out["webrtc_packet_loss_percent"] = round(lost / (received + lost) * 100, 2)
    if stream.get("decoderImplementation"):
        out["webrtc_decoder"] = stream["decoderImplementation"][:64]
    efficient = stream.get("powerEfficientDecoder", "").lower()
    if efficient in ("true", "false"):
        out["webrtc_power_efficient_decoder"] = efficient == "true"
    # A report can list retransmission codecs and other video tracks first.
    # Without a codecId, only report an unambiguous media codec.
    codecs = set()
    for (t, oid), o in objects.items():
        if t != "codec" or (codec_id and codec_id != o.get("id", oid)):
            continue
        media, _, codec = o.get("mimeType", "").partition("/")
        if media.lower() == "video" and codec and codec.lower() not in ("rtx", "red", "ulpfec", "flexfec-03"):
            codecs.add(codec)
    if len(codecs) == 1:
        out["webrtc_codec"] = codecs.pop()[:32]

    def lookup(kind, ident):
        # Some Selkies reports put the id only in the flattened label.
        if ident:
            for (t, oid), obj in objects.items():
                if t == kind and obj.get("id", oid) == ident:
                    return obj
        return {}

    # Nomination and nonzero byte counts can outlive an ICE switch. Only the
    # selected pair of the video transport can supply its path and RTT.
    if not transport_id and any(obj.get("transportId") for (t, _), obj in objects.items() if t == "inbound-rtp"):
        return out
    transports = [o for (t, oid), o in objects.items()
                  if t == "transport" and (not transport_id or transport_id == o.get("id", oid))]
    if len(transports) != 1:
        return out
    pair = lookup("candidate-pair", transports[0].get("selectedCandidatePairId"))
    if pair.get("state") != "succeeded":
        return out
    milliseconds("webrtc_rtt_ms_last", number(pair.get("currentRoundTripTime")), digits=1)
    milliseconds("webrtc_rtt_ms_mean", number(pair.get("totalRoundTripTime")),
                 counter(pair.get("responsesReceived")), digits=1)

    types_seen = set()
    protocols = set()
    for side in ("local", "remote"):
        candidate = lookup(side + "-candidate", pair.get(side + "CandidateId"))
        kind = candidate.get("candidateType", "").lower()
        protocol = candidate.get("protocol", "").lower()
        if kind in ("host", "srflx", "prflx", "relay"):
            out[f"webrtc_{side}_candidate_type"] = kind
            types_seen.add(side)
        if protocol in ("udp", "tcp"):
            out[f"webrtc_{side}_protocol"] = protocol
            protocols.add(protocol)
        if kind == "relay" and "webrtc_media_path" not in out:
            relay = candidate.get("relayProtocol", "").lower()
            out["webrtc_media_path"] = "turn-" + relay if relay in ("udp", "tcp", "tls") else "turn"
    if len(types_seen) == 2 and len(protocols) == 1:
        out.setdefault("webrtc_media_path", protocols.pop() + "-direct")
    return out


def archive(state, sess, reason):
    sid = sess["id"]
    if not re.fullmatch("[0-9a-f]{8}", sid):
        raise ValueError("Unexpected session id")
    report = {"session": sid, "profile": sess["profile"], "created": sess["created"],
              "collected": time.time(), "reason": reason,
              "game": gameplay(state, sid), "video": video(sess)}
    for key in ("transport_offer", "render_cache_hit", "prefer_h264"):
        if key in sess:
            report[key] = sess[key]
    dest = state / "performance"
    dest.mkdir(mode=0o700, exist_ok=True)
    with tempfile.NamedTemporaryFile(mode="w", dir=dest, delete=False) as tmp:
        json.dump(report, tmp, allow_nan=False)
        tmp.write("\n")
    os.replace(tmp.name, dest / (sid + ".json"))
