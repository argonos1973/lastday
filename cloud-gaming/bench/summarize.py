"""One CSV row per measured slot, with blanks for unavailable counters."""
import argparse
import csv
import json
import math
from pathlib import Path
import re
import sys


def percentile(values, fraction=.5):
    ordered = sorted(v for v in values if v is not None)
    return ordered[math.ceil(len(ordered) * fraction) - 1] if ordered else None


def delta(samples, key):
    a, b = samples[0].get(key), samples[-1].get(key)
    if a is not None and b is not None and b >= a:
        return b - a


def pacer_drops(slot, phase):
    # Selkies counts discarded video packets here, not displayed frames.
    lines = [s for s in slot.get(phase, []) if 'event="video_dropped"' in s and 'display="primary"' in s]
    if len(lines) == 1:
        return int(float(lines[0].split()[-1]))


def route(config, slot, stream):
    game = slot["game"]
    result = stream["result"]
    if not (result["count"] == slot["presses"] == slot["releases"] == len(stream["delays"])):
        raise ValueError("Unmatched press, release or video response")
    if slot["cap"] != config["fps"] or game["scenario"] != "client_turn" or game["occluded_frames"]:
        raise ValueError("Unexpected cap, scene or occluded frames")
    rtc = stream["samples"]
    first, last = rtc[0], rtc[-1]
    loading = [s for s in slot["samples"] if not s["live"]]
    host = [s for s in slot["samples"] if s["live"]]
    startup = "\n".join(slot["startup"])
    generation = dict(re.findall(r"\[GEN\] (\w+)=(\d+)ms", startup))
    startup_vsync = re.search(r'"vsync": (\d+)', startup)
    path = result.get("path")
    pacer = [{"drops": pacer_drops(slot, phase)} for phase in ("pacer_start", "pacer_turn", "pacer")]

    def rate(key, scale=1):
        # The video engine can close its DRM fd before the last game sample.
        # Divide by the same interval that provided the counter, not the run.
        samples = [s for s in host if s.get(key) is not None]
        if len(samples) < 2:
            return None
        value, seconds = delta(samples, key), delta(samples, "t")
        return value / seconds / scale if value is not None and seconds else None

    # The same frame count and clock underlie both Selkies readings.
    # Their difference includes scheduling and preparation, not just the blit.
    pre_encode = [s["pipeline_ms"] - s["encode_ms"] for s in rtc
                  if s.get("pipeline_ms") is not None and s.get("encode_ms") is not None]
    return {
        "slots": config["sessions"], "seconds": config["seconds"], "height": config["height"], "fps_cap": slot["cap"],
        "cpus": config["cpus"], "affinity": config["cpuset"], "seeded": bool(config.get("render_cache")),
        "entry_ms": generation.get("entry_to_control"), "litter_ms": generation.get("litter_index"),
        "load_throttles": host[0]["nr_throttled"], "load_freezes": first.get("freezes"),
        "load_freeze_s": first.get("freezeSeconds"), "load_drops": first.get("dropped"),
        "load_peak_package_c": max((s["package_c"] for s in loading if "package_c" in s), default=None),
        "load_package_throttles": delta(loading, "package_throttled") if loading else None,
        "game_fps": game["fps"], "game_min_1s": min(slot.get("fps_windows", []), default=None),
        **{f"frame_{k}_ms": game[k] for k in ("p50", "p95", "p99", "max")},
        **{k: game[k] for k in ("over_50", "over_100", "render_cpu_p95", "render_gpu_p95", "physics_p95")},
        "slot_cpu_cores": rate("usage_usec", 1e6), "game_cpu_cores": rate("godot_cpu_s"),
        "throttles": delta(host, "nr_throttled"), "godot_render_pct": rate("godot_render_ns", 1e7),
        "selkies_video_pct": rate("selkies_video_ns", 1e7), "package_throttles": delta(host, "package_throttled"),
        **{f"peak_{k}": max((s[k] for s in host if k in s), default=None)
           for k in ("memory_mib", "anon_mib", "swap_mib", "package_c", "gpu_mhz", "godot_drm_resident_kib")},
        "video_memory_mib": game.get("video_mb"), "oom_kills": host[-1].get("oom_kill"),
        "capture": last.get("capture"), "encoder": last.get("encoder"), "decoder": last.get("decoder_type"),
        "health": slot.get("stream_health"), "path": "/".join(path) if path and all(path) else None,
        "codec": result.get("codec"), "browser": stream.get("version"),
        "encoders": config.get("encoders") or {"av1": "av1enc", "h264": "h264enc"}.get(config.get("codec")),
        "bitrate_setting": config.get("bitrate"), "vsync": slot.get("vsync", startup_vsync[1] if startup_vsync else None),
        "cache_part": config.get("cache_part"),
        "target_mbps": percentile(s.get("target_mbps") for s in rtc),
        "video_mbps": percentile(s.get("video_mbps") for s in rtc),
        "peak_mbps": max((s["peak_mbps"] for s in rtc if s.get("peak_mbps") is not None), default=None),
        "keyframes": delta(rtc, "keyframes"), "retransmitted_bytes": delta(rtc, "retransmitted"),
        "capture_to_encode_ms": percentile(pre_encode),
        **{k: percentile(s.get(k) for s in rtc) for k in ("encode_ms", "pipeline_ms", "send_ms", "encoded_fps")},
        "rtt_p50_ms": percentile(s.get("rtt") for s in rtc),
        "rtt_p95_ms": percentile((s.get("rtt") for s in rtc), .95),
        "jitter_p95_ms": percentile((s.get("jitter") for s in rtc), .95),
        "video_s": delta(rtc, "ms") / 1000, "freeze_s": delta(rtc, "freezeSeconds"),
        "pacer_before_route": pacer[0]["drops"],
        "pacer_packets_dropped": delta(pacer, "drops"), "pacer_drops_after_3s": delta(pacer[1:], "drops"),
        **{k: result.get(k) for k in ("received_fps", "decoded_fps", "presented_fps", "bitrate_mbps",
                                      "decode_ms", "buffer_ms", "display_p95", "callback_gap_p95", "callback_gap_max",
                                      "dropped", "lost", "freezes", "count", "input_p50", "input_p95", "input_max")},
    }


def rows(path):
    record = json.loads(path.read_text())
    if record["config"].get("reconnect"):
        raise ValueError(f"{path}: handoff data is in host.summary, not a camera run")
    for i, (slot, stream) in enumerate(zip(record["host"]["slots"], record["browser"], strict=True), 1):
        yield {"case": f"{path.parent.name}/{path.stem}", "slot": i, **route(record["config"], slot, stream)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("files", nargs="+", type=Path)
    writer = None
    for path in parser.parse_args().files:
        for row in rows(path):
            if writer is None:
                writer = csv.DictWriter(sys.stdout, fieldnames=row.keys(), lineterminator="\n")
                writer.writeheader()
            writer.writerow({k: round(v, 3) if isinstance(v, float) else v for k, v in row.items()})


if __name__ == "__main__":
    main()
