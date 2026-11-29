#!/usr/bin/env python3
"""Synthesize a seamless surf loop for res://ruido_de_mar.mp3 with pure stdlib.

Output is a WAV; convert it once to MP3 with
`ffmpeg -i mar_oleaje.wav -codec:a libmp3lame -q:a 4 ruido_de_mar.mp3`.

The loop wraps perfectly because every filtered layer is computed on the
signal repeated twice and only the second pass is kept: filter state at the
wrap then matches the start. One swell cycle is exactly half the loop.
"""
import math
import random
import struct
import wave

RATE = 22050
SECONDS = 24.0
N = int(RATE * SECONDS)
random.seed(0x5EA1)


def envelope(i):
    # Two swells per loop: slow rise, faster collapse, plus a faint breeze.
    t = i / N
    swell = 0.5 + 0.5 * math.sin(2 * math.pi * 2 * t - math.pi / 2)
    breeze = 0.5 + 0.5 * math.sin(2 * math.pi * 11 * t + 1.9)
    return (0.30 + 0.70 * swell * swell) * (0.75 + 0.25 * breeze)


def channel():
    white = [random.uniform(-1, 1) for _ in range(N)]
    # Low-pass the noise twice over its own repeat to learn the wrap state.
    lp = [0.0] * N
    state = 0.0
    for rep in range(2):
        for i in range(N):
            state += 0.030 * (white[i] - state)
            if rep:
                lp[i] = state
    hp = [w - l for w, l in zip(white, lp)]
    # Deeper rumble: stronger filtering of the same circular noise.
    rumble = [0.0] * N
    state = 0.0
    for rep in range(2):
        for i in range(N):
            state += 0.004 * (white[i] - state)
            if rep:
                rumble[i] = state
    out = [0.0] * N
    for i in range(N):
        e = envelope(i)
        # Foam hiss rides the swell square; rumble stays nearly constant.
        out[i] = rumble[i] * 1.15 + hp[i] * (0.10 + 0.42 * e * e)
    # Sparse foam crackle at loop-aligned pseudo-random spots.
    pos = 0
    while pos < N:
        pos += int(random.uniform(900, 24000))
        env = envelope(pos % N)
        if random.random() > env * env:
            continue
        for k in range(random.randint(4, 14)):
            idx = (pos + k) % N
            out[idx] += random.uniform(-0.35, 0.35) * math.exp(-k * 0.7)
    peak = max(0.001, max(abs(v) for v in out))
    return [v / peak * 0.62 for v in out]


def main():
    left, right = channel(), channel()
    # Slightly decorrelate channels so the shore sounds wide, not mono.
    shift = int(RATE * 0.11)
    right = right[shift:] + right[:shift]
    with wave.open("mar_oleaje.wav", "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(RATE)
        frames = bytearray()
        for i in range(N):
            frames += struct.pack("<hh",
                int(left[i] * 32767), int(right[i] * 32767))
        w.writeframes(bytes(frames))
    print("mar_oleaje.wav", N / RATE, "s stereo")


if __name__ == "__main__":
    main()
