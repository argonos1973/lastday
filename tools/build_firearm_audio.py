#!/usr/bin/env python3
"""Trim CC0 field recordings into separate, synchronized firearm cues.

Requires ffmpeg. Sources and attribution: assets/audio/FIREARMS_LICENSES.md.
The cached originals stay under build/tmp, outside the exported resources.
"""
import argparse
import array
import io
import math
from pathlib import Path
import subprocess
import urllib.request
import wave
import zipfile

ROOT = Path(__file__).resolve().parents[1]
RATE = 48000
SOURCES = {
    "shotgun-source.mp3": "https://cdn.freesound.org/previews/184/184418_71257-hq.mp3",
    "casing-source.mp3": "https://cdn.freesound.org/previews/490/490309_9250976-hq.mp3",
}


def prepare_sources(directory):
    directory.mkdir(parents=True, exist_ok=True)
    for name, url in SOURCES.items():
        if not (directory / name).exists():
            with urllib.request.urlopen(url, timeout=30) as response:
                (directory / name).write_bytes(response.read())
    if not all((directory / name).exists() for name in ("pump-source.mp3", "insert-source.mp3")):
        url = "https://opengameart.org/sites/default/files/shotgunsounds.zip"
        with urllib.request.urlopen(url, timeout=30) as response:
            archive = zipfile.ZipFile(io.BytesIO(response.read()))
        for name, entry in (("pump-source.mp3", "Rack"), ("insert-source.mp3", "Subsequent Shells")):
            (directory / name).write_bytes(archive.read(f"ShotgunSounds/{entry}.mp3"))


def cue(directory, source, name, start, end, lowpass=14000, peak_db=-3.0):
    duration = end - start
    filters = (f"atrim=start={start}:end={end},asetpts=PTS-STARTPTS,"
               f"highpass=f=55,lowpass=f={lowpass},"
               f"afade=t=in:d=0.001,afade=t=out:st={max(0, duration - 0.09)}:d=0.09")
    raw = subprocess.check_output([
        "ffmpeg", "-v", "error", "-i", str(directory / f"{source}-source.mp3"),
        "-af", filters, "-ac", "1", "-ar", str(RATE), "-f", "f32le", "pipe:1",
    ])
    samples = array.array("f", raw)
    peak = max(abs(value) for value in samples)
    gain = math.pow(10.0, peak_db / 20.0) / max(peak, 1e-9)
    pcm = array.array("h", (round(value * gain * 32767) for value in samples))
    output = ROOT / "assets/audio" / f"{name}.wav"
    with wave.open(str(output), "wb") as stream:
        stream.setparams((1, 2, RATE, len(pcm), "NONE", "not compressed"))
        stream.writeframes(pcm.tobytes())
    assert max(abs(value) for value in pcm) < 32767
    print(f"{output.name}: {len(pcm) / RATE:.3f}s, mono, peak {peak_db:.1f} dBFS")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source-dir", type=Path, default=ROOT / "build/tmp/firearm-audio-sources")
    args = parser.parse_args()
    prepare_sources(args.source_dir)
    cue(args.source_dir, "shotgun", "shotgun_fire", 0.98, 1.75)
    cue(args.source_dir, "pump", "shotgun_pump", 0.69, 1.06, peak_db=-6.0)
    cue(args.source_dir, "insert", "shotgun_insert", 0.65, 1.26, peak_db=-6.0)
    for index, start in enumerate((0.015, 1.82, 3.27), 1):
        cue(args.source_dir, "casing", f"casing_hard_{index}", start, start + 0.65, peak_db=-5.0)
    cue(args.source_dir, "casing", "casing_soft", 0.015, 0.265, lowpass=900, peak_db=-10.0)


if __name__ == "__main__":
    main()
