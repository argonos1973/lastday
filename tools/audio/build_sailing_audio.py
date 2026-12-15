#!/usr/bin/env python3
"""Build sailing foley from the project's recordings and deterministic synthesis.

Run from any directory with Python 3 and ffmpeg. The mono 24 kHz WAVs include
crossfaded loops, three water impacts, three wood creaks, two rope twangs, and
a boom impact. No audio processing runs in the game. SOURCES.json records
the inputs and edits; generated cloth and rope sounds have no external source.
"""
import array
import hashlib
import json
import math
from pathlib import Path
import random
import shutil
import subprocess
import wave

ROOT = Path(__file__).resolve().parents[2]
DEST = ROOT / "assets/audio/sailing"
RATE = 24000
FFMPEG = shutil.which("ffmpeg") or "/opt/homebrew/bin/ffmpeg"


def recording(path, start, duration, filters):
    """Decode an edited recording directly into memory, without scratch files."""
    pcm = subprocess.run(
        [FFMPEG, "-v", "error", "-ss", str(start), "-i", str(ROOT / path),
         "-t", str(duration), "-af", filters, "-ac", "1", "-ar", str(RATE),
         "-f", "f32le", "pipe:1"], check=True, capture_output=True).stdout
    result = array.array("f")
    result.frombytes(pcm)
    return list(result)


def loop_join(samples, seconds=.4):
    """Overlap the tail and head so the loop has neither a gap nor a click."""
    n = min(int(seconds * RATE), len(samples) // 4)
    body = samples[n:-n]
    seam = [samples[-n + i] * (1 - i / n) + samples[i] * (i / n)
            for i in range(n)]
    return body + seam


def save(name, samples, peak_db=-6, loop=False):
    """Remove DC, fade one-shots, and normalize to a measured peak."""
    mean = sum(samples) / len(samples)
    samples = [v - mean for v in samples]
    if not loop:
        fade = min(int(.025 * RATE), len(samples) // 4)
        for i in range(fade):
            samples[i] *= i / fade
            samples[-i - 1] *= i / fade
    peak = max(abs(v) for v in samples)
    if peak < 1e-6:
        raise ValueError(f"Silent sailing sound: {name}")
    gain = 32767 * 10 ** (peak_db / 20) / peak
    pcm = array.array("h", (round(v * gain) for v in samples))
    with wave.open(str(DEST / (name + ".wav")), "wb") as out:
        out.setnchannels(1)
        out.setsampwidth(2)
        out.setframerate(RATE)
        out.writeframes(pcm.tobytes())
    return {"duration": round(len(samples) / RATE, 3), "peak_dbfs": peak_db,
            "format": "24 kHz mono PCM16", "loop": loop}


def cloth():
    """Irregular low cloth thumps plus filtered rustle as a loose sail flaps."""
    rng = random.Random(7419)
    length = 8 * RATE
    signal = [0.0] * length
    slow = fast = 0.0
    for i in range(length):
        noise = rng.uniform(-1, 1)
        slow += .06 * (noise - slow)
        fast += .42 * (noise - fast)
        signal[i] = (fast - slow) * .06
    t = 0.0
    while t < 8:
        duration = rng.uniform(.055, .17)
        pitch = rng.uniform(50, 95)
        amplitude = rng.uniform(.25, .8)
        for k in range(int(duration * RATE)):
            i = (int(t * RATE) + k) % length
            x = k / RATE
            envelope = math.sin(math.pi * x / duration) ** 2
            signal[i] += amplitude * envelope * (
                .28 * math.sin(2 * math.pi * pitch * x) +
                .18 * rng.uniform(-1, 1))
        t += rng.uniform(.09, .28)
    return loop_join(signal)


def rope(index):
    """A short damped, slightly inharmonic rope/wood tension release."""
    rng = random.Random(830 + index)
    pitch = 115 + index * 32
    return [sum(math.sin(2 * math.pi * pitch * partial * (i / RATE)) *
                math.exp(-(i / RATE) * (7 + partial * 3)) / partial ** 1.6
                for partial in (1, 2.03, 3.12, 4.25)) * .25
            + rng.uniform(-.05, .05) * math.exp(-i / RATE * 80)
            for i in range(int(.75 * RATE))]


def main():
    DEST.mkdir(parents=True, exist_ok=True)
    manifest = {"sources": {}, "clips": {}}
    for path in ("ruido_de_mar.mp3", "andarporagua.mp3",
                 "objetocaeagua.mp3", "abrirpuerta.mp3", "cerrarpuerta.mp3"):
        manifest["sources"][path] = {
            "origin": "Existing project recording; original license unchanged",
            "sha256": hashlib.sha256((ROOT / path).read_bytes()).hexdigest()}
    specs = [
        ("open_sea_loop", "ruido_de_mar.mp3", 5, 14,
         "highpass=f=75,lowpass=f=2600", True, -10),
        # Stay inside the continuous wash. The silent intro and tail used
        # to cut the flow once a loop, even at constant hull speed.
        ("hull_rush_loop", "andarporagua.mp3", 1.4, 7.5,
         "highpass=f=55,lowpass=f=5800,acompressor=threshold=0.013:ratio=5:attack=1.5:release=130", True, -8),
        ("gybe_bang", "cerrarpuerta.mp3", 0, 3.6,
         "silenceremove=start_periods=1:start_threshold=-35dB:start_silence=0.01,lowpass=f=2200,atrim=duration=0.7", False, -6),
    ]
    # The leading transient belongs on the frame the stem meets the crest.
    for index, start in enumerate((2.47, 4.91, 7.185), 1):
        specs.append((f"wave_slap_{index}", "objetocaeagua.mp3", start, .84,
                      "highpass=f=55,lowpass=f=5800,acompressor=threshold=0.013:ratio=5:attack=1.5:release=180,"
                      "afade=t=out:st=0.4:d=0.44", False, -6))
    for index, pitch in enumerate((.76, .88, 1.05), 1):
        specs.append((f"rigging_creak_{index}", "abrirpuerta.mp3", .1, 3.8,
                      f"asetrate=48000*{pitch},aresample=24000,"
                      "highpass=f=150,lowpass=f=2200,"
                      "silenceremove=start_periods=1:start_threshold=-38dB:start_silence=0.01,"
                      "atrim=duration=1.2", False, -9))
    for name, source, start, duration, filters, loop, peak in specs:
        samples = recording(source, start, duration, filters)
        if loop:
            samples = loop_join(samples)
        manifest["clips"][name] = {
            **save(name, samples, peak, loop), "source": source,
            "start": start, "filters": filters}
    manifest["clips"]["sail_luff_loop"] = {
        **save("sail_luff_loop", cloth(), -9, True),
        "source": "Original procedural cloth flutter; seed 7419"}
    for index in (1, 2):
        name = f"rope_ping_{index}"
        manifest["clips"][name] = {
            **save(name, rope(index), -12),
            "source": "Original damped rope harmonics and friction"}
    (DEST / "SOURCES.json").write_text(json.dumps(manifest, indent=2) + "\n")
    print("SAILING_AUDIO", len(manifest["clips"]), "clips", DEST)


if __name__ == "__main__":
    main()
