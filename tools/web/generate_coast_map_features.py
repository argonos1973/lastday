#!/usr/bin/env python3
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / "assets/models/environment/east_coast/islands.tres"
OUT = ROOT / "tools/web/coast_map_features.js"
OFFSET_X = 510.0
OFFSET_Z = 684.0
LAND_Y = 0.25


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
            "id": "cay" if name == "Cayo de Pinos" else "salt",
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
    payload = {
        "sea": [500, -500, 1050, 900],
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
