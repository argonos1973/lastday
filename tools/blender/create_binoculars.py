"""Handheld binoculars from Poly Haven's CC0 vintage_binocular scan.

python3 tools/fetch_polyhaven.py vintage_binocular:1k
blender -b --factory-startup -P tools/blender/create_binoculars.py
The game's survivors stand 2.70 m tall, so props are built 1.5 times life size.
Origin on the table, objective lenses towards -Z in Godot.
"""
from math import pi
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "tools/blender/sources/polyhaven/vintage_binocular/vintage_binocular.gltf"
TARGET = ROOT / "assets/models/props/binoculars.glb"
SCALE = 1.5
TRIANGLES = 8000


def build():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(SOURCE))
    parts = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    for part in parts:
        part.select_set(True)
    body = parts[0]
    bpy.context.view_layer.objects.active = body
    bpy.ops.object.join()
    body.data.transform(Matrix.Scale(SCALE, 4) @ Matrix.Rotation(pi, 4, "Z") @ body.matrix_world)
    body.matrix_world = Matrix.Identity(4)
    points = [v.co for v in body.data.vertices]
    low = Vector(min(p[i] for p in points) for i in range(3))
    high = Vector(max(p[i] for p in points) for i in range(3))
    body.data.transform(Matrix.Translation(-Vector(((low.x + high.x) / 2, (low.y + high.y) / 2, low.z))))
    body.data.calc_loop_triangles()
    slim = body.modifiers.new("Slim", "DECIMATE")
    slim.ratio = TRIANGLES / len(body.data.loop_triangles)
    bpy.ops.object.modifier_apply(modifier=slim.name)
    body.name = body.data.name = "Binoculars"
    body["attribution"] = "Vintage Binocular by Poly Haven (https://polyhaven.com/a/vintage_binocular) CC0 1.0"
    for image in bpy.data.images:
        if "diff" not in image.name and image.size[0] > 512:
            image.scale(512, 512)
    result = bpy.ops.export_scene.gltf(
        filepath=str(TARGET), export_format="GLB", use_selection=True, export_yup=True, export_extras=True,
        export_animations=False, export_image_format="JPEG", export_jpeg_quality=90)
    assert "FINISHED" in result
    print("BINOCULARS", TARGET.stat().st_size, "bytes", [round(v, 3) for v in high - low])


if __name__ == "__main__":
    build()
