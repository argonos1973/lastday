"""Edit the four CC0 recordings listed in assets/audio/construction/SOURCES.md."""
import sys
from pathlib import Path

import numpy as np

from build_strike_audio import OUT, RATE, add, cut, save


def build(folder):
    (OUT / "construction").mkdir(exist_ok=True)

    # Keep the short pauses and changes of direction of the original handsaw.
    saw = cut(folder / "635376.mp3", 3.34, 13.49, 105, 10500, fade_out=.055)
    save("construction/handsaw.wav", saw, .63)

    # Six blows over two cycles of the overhead swing. Contact is at 40%.
    axe = np.zeros(10 * RATE)
    for at, start, end, level in (
        (.60, 1.84, 2.22, .86), (2.26, 2.80, 3.38, .95),
        (3.93, 3.84, 4.52, .81), (5.60, .47, .91, .93),
        (7.24, 5.30, 6.14, .90), (8.91, 6.15, 6.64, 1.),
    ):
        add(axe, cut(folder / "847816.mp3", start, end, 68, 13500), at, level)
    save("construction/axe.wav", axe * 2.4, .88)

    # Whole runs of nails, with a rest for repositioning, rather than one repeated tap.
    hammer = np.zeros(round(6.8 * RATE))
    for at, start, end, level in (
        (.08, 2.03, 3.50, .77), (1.97, 15.68, 17.44, 1.),
        (4.32, 21.42, 23.58, .95),
    ):
        add(hammer, cut(folder / "498517.mp3", start, end, 80, 12000, fade_out=.06), at, level)
    save("construction/hammer.wav", hammer * 1.9, .82)

    fittings = np.zeros(round(5.7 * RATE))
    for at, start, end in ((.12, 7.46, 8.61), (1.95, 10.52, 12.09), (4.01, 14.06, 15.61)):
        add(fittings, cut(folder / "461739.mp3", start, end, 145, 10500, fade_out=.05), at, 1.)
    save("construction/fittings.wav", fittings * 1.8, .70)


if __name__ == "__main__":
    build(Path(sys.argv[1]))
