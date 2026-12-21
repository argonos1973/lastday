"""Pack the CC0 scans and small branching sprays for create_cave_growth.py."""
from io import BytesIO
from math import cos, degrees, pi, sin
from pathlib import Path
from random import Random
import sys
from zipfile import ZipFile

from PIL import Image, ImageDraw, ImageEnhance


ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "assets/external/polyhaven"
TILE = 512
ATLAS = Image.new("RGBA", (4 * TILE, 4 * TILE))
RNG = Random(81243)
U = RNG.uniform


def tile(index, image):
    content = image.resize((TILE - 12, TILE - 12), Image.Resampling.LANCZOS)
    ATLAS.paste(content, (index % 4 * TILE + 6, index // 4 * TILE + 6))


def scan(name):
    folder = SOURCE / name / "textures"
    image = Image.open(folder / f"{name}_diff_4k.jpg")
    alpha = Image.open(folder / f"{name}_alpha_4k.png").convert("L")
    image.putalpha(alpha.point(lambda a: 0 if a < 48 else a))
    return image


def ivy_leaves(source):
    with ZipFile(source) as archive:
        def load(channel):
            return Image.open(BytesIO(archive.read(f"LeafSet017_2K-JPG_{channel}.jpg")))

        ivy = load("Color")
        ivy.putalpha(load("Opacity").convert("L").point(lambda a: 0 if a < 48 else a))
    result = []
    for y0, y1 in [(0, 705), (705, 1404), (1404, 2048)]:
        for x in [0, 1024]:
            leaf = ivy.crop((x, y0, x + 1024, y1))
            leaf = leaf.crop(leaf.getbbox())
            result.append(leaf)
    return result


def sprig(leaves, ivy):
    # Bake the small secondary shoots only. The leading leaves are separate
    # folded meshes and the main stem is grown on the cliff in Blender.
    img = Image.new("RGBA", (768, 768))
    pen = ImageDraw.Draw(img)
    for j in [1, -1, 0]:
        root = (384, 751)
        angle = j * U(.47, .64)
        count = 12 if j == 0 else RNG.randint(6, 9)
        for k in range(count):
            angle += U(-.12, .12) - .028 * j
            end = (root[0] + 51 * sin(angle), root[1] - 51 * cos(angle))
            pen.line([root, end], (86, 68, 34), max(2, 8 - k))
            root = end
            if k < 2:
                continue
            for side in [-1, 1]:
                a = angle + side * U(.47, 1.53)
                length = U(91, 141) * (1.0 - .32 * k / count)
                if ivy:
                    length *= 1.19
                width = length * U(.83, 1.17) if ivy else length * U(.40, .67)
                x = root[0] + length * .42 * sin(a)
                y = root[1] - length * .42 * cos(a)
                leaf = RNG.choice(leaves).resize((int(width), int(length)), Image.Resampling.LANCZOS)
                leaf = ImageEnhance.Brightness(leaf).enhance(U(.68, 1.02) + .15 * k / count)
                leaf = leaf.rotate(-degrees(a), Image.Resampling.BICUBIC, expand=True)
                img.alpha_composite(leaf, (round(x - leaf.width / 2), round(y - leaf.height / 2)))
    return img


def thicket(leaves):
    img = Image.new("RGBA", (1024, 1024))
    for x, y, angle in [(16, 298, 34), (374, 245, -31), (0, 45, 10), (270, 18, -8), (98, 198, 4)]:
        shoot = sprig(leaves, True).rotate(angle, Image.Resampling.BICUBIC)
        img.alpha_composite(shoot, (x, y))
    return img


def meadow(base, dry):
    img = Image.new("RGBA", (1024, 1024))
    pen = ImageDraw.Draw(img)
    for crop, pos in [((49, 2450, 775, 4060), (116, 345)), ((1570, 2630, 2530, 4070), (361, 314)),
                      ((2700, 2540, 3550, 4060), (596, 386))]:
        img.alpha_composite(base.crop(crop).resize((314, 608)), pos)
    for i in range(114):
        x = U(321, 690)
        spread = (x - 512) * U(.35, 1.0) + U(-217, 217)
        height = U(285, 939) * (1.0 - abs(spread) / 875)
        tone = (168, 139, 74) if RNG.random() < dry else (117, 132, 63)
        light = U(.74, 1.28)
        curl = U(.33, .63)
        width = U(7, 18)
        curve = [(x + spread * (j / 12) ** 1.7, 1012 - height * sin(j * pi * curl / 12)) for j in range(13)]
        for j in range(12):
            tint = tuple(round(c * light * (.52 + j * .051)) for c in tone)
            pen.line(curve[j:j + 2], tint, int((1 - j / 13) * width) + 1)
        if i % 15 == 0:
            for j in range(13):
                a, b = curve[10]
                a += j * (curve[11][0] - a) / 9
                b -= j * 6
                pen.line((a, b, a + U(-14, 14), b - 16), (179, 152, 89), 4)
    return img


def main():
    leaves = ivy_leaves(sys.argv[1])
    for index, leaf in enumerate(leaves):
        tile(index, leaf)
    bracken = scan("fern_02")
    for i, box in enumerate([(320, 435, 1040, 3900), (2920, 415, 3515, 3680)]):
        frond = bracken.crop(box)
        # Isolate the stray tips from the next frond in the original scan.
        if i == 0:
            frond.paste((0, 0, 0, 0), (554, 0, 720, 515))
        else:
            frond.paste((0, 0, 0, 0), (0, 2020, 42, 2210))
        tile(6 + i, ImageEnhance.Brightness(frond).enhance(1.25))
    grass = scan("grass_bermuda_01")
    tile(8, meadow(grass, .09))
    tile(9, meadow(grass, .38))
    plant = Image.open(SOURCE / "periwinkle_plant/textures/periwinkle_plant_cutout_1024.png")
    twigs = [plant.crop(box).rotate(90, expand=True) for box in
             [(205, 115, 397, 212), (560, 651, 775, 785), (316, 814, 627, 1008)]]
    for i in range(10, 14):
        tile(i, sprig(twigs if i < 12 else leaves, i >= 12))
    tile(14, thicket(leaves))
    tile(15, plant.crop((62, 0, 94, 1024)))
    ATLAS.save(ROOT / "assets/models/environment/cave_leaves.png")


if __name__ == "__main__":
    main()
