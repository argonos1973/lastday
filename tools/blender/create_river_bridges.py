"""Weathered timber footbridge. Profile also drives Godot collision and support."""
import json
import math
from pathlib import Path
import random
import sys

import bpy
import numpy as np
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "assets/models/environment/river_bridges"
SPEC = json.loads((OUT / "profile.json").read_text())
sys.path.insert(0, str(Path(__file__).resolve().parent))
from coast_station_harbor import Builder, make_pbr_tex_mat


def height(z):
    for a, b in zip(SPEC["profile"], SPEC["profile"][1:]):
        if z <= b[0]:
            return a[1] + (b[1] - a[1]) * (z - a[0]) / (b[0] - a[0])
    return SPEC["profile"][-1][1]


def build():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    builder = Builder(ROOT, bpy.context.scene.collection)
    builder.mats["wood"] = make_pbr_tex_mat(
        "RiverBridgeOak", ROOT / "assets/external/textures/wood_floor_deck/wood_floor_deck_diff_4k.jpg",
        (.82, .80, .75), .9, size=1024)
    # Bleached outdoor timber retains grain without looking red-varnished.
    image = next(n.image for n in builder.mats["wood"].node_tree.nodes if n.type == "TEX_IMAGE")
    pixels = np.empty(len(image.pixels), dtype=np.float32)
    image.pixels.foreach_get(pixels)
    colors = pixels.reshape((-1, 4))
    luminance = colors[:, :3] @ np.asarray((.2126, .7152, .0722), dtype=np.float32)
    colors[:, :3] = colors[:, :3]*.20 + luminance[:, None]*.80
    # The source is dark varnished decking; lift its grain to faded oak.
    colors[:, :3] = np.clip(colors[:, :3]*(.42/max(float(luminance.mean()), .001)), 0, 1)
    image.pixels.foreach_set(pixels)
    image.pack()
    objects = []
    rng = random.Random(6149)

    def box(name, p, size, material="wood", bevel=.008):
        obj = builder.box("Bridge", name, p, size, material, uv_scale=1.7, bevel=bevel)
        objects.append(obj)
        color = obj.data.color_attributes.new(name="Color", type="BYTE_COLOR", domain="CORNER")
        shade = rng.uniform(.80, 1.0) if material == "wood" else 1.0
        for corner in color.data:
            corner.color = (shade, shade, shade, 1)
        return obj

    def beam(name, a, b, width=.12, thickness=.12, material="wood"):
        # A beam's long axis is Blender Y (Godot Z).
        av, bv = Vector((a[0], -a[2], a[1])), Vector((b[0], -b[2], b[1]))
        delta = bv-av
        obj = box(name, ((a[0]+b[0])*.5, (a[1]+b[1])*.5, (a[2]+b[2])*.5),
                  (width, thickness, delta.length), material)
        obj.rotation_euler = delta.to_track_quat("Y", "Z").to_euler()
        return obj

    length = SPEC["profile"][-1][0] - SPEC["profile"][0][0]
    count = math.ceil(length / .30)
    for i in range(count):
        z = -length*.5 + (i+.5)*length/count
        slope = (height(z+.04)-height(z-.04))/.08
        board = box("Plank", (0, height(z)-SPEC["deck_thickness"]*.5, z),
                    (SPEC["width"]+rng.uniform(-.025,.025), SPEC["deck_thickness"], length/count-.012))
        board.rotation_euler.x = -math.atan(slope)
        for side in [-1, 1]:
            box("Nail", (side*1.30, height(z)+.002, z), (.018,.006,.018), "steel", 0.0)
    for a, b in zip(SPEC["profile"], SPEC["profile"][1:]):
        for x in [-1.30, 1.30]:
            beam("Stringer", (x,a[1]-.20,a[0]), (x,b[1]-.20,b[0]), .18,.22)
        subdivisions = max(1, math.ceil((b[0]-a[0])/2.0))
        for j in range(subdivisions):
            z0 = a[0]+(b[0]-a[0])*j/subdivisions
            z1 = a[0]+(b[0]-a[0])*(j+1)/subdivisions
            for side in [-1, 1]:
                x = side*SPEC["rail_x"]
                box("Post", (x,height(z0)+.60,z0), (.16,1.30,.16))
                for rail_y in [.48, 1.15]:
                    beam("Handrail", (x,height(z0)+rail_y,z0), (x,height(z1)+rail_y,z1), .11,.12)
                beam("Diagonal", (x,height(z0)+.20,z0), (x,height(z1)+1.10,z1), .065,.075)
    for side in [-1, 1]:
        box("EndPost", (side*SPEC["rail_x"],height(15)+.60,15), (.16,1.30,.16))
        for z in [-12,-6,6,12]:
            top = height(z)-.15
            box("BankPile", (side*1.42,(top-.35)*.5,z), (.24,top+.35,.24), bevel=.012)
            box("IronStrap", (side*1.42,top-.16,z), (.252,.085,.252), "steel", .003)
    # One mesh / two material surfaces shared by both crossings.
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    bpy.ops.object.join()
    obj = bpy.context.object
    obj.name = "WeatheredTimberBridge"
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    bpy.ops.export_scene.gltf(filepath=str(OUT / "timber_footbridge.glb"), use_selection=True,
                              export_animations=False, export_yup=True)
    print("RIVER_BRIDGE", len(obj.data.polygons), "faces", len(obj.data.materials), "materials")


if __name__ == "__main__":
    build()
