"""Cut the CC0 tyre loops. See assets/audio/TYRE_LICENSES.md."""
from array import array
from math import cos, pi, sin
from pathlib import Path
import subprocess
import sys

from build_lince_audio import RATE, save


def cut(source, start, end, highpass):
    raw = subprocess.check_output([
        "ffmpeg", "-v", "error", "-i", str(source), "-ac", "1", "-ar", str(RATE),
        "-af", f"highpass=f={highpass},lowpass=f=9500", "-f", "f32le", "-",
    ])
    clip = array("f", raw)[round(start * RATE):round(end * RATE)]
    assert len(clip) == round((end - start) * RATE)
    return clip


def loop(name, clip, overlap):
    fade = round(overlap * RATE)
    assert len(clip) > 2 * fade
    # Cross the end into the start at equal power, leaving no silent seam.
    for i in range(fade):
        angle = i * pi / (2 * (fade - 1))
        clip[i] = clip[i - fade] * cos(angle) + clip[i] * sin(angle)
    save(name, clip[:-fade])


def splash(folder):
    # Keep the passing tyre's spray, not the approaching engine. The
    # isolated splash is much louder than the field recording.
    spray = cut(folder / "traffic.mp3", 92.04, 94.16, 550)
    water = cut(folder / "puddle.mp3", .52, 2.64, 95)
    loop("tyre_splash", array("f", (s + .14 * w for s, w in zip(spray, water))), .22)


if __name__ == "__main__":
    folder = Path(sys.argv[1])
    # Avoid the engine rev before the squeal and the tail of the pass-by.
    loop("tyre_squeal", cut(folder / "peel.mp3", .32, 1.40, 420), .16)
    loop("tyre_scrub", cut(folder / "earth.mp3", 1.12, 2.66, 120), .22)
    splash(folder)
