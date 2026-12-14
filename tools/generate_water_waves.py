"""Pack a periodic wave field into a linear RGBA texture for the water shader.

RG is surface slope, B is elevation, A is the light density where refracted
rays land on a flat bed. Run with Python 3 and Pillow. No simulation at runtime.
"""
from math import cos, sin, tau, sqrt
from pathlib import Path
from random import Random

from PIL import Image

SIZE = 256
COUNT = SIZE * SIZE
OUTPUT = Path(__file__).resolve().parents[1] / "shaders/wave_field.png"


def field():
    rng = Random(88014)
    dx, dz, heights = ([0.] * COUNT for _ in range(3))
    # Integer spatial frequencies close the tile exactly. Cross swell stops
    # the long crests from becoming a grid when the wind changes direction.
    for band, end, energy, modes in [(3, 7, .85, 32), (7, 15, 1., 62), (15, 31, .55, 74)]:
        for _ in range(modes):
            angle = rng.uniform(-1.57, 1.57) if rng.random() < .32 else rng.gauss(0, .52)
            k = rng.uniform(band, end)
            x, z = round(k * cos(angle)), round(k * sin(angle))
            a = energy / sqrt(modes * (x*x + z*z))
            phase = rng.random() * tau
            h = [a * sin(phase + tau*i/SIZE) for i in range(SIZE)]
            slope = [a * cos(phase + tau*i/SIZE) for i in range(SIZE)]
            for i in range(COUNT):
                u = (x*(i % SIZE) + z*(i // SIZE)) % SIZE
                dx[i] += x*slope[u]
                dz[i] += z*slope[u]
                heights[i] += h[u]
    return dx, dz, heights


def focus(dx, dz):
    # Splat four rays per texel with bilinear weights, wrapping over edges.
    light = [0.] * COUNT
    for i in range(COUNT):
        x, y = i % SIZE, i // SIZE
        for ox, oy in ((0, 0), (1, 0), (0, 1), (1, 1)):
            j = ((y+oy) % SIZE)*SIZE + (x+ox) % SIZE
            u = (x + ox*.5 + 2.45*(dx[i]+dx[j])) % SIZE
            v = (y + oy*.5 + 2.45*(dz[i]+dz[j])) % SIZE
            for col, wx in ((int(u), 1.-u%1), (int(u)+1, u%1)):
                for row, wy in ((int(v), 1.-v%1), (int(v)+1, v%1)):
                    light[(row % SIZE)*SIZE + col % SIZE] += .25 * wx * wy
    return light


if __name__ == "__main__":
    dx, dz, heights = field()
    light = focus(dx, dz)
    data = bytearray()
    for x, z, h, caustic in zip(dx, dz, heights, light):
        for value in (x*.17+.5, z*.17+.5, h*1.04+.5, caustic*.24):
            data.append(round(max(.0, min(1., value)) * 255))
    Image.frombytes("RGBA", (SIZE, SIZE), bytes(data)).save(OUTPUT)
