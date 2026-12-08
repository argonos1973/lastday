"""Import the supplied stilt dock, bake its unit scaling and split visual/physics GLBs."""
from pathlib import Path

import bpy
from mathutils import Matrix

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / "assets_src/dock_pier.glb"
OUT = ROOT / "assets/models/environment/east_coast"
PREFIX = "VALVoodoohut_MainB.Shape_"

COLLISION_PARTS = (
    "FloorDock", "FloorInside", "FlrCrrdr",
    "VdHWalls", "FenceH", "FenceV",
    "Bases1a", "Bases2a", "Bases2b", "Bases3", "Bases4",
)


def stair_ramp():
    # The authored stair is a decorative row of separated round treads.  A
    # capsule catches on every lip, so collision uses one thin smooth sheet
    # following the same central flight (no vertical end face to act as a wall).
    x0, x1 = -1.08, 1.08
    y0, y1 = 2.35, 10.66
    z0, z1 = 0.30, 1.20
    verts = [(x0,y0,z0),(x1,y0,z0),(x1,y1,z1),(x0,y1,z1)]
    mesh = bpy.data.meshes.new("StairRamp")
    mesh.from_pydata(verts, [], [(0,1,2,3)])
    mesh.update()
    obj = bpy.data.objects.new("StairRamp-colonly", mesh)
    bpy.context.collection.objects.link(obj)
    return obj


def export(name, objects):
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.select_set(True)
    bpy.ops.export_scene.gltf(filepath=str(OUT / (name + ".glb")), use_selection=True,
                              export_animations=False, export_yup=True)


def short_name(name):
    result = name.removeprefix(PREFIX)
    if result.endswith("_0"):
        result = result[:-2]
    return result


def collision_part(name):
    return any(part in name for part in COLLISION_PARTS)


bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=str(SRC))
objects = []
for obj in list(bpy.context.scene.objects):
    if obj.type != "MESH":
        continue
    transform = obj.matrix_world.copy()
    obj.parent = None
    obj.matrix_world = Matrix.Identity(4)
    obj.data.transform(transform)
    obj.name = short_name(obj.name)
    objects.append(obj)

export("dock_pier", objects)

collision = []
for obj in objects:
    if not collision_part(obj.name):
        bpy.data.objects.remove(obj, do_unlink=True)
        continue
    obj.name += "-colonly"
    obj.data.materials.clear()
    collision.append(obj)
collision.append(stair_ramp())
export("dock_pier_physics", collision)
print("DOCK_VISUAL_OBJECTS", len(objects), "DOCK_COLLISION_OBJECTS", len(collision))
