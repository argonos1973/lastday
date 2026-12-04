"""Build the north island house, its server collision and the shared hand pump."""
import math
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Matrix

sys.path.insert(0, str(Path(__file__).resolve().parent))
from coast_station_harbor import Builder, make_pbr_tex_mat, make_solid_mat

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "assets/models/environment/east_coast"


def export(name, objects):
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.select_set(True)
    bpy.ops.export_scene.gltf(filepath=str(OUT / (name + ".glb")), use_selection=True,
                              export_animations=False, export_yup=True)


def build_house():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(ROOT / "western_town_house_1.glb"))
    house = []
    for obj in list(bpy.context.scene.objects):
        if obj.type != "MESH" or "Ground" in obj.name:
            continue
        transform = obj.matrix_world.copy()
        obj.parent = None
        obj.matrix_world = Matrix.Identity(4)
        obj.data.transform(transform)
        house.append(obj)
    for i, image in enumerate(list(bpy.data.images)):
        if not image.packed_file:
            continue
        image.name = f"atlas_{i}"
        w, h = image.size
        if max(w, h) > 1024:
            factor = 1024 / max(w, h)
            image.scale(round(w * factor), round(h * factor))
            image.pack()
    export("north_house", house)
    # Exclude the diorama ground and alpha cards (grass), not the porch.
    solid = next(o for o in house if "Alpha" not in o.name)
    solid.name = "WesternHouse-colonly"
    solid.data.materials.clear()
    export("north_house_physics", [solid])


def build_pump():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    b = Builder.__new__(Builder)
    b.col = bpy.context.scene.collection
    b.base_y = 0
    concrete = ROOT / "assets/external/textures/concrete_floor_02/concrete_floor_02_diff_4k.jpg"
    rust = ROOT / "assets/external/textures/rusty_metal_03/rusty_metal_03_diff_4k.jpg"
    b.mats = {
        "concrete": make_pbr_tex_mat("WellCastConcrete", concrete, (.58, .63, .62), .94, size=512),
        "lid": make_solid_mat("WellGalvanizedLid", (.19, .25, .25), .55, .64),
        "iron": make_solid_mat("WellExposedIron", (.055, .067, .066), .56, .75),
        "paint": make_pbr_tex_mat("WellBlueEnamel", rust, (1, 1, 1), .57, .48, size=512),
    }
    # Keep the scanned pitting in the paint; expose iron on its darkest flecks.
    image = next(n.image for n in b.mats["paint"].node_tree.nodes if n.type == "TEX_IMAGE")
    pixels = np.empty(len(image.pixels), dtype=np.float32)
    image.pixels.foreach_get(pixels)
    rgb = pixels.reshape((-1, 4))[:, :3]
    grain = rgb.mean(axis=1, keepdims=True)
    chips = np.clip((grain - np.quantile(grain, .09)) * 60, 0, 1)
    rgb[:] = rgb * (1 - chips) + np.array([.035, .17, .235]) * (.55 + grain * 2) * chips
    image.pixels.foreach_set(pixels)
    image.pack()

    def column(label, bottom, top, radius, material, sides=32):
        return b.cyl("Pump", label, (0, bottom, 0), (0, top, 0), radius, material, sides)

    column("Footing", -.28, .065, 1.03, "concrete", 48)
    column("WellRing", .055, .69, .68, "concrete", 48)
    column("Rim", .665, .715, .695, "iron", 48)
    column("Lid", .715, .738, .68, "lid", 48)
    for x in [-.32, .32]:
        b.box("Pump", "LidFold", (x, .746, 0), (.015, .014, 1.17), "iron")
    column("FootFlange", .738, .78, .138, "iron")
    column("CastFoot", .78, .87, .103, "paint")
    column("Riser", .86, 1.48, .073, "paint")
    column("BarrelBand", 1.34, 1.38, .09, "iron")
    column("Barrel", 1.38, 1.69, .092, "paint")
    column("Bonnet", 1.68, 1.735, .105, "paint")
    column("Piston", 1.73, 1.85, .026, "iron")
    for i in range(4):
        x, z = .105 * math.sin(i*math.pi/2), .105 * math.cos(i*math.pi/2)
        b.cyl("Pump", "AnchorNut", (x, .779, z), (x, .799, z), .018, "iron", 6)
    for label, points, radius, mat in [
        ("Spout", [(0, 1.48, 0), (0, 1.50, .16), (0, 1.47, .23), (0, 1.405, .25)], .042, "paint"),
        ("Rocker", [(0, 1.83, 0), (.095, 1.88, 0), (.16, 1.76, 0), (.21, 1.56, 0),
                    (.32, 1.28, 0), (.39, 1.17, 0)], .024, "paint"),
        ("Bracket", [(0, 1.65, 0), (.14, 1.76, 0)], .028, "iron"),
        ("Grip", [(.32, 1.28, 0), (.40, 1.155, 0)], .032, "iron"),
        ("Pivot", [(.14, 1.76, -.043), (.14, 1.76, .043)], .042, "iron"),
    ]:
        for a, end in zip(points, points[1:]):
            b.cyl("Pump", label, a, end, radius, mat, 16)
    objects = list(bpy.context.scene.objects)
    for obj in objects:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    bpy.ops.object.join()
    pump = bpy.context.object
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    pump.name = "IslandHandPump"
    export("hand_pump", [pump])


build_house()
build_pump()
