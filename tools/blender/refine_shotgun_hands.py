"""Close the visible Body hands' wrist seams against their matching arm mesh.

Keeps the existing fingers, UVs and skin weights. The narrow connecting strip
belongs to the hands, so hiding bare hands for gloves hides the strip as well.
"""
from pathlib import Path
import bpy
import bmesh

ROOT = Path(__file__).resolve().parents[2]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=str(ROOT / "assets/characters/adapted/player_with_clothes.glb"))
hands = bpy.data.objects["Body_hands"]
rig = hands.find_armature()
arms = bpy.data.objects["Body_arms"]

for obj, source in [(hands, 0), (arms, 1)]:
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bmesh.ops.remove_doubles(bm, verts=list(bm.verts), dist=0.0001)
    layer = bm.faces.layers.int.new("arm_source")
    for face in bm.faces:
        face[layer] = source
    bm.to_mesh(obj.data)
    bm.free()

bpy.ops.object.select_all(action="DESELECT")
hands.select_set(True)
arms.select_set(True)
bpy.context.view_layer.objects.active = hands
bpy.ops.object.join()
bm = bmesh.new()
bm.from_mesh(hands.data)
source = bm.faces.layers.int["arm_source"]

boundary = {e for e in bm.edges if e.is_boundary}
loops = []
while boundary:
    stack = [boundary.pop()]
    component = set(stack)
    while stack:
        edge = stack.pop()
        for v in edge.verts:
            for other in v.link_edges:
                if other in boundary:
                    boundary.remove(other)
                    component.add(other)
                    stack.append(other)
    verts = {v for e in component for v in e.verts}
    center = sum((v.co for v in verts), next(iter(verts)).co * 0) / len(verts)
    loops.append((component, center, next(iter(component)).link_faces[0][source]))

hand_loops = [loop for loop in loops if loop[2] == 0]
arm_loops = [loop for loop in loops if loop[2] == 1]
print("WRIST_LOOPS", [(len(edges), tuple(center), kind) for edges, center, kind in loops])
assert len(hand_loops) == 2, f"Expected two wrist openings, found {len(hand_loops)}"
bridges = []
for edges, center, _ in hand_loops:
    closest = min(arm_loops, key=lambda loop: (loop[1] - center).length)
    arm_loops.remove(closest)
    print("WRIST_SEPARATION", (closest[1] - center).length)
    uv_layer = bm.loops.layers.uv.active
    uv_by_vertex = {
        v: next(loop[uv_layer].uv.copy() for face in v.link_faces if face[source] == 0
                for loop in face.loops if loop.vert == v)
        for edge in edges for v in edge.verts
    }
    result = bmesh.ops.bridge_loops(bm, edges=list(edges | closest[0]), use_pairs=True)
    for face in result["faces"]:
        face[source] = 0
        face.material_index = 0
        face.smooth = True
        for loop in face.loops:
            nearest = min(uv_by_vertex, key=lambda v: (v.co - loop.vert.co).length_squared)
            loop[uv_layer].uv = uv_by_vertex[nearest]
    bridges.extend(result["faces"])
bmesh.ops.delete(bm, geom=[face for face in bm.faces if face[source] == 1], context="FACES")
bm.faces.layers.int.remove(source)
crease = bm.edges.layers.float.new("crease_edge")
for edge in bm.edges:
    if edge.is_boundary:
        edge[crease] = 1.0
bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
bm.normal_update()
bm.to_mesh(hands.data)
bm.free()
for modifier in hands.modifiers:
    if modifier.type == "ARMATURE":
        modifier.object = rig

bpy.ops.object.select_all(action="DESELECT")
hands.select_set(True)
rig.select_set(True)
bpy.context.view_layer.objects.active = hands
smooth = hands.modifiers.new("Smooth gripping fingers", "SUBSURF")
smooth.levels = 1
while list(hands.modifiers).index(smooth) > 0:
    bpy.ops.object.modifier_move_up(modifier=smooth.name)
bpy.ops.object.modifier_apply(modifier=smooth.name)
target = ROOT / "assets/characters/adapted/shotgun_hands.glb"
bpy.ops.export_scene.gltf(filepath=str(target), export_format="GLB",
                         use_selection=True, export_animations=False,
                         export_skins=True, export_materials="NONE")
print("SHOTGUN_WRISTS", len(bridges), "bridge faces", target)
