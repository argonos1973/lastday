"""Fit the user's CC-BY wooden bridge to the river, retaining its bark and logs.

Repeat the original log meshes at human scale instead of stretching their
diameters across the river. The shared profile drives art and walkable support.
See assets/models/environment/river_bridges/LICENSE.md for attribution.
"""
import json
import math
from pathlib import Path
import random

import bmesh
import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "assets/models/environment/river_bridges"
SPEC = json.loads((OUT / "profile.json").read_text())


def height(z):
    for a, b in zip(SPEC["profile"], SPEC["profile"][1:]):
        if z <= b[0]:
            return a[1] + (b[1] - a[1]) * (z - a[0]) / (b[0] - a[0])
    return SPEC["profile"][-1][1]


def components(source):
    """Separate the source's logs/stringers without losing the per-corner UVs."""
    bm = bmesh.new()
    bm.from_mesh(source.data)
    bmesh.ops.remove_doubles(bm, verts=list(bm.verts), dist=.001)
    bm.verts.index_update()
    uv_layer = bm.loops.layers.uv.active
    unseen = set(bm.verts)
    parts = []
    while unseen:
        connected = set()
        pending = [unseen.pop()]
        while pending:
            vertex = pending.pop()
            connected.add(vertex)
            for edge in vertex.link_edges:
                other = edge.other_vert(vertex)
                if other in unseen:
                    unseen.remove(other)
                    pending.append(other)
        vertices = sorted(connected, key=lambda v: v.index)
        indices = {v: i for i, v in enumerate(vertices)}
        faces = sorted({f for v in connected for f in v.link_faces}, key=lambda f: f.index)
        parts.append({
            "vertices": [v.co.copy() for v in vertices],
            "faces": [[indices[loop.vert] for loop in face.loops] for face in faces],
            "uvs": [[tuple(loop[uv_layer].uv) for loop in face.loops] for face in faces],
            "lo": Vector([min(v.co[i] for v in vertices) for i in range(3)]),
            "hi": Vector([max(v.co[i] for v in vertices) for i in range(3)]),
        })
    bm.free()
    return sorted(parts, key=lambda p: tuple(p["lo"]))


def build():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(ROOT / "assets_src/wooden_bridge.glb"))
    source = next(o for o in bpy.context.scene.objects if o.type == "MESH")
    matrix = source.matrix_world.copy()
    source.parent = None
    source.matrix_world = matrix
    bpy.context.view_layer.objects.active = source
    bpy.ops.object.select_all(action="DESELECT")
    source.select_set(True)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    material = source.data.materials[0]
    material.name = "RiverBridgeBark"
    material.use_backface_culling = True
    for image in {n.image for n in material.node_tree.nodes if n.type == "TEX_IMAGE"}:
        image.name = "BridgeBark_" + image.name
    parts = components(source)
    logs = [p for p in parts if p["hi"].x-p["lo"].x < 100]
    stringers = [p for p in parts if p["hi"].x-p["lo"].x > 300]
    assert len(logs) == 23 and len(stringers) == 2, "Unexpected source bridge geometry"
    vertices, faces, uvs = [], [], []

    def append(part, transformed):
        start = len(vertices)
        # Author in Godot coordinates, then rotate into Blender's Z-up axes.
        vertices.extend((v.x, -v.z, v.y) for v in transformed)
        faces.extend([start+i for i in f] for f in part["faces"])
        uvs.extend(part["uvs"])

    length = SPEC["profile"][-1][0] - SPEC["profile"][0][0]
    count = math.ceil(length/SPEC["log_pitch"])
    rng = random.Random(6149)
    for i in range(count):
        part = logs[i % len(logs)]
        lo, hi = part["lo"], part["hi"]
        centre = (lo+hi)*.5
        bvh = BVHTree.FromPolygons(part["vertices"], part["faces"])
        top = bvh.ray_cast(Vector((centre.x, centre.y, hi.z+1)), Vector((0, 0, -1)))[0].z
        z = -length*.5+(i+.5)*length/count
        width = SPEC["width"]+rng.uniform(0, .035)
        transformed = []
        for v in part["vertices"]:
            along = z+(v.x-centre.x)/(hi.x-lo.x)*(length/count-.006)
            transformed.append(Vector((
                (v.y-centre.y)/(hi.y-lo.y)*width,
                height(along)+(v.z-top)/(hi.z-lo.z)*SPEC["log_depth"],
                along,
            )))
        append(part, transformed)
    for part in stringers:
        lo, hi = part["lo"], part["hi"]
        centre = (lo+hi)*.5
        # Remove the source arch before fitting the shared game profile.
        bvh = BVHTree.FromPolygons(part["vertices"], part["faces"])
        samples = []
        for i in range(257):
            x = lo.x+.01+(hi.x-lo.x-.02)*i/256
            hit = bvh.ray_cast(Vector((x, centre.y, hi.z+1)), Vector((0, 0, -1)))[0]
            if hit is not None:
                samples.append(hit)
        transformed = []
        beam_depth = SPEC["deck_thickness"]-SPEC["log_depth"]
        for v in part["vertices"]:
            along = ((v.x-lo.x)/(hi.x-lo.x)-.5)*(length-.16)
            top = bvh.ray_cast(Vector((v.x, centre.y, hi.z+1)), Vector((0, 0, -1)))[0]
            if top is None:
                top = min(samples, key=lambda s: abs(s.x-v.x))
            transformed.append(Vector((
                math.copysign(SPEC["width"]*.5-.12, centre.y)+(v.y-centre.y)/(hi.y-lo.y)*.12,
                height(along)-SPEC["log_depth"]+min(0, v.z-top.z)*.01,
                along,
            )))
        # Bound the beam's underside to the shared conservative collider.
        for v in transformed:
            v.y = max(v.y, height(v.z)-SPEC["log_depth"]-beam_depth)
        append(part, transformed)
    mesh = bpy.data.meshes.new("RusticLogBridge")
    mesh.from_pydata(vertices, [], faces)
    uv_layer = mesh.uv_layers.new(name="UVMap")
    for polygon, coordinates in zip(mesh.polygons, uvs):
        for loop, uv in zip(polygon.loop_indices, coordinates):
            uv_layer.data[loop].uv = uv
    mesh.materials.append(material)
    obj = bpy.data.objects.new("RusticLogBridge", mesh)
    bpy.context.scene.collection.objects.link(obj)
    # Keep the original bark maps; there is one material/draw surface.
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    for face in bm.faces:
        face.smooth = abs(face.normal.x) < .8
    bm.to_mesh(mesh)
    bm.free()
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.export_scene.gltf(filepath=str(OUT / "timber_footbridge.glb"), use_selection=True,
                              export_animations=False, export_yup=True)
    print("RIVER_BRIDGE", count, "logs", len(mesh.polygons), "faces", len(mesh.materials), "materials")


if __name__ == "__main__":
    build()
