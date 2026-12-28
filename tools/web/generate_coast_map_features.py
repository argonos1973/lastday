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


def island_contours(field, level, offset):
    # Trace the NW-SE triangles from CoastLandscape._sample_field. Taking the
    # first and last dry point in a column closes the inlets at Alisos and Arco.
    nx, nz, step = field["nx"], field["nz"], field["step"]
    heights = field["heights"]
    links = {}
    for z in range(nz - 1):
        for i in range(z * nx, (z + 1) * nx - 1):
            for triangle in ((i, i+1, i+nx+1), (i, i+nx+1, i+nx)):
                a, b, c = triangle
                if (heights[a] > level) == (heights[b] > level) == (heights[c] > level):
                    continue
                # Key by edge indices, not rounded crossing positions.
                for u, v in ((a, b), (b, c), (c, a)):
                    if heights[u] > level >= heights[v]:
                        start = (u, v)
                    elif heights[u] <= level < heights[v]:
                        end = (v, u)
                links[start] = end

    def crossing(edge):
        a, b = edge
        t = (level - heights[a]) / (heights[b] - heights[a])
        x = a % nx + t * (b % nx - a % nx)
        z = a // nx + t * (b // nx - a // nx)
        return [round(offset[0] + field["x"] + x * step, 1), round(offset[1] + field["z"] + z * step, 1)]

    rings = []
    while links:
        first = next(iter(links))
        line = [crossing(first)]
        edge = links.pop(first)
        while edge != first:
            line.append(crossing(edge))
            edge = links.pop(edge)
        ring = simplify(line + [line[0]], .75)[:-1]
        if len(ring) >= 3:
            rings.append(ring)
    return sorted(rings, key=len, reverse=True)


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
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=60)
    if result.returncode or "ERROR:" in result.stdout:
        raise RuntimeError(f"Failed {description}: {result.stdout[:1000]}")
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
    frontier = godot_survey("tools/web/FrontierMapSurvey.gd", "FRONTIER_MAP=", "southern and island survey")
    names_en = {
        "cay": "Pine Cay", "salt": "Salt Shoal", "north": "North Isle",
        "faro": "Lighthouse Isle", "aguja": "Needle Isle", "brezo": "Heath Isle",
        "alisos": "Alder Isle", "vigia": "Lookout Isle", "junco": "Reed Isle",
        "arco": "Arch Isle", "horizonte": "Horizon Isle",
    }
    fields = {field["name"]: field for field in data["fields"] if field["name"] != "Faro del Oeste"}
    islands = frontier["islands"]
    offset = frontier["offset"]
    levels = [1.4, 3, 6, 10, 16, 24, 34, 45, 56]
    for island in islands:
        name = island.pop("terrain")
        field = fields.pop(name)
        # Each playable island has one continuous coast, but may have multiple peaks.
        points, = island_contours(field, frontier["sea_level"], offset)
        xs, zs = zip(*points)
        top = max(field["heights"])
        island.update({
            "name_es": name.replace("Vigia", "Vigía"),
            "name_en": names_en[island["id"]],
            "label": island["center"],
            "points": points,
            "bounds": [min(xs), min(zs), max(xs), max(zs)],
            "contours": [island_contours(field, h, offset) for h in levels if h < top],
            "trees": [[round(t["pos"][0] + offset[0], 1), round(t["pos"][2] + offset[1], 1)]
                      for t in data["trees"] if t["island"] == name],
        })
    if fields:
        raise RuntimeError(f"Unmapped eastern terrain: {list(fields)}")
    sites = []
    for site in data["military"]:
        sites.append({
            "id": site["id"],
            "pos": [round(float(site["x"]) + offset[0], 1), round(float(site["z"]) + offset[1], 1)],
            "half_x": float(site["half_x"]),
            "half_z": float(site["half_z"]),
        })
    sea = frontier["sea"]
    west, north = sea[:2]
    south = south_valley(sea)
    # EastCoast.shore_x is sampled by Godot across both former limits.
    shore = frontier["shore"]
    if shore[0][1] != north or shore[-1][1] != sea[3] or sea[3] != frontier["plains"]["bounds"][3]:
        raise RuntimeError("Inconsistent shoreline, sea and plains boundaries")
    beach_width = 11
    limits = (ROOT / "scripts/GameConst.gd").read_text()
    western = west_valley()
    northern = north_valley()
    # Draw the entire outflow from its two measured banks, not a duplicate
    # lowland ribbon under a constant-width line from the lake.
    northern["river_banks"] = western["channels"].pop("north_river")
    payload = {
        "mainland": [gd_const(limits, "MOUNTAIN_WEST"), gd_const(limits, "MOUNTAIN_NORTH"),
                     west, gd_const(limits, "MOUNTAIN_SOUTH")],
        "sea": sea,
        "south": south,
        "plains": frontier["plains"],
        "west": western,
        "north": northern,
        "shore": shore,
        "shore_x": west,
        "beach_width": beach_width,
        "beach": [min(p[0] for p in shore) - beach_width, north, max(p[0] for p in shore), sea[3]],
        "pier": {"pos": frontier["pier"], "pump": frontier["pier_pump"], "name_es": "Muelle Este", "name_en": "East Pier"},
        "salinas": {**frontier["salinas"], "name_es": "Muelle de Salinas", "name_en": "Salinas Pier"},
        "gelliswick": frontier["gelliswick"],
        "station": {"pos": frontier["station"], "half_x": 7, "half_z": 5, "name_es": "Comisaría Marítima", "name_en": "Maritime Police Station"},
        "islands": islands,
        "buoys": frontier["buoys"],
        "fuel": frontier["fuel"],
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
