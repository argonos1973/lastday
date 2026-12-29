from pathlib import Path

import bmesh
import bpy
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[2]


def close_wrists(arms, hands, rig):
    # The two skin pieces end on different rings. The new rim must use the
    # hand's weights as well as its positions or it opens again during a sip.
    mesh = bmesh.new()
    source = bmesh.new()
    mesh.from_mesh(arms.data)
    source.from_mesh(hands.data)
    # Join split normals/UVs before looking for open boundaries.
    for bm in (mesh, source):
        bmesh.ops.remove_doubles(bm, verts=list(bm.verts), dist=.0001)
    arm_weights = mesh.verts.layers.deform.active
    hand_weights = source.verts.layers.deform.active
    arm_uv = mesh.loops.layers.uv.active
    hand_uv = source.loops.layers.uv.active
    relative = arms.matrix_world.inverted() @ hands.matrix_world
    to_arm = arms.matrix_world.inverted() @ rig.matrix_world
    wrists = []
    for side in ('Left', 'Right'):
        wrist = to_arm @ rig.data.bones['mixamorig:' + side + 'Hand'].head_local
        forearm = to_arm @ rig.data.bones['mixamorig:' + side + 'ForeArm'].head_local
        along = (wrist - forearm).normalized()
        opening = [v for v in source.verts if v.is_boundary and (relative @ v.co - wrist).length < 18]
        centre = sum((relative @ v.co for v in opening), Vector()) / len(opening)
        # The donor has a deep circular indentation under its old glove cuff.
        # Bridge to the first full ring beyond it (mesh units are centimetres).
        cuff = [v for v in source.verts if (relative @ v.co - centre).length < 9
                and (relative @ v.co - centre).dot(along) < 1.35]
        bmesh.ops.delete(source, geom=cuff, context='VERTS')
        edges = [e for e in mesh.edges if e.is_boundary and (e.verts[0].co - centre).length < 18]
        coords = {v: {l[arm_uv].uv.copy().freeze() for l in v.link_loops} for e in edges for v in e.verts}
        rim = {}
        for edge in source.edges:
            if not edge.is_boundary or (relative @ edge.verts[0].co - centre).length >= 18:
                continue
            for v in edge.verts:
                if v in rim:
                    continue
                dest = mesh.verts.new(relative @ v.co)
                coords[dest] = {l[hand_uv].uv.copy().freeze() for l in v.link_loops}
                for group, weight in v[hand_weights].items():
                    name = hands.vertex_groups[group].name
                    dest[arm_weights][arms.vertex_groups[name].index] = weight
                rim[v] = dest
            edges.append(mesh.edges.new([rim[v] for v in edge.verts]))
        assert rim and len(edges) > len(rim)
        for v in {v for edge in edges for v in edge.verts}:
            assert sum(e in edges for e in v.link_edges) == 2, (side, v.co - centre, len(edges))
        bridge = bmesh.ops.bridge_loops(mesh, edges=edges, use_pairs=True)
        assert bridge['faces'] and all(edge.link_faces for edge in edges)
        # Without loop UVs the new strip samples the entire skin atlas.
        # At a UV seam choose the copy on this face's side of the cut.
        for face in bridge['faces']:
            ref = next(uv for v in face.verts if len(coords[v]) == 1 for uv in coords[v])
            for loop in face.loops:
                loop[arm_uv].uv = min(coords[loop.vert], key=lambda uv: (uv - ref).length_squared)
        wrists.append((wrist, along, centre))
    # The Ch36 forearm UV islands still have a dark painted groove at the
    # removed cuff. Compress the last 24 cm into the adjacent clean skin.
    # UVs on the separate palm/finger islands stay untouched.
    for bm, uv in ((mesh, arm_uv), (source, hand_uv)):
        for face in bm.faces:
            for loop in face.loops:
                x = loop.vert.co.x
                if abs(x) > 120 and loop[uv].uv.y < .5:
                    amount = min(1, (abs(x) - 120) / 24)
                    loop[uv].uv.x += (-.022 if x > 0 else .022) * amount
    bmesh.ops.recalc_face_normals(mesh, faces=list(mesh.faces))
    mesh.to_mesh(arms.data)
    source.to_mesh(hands.data)
    mesh.free()
    source.free()
    return wrists


