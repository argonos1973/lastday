#!/usr/bin/env python3
import ast
import json
import math
import os
import re
import shutil
import subprocess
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
    def smooth(a,b,x):
        q = min(1.0, max(0.0, (x-a)/(b-a)))
        return q*q*(3-2*q)
    w += 300.0*smooth(0.0,908.0,-500.0-z)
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


def gd_const(src, name):
    """Read literal map coordinates without requiring Godot on the web host."""
    m = re.search(rf"^const {name}\s*:=\s*(\[\s*\n.*?^\]|[^\n#]+)", src, re.M | re.S)
    if not m:
        raise RuntimeError(f"Missing map constant {name}")
    return ast.literal_eval(re.sub(r"\b(?:Vector[23]|Rect2)\(", "(", m[1]))


def sample_road(points):
    # SouthValley.paths(): Vector2.cubic_interpolate every three metres.
    def cubic(p, x, y, q, t):
        linear = y - p
        square = 2*p - 5*x + 4*y - q
        cube = 3*(x-y) + q-p
        return round(x + 0.5*t*(linear + t*(square + t*cube)), 2)

    road = []
    for i, (a, b) in enumerate(zip(points, points[1:])):
        prev, nxt = points[max(0, i - 1)], points[min(len(points) - 1, i + 2)]
        steps = math.ceil(math.dist(a, b) / 3)
        for j in range(steps):
            t = j / steps
            road.append([cubic(p, x, y, q, t) for p, x, y, q in zip(prev, a, b, nxt)])
    return road + [points[-1]]


def south_valley(sea):
    valley = (ROOT / "scripts/SouthValley.gd").read_text()
    city = (ROOT / "scripts/CityExpansion.gd").read_text()
    extent = gd_const((ROOT / "scripts/Main.gd").read_text(), "MAP_EXTENT")
    end = gd_const((ROOT / "scripts/GameConst.gd").read_text(), "SOUTH_TERRAIN_END")
    cx, _, cz = gd_const(city, "CENTER")
    x, z, w, h = gd_const(city, "ROAD_RING")
    homes, barns = gd_const(valley, "HOMES"), gd_const(valley, "BARNS")
    # Main._create_mountain_peak reserves a buffer west of the playable sea.
    # Without this test the monitor shows an extra ridge at the bay.
    ridges = []
    for ridge in gd_const(valley, "RIDGES"):
        px, pz, rx, rz, _, _ = ridge
        edge = 1.35 * max(rx, rz)
        if px + edge > sea[0] - 12 and pz - edge < sea[3]:
            continue
        ridges.append(ridge)
    if len(homes) != len(barns):
        raise RuntimeError("South Valley farms require a home and a barn")
    farms = []
    for home, barn in zip(homes, barns):
        west = home["pos"][0] < 0
        farms.append({
            "house": home["pos"][::2], "barn": barn[::2],
            "name_es": "Granja oeste" if west else "Granja este",
            "name_en": "West farm" if west else "East farm",
        })
    return {
        "name_es": "Valle del Sur", "name_en": "South Valley",
        "bounds": [-extent, gd_const(valley, "OLD_LIMIT"), extent, end],
        "city": [cx+x, cz+z, cx+x+w, cz+z+h],
        "road": sample_road(gd_const(valley, "ROAD")),
        "width": 2 * gd_const(valley, "HALF_WIDTH"),
        "drives": gd_const(valley, "DRIVES"),
        "groves": gd_const(valley, "GROVES"),
        "ridges": ridges,
        "farms": farms,
    }


