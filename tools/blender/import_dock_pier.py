"""Import the supplied stilt dock, bake its unit scaling and split visual/physics GLBs."""
from pathlib import Path

import bpy
from mathutils import Matrix

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / "assets_src/dock_pier.glb"
OUT = ROOT / "assets/models/environment/east_coast"
PREFIX = "VALVoodoohut_MainB.Shape_"

# Grow inland rather than moving the outer walkways across existing berths.
FIT = Matrix.Translation((-.8, -1.9, -.12)) @ Matrix.Diagonal((1.12, 1.32, 1.25, 1))
COLLISION_PARTS = ("VdHWalls", "FenceH", "FenceV")


def surface(name, x0, x1, y0, y1, heights):
    corners = [(x0,y0), (x1,y0), (x1,y1), (x0,y1)]
    verts = [(x,y,z) for (x,y),z in zip(corners, heights)]
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts, [], [(0,1,2,3)])
    mesh.transform(FIT)
    mesh.update()
    obj = bpy.data.objects.new(name + "-colonly", mesh)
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
    if "VdHWalls_Doors" in obj.name:
        # Closed decorative door leaves; keep jambs/walls and leave entries open.
        bpy.data.objects.remove(obj, do_unlink=True)
        continue
    obj.data.transform(FIT)
    objects.append(obj)

landing = surface("GangwayLanding", -1.34, 1.34, 2.30, 3.12, (.326,.326,.49,.49))
landing.name = "GangwayLanding"
deck = next(o for o in objects if "FloorDock" in o.name)
landing.data.materials.append(deck.data.materials[0])
uv = landing.data.uv_layers.new(name="UVMap")
for poly in landing.data.polygons:
    for loop in poly.loop_indices:
        p = landing.data.vertices[landing.data.loops[loop].vertex_index].co
        uv.data[loop].uv = (p.x*.5,p.y*.5)
objects.append(landing)
export("dock_pier", objects)

collision = []
for obj in objects:
    if not collision_part(obj.name):
        bpy.data.objects.remove(obj, do_unlink=True)
        continue
    obj.name += "-colonly"
    obj.data.materials.clear()
    collision.append(obj)
collision.extend([
    # The imported boards are horizontal at .326, not a ramp rising all
    # the way to .49: a mismatched surface left the feet above the timber.
    surface("ShoreGangway", -1.34, 1.34, -.92, 2.30, (.326,)*4),
    surface("GangwayLanding", -1.34, 1.34, 2.30, 3.12, (.326,.326,.49,.49)),
    surface("FrontDeck", -6.68, 6.68, 3.09, 6.18, (.49,)*4),
    surface("PortGallery", 4.04, 6.68, 6.12, 11.48, (.49,)*4),
    surface("StarboardGallery", -6.68, -4.04, 6.12, 11.48, (.49,)*4),
    surface("HutFloor", -4.14, 4.14, 5.84, 11.63, (1.22,)*4),
    surface("FrontStairRamp", -.65, .65, 4.60, 5.84, (.49,.49,1.22,1.22)),
    surface("SideStairRamp", 4.14, 5.38, 9.45, 10.55, (1.22,.49,.49,1.22)),
    surface("RearLanding", -3.04, -2.14, 11.41, 14.21, (1.22,1.22,.53,.53)),
])
export("dock_pier_physics", collision)
print("DOCK_VISUAL_OBJECTS", len(objects), "DOCK_COLLISION_OBJECTS", len(collision))
