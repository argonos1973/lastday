"""Bake the lasting cannon scars: masonry, timber, metal and ground.

Run in Blender with --background --factory-startup after fetching
broken_brick_wall, rough_plaster_broken, weathered_planks and
burned_ground_01 at 1k with tools/fetch_polyhaven.py.
"""
from pathlib import Path

import bpy
import numpy as np

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / "tools/blender/sources/polyhaven"
OUT = ROOT / "assets/textures"
N = 512
rng = np.random.default_rng(3047)
Y, X = np.mgrid[0:N, 0:N] / (N - 1) * 2 - 1
R, A = np.hypot(X, Y), np.arctan2(Y, X)


def photo(name, crop=1.0):
    image = bpy.data.images.load(str(SRC / name / "diff_1k.jpg"))
    w, h = image.size
    raw = np.empty(w * h * 4, dtype=np.float32)
    image.pixels.foreach_get(raw)
    grid = (np.linspace(0, crop * h - 1, N)).astype(int)
    return raw.reshape(h, w, 4)[::-1][grid][:, grid, :3]


def noise(cells, shape=(N, N)):
    c = rng.normal(size=(cells + 1, cells + 1))
    v, u = np.mgrid[0:shape[0], 0:shape[1]] * cells / N
    i, j = v.astype(int), u.astype(int)
    v, u = v - i, u - j
    v, u = v * v * (3 - 2 * v), u * u * (3 - 2 * u)
    return (c[i, j] * (1 - u) + c[i, j + 1] * u) * (1 - v) + (c[i + 1, j] * (1 - u) + c[i + 1, j + 1] * u) * v


def fbm(cells, octaves=4):
    return sum(noise(cells * 2 ** k) / 2 ** k for k in range(octaves)) / 1.7


