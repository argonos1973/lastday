"""Drape one camouflage net over every vehicle with Blender's cloth solver.

blender --background --factory-startup --python create_vehicle_nets.py -- [kind ...]
The netting texture and its runtime material are the shelter's.
"""
import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector

ROOT = Path(__file__).resolve().parents[2]
PROPS = ROOT / "assets/models/props"
# model, net width and length, centre along the hull (game +Z), clip height.
NETS = {
    "humvee": ("humvee", 11.4, 13.6, .25, 3.85),
    "pickup": ("vega", 8.6, 12.0, 0, 9),
    "van": ("senda", 10.2, 13.7, .05, 9),
    "jeep": ("jeep", 7.5, 10.2, .1, 9),
    "cessna": ("cessna_172", 24.6, 20.2, 1.65, 9),
    "rescue": ("rescue_helicopter", 14.4, 19.8, 1.9, 9),
    "apache": ("apache", 21.8, 32.4, 2.9, 7.0),
}
# A single sheet on the blade tips leaves the entire cockpit exposed.
# The aircraft kit has a second panel fitted under the blades.
SKIRTS = {"rescue": (9.8, 18.4, 2.05), "apache": (13.8, 28.0, 3.75)}
FRAMES = 105
TILE = 3.4
# Stopped blades: Godot parks the hub at this angle before the net goes on.
PARKED = math.radians(45)


def activate(obj):
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj


def blade_sleeves(rotor):
    """Fitted pockets wrap the sharp edges where the main sheet slips off."""
    mesh = bpy.data.meshes.new("BladePockets")
    sleeves = bpy.data.objects.new(mesh.name, mesh)
    bpy.context.scene.collection.objects.link(sleeves)
    cloth = bmesh.new()
    uv = cloth.loops.layers.uv.new("UVMap")
    for arm in range(4):
        axis = Vector((math.cos(PARKED + arm*math.pi/2), math.sin(PARKED + arm*math.pi/2), 0))
        blade = [v.co for v in rotor.data.vertices if v.co.dot(axis) > 1.7]
        # Include the swept-back tips. The hub itself is under both panels.
        points = [cloth.verts.new(p + pad) for p in blade
                  for pad in (Vector((.057, 0, 0)), Vector((-.057, 0, 0)), Vector((0, .057, 0)),
                              Vector((0, -.057, 0)), Vector((0, 0, .058)), Vector((0, 0, -.085)))]
        bmesh.ops.convex_hull(cloth, input=points)
    bmesh.ops.delete(cloth, geom=[v for v in cloth.verts if not v.link_faces], context="VERTS")
    for face in cloth.faces:
        for loop in face.loops:
            p = loop.vert.co
            loop[uv].uv = ((p.x + p.z) / TILE, (p.y - p.z) / TILE)
    cloth.to_mesh(mesh)
    cloth.free()
    return sleeves


def hull(model, clip):
    bpy.ops.import_scene.gltf(filepath=str(PROPS / (model + ".glb")))
    parts, blades = [], []
    for obj in list(bpy.context.scene.objects):
        if obj.type != "MESH" or (model == "cessna_172" and obj.name == "Shutter"):
            continue
        rotor = obj.name.startswith("MainRotor")
        if rotor:
            obj.rotation_mode = "XYZ"
            obj.rotation_euler.z += PARKED
        (blades if rotor else parts).append(obj)
    bpy.context.view_layer.update()
    for obj in parts + blades:
        obj.data = obj.data.copy()
        obj.data.transform(obj.matrix_world)
        obj.parent = None
        obj.matrix_world = Matrix()
    activate(parts[0])
    for obj in parts:
        obj.select_set(True)
    bpy.ops.object.join()
    body = bpy.context.object
    # The whip aerial goes through the net instead of holding it up like a pole.
    bm = bmesh.new()
    bm.from_mesh(body.data)
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if v.co.z > clip], context="VERTS")
    bm.to_mesh(body.data)
    bm.free()
    remesh = body.modifiers.new("Skin", "REMESH")
    remesh.mode = "VOXEL"
    remesh.voxel_size = .085
    thin = body.modifiers.new("Light", "DECIMATE")
    thin.ratio = .22
    for modifier in ("Skin", "Light"):
        bpy.ops.object.modifier_apply(modifier=modifier)
    # Leave room for the cloth's coarse triangles across the thin blade
    # edges and lamp guards, which otherwise cut through after decimation.
    body.data.transform(Matrix.Diagonal((1.06, 1.022, 1.025, 1)))
    sleeves = blade_sleeves(blades[0]) if blades else None
    for blade in blades:
        blade.data.transform(Matrix.Translation(Vector((0, 0, .16))) @
                             Matrix.Diagonal((1.035, 1.035, 1, 1)))
    if model == "humvee":
        # Keep the cloth off the pintle, too thin for a voxel collision body.
        bpy.ops.mesh.primitive_cube_add(size=1, location=(.08,.06,3.62))
        rest = bpy.context.object
        rest.dimensions = (.47, 2.96, .39)
        bpy.ops.object.transform_apply()
        return [body, rest], [], None
    return [body], blades, sleeves


