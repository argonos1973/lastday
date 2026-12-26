"""Soft irregular puff shared by steam, dust, flame and vehicle smoke."""
from math import hypot
from pathlib import Path
from random import Random

from PIL import Image


def bake():
    rng = Random(234)
    side = 256
    layers = []
    for level in range(3, 9):
        n = 2**level
        noise = Image.frombytes("L", (n, n), rng.randbytes(n*n))
        layers.append(noise.resize((side, side), Image.Resampling.BICUBIC))
    sprite = Image.new("RGBA", (side, side))
    for y in range(side):
        for x in range(side):
            r = hypot(x/128-1, y/128-1)
            v = sum((layer.getpixel((x, y))/255-.5)*(.74**i) for i, layer in enumerate(layers))
            density = min(1, max(0, 1.38-r*1.64+.46*v)) * min(1, max(0, (1-r)*9))
            shade = round(max(55, min(255, 181 + 105*v + 26*(1-r))))
            sprite.putpixel((x, y), (shade, shade, shade, round(255*density*density)))
    sprite.save(Path(__file__).resolve().parents[1] / "assets/textures/blast_cloud.png")


if __name__ == "__main__":
    bake()
