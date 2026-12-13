"""Author the walkable lighthouse, spiral stair, gallery, and keeper's shelter."""
import json
import math
from pathlib import Path
import sys

import bpy
from mathutils import Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
from coast_station_harbor import Builder, _apply_box_uv, make_pbr_tex_mat, make_solid_mat

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "assets/models/environment/east_coast"
SCRATCH = ROOT / "build/tmp/lighthouse"
STEPS = 120
RISE = .18
TURN = math.tau / 24
GALLERY = STEPS * RISE
HUT_SHIFT = -1.6  # Same as CoastLighthouse.HUT_SHIFT. Leave a walkable alley.


def point(radius, angle, height):
    """Convert a radial Godot position to Blender's axes."""
    return (radius * math.cos(angle), -radius * math.sin(angle), height)


def mesh_object(name, vertices, faces, material):
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(vertices, [], faces)
    mesh.update()
    if material:
        mesh.materials.append(material)
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    _apply_box_uv(obj, 2.4)
    return obj


def ring(name, inner, outer, bottom, top, material, start=0, end=math.tau, segments=64):
    """Build an annular solid, retaining real inner walls and horizontal treads."""
    vertices, faces = [], []
    for i in range(segments + 1):
        angle = start + (end-start)*i/segments
        for height in (bottom, top):
            for radius in (inner, outer):
                vertices.append(point(radius, angle, height))
    for i in range(segments):
        a, b = i*4, (i+1)*4
        faces.extend([(a+2, a+3, b+3, b+2), (a, b, b+1, a+1),
                      (a, a+2, b+2, b), (a+1, b+1, b+3, a+3)])
    faces.extend([(0, 1, 3, 2),
                  (segments*4, segments*4+2, segments*4+3, segments*4+1)])
    return mesh_object(name, vertices, [tuple(reversed(face)) for face in faces], material)


def combine(objects, name):
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    bpy.ops.object.join()
    result = bpy.context.object
    result.name = name
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    return result


def export(name, objects):
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.select_set(True)
    bpy.ops.export_scene.gltf(filepath=str(OUT / (name+".glb")),
                              use_selection=True, export_animations=False, export_yup=True)


def lantern(b):
    # Cast brackets and drip courses step out from the masonry to the gallery.
    h = GALLERY
    for radius, y in [(3.54, -1.10), (3.68, -.42), (4.28, -.24), (4.52, -.11)]:
        ring("Detail_Course", 3.38, radius, h+y, h+y+.12, b.mats["stone"])
    for i in range(24):
        a = i*math.tau/24
        x, z = math.cos(a), math.sin(a)
        b.cyl("Detail", "Bracket", (3.35*x, h-1.10, 3.35*z),
              (4.14*x, h-.21, 4.14*z), .115, "iron", 8)
    # Crown of folded verdigris sheets with a swept eave and raised seams.
    profile = [(3.35, 3.31), (3.46, 3.42), (2.91, 3.59), (2.40, 4.03),
               (1.80, 4.57), (1.08, 4.98), (.41, 5.12)]
    vertices = [point(r, i*math.tau/48, h+y) for r, y in profile for i in range(48)]
    faces = []
    for j in range(len(profile)-1):
        for i in range(48):
            u, v = 48*j+i, 48*j+(i+1)%48
            faces.append((u+48, v+48, v, u))
    mesh_object("Solid_LanternRoof", vertices, faces, b.mats["copper"])
    ring("Detail_Eave", 2.85, 3.40, h+3.26, h+3.38, b.mats["iron"])
    for i in range(16):
        a = i*math.tau/16
        seam = [(r*math.cos(a), h+y+.018, r*math.sin(a)) for r,y in profile[1:]]
        for start,end in zip(seam,seam[1:]):
            b.cyl("Detail", "Seam", start, end, .031, "iron", 6)
    b.cyl("Detail", "Cap", (0,h+5.04,0), (0,h+5.25,0), .46, "iron", 32)
    b.cyl("Detail", "Finial", (0,h+5.25,0), (0,h+6.60,0), .051, "brass", 16)
    b.cyl("Detail", "Vane", (-.96,h+6,0), (.97,h+6,0), .035, "brass", 8)
    b.box("Detail", "Pennant", (-.76,h+6,0), (.43,.36,.045), "copper")
    for rise in [-.19,.19]:
        b.cyl("Detail", "Arrow", (.57,h+6+rise,0), (.96,h+6,0), .035, "brass", 8)


