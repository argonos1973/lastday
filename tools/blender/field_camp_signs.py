"""Paint the camp plates with Pillow. Then run tools/debug/BakeCampCharts.gd
in the imported game to fill the reserved atlas tiles with the terrain maps.
"""
from pathlib import Path

from PIL import Image, ImageDraw


OUT = Path(__file__).resolve().parents[2] / "assets/models/environment/field_camp"
INK, WHITE, GOLD = "#242e2b", "#e7e4cd", "#efb84c"
# Stencil strokes on a 5 x 7 grid. Spaces separate independent strokes.
GLYPHS = {
    "A": "070110405157 0454", "C": "5140100106174756", "F": "070050 0343",
    "I": "0040 2027 0747", "L": "000757", "M": "0700235057",
    "N": "07005750", "O": "011040515647170601", "P": "07004051524303",
    "R": "07004051524303 2357", "S": "50100102134354564707",
    "U": "000617475650", "0": "011040515647170601", "1": "012027 0747",
    "2": "01104051524314050757", "3": "004051524353 134354564707",
    "4": "4047 300454", "5": "5000034354564707", "6": "50100106174756544303",
    "-": "0343",
}


def lettering(draw, title):
    pitch = 143 / len(title)
    for i, glyph in enumerate(title):
        x = 88 + i*pitch
        for stroke in GLYPHS[glyph].split():
            pts = [(round((x + int(a)*(pitch-12)/5)*4), 108+int(b)*23)
                   for a, b in zip(stroke[::2], stroke[1::2])]
            draw.line(pts, WHITE, 31, joint="curve")
    draw.rectangle((320, 210, 940, 218), INK)


def plate(site, title):
    image = Image.new("RGB", (1024, 384), INK)
    d = ImageDraw.Draw(image)
    d.rounded_rectangle((26, 22, 998, 362), radius=13, outline="#b3b6a0", width=6)
    d.rectangle((310, 55, 317, 330), GOLD)
    d.rectangle((345, 55, 925, 67), WHITE)
    for x in range(352, 924, 38):
        d.polygon([(x, 308), (x+13, 308), (x+2, 329), (x-11, 329)], GOLD)
    d.polygon([(79, 88), (253, 88), (253, 223), (166, 295), (79, 223)], GOLD)
    if site == "N":
        d.polygon([(85, 217), (138, 135), (158, 165), (192, 114), (248, 217)], INK)
        d.polygon([(169, 168), (192, 135), (215, 168), (192, 158)], GOLD)
    elif site in "PS":
        for y in (152, 190, 228):
            d.line([(92, y), (128, y-16), (166, y), (204, y-16), (240, y)], INK, 15)
    else:
        for y in (123, 181):
            d.line([(102, y+42), (166, y), (230, y+42)], INK, 23)
    lettering(d, title)
    return image.resize((248, 94), Image.Resampling.LANCZOS)


if __name__ == "__main__":
    atlas = Image.new("RGB", (1024, 1024), INK)
    for index, site, gate, tents in [(0, "N", "CIMA", 2), (4, "C", "SUR", 2),
                                     (8, "F", "", 1), (12, "R", "", 1),
                                     (16, "P", "PINOS", 6), (24, "S", "SAL", 2)]:
        for number in range(tents+1):
            slot = index + number
            title = f"{site}-{number:02}" if number else gate
            if title:
                atlas.paste(plate(site, title), (slot % 4 * 256 + 4, slot // 4 * 128 + 17))
    atlas.save(OUT / "plates.png")