def drape(solids, width, length, centre, cell):
    scene = bpy.context.scene
    for obj in solids:
        activate(obj)
        if obj.collision is None or not obj.collision.use:
            bpy.ops.object.modifier_add(type="COLLISION")
        obj.collision.thickness_outer = .045
        obj.collision.thickness_inner = .16
        obj.collision.cloth_friction = 26
        obj.collision.damping = .6
    top = max(v.co.z for o in solids for v in o.data.vertices)
    nx, ny = round(width / cell), round(length / cell)
    bpy.ops.mesh.primitive_grid_add(x_subdivisions=nx, y_subdivisions=ny, size=1)
    net = bpy.context.object
    net.name = "CamouflageNet"
    net.data.transform(Matrix.Diagonal((width, length, 1, 1)))
    uv = net.data.uv_layers.active.data
    for loop in net.data.loops:
        p = net.data.vertices[loop.vertex_index].co
        uv[loop.index].uv = (p.x / TILE + .13, p.y / TILE + .29)
    for v in net.data.vertices:
        # Slack sewn into the middle gathers in folds instead of a taut sheet.
        v.co.z += .10 * math.sin(v.co.x * 2.3 + .6) * math.sin(v.co.y * 1.7)
    net.location = (0, -centre, top + .30)
    bpy.ops.object.transform_apply()
    activate(net)
    bpy.ops.object.modifier_add(type="CLOTH")
    cloth = net.modifiers["Cloth"]
    s = cloth.settings
    s.quality, s.mass, s.air_damping = 9, .32, 2.2
    s.tension_stiffness = s.compression_stiffness = 14
    s.shear_stiffness, s.bending_stiffness = 4, .35
    s.tension_damping = s.compression_damping = s.shear_damping = 9
    cloth.collision_settings.collision_quality = 5
    cloth.collision_settings.distance_min = .03
    scene.frame_start, scene.frame_end = 1, FRAMES
    cloth.point_cache.frame_start, cloth.point_cache.frame_end = 1, FRAMES
    for frame in range(1, FRAMES + 1):
        scene.frame_set(frame)
    bpy.ops.object.modifier_apply(modifier="Cloth")
    smooth = net.modifiers.new("Settle", "SMOOTH")
    smooth.factor, smooth.iterations = .4, 2
    lod = net.modifiers.new("Mesh", "DECIMATE")
    lod.ratio = min(1, 9500 / (nx * ny * 2))
    for modifier in ("Settle", "Mesh"):
        bpy.ops.object.modifier_apply(modifier=modifier)
    for poly in net.data.polygons:
        poly.use_smooth = True
    low = min(v.co.z for v in net.data.vertices)
    for v in net.data.vertices:
        v.co.z = max(.015, v.co.z - .08 + min(v.co.z * .21, .17))
    print("DRAPE", len(net.data.polygons), "faces, low", round(low, 3), flush=True)
    scene.frame_set(1)
    return net


def build(kind):
    model, width, length, centre, clip = NETS[kind]
    bpy.ops.wm.read_factory_settings(use_empty=True)
    solids, blades, sleeves = hull(model, clip)
    bpy.ops.mesh.primitive_plane_add(size=80, location=(0, 0, .015))
    solids.append(bpy.context.object)
    inner = drape(solids, *SKIRTS[kind], .21) if blades else None
    net = drape(solids + blades, width, length, centre, .23 if blades else .17)
    if inner:
        activate(net)
        inner.select_set(True)
        sleeves.select_set(True)
        bpy.ops.object.join()
    mat = bpy.data.materials.new("MAT_CamoNet_Woodland")
    mat.use_nodes = True
    net.data.materials.clear()
    net.data.materials.append(mat)
    activate(net)
    target = PROPS / f"camo_{kind}.glb"
    bpy.ops.export_scene.gltf(filepath=str(target), use_selection=True, export_format="GLB",
                              export_animations=False, export_tangents=True)
    size = [max(v.co[i] for v in net.data.vertices) - min(v.co[i] for v in net.data.vertices) for i in range(3)]
    print("NET", kind, len(net.data.polygons), "faces", [round(x, 2) for x in size], target.stat().st_size, flush=True)


wanted = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
for name in wanted or NETS:
    build(name)