def step(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def around(count, wobble):
    """Irregular lobes that meet where the angle wraps."""
    ring = sum(np.cos(A * k + rng.uniform(0, 6.28)) * rng.uniform(.4, 1) / k for k in range(2, count))
    return ring * wobble


def rays(count, width, reach):
    """Cracks and soot streaks thrown out of the crater."""
    out = np.zeros((N, N))
    for angle in rng.uniform(-np.pi, np.pi, count):
        bend = angle + .035 * np.sin(R * rng.uniform(5, 12) + rng.uniform(0, 6)) + fbm(9, 2) * .05
        away = np.abs(np.angle(np.exp(1j * (A - bend)))) * R
        size = rng.uniform(.5, 1) * reach
        out = np.maximum(out, step(width, width * .2, away) * step(size, size * .55, R) * step(.10, .2, R))
    return out


def lit(height, strength):
    gy, gx = np.gradient(height * strength * N / 40)
    normal = np.dstack([-gx, gy, np.ones_like(gx)])
    normal /= np.linalg.norm(normal, axis=2, keepdims=True)
    wide = height
    for shift in (3, 7, 15, 29):
        wide = (wide + np.roll(wide, shift, 0) + np.roll(wide, -shift, 0) + np.roll(wide, shift, 1) + np.roll(wide, -shift, 1)) / 5
    return normal, np.clip(1 + (height - wide) * 2.2, .28, 1.25)[:, :, None]


def mix(a, b, w):
    return a * (1 - w[:, :, None]) + b * w[:, :, None]


def soot(edge, power, seed_cells=5):
    return np.clip(step(1.0, edge, R + fbm(seed_cells) * .10 + around(9, .05)), 0, 1) ** power


def masonry():
    edge = .37 + around(11, .07) + fbm(12) * .05
    pit, chip = step(edge, edge * .62, R), step(edge * 1.5, edge * 1.18, R + fbm(26) * .05)
    cracks = rays(9, .013, .92)
    height = -.55 * pit - .22 * chip - .3 * cracks + fbm(40) * .05 * chip + fbm(18) * .14 * pit
    normal, shade = lit(height, 1.0)
    color = mix(photo("rough_plaster_broken") * 1.12, photo("broken_brick_wall", .62) * .92, step(.25, .7, pit + fbm(16) * .2))
    black = np.clip(soot(.16, 1.35) * .86 + rays(18, .06, 1.0) * .35, 0, .9) * (1 - .6 * pit)
    color = mix(color * shade, np.full((N, N, 3), .035), black)
    return color, np.clip(np.maximum(np.maximum(chip, cracks * .9), black), 0, 1), normal


def timber():
    # Splinters break along the grain: each narrow strip tears its own length.
    strips = np.repeat(rng.normal(size=(N // 4, 1)), 4, 0) + .6 * np.repeat(rng.normal(size=(N // 16, 1)), 16, 0)
    strips = np.where(X < 0, strips, np.roll(strips, 37, 0))
    lens = np.hypot(X * 1.12, Y * 1.42) + strips * .045 + fbm(14) * .06
    hole, torn = step(.36, .29, lens), step(.66, .50, lens)
    fibre = np.repeat(noise(150)[:, :1], N, 1) * .5 + np.repeat(noise(60)[:, :1], N, 1) * .5 + fbm(20) * .25
    height = -.5 * hole - .16 * torn + fibre * .12 * torn * (1 - hole)
    normal, shade = lit(height, 1.0)
    wood = photo("weathered_planks", .16)
    fresh = np.clip(wood.mean(2, keepdims=True) * np.array([1.62, 1.20, .78]) * (1 + fibre[:, :, None] * .22) + .02, 0, 1)
    color = mix(fresh, np.dstack([.055 + fibre * .02, .040 + fibre * .015, .028 + fibre * .01]), hole)
    black = np.clip(soot(.12, 1.6) * .80 + rays(14, .06, .95) * .25, 0, .85) * (1 - .55 * torn)
    return mix(color * shade, np.full((N, N, 3), .03), black), np.clip(np.maximum(torn, black), 0, 1), normal


def metal():
    jag = np.abs(np.sin(A * 4.5 + np.sin(A * 2 + 1.3) * 1.6)) ** 1.6 * .085
    edge = .22 + jag + around(12, .05) + fbm(18) * .035
    hole, lip = step(edge, edge * .88, R), step(edge * 1.42, edge * 1.0, R + fbm(22) * .03)
    height = -.7 * hole + .30 * lip * (1 - hole) + fbm(30) * .03
    normal, shade = lit(height, 1.1)
    grey, rust = fbm(44), fbm(13)
    steel = np.dstack([.40 + grey * .07, .385 + grey * .07, .365 + grey * .065])
    burnt = np.dstack([.24 + rust * .07, .135 + rust * .04, .075 + rust * .025])
    color = mix(mix(burnt, steel, step(.45, .95, lip + grey * .2)), np.full((N, N, 3), .012), hole)
    black = np.clip(soot(.14, 1.35) * .86 + rays(22, .045, .98) * .3, 0, .92) * (1 - lip * .55)
    return mix(color * shade, np.full((N, N, 3), .028), black), np.clip(np.maximum(lip, black), 0, 1), normal


def ground():
    edge = .44 + around(10, .05) + fbm(8) * .07
    bowl, rim = step(edge, 0, R), np.exp(-((R - edge * 1.12) / .10) ** 2)
    height = -.75 * bowl + .30 * rim + fbm(26) * .16
    normal, shade = lit(height, .9)
    earth = photo("burned_ground_01")
    color = mix(earth * np.array([1.25, 1.08, .9]), earth * .42, step(.1, .8, bowl))
    spray = rays(26, .06, 1.0)
    cover = step(1.0, .52, R + fbm(7) * .14 + around(8, .06) - spray * .18)
    return mix(color * shade, np.full((N, N, 3), .03), soot(.05, 2.4) * .55), np.clip(cover, 0, 1), normal


def write(name, data, colorspace):
    h, w = data.shape[:2]
    image = bpy.data.images.new(name, w, h, alpha=True)
    image.colorspace_settings.name = colorspace
    image.pixels.foreach_set(np.clip(data[::-1], 0, 1).astype(np.float32).ravel())
    image.filepath_raw = str(OUT / name)
    image.file_format = "PNG"
    image.save()
    print("SCAR", name, (OUT / name).stat().st_size)


tiles = [masonry(), timber(), metal(), ground()]
albedo, relief = np.zeros((2 * N, 2 * N, 4)), np.zeros((2 * N, 2 * N, 4))
border = step(1.0, .94, np.maximum(np.abs(X), np.abs(Y)))
for i, (color, alpha, normal) in enumerate(tiles):
    window = (slice(i // 2 * N, (i // 2 + 1) * N), slice(i % 2 * N, (i % 2 + 1) * N))
    albedo[window] = np.dstack([color, alpha * border])
    relief[window] = np.dstack([normal * .5 + .5, np.ones((N, N))])
write("blast_scars.png", albedo, "sRGB")
write("blast_scars_normal.png", relief, "Non-Color")