def cottage_trim(b):
    for side in (-1, 1):
        x = -7+side*2.56
        b.box("Detail", "Fascia", (x,2.7,2), (.10,.19,6.54), "wood")
        for z in (-1.20, 5.20):
            b.cyl("Detail", "Bargeboard", (x,2.77,z), (-7,3.61,z), .115, "wood", 6)
        for i in range(12):
            z = -1.16+i*.575
            b.cyl("Detail", "StandingSeam", (x,2.82,z), (-7,3.66,z), .027, "iron", 6)
        for z in (.79, 3.01):
            for i in range(5):
                b.box("Detail", "ShutterSlat", (x-side*.004,1.78,z+(i-2)*.14), (.055,1.15,.13), "copper")
            for y in (1.42, 2.14):
                b.box("Detail", "Strap", (x+side*.04,y,z), (.04,.055,.70), "iron")
    b.cyl("Detail", "Ridge", (-7,3.62,-1.30), (-7,3.62,5.30), .10, "copper", 12)
    b.box("Solid", "Chimney", (-8.32,3.63,.18), (.54,1.64,.55), "stone")
    b.box("Detail", "Coping", (-8.32,4.46,.18), (.68,.14,.67), "red")
    b.cyl("Detail", "Flue", (-8.32,4.51,.18), (-8.32,4.8,.18), .16, "iron", 12)
    for x in (-7.92,-6.08):
        b.box("Detail", "Portal", (x,1.34,5.14), (.15,2.56,.12), "copper")
    b.box("Detail", "PortalHead", (-7,2.55,5.18), (2.18,.16,.19), "wood")
    b.box("Detail", "LampBack", (-8.39,1.9,5.17), (.28,.42,.13), "iron")
    b.cyl("Detail", "Lamp", (-8.39,1.78,5.32), (-8.39,2.05,5.32), .112, "linen", 12)
    for y in (1.75,2.08):
        b.cyl("Detail", "LampCap", (-8.39,y,5.32), (-8.39,y+.04,5.32), .15, "iron", 12)


