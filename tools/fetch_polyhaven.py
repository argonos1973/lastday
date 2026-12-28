"""Download CC0 maps or models from Poly Haven: name[:resolution] ...

Everything goes to tools/blender/sources/polyhaven/, which Git and Godot
ignore. The authored GLBs and textures that ship are built from these files.
"""
import json
import sys
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent / "blender/sources/polyhaven"
AGENT = {"User-Agent": "LastDay asset builder"}
MAPS = {"Diffuse": "diff", "nor_gl": "nor", "arm": "arm", "Rough": "rough", "Displacement": "disp"}


def read(url):
    with urllib.request.urlopen(urllib.request.Request(url, headers=AGENT), timeout=90) as reply:
        return reply.read()


def save(url, path):
    if not path.exists():
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(read(url))
    return path


def fetch(name, size="2k"):
    files = json.loads(read("https://api.polyhaven.com/files/" + name))
    # Both materials and models can include a preview glTF and diffuse maps.
    entry = files.get("gltf", {}).get(size, {}).get("gltf", {})
    if "/Models/" in entry.get("url", ""):
        for relative, extra in entry.get("include", {}).items():
            save(extra["url"], ROOT / name / relative)
        return [save(entry["url"], ROOT / name / (name + ".gltf"))]
    return [save(files[key][size]["jpg"]["url"], ROOT / name / f"{short}_{size}.jpg")
            for key, short in MAPS.items() if key in files and size in files[key]]


if __name__ == "__main__":
    for spec in sys.argv[1:]:
        asset, _, resolution = spec.partition(":")
        for path in fetch(asset, resolution or "2k"):
            print(path.relative_to(ROOT), path.stat().st_size)
