"""Cut the two CC0 skid loops. See assets/audio/TYRE_LICENSES.md."""
from array import array
from math import cos, pi, sin
from pathlib import Path
import subprocess
import sys

from build_lince_audio import RATE, save


def loop(source, name, start, end, overlap, highpass):
    raw = subprocess.check_output([
        "ffmpeg", "-v", "error", "-i", str(source), "-ac", "1", "-ar", str(RATE),
        "-af", f"highpass=f={highpass},lowpass=f=9500", "-f", "f32le", "-",
    ])
    clip = array("f", raw)[round(start * RATE):round(end * RATE)]
    fade = round(overlap * RATE)
    assert len(clip) == round((end - start) * RATE) > 2 * fade
    # Cross the end into the start at equal power, leaving no silent seam.
    for i in range(fade):
        angle = i * pi / (2 * (fade - 1))
        clip[i] = clip[i - fade] * cos(angle) + clip[i] * sin(angle)
    save(name, clip[:-fade])


if __name__ == "__main__":
    folder = Path(sys.argv[1])
    # Avoid the engine rev before the squeal and the tail of the pass-by.
    loop(folder / "peel.mp3", "tyre_squeal", .32, 1.40, .16, 420)
    loop(folder / "earth.mp3", "tyre_scrub", 1.12, 2.66, .22, 120)
