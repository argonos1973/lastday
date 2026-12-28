"""Original recordings-free Foley for trees, collapsing walls and mining.

Run with any Python that has NumPy (Blender's bundled interpreter does).
"""
import wave
from pathlib import Path

import numpy as np

RATE = 44100
OUT = Path(__file__).resolve().parents[2] / "assets/audio"
rng = np.random.default_rng(9041)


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


def crack(low, high, tau):
    # A sharp fibre snap with a short woody ring behind it.
    t = np.arange(int(tau * 7 * RATE)) / RATE
    ring = sum(np.sin(2 * np.pi * f * t + rng.uniform(0, 6)) * np.exp(-t / (tau * k))
               for f, k in ((rng.uniform(170, 260), 1.5), (rng.uniform(420, 640), .9), (rng.uniform(900, 1500), .5)))
    return decay(band(tau * 7, low, high), tau) * .8 + ring * .28


def save(name, track, peak=.89):
    track = np.tanh(track * 1.25)
    tail = int(.12 * RATE)
    track[-tail:] *= np.linspace(1, 0, tail)
    data = (track / np.abs(track).max() * peak * 32767).astype("<i2")
    with wave.open(str(OUT / name), "wb") as f:
        f.setparams((1, 2, RATE, 0, "NONE", ""))
        f.writeframes(data.tobytes())
    print("AUDIO", name, round(len(track) / RATE, 2), "s")


def tree():
    track = np.zeros(int(3.6 * RATE))
    add(track, crack(260, 7200, .05), 0, 1.0)
    for i in range(24):
        # Fibres part slowly at first, then all at once as the trunk leans.
        add(track, crack(500, 8000, rng.uniform(.008, .026)), .1 + 1.35 * (i / 24) ** .62, rng.uniform(.10, .34))
    n = int(1.5 * RATE)
    rush = band(1.5, 320, 5200) * np.linspace(0, 1, n) ** 2.4
    add(track, rush * (1 + .35 * np.sin(np.arange(n) / RATE * 43)), .28, .46)
    t = np.arange(int(1.1 * RATE)) / RATE
    thud = np.sin(2 * np.pi * (46 * t - 9 * t * t)) * np.exp(-t / .19)
    add(track, thud, 1.72, 1.25)
    add(track, decay(band(1.5, 60, 900), .20), 1.72, .9)
    add(track, decay(band(1.6, 900, 7800), .36, .02), 1.75, .52)
    for i in range(22):
        add(track, crack(900, 9000, rng.uniform(.004, .013)), 1.74 + rng.exponential(.28), rng.uniform(.08, .3))
    return track


def rubble():
    track = np.zeros(int(4.6 * RATE))
    t = np.arange(int(2.2 * RATE)) / RATE
    add(track, np.sin(2 * np.pi * (39 * t - 4 * t * t)) * np.exp(-t / .52), .05, 1.3)
    rumble = band(3.6, 38, 420)
    add(track, rumble * np.exp(-np.arange(len(rumble)) / RATE / 1.05) * np.minimum(1, np.arange(len(rumble)) / RATE / .12), 0, 1.0)
    for i in range(150):
        size = rng.uniform(.006, .06)
        at = rng.gamma(2.0, .42)
        if at < 3.9:
            add(track, decay(band(size * 6, rng.uniform(90, 700), rng.uniform(1500, 6500)), size), at, rng.uniform(.06, .5) * np.exp(-at / 2.2))
    add(track, decay(band(3.2, 1800, 9000), .95, .25), .25, .22)
    return track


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
    save("tree_fall.wav", tree())
    save("building_collapse.wav", rubble())
    save("pickaxe.wav", pickaxe())