def build():
    SCRATCH.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    b = Builder.__new__(Builder)
    b.root, b.col, b.base_y = ROOT, bpy.context.scene.collection, 0.0
    b._prop_cache = {}
    plaster = ROOT / "assets/textures/city_interior/facade_lime_0.png"
    concrete = ROOT / "assets/external/textures/concrete_floor_02/concrete_floor_02_diff_4k.jpg"
    wood = ROOT / "assets/external/textures/wood_floor_deck/wood_floor_deck_diff_4k.jpg"
    b.mats = {
        "white": make_pbr_tex_mat("LighthouseLime", plaster, (1.04, 1.01, .90), .9, size=512),
        "red": make_pbr_tex_mat("LighthouseOxide", plaster, (.95, .25, .17), .88, size=512),
        "stone": make_pbr_tex_mat("LighthouseConcrete", concrete, (.72, .73, .70), .94, size=512),
        "wood": make_pbr_tex_mat("KeeperOak", wood, (.66, .53, .36), .87, size=512),
        "iron": make_solid_mat("LighthouseIron", (.055, .075, .08), .55, .65),
        "roof": make_solid_mat("KeeperSlate", (.13, .20, .23), .85),
        "copper": make_solid_mat("WeatheredCopper", (.058, .194, .165), .67, .28),
        "cloth": make_solid_mat("KeeperBlanket", (.30, .37, .28), 1.0),
        "linen": make_solid_mat("KeeperLinen", (.70, .68, .54), 1.0),
        "brass": make_solid_mat("BeaconBrass", (.49, .34, .12), .36, .75),
        "lens": make_solid_mat("BeaconLens", (.9, .72, .38), .2, .15),
        "glass": make_solid_mat("LanternGlass", (.13, .25, .27), .12, .3),
    }
    b.mats.update(plaster=b.mats["white"], enamel=b.mats["iron"], concrete=b.mats["stone"])
    node = next(n for n in b.mats["lens"].node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    node.inputs["Emission Color"].default_value = (1.0, .78, .36, 1.0)
    node.inputs["Emission Strength"].default_value = 0.0  # Driven by daylight in Godot.

    ring("Solid_Footing", .001, 3.8, -.75, .08, b.mats["stone"])
    b.box("Solid", "DoorApron", (-4.2, .005, 0), (2.5, .15, 2.2), "stone")
    ring("Detail_Plinth", 3.34, 3.55, .08, .68, b.mats["stone"],
         math.pi+math.radians(16), 3*math.pi-math.radians(16))
    # Door and slits are gaps in the actual wall rather than painted recesses.
    for band, (bottom, top, material) in enumerate([
            (.08, 2.65, "white"), (2.65, 6.8, "white"), (6.8, 9.2, "red"),
            (9.2, 14.4, "white"), (14.4, 16.8, "red"), (16.8, GALLERY, "white")]):
        for sector in range(48):
            centre = (sector+.5)*math.tau/48
            door = bottom < 2.65 and abs(centre-math.pi) < math.radians(15)
            slit = band in (1, 3, 5) and sector in (0, 12, 24, 36)
            if door:
                continue
            start, end = sector*math.tau/48, (sector+1)*math.tau/48
            intervals = [(bottom, top)]
            if slit:
                window_low = bottom + 1.4
                intervals = [(bottom, window_low), (window_low+1.25, top)]
                for y in (window_low-.09, window_low+1.25):
                    ring("Detail_Sill", 3.32, 3.55, y, y+.09,
                         b.mats["stone"], start-.04, end+.04, 4)
            for low, high in intervals:
                if high > low:
                    ring("Solid_TowerWall", 2.9, 3.4, low, high, b.mats[material],
                         start, end, 1)
    for height in (.08, 2.65, 6.8, 9.2, 14.4, 16.8, GALLERY):
        if height > 2.65:
            ring("Solid_Belt", 3.35, 3.46, height-.06, height+.06, b.mats["stone"])
    b.box("Solid", "DoorLintel", (-3.43, 2.70, 0), (.18, .25, 1.9), "stone")
    for z in (-.88, .88):
        b.box("Solid", "DoorJamb", (-3.42, 1.32, z), (.18, 2.64, .15), "stone")

    # Each revolution gains 4.32 m, leaving full standing headroom.
    b.cyl("Solid", "StairColumn", (0, .08, 0), (0, GALLERY+1.0, 0), .24, "iron", 24)
    for i in range(STEPS):
        angle = math.pi + i*TURN
        top = .08+(i+1)*RISE
        ring("Stair_Tread", 1.10, 2.78, top-.12, top, b.mats["stone"],
             angle, angle+TURN+.0005, 3)
        for radius in (1.12, 2.72):
            if radius > 2 and i < 2:
                continue
            a = (radius*math.cos(angle), top, radius*math.sin(angle))
            tip = (a[0], top+1.0, a[2])
            if i % 2 == 0:
                b.cyl("Solid", "StairUpright", a, tip, .022, "iron", 8)
            next_tip = (radius*math.cos(angle+TURN), top+RISE+1.0,
                        radius*math.sin(angle+TURN))
            b.cyl("Solid", "StairRail", tip, next_tip, .025, "iron", 8)
    # The stairwell also clears the standing capsule before its final flight.
    ring("Solid_GalleryOuter", 2.82, 4.45, GALLERY-.08, GALLERY+.08, b.mats["stone"])
    ring("Solid_GalleryLanding", .001, 2.84, GALLERY-.08, GALLERY+.08,
         b.mats["stone"], math.pi, math.tau+math.pi-13*TURN, 30)
    ring("Solid_GalleryCentre", .001, 1.08, GALLERY-.08, GALLERY+.08, b.mats["stone"])
    for i in range(12):
        angle = math.pi-13*TURN+i*TURN
        x, z = 2.84*math.cos(angle), 2.84*math.sin(angle)
        b.cyl("Solid", "StairwellUpright", (x, GALLERY+.08, z),
              (x, GALLERY+1.15, z), .025, "iron", 8)
        for height in (GALLERY+.60, GALLERY+1.15):
            b.cyl("Solid", "StairwellGuard", (x, height, z),
                  (2.84*math.cos(angle+TURN), height, 2.84*math.sin(angle+TURN)),
                  .025, "iron", 8)
    for i in range(48):
        angle, next_angle = i*math.tau/48, (i+1)*math.tau/48
        a = (4.3*math.cos(angle), GALLERY+.08, 4.3*math.sin(angle))
        b.cyl("Solid", "GalleryUpright", a, (a[0], GALLERY+1.18, a[2]), .03, "iron", 8)
        for height in (GALLERY+.65, GALLERY+1.18):
            b.cyl("Solid", "GalleryRail", (a[0], height, a[2]),
                  (4.3*math.cos(next_angle), height, 4.3*math.sin(next_angle)), .035, "iron", 8)

    # An open lantern frame keeps the gallery accessible around its centre.
    ring("Solid_LanternBase", .001, 1.08, GALLERY+.08, GALLERY+.65, b.mats["stone"])
    b.cyl("Detail", "LensPedestal", (0, GALLERY+.65, 0), (0, GALLERY+1.25, 0), .21, "brass", 32)
    for i in range(9):
        height = GALLERY+1.3+i*.12
        radius = .48 + .09*math.sin(i*math.pi/8)
        ring("Lens_Fresnel", .001, radius, height, height+.10, b.mats["lens"], segments=48)
    for i in range(12):
        angle = i*math.tau/12
        x, z = 2.8*math.cos(angle), 2.8*math.sin(angle)
        b.cyl("Solid", "LanternPost", (x, GALLERY+.08, z), (x, GALLERY+3.3, z), .055, "iron", 12)
    ring("Solid_LanternCornice", 2.72, 3.08, GALLERY+3.12, GALLERY+3.35, b.mats["iron"])
    lantern(b)

    # The keeper's hut sits entirely on the authored summit terrace.
    tower_parts = set(bpy.context.scene.objects)
    b.box("Solid", "KeeperSlab", (-7, -.12, 2), (4.8, .40, 6.0), "stone")
    b.wall_x("KeeperBack", .08, 2.8, -1, -9.4, -4.6, [], "white", thick=.22)
    b.wall_x("KeeperFront", .08, 2.8, 5, -9.4, -4.6,
             [(-7, 1.7, 0, 2.4)], "white", thick=.22)
    for x in (-9.4, -4.6):
        b.wall_z("KeeperSide", .08, 2.8, x, -1, 5, [(1.9, 1.4, 1.2, 2.2)], "white", thick=.22)
    for x in (-8.25, -5.75):
        roof = b.box("Solid", "KeeperRoof", (x, 3.15, 2), (2.7, .16, 6.5), "roof")
        roof.rotation_euler.y = math.radians(-18 if x < -7 else 18)
    for z in (-1, 5):
        mesh_object("Solid_KeeperGable", [
            (x, -side, height) for side in (z-.11, z+.11)
            for x, height in ((-9.4, 2.88), (-4.6, 2.88), (-7, 3.52))
        ], [(0, 1, 2), (3, 5, 4), (0, 3, 4, 1), (1, 4, 5, 2), (2, 5, 3, 0)], b.mats["white"])
    b.box("Solid", "KeeperPorch", (-7, -.005, 5.5), (2.1, .17, 1.0), "stone")
    for x in (-8.7, -7.55):
        for z in (.2, 2.35):
            b.box("Solid", "BedLeg", (x, .23, z), (.08, .40, .08), "wood")
    b.box("Solid", "BedFrame", (-8.125, .43, 1.275), (1.30, .18, 2.34), "wood", bevel=.02)
    b.box("Detail", "Mattress", (-8.125, .58, 1.275), (1.18, .22, 2.18), "linen", bevel=.07)
    b.box("Detail", "Blanket", (-8.125, .71, 1.65), (1.20, .045, 1.40), "cloth", bevel=.02)
    b.box("Detail", "Pillow", (-8.125, .75, .51), (.85, .19, .45), "linen", bevel=.07)
    b.box("Solid", "KeeperTable", (-5.3, .84, .15), (1.12, .10, 1.55), "wood")
    for x in (-5.72, -4.88):
        for z in (-.48, .78):
            b.box("Solid", "TableLeg", (x, .45, z), (.08, .80, .08), "wood")
    b.box("Detail", "KeeperShelf", (-5.0, 1.7, -.72), (.85, .08, .40), "wood")
    b.box("Solid", "KeeperChest", (-5.35, .36, 3.9), (1.1, .62, .75), "wood", bevel=.035)
    for x in (-5.7, -5.0):
        b.box("Detail", "ChestStrap", (x, .69, 3.9), (.06, .03, .78), "iron")
    cottage_trim(b)
    for obj in set(bpy.context.scene.objects)-tower_parts:
        obj.location.x += HUT_SHIFT

    # Physics keeps the identical stair treads, wall openings, and furniture.
    solids = [obj for obj in bpy.context.scene.objects
              if obj.type == "MESH" and obj.name.startswith(("Solid_", "Shell_", "Stair_"))]
    stair = [obj for obj in solids if obj.name.startswith("Stair_")]
    shell = [obj for obj in solids if obj not in stair]
    visuals = [obj for obj in bpy.context.scene.objects if obj.type == "MESH"]
    physics = []
    for source, name in ((shell, "LighthouseShell-colonly"), (stair, "LighthouseStairs-colonly")):
        copies = []
        for obj in source:
            clone = obj.copy()
            clone.data = obj.data.copy()
            clone.data.materials.clear()
            bpy.context.scene.collection.objects.link(clone)
            copies.append(clone)
        physics.append(combine(copies, name))
    export("lighthouse_physics", physics)
    for obj in physics:
        bpy.data.objects.remove(obj, do_unlink=True)
    exterior = [obj for obj in visuals if not obj.name.startswith(("Lens_", "Stair_"))]
    lenses = [obj for obj in visuals if obj.name.startswith("Lens_")]
    art = [combine(exterior, "LighthouseExterior"),
           combine(stair, "LighthouseSteps"),
           combine(lenses, "LighthouseLens")]
    export("lighthouse", art)
    bpy.ops.wm.save_as_mainfile(filepath=str(SCRATCH / "lighthouse.blend"))
    (SCRATCH / "lighthouse-metrics.json").write_text(json.dumps({
        "steps": STEPS, "rise": RISE, "turn_rise": RISE*24,
        "gallery_y": GALLERY+.08, "top_y": GALLERY+6.6,
        "entrance": [-4.5, .08, 0], "bed": [-8.125+HUT_SHIFT, .83, 1.275],
        "hut": {"centre": [-7+HUT_SHIFT, .08, 2], "size": [4.8, 2.8, 6]},
        "triangles": sum(sum(len(p.vertices)-2 for p in obj.data.polygons) for obj in art),
    }, indent=2)+"\n")


if __name__ == "__main__":
    build()