def godot_survey(script, prefix, description):
    local = ROOT / "work/godot4.7/Godot.app/Contents/MacOS/Godot"
    godot = os.environ.get("GODOT_BIN") or (local if local.is_file() else shutil.which("godot4") or shutil.which("godot"))
    if not godot:
        raise RuntimeError(f"Set GODOT_BIN to Godot 4.7 to read {description}")
    result = subprocess.run([godot, "--headless", "--path", ROOT, "--script", script],
                            stdout=subprocess.PIPE, text=True, check=True, timeout=60)
    survey = next((line.removeprefix(prefix) for line in result.stdout.splitlines() if line.startswith(prefix)), None)
    if not survey:
        raise RuntimeError(f"Missing {description}; import the Godot project before regenerating the map")
    return json.loads(survey)


def west_valley():
    west = godot_survey("tools/web/WestMapSurvey.gd", "WEST_MAP=", "western survey")

    # Keep both banks: a single fixed-width line loses the basin below the lock.
    def ribbon(banks, tolerance):
        a, b = (simplify(bank, tolerance) for bank in banks)
        return [[round(x, 1), round(z, 1)] for x, z in a + b[::-1]]

    west["river"] = ribbon(west["river"], 1.0)
    west["streams"] = [ribbon(rows, .35) for rows in west["streams"]]
    west["channels"] = {key: ribbon(rows, .35) for key, rows in west["channels"].items()}
    for key in ("road", "service", "summitRoad"):
        west[key] = simplify(west[key], .5)
    # The Blender generator positions the flooded houses relative to the belfry.
    model = ast.parse((ROOT / "tools/blender/west_valley.py").read_text())
    offsets = next(ast.literal_eval(node.value) for node in model.body if isinstance(node, ast.Assign)
                   and isinstance(node.targets[0], ast.Name) and node.targets[0].id == "VILLAGE_HOUSES")
    x, z = west["village"]
    west["houses"] = [[x + dx, z + dz] for dx, dz in offsets]
    return west


def north_valley():
    north = godot_survey("tools/web/NorthMapSurvey.gd", "NORTH_MAP=", "northern survey")
    north["trail"] = simplify(north["trail"], .5)
    return north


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
    west, north, width, height = gd_const((ROOT / "scripts/SeaSwell.gd").read_text(), "BOUNDS")
    sea = [west, north, west + width, north + height]
    south = south_valley(sea)
    if sea[3] != south["bounds"][3]:
        raise RuntimeError("Sea and South Valley have different southern boundaries")
    # One continuous sample chain across the former limit. Match EastCoast.shore_x
    # on the 8 m SeaSwell grid, including the exact end and only one point at each Z.
    stations = [north + i * 8 for i in range(math.ceil(height / 8))] + [sea[3]]
    shore = [[round(501.3 + shore_shift(z), 2), z] for z in stations]
    beach_width = 11
    limits = (ROOT / "scripts/GameConst.gd").read_text()
    payload = {
        "mainland": [gd_const(limits, "MOUNTAIN_WEST"), gd_const(limits, "MOUNTAIN_NORTH"),
                     west, gd_const(limits, "MOUNTAIN_SOUTH")],
        "sea": sea,
        "south": south,
        "west": west_valley(),
        "north": north_valley(),
        "shore": shore,
        "shore_x": west,
        "beach_width": beach_width,
        "beach": [min(p[0] for p in shore) - beach_width, north, max(p[0] for p in shore), sea[3]],
        "pier": {"pos": [516, 693], "name_es": "Muelle Este", "name_en": "East Pier"},
        "station": {"pos": [25, 630], "half_x": 7, "half_z": 5, "name_es": "Comisaría Marítima", "name_en": "Maritime Police Station"},
        "islands": islands,
        "military_sites": sites,
        "labels": {
            "south_beach": ["Playa del Sur", "South Beach"],
            "cay_base": ["Base militar", "Military base"],
            "salt_camp": ["Campamento", "Camp"],
        },
    }
    OUT.write_text("window.COAST_MAP_FEATURES = " + json.dumps(payload, ensure_ascii=False, separators=(",", ":")) + ";\n")
    print(OUT, "islands", [(i["id"], len(i["points"])) for i in islands], "bytes", OUT.stat().st_size)


if __name__ == "__main__":
    main()
