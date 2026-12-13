#!/usr/bin/env python3
import json
import math
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / "assets/models/environment/east_coast/islands.tres"
OUT = ROOT / "tools/web/coast_map_features.js"
OFFSET_X = 510.0
OFFSET_Z = 684.0
LAND_Y = 0.25


def shore_shift(z):
    # Must match CoastLandscape.shore_shift / coast_islands.shore_shift.
    w = 5.2*math.sin(z*0.011+1.3) + 3.1*math.sin(z*0.024+4.2) + 1.8*math.sin(z*0.047+0.6)
    w = 0.7*w + 3.0  # seaward bias: keep the waterline east of the x=500 ground box
    t = min(1.0, max(0.0, (abs(z-690.0)-18.0)/(55.0-18.0)))
    return w * t*t*(3-2*t)


def load_islands():
    text = SRC.read_text()
    match = re.search(r'metadata/json = "(.*)"\n?$', text, re.S)
    if not match:
        raise RuntimeError("islands.tres has no metadata/json payload")
    return json.loads(json.loads('"' + match.group(1).replace("\n", "") + '"'))


def simplify(points, tolerance):
    if len(points) <= 2:
        return points
    ax, az = points[0]
    bx, bz = points[-1]
    dx = bx - ax
    dz = bz - az
    denom = (dx * dx + dz * dz) ** 0.5
    worst = -1.0
    index = 0
    for i in range(1, len(points) - 1):
        px, pz = points[i]
        if denom == 0:
            dist = ((px - ax) ** 2 + (pz - az) ** 2) ** 0.5
        else:
            dist = abs(dz * px - dx * pz + bx * az - bz * ax) / denom
        if dist > worst:
            worst = dist
            index = i
    if worst <= tolerance:
        return [points[0], points[-1]]
    return simplify(points[:index + 1], tolerance)[:-1] + simplify(points[index:], tolerance)


def silhouette(field):
    nx = int(field["nx"])
    step = float(field["step"])
    heights = field["heights"]
    columns = {}
    for i, height in enumerate(heights):
        if float(height) <= LAND_Y:
            continue
        ix = i % nx
        iz = int(i / nx)
        columns.setdefault(ix, []).append(iz)
    upper = []
    lower = []
    for ix in sorted(columns):
        x = OFFSET_X + float(field["x"]) + ix * step
        z_values = [OFFSET_Z + float(field["z"]) + iz * step for iz in columns[ix]]
        upper.append((round(x, 1), round(min(z_values), 1)))
        lower.append((round(x, 1), round(max(z_values), 1)))
    points = simplify(upper + list(reversed(lower)), 2.0)
    return [[x, z] for x, z in points]


def main():
    data = load_islands()
    names = {
        "Cayo de Pinos": ["Cayo de Pinos", "Pine Cay"],
        "Bajo de Sal": ["Bajo de Sal", "Salt Shoal"],
        "Isla Norte": ["Isla Norte", "North Isle"],
        "Isla del Faro": ["Isla del Faro", "Lighthouse Isle"],
        "Isla de la Aguja": ["Isla de la Aguja", "Needle Isle"],
    }
    island_ids = {
        "Cayo de Pinos": "cay", "Bajo de Sal": "salt", "Isla Norte": "north",
        "Isla del Faro": "faro", "Isla de la Aguja": "aguja",
    }
    islands = []
    for field in data["fields"]:
        name = str(field["name"])
        if name not in names:
            continue
        points = silhouette(field)
        cx = sum(p[0] for p in points) / len(points)
        cz = sum(p[1] for p in points) / len(points)
        islands.append({
            "id": island_ids[name],
            "name_es": names[name][0],
            "name_en": names[name][1],
            "label": [round(cx, 1), round(cz, 1)],
            "points": points,
        })
    sites = []
    for site in data["military"]:
        sites.append({
            "id": site["id"],
            "pos": [round(float(site["x"]) + OFFSET_X, 1), round(float(site["z"]) + OFFSET_Z, 1)],
            "half_x": float(site["half_x"]),
            "half_z": float(site["half_z"]),
        })
    # The waterline meanders: sample the shared sines every ~14 m.
    shore = [[round(501.3 + shore_shift(z), 1), z]
             for z in range(-500, 901, 14)]
    shore.append([round(501.3 + shore_shift(900.0), 1), 900])
    bounds = re.search(r"const BOUNDS\s*:=\s*Rect2\(([^)]+)\)",
                       (ROOT / "scripts/SeaSwell.gd").read_text())
    if not bounds:
        raise RuntimeError("SeaSwell.gd has no constant sea bounds")
    west, north, width, height = map(float, bounds.group(1).split(","))
    payload = {
        "sea": [west, north, west + width, north + height],
        "shore": shore,
        "shore_x": 500,
        "beach": [492, -500, 503, 900],
        "pier": {"pos": [516, 693], "name_es": "Muelle Este", "name_en": "East Pier"},
        "station": {"pos": [25, 630], "half_x": 7, "half_z": 5, "name_es": "Comisaría Marítima", "name_en": "Maritime Police Station"},
        "islands": islands,
        "military_sites": sites,
        "labels": {
            "cay_base": ["Base militar", "Military base"],
            "salt_camp": ["Campamento", "Camp"],
        },
    }
    OUT.write_text("window.COAST_MAP_FEATURES = " + json.dumps(payload, ensure_ascii=False, separators=(",", ":")) + ";\n")
    print(OUT, "islands", [(i["id"], len(i["points"])) for i in islands], "bytes", OUT.stat().st_size)


if __name__ == "__main__":
    main()