def line_gloves(gloves, lining, wrists):
    # The imported fingerless shells have no fingertips or inner palm.
    # Keep the outer panels and use the matching weighted hand as a liner.
    assert gloves.matrix_world == lining.matrix_world
    for v, normal in zip(lining.data.vertices, [v.normal.copy() for v in lining.data.vertices]):
        v.co -= normal * .38
    # Sample the leather strip of the existing glove atlas.
    for loop in lining.data.loops:
        p = lining.data.vertices[loop.vertex_index].co
        lining.data.uv_layers.active.data[loop.index].uv = (.08 + (abs(p.x) - 140) * .008, .73 + (p.y - 300) * .003)
    bpy.ops.object.select_all(action='DESELECT')
    for obj in (gloves, lining):
        obj.select_set(True)
    bpy.context.view_layer.objects.active = gloves
    bpy.ops.object.join()
    # The cloth was fitted to the dressed body, but an equipped glove
    # exposes the transferred forearm. Taper the cuff to its actual centre.
    for wrist, along, centre in wrists:
        offset = (centre - wrist) - along * (centre - wrist).dot(along)
        for v in gloves.data.vertices:
            if (v.co - wrist).length > 26:
                continue
            t = max(0, min(1, (12 - (v.co - wrist).dot(along)) / 17))
            v.co += offset * (t*t*(3-2*t))


def smooth(lo, hi, x):
    t = max(0, min(1, (x - lo) / (hi - lo)))
    return t * t * (3 - 2 * t)


def fit_uniform(coat, rig, wrists):
    # The donor bends 8 cm past our elbow and its cuff covers the palm.
    # Keep the existing folds, UVs and turned edge, but centre the last
    # section on the hand opening (not on the offset Mixamo wrist joint).
    local = coat.matrix_world.inverted() @ rig.matrix_world
    bottom = min(v.co.y for v in coat.data.vertices)
    for side, (wrist, direction, centre) in zip(('Left', 'Right'), wrists):
        prefix = 'mixamorig:' + side
        elbow = local @ rig.data.bones[prefix + 'ForeArm'].head_local
        arm, fore, hand = [coat.vertex_groups[prefix + name] for name in ('Arm', 'ForeArm', 'Hand')]
        for v in coat.data.vertices:
            p = v.co
            if p.dot(direction) < 64:
                continue
            along = (p - elbow).dot(direction)
            blend = smooth(0, 54, along)
            p.x += direction.x * (abs(wrist.x) + 1.5 - 158) * blend
            p.y += (centre.y - 303 - (p.y - 303) * .15) * blend
            p.z += (centre.z - (-11.5) - (p.z + 11.5) * .08) * blend
            bend = smooth(-18, 18, along)
            follow = .82 * smooth(-14, 1, (p - wrist).dot(direction))
            for g in list(v.groups):
                coat.vertex_groups[g.group].remove([v.index])
            for group, amount in ((arm, 1 - bend), (fore, bend - follow), (hand, follow)):
                if amount > 0:
                    group.add([v.index], amount, 'REPLACE')
    # Bake the waistband fit once instead of rebuilding the mesh on each spawn.
    for v in coat.data.vertices:
        p = v.co
        tuck = 1 - smooth(bottom, bottom + 40, p.y)
        p.y -= 20 * tuck
        p.x *= 1 + .06 * tuck
        p.z *= 1 + .06 * tuck


bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=str(ROOT / 'assets/characters/adapted/player_with_clothes.glb'))
o=bpy.data.objects['Desnudo_arms']; rig=o.find_armature()
# Broaden the elbow's transferred skin weights.
for side in ('Left','Right'):
    upper=o.vertex_groups['mixamorig:'+side+'Arm']; fore=o.vertex_groups['mixamorig:'+side+'ForeArm']
    bone=rig.data.bones['mixamorig:'+side+'ForeArm']
    xf=o.matrix_world.inverted()@rig.matrix_world
    head=xf@bone.head_local; tail=xf@bone.tail_local; direction=(tail-head).normalized()
    for v in o.data.vertices:
        d=v.co-head; along=d.dot(direction)
        if abs(along)>18 or (d-direction*along).length>22:continue
        t=max(0,min(1,(along+18)/36)); t=t*t*(3-2*t)
        for g in list(v.groups):o.vertex_groups[g.group].remove([v.index])
        upper.add([v.index],1-t,'REPLACE');fore.add([v.index],t,'REPLACE')
bpy.context.view_layer.objects.active=o
o.select_set(True)
sub=o.modifiers.new('Smooth elbow topology','SUBSURF');sub.levels=1
bpy.ops.object.modifier_move_up(modifier=sub.name)
bpy.ops.object.modifier_apply(modifier=sub.name)
hands = bpy.data.objects['Desnudo_hands']
wrists = close_wrists(o, hands, rig)
gloves = bpy.data.objects['cloth_hands']
line_gloves(gloves, bpy.data.objects['Body_hands'], wrists)
uniform = bpy.data.objects['soldier_torso']
fit_uniform(uniform, rig, wrists)
for p in o.data.polygons:p.use_smooth=True
bpy.ops.object.select_all(action='DESELECT')
for part in (o, hands, gloves, uniform, rig):
    part.select_set(True)
bpy.ops.export_scene.gltf(filepath=str(ROOT / 'assets/characters/adapted/arms_refined.glb'),export_format='GLB',use_selection=True,export_animations=False,export_skins=True,export_materials='NONE')
print('REFINED_ARMS',len(o.data.vertices))
