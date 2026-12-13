"""Build the spatial rotor loop from helip.mp3. Requires ffmpeg and Python 3."""
import array
import math
from pathlib import Path
import random
import subprocess
import sys
import wave

ROOT = Path(__file__).resolve().parents[2]
RATE = 32000


def write_wav(name, samples, peak):
    scale = peak * 32767 / max(map(abs, samples))
    pcm = array.array("h", (round(x * scale) for x in samples))
    if sys.byteorder != "little":
        pcm.byteswap()
    with wave.open(str(ROOT / "assets/audio" / name), "wb") as file:
        file.setparams((1, 2, RATE, 0, "NONE", "not compressed"))
        file.writeframes(pcm.tobytes())


def rotor():
    # The first 2 s are silent. Keep the steady middle, before the flyby fades.
    chunk = subprocess.check_output([
        "ffmpeg", "-v", "error", "-i", str(ROOT / "helip.mp3"), "-af",
        "highpass=f=34,lowpass=f=13000", "-ar", str(RATE), "-ac", "1",
        "-f", "s16le", "-",
    ])
    signal = array.array("h", chunk)
    if sys.byteorder != "little":
        signal.byteswap()
    start, end = int(6.6 * RATE), int(13.45 * RATE)
    overlap = int(.72 * RATE)
    if len(signal) < end + overlap + 3200:
        raise ValueError("Expected the original 22 s helip.mp3")
    # Match the low-frequency blade pulses before overlapping both sides.
    def score(i):
        return sum(signal[start + j] * signal[i + j] for j in range(0, overlap, 16))
    best = max(range(end - 3200, end + 3201, 4), key=score)
    cut = max(range(best - 3, best + 4), key=score)
    samples = list(signal[start:cut])
    for j in range(overlap):
        angle = j * math.pi / (2 * (overlap - 1))
        samples[j] = math.cos(angle) * signal[cut+j] + math.sin(angle) * signal[start+j]
    write_wav("helicopter_rotor.wav", samples, .86)
    print(f"Rotor: {len(samples)/RATE:.3f}s, seam delta {abs(samples[0]-samples[-1]):.0f}")


def impact():
    # A short low thump and flexing sheets. Never synthesize in the render loop.
    rng = random.Random(272)
    noise = 0
    samples = []
    for i in range(int(.63 * RATE)):
        t = i / RATE
        noise = .72 * noise + .28 * rng.uniform(-1, 1)
        body = math.sin(math.tau * (94 - 70*t) * t) + 2.8 * noise
        ring = sum(math.sin(math.tau * f * t) for f in (203, 307, 533, 789))
        samples.append(min(1, i / 55) * (body * math.exp(-17*t) + .13 * ring * math.exp(-10*t)))
    write_wav("helicopter_impact.wav", samples, .81)


if __name__ == "__main__":
    rotor()
    impact()
