"""Build the CC0 destruction cues and the original procedural pickaxe.

Pass the MP3 folder described in assets/audio/DESTRUCTION_LICENSES.md.
Requires NumPy and ffmpeg. With no arguments, rebuild just the pickaxe.
"""
import subprocess
import sys
import wave
from pathlib import Path

import numpy as np

RATE = 44100
OUT = Path(__file__).resolve().parents[2] / "assets/audio"
rng = np.random.default_rng(9041)
# Preserve the mining take after retiring the two synthesized effects before it.
rng.bit_generator.advance(2_142_314)


def band(seconds, low, high, slope=1.0):
    n = int(seconds * RATE)
    f = np.fft.rfftfreq(n, 1 / RATE)
    shape = 1 / (1 + (low / np.maximum(f, 1)) ** (4 * slope)) / (1 + (f / high) ** (4 * slope))
    out = np.fft.irfft(np.fft.rfft(rng.normal(size=n)) * shape, n)
    return out / np.abs(out).max()


def add(track, sound, at, gain):
    i = int(at * RATE)
    j = min(len(track), i + len(sound))
    track[i:j] += sound[: j - i] * gain


def decay(sound, tau, attack=.002):
    t = np.arange(len(sound)) / RATE
    return sound * np.minimum(1, t / attack) * np.exp(-t / tau)


def save(name, track, peak=.89):
    track = np.tanh(track * 1.25)
    tail = int(.12 * RATE)
    track[-tail:] *= np.linspace(1, 0, tail)
    data = (track / np.abs(track).max() * peak * 32767).astype("<i2")
    with wave.open(str(OUT / name), "wb") as f:
        f.setparams((1, 2, RATE, 0, "NONE", ""))
        f.writeframes(data.tobytes())
    print("AUDIO", name, round(len(track) / RATE, 2), "s")


def cut(source, start, end, highpass, lowpass, speed=1., fade_in=.01, fade_out=.16):
    first, last = round(start * RATE), round(end * RATE)
    filters = (f"aresample={RATE},atrim=start_sample={first}:end_sample={last},"
               f"highpass=f={highpass},lowpass=f={lowpass},asetrate={round(RATE * speed)}")
    raw = subprocess.check_output([
        "ffmpeg", "-v", "error", "-i", str(source), "-af", filters,
        "-ac", "1", "-ar", str(RATE), "-f", "f32le", "-"
    ])
    clip = np.frombuffer(raw, "<f4").astype(float)
    if abs(len(clip) - (last - first) / speed) > 2:
        raise ValueError(f"Wrong source length: {source}")
    head, tail = round(RATE * fade_in), round(RATE * fade_out)
    clip[:head] *= np.linspace(0, 1, head)
    clip[-tail:] *= np.linspace(1, 0, tail)
    return clip / np.abs(clip).max()


def destruction(folder):
    # Keep the first split, crossfade past the pause in the field recording.
    # The two landings are at 1.76 and 1.29 s (see CannonStrike.animate_fall).
    tree = np.zeros(round(3.4 * RATE))
    add(tree, cut(folder / "trunk.mp3", 2.26, 3.23, 85, 12000, fade_out=.26), 0, .76)
    add(tree, cut(folder / "trunk.mp3", 3.74, 6.45, 56, 11500, fade_in=.16), .69, 1.)
    save("tree_fall.wav", tree, .8)
    small = cut(folder / "pine.mp3", 3.12, 5.49, 75, 11500)
    save("tree_fall_small.wav", small, .78)

    # A breach sheds a handful of loose bricks. Save the heavy rolling
    # impacts and the longer trickle of loose rubble for a falling roof.
    wall = cut(folder / "bricks.mp3", 1.54, 4.06, 100, 11500)
    save("wall_break.wav", wall, .74)
    collapse = np.zeros(round(4.8 * RATE))
    add(collapse, cut(folder / "aachen.mp3", 35.8, 39.41, 80, 6800, .85, .05, .96), 0, .62)
    add(collapse, cut(folder / "rock.mp3", 1.21, 4.57, 54, 5400, .84, .32, .54), .24, 1.)
    # Let the heavy pieces crest as the facade lands, before the last stones settle.
    collapse *= np.interp(np.arange(len(collapse)) / RATE,
                          [0, .65, 1.1, 1.6, 2.6, 4.2], [.53, .74, 1., 1., .48, .07])
    add(collapse, cut(folder / "rubble.mp3", 2.9, 7.15, 390, 10500, fade_in=.3, fade_out=.62), .55, .43)
    save("building_collapse.wav", collapse, .84)

    # One dry detonation. Cut before the second report in the distance.
    shell = np.zeros(round(.68 * RATE))
    add(shell, cut(folder / "city.mp3", 0, .48, 190, 12000, .72, .0004), 0, .85)
    add(shell, cut(folder / "blast.mp3", 2.36, 2.69, 65, 3000, 1., .002, .21), .003, 1.)
    save("shell_burst.wav", shell, .8)


def pickaxe():
    # Three passes through the overhead swing. The point meets the vein
    # about 40% into each pass, followed by bouncing chips and a short echo.
    track = np.zeros(5 * RATE)
    for i, pitch in enumerate((1., .946, 1.039)):
        at = (i + .4) * 5 / 3
        add(track, band(.24, 260, 3100) * np.hanning(int(.24 * RATE)), at-.22, .13)
        hit = decay(band(.9, 240, 6800), .027, .0004)
        hit += decay(band(.9, 74, 360), .078) * .85
        t = np.arange(len(hit)) / RATE
        for freq, tau, gain in ((466, .048, .29), (1642, .12, .23), (2953, .16, .12), (5160, .07, .095)):
            hit += decay(np.sin(2 * np.pi * freq * pitch * t), tau, .0006) * gain
        for offset, level in ((0, 1.), (.061, .25), (.103, .17), (.173, .08)):
            add(track, hit, at+offset, level)
        for _ in range(12 + 4*i):
            dt = rng.uniform(.06, .68)
            chip = decay(band(.19, rng.uniform(460, 1600), 7700), rng.uniform(.007, .034))
            add(track, chip, at+dt, rng.uniform(.09, .39) * (1.-dt))
    return track


if __name__ == "__main__":
    if len(sys.argv) > 1:
        destruction(Path(sys.argv[1]))
    else:
        save("pickaxe.wav", pickaxe())
