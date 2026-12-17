"""Make matching colour/alpha and tangent normal atlases from the CC0 sources."""
from pathlib import Path
import sys

from PIL import Image, ImageEnhance


ROOT = Path(__file__).resolve().parents[2]
SOURCE = Path(sys.argv[1])
OUTPUT = ROOT / "assets/models/environment/pines"
TILE = 1024


def tile(folder, name, brightness):
    def load(kind):
        return Image.open(folder / f"{name}_{kind}_1k.png")

    colour = ImageEnhance.Brightness(load("diff").convert("RGB")).enhance(brightness)
    if "twig" in name:
        colour.putalpha(load("alpha").convert("L"))
    return colour, load("nor_gl")


def main():
    pine = ROOT / "build/tmp/pine_sapling_source/textures"
    fir = SOURCE / "fir_sapling_medium/textures"
    juniper = SOURCE / "juniper-shrub"
    surfaces = [
        tile(pine, "pine_sapling_medium_bark", 1.37),
        tile(pine, "pine_sapling_medium_twig", 1.12),
        tile(fir, "fir_sapling_medium_twigs", 1.10),
        (Image.open(juniper / "lod0-1.png"), Image.open(juniper / "lod0-0.png")),
    ]
    for channel, filename in enumerate(("alpine_sprays.png", "alpine_normals.png")):
        atlas = Image.new("RGB" if channel else "RGBA", (2 * TILE, 2 * TILE))
        for i, surface in enumerate(surfaces):
            image = surface[channel].resize((TILE, TILE), Image.Resampling.LANCZOS)
            atlas.paste(image, (i % 2 * TILE, i // 2 * TILE))
        atlas.save(OUTPUT / filename)


if __name__ == "__main__":
    main()
