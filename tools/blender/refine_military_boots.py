"""Fit high boots, exposed calves and over-boot cuffs on the existing rig."""

import sys
from math import atan, atan2, cos, hypot, sin, tau
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

ROOT = Path(__file__).resolve().parents[2]
ASSETS = ROOT / 'assets/characters/adapted'
OUT = Path(sys.argv[sys.argv.index('--') + 1]) if '--' in sys.argv else ASSETS

# Local bind coordinates are centimetres, Y up, toes towards +Z. The donors
# have different stances. Centre and radii of each calf at the ankle (X, Z).
CALVES = {
    'Body_legs': (19.5, -7.3, 6.3, 8.0),
    'Desnudo_legs': (31.0, -9.2, 7.2, 8.0),
}
# Donor centre, height of the hem, finished half-width and half-depth.
TROUSERS = {
    'soldier_legs': (20.9, -8.2, 48.0, 14.8, 18.6),
    'autumn_pants': (24.7, -10.0, 32.5, 13.9, 18.6),
    'cargo_kneepad_pants': (18.2, -4.0, 26.5, 13.6, 18.3),
}


def smooth(a, b, y):
    t = max(0, min(1, (y - a) / (b - a)))
    return t * t * (3 - 2 * t)


def weight(obj, v, deform, shin, toe=0):
    prefix = 'mixamorig:' + ('Left' if v.co.x > 0 else 'Right')
    v[deform].clear()
    for bone, w in [('Leg', shin), ('Foot', 1 - shin - toe), ('ToeBase', toe)]:
        if w > 0:
            v[deform][obj.vertex_groups[prefix + bone].index] = w


def clean_uniform(bm):
    # The trousers include the toes, laces and heel tabs of the donor boots.
    # Keep only fabric connected to the legs, even when another shoe is worn.
    bmesh.ops.remove_doubles(bm, verts=[v for v in bm.verts if v.co.y < 65], dist=.001)
    loose = {v for v in bm.verts if v.co.y < 48}
    stack = [v for v in loose if any(e.other_vert(v) not in loose for e in v.link_edges)]
    while stack:
        v = stack.pop()
        if v in loose:
            loose.remove(v)
            stack.extend(e.other_vert(v) for e in v.link_edges)
    bmesh.ops.delete(bm, geom=list(loose), context='VERTS')
    assert 28 < min(v.co.y for v in bm.verts) < 30
    # Normals must agree at UV seams: the uniform shrinks along them in game.
    for e in bm.edges:
        if all(v.co.y < 65 for v in e.verts):
            e.smooth = True


def ankle(obj, bm):
    # The two donors have disjoint ankle cuts and stances. Give exposed feet
    # and both calves the very same weighted ring, inside the tall boot.
    foot = obj.name == 'Desnudo_feet'
    if foot:
        for v in bm.verts:
            v.co.x -= 12.5 if v.co.x > 0 else -12.5
            v.co.z += 2.0
    else:
        bmesh.ops.delete(bm, geom=[v for v in bm.verts if v.co.y < 43], context='VERTS')
    bmesh.ops.remove_doubles(bm, verts=[v for v in bm.verts if v.co.y < 56], dist=.001)
    uv = bm.loops.layers.uv.active
    deform = bm.verts.layers.deform.active
    for side in [-1, 1]:
        edges = [e for e in bm.edges if e.is_boundary and
                 all(v.co.x * side > 0 and v.co.y < 55 for v in e.verts)]
        assert len(edges) >= 12
        rings = [(26, 6, 7.3), (38, 5.7, 6.5)] if foot else [(38, 5.7, 6.5)]
        for y, rx, rz in rings:
            ring = []
            for i in range(20):
                a = tau * i / 20
                v = bm.verts.new((19.2 * side + rx * cos(a), y, -6.4 + rz * sin(a)))
                weight(obj, v, deform, .86 if y == 26 else 1)
                ring.append(v)
            rim = [bm.edges.new((v, ring[i - 1])) for i, v in enumerate(ring)]
            bridge = bmesh.ops.bridge_loops(bm, edges=edges + rim, use_pairs=True)
            assert bridge['faces'] and all(e.is_manifold for e in edges)
            for f in bridge['faces']:
                f.smooth = True
                for loop in f.loops:
                    p = loop.vert.co
                    u = (abs(p.x) - 19.2 + p.z * .3) * .0015
                    v = (p.y - 33) * .001
                    loop[uv].uv = (.94 - v, .34 + u) if obj.name == 'Body_legs' else (.285 + u, .50 + v)
            edges = rim


def uniform_hem(obj, bm, high):
    deform = bm.verts.layers.deform.active
    for v in bm.verts:
        p = v.co
        if p.y >= 60:
            continue
        side = 1 if p.x > 0 else -1
        if high:
            # The high collars overlap over the shin. Keep the end inside
            # their common opening, not down on the flexing instep.
            t = 1 - smooth(42, 56, p.y)
            p.x += side * (21.4 + (abs(p.x) - 20.9) * .39 - abs(p.x)) * t
            p.z += (-7.4 + (p.z + 8.2) * .40 - p.z) * t
            # Stop above the hiking boot's closed lining, below both rims.
            p.y += .5 * max(0, 48 - p.y)
        else:
            # A straight, full-width hem for bare ankles and low shoes.
            t = 1 - smooth(32, 49, p.y)
            p.x -= side * 1.7 * t
            p.z += 1.8 * t
            p.y -= 10 * t
        if p.y < 50:
            weight(obj, v, deform, smooth(12, 32, p.y))


def turn_up_hem(bm):
    # The uniform is single-sided. Fold the fabric back inside the leg so
    # the underside is visible on a lifted foot, even with backface culling.
    rim = [e for e in bm.edges if e.is_boundary and all(v.co.y < 44 for v in e.verts)]
    assert len(rim) == 24
    uv = bm.loops.layers.uv.active
    for rise, scale in [(1.1, .91), (8, .93), (10, .80)]:
        new = bmesh.ops.extrude_edge_only(bm, edges=rim)['geom']
        ring = {v for v in new if isinstance(v, bmesh.types.BMVert)}
        for v in ring:
            p = v.co
            cx = 19.6 if p.x > 0 else -18.8
            p.x = cx + (p.x - cx) * scale
            p.z = -4.4 + (p.z + 4.4) * scale
            p.y += rise
            for loop in v.link_loops:
                loop[uv].uv.y += rise * .002
        rim = [e for e in new if isinstance(e, bmesh.types.BMEdge) and e.is_boundary]
    # Close the lining above the tongue, clear of the moving shaft.
    caps = bmesh.ops.holes_fill(bm, edges=rim)['faces']
    assert len(caps) == 2 and all(v.co.y > 54 for f in caps for v in f.verts)


def over_boot(obj, bm):
    cx, cz, bottom, width, depth = TROUSERS[obj.name]
    uniform = obj.name == 'soldier_legs'
    if uniform:
        # The donor's straight gaiter has its own UV island. Drape the
        # actual trouser fabric instead, keeping the camouflage continuous.
        bmesh.ops.delete(bm, geom=[v for v in bm.verts if v.co.y < 45], context='VERTS')
    deform = bm.verts.layers.deform.active
    for v in bm.verts:
        p = v.co
        if p.y >= 90:
            continue
        side = 1 if p.x > 0 else -1
        x, z = abs(p.x) - cx, p.z - cz
        # Centre the fabric on the shaft, easing back to the donor at the knee.
        axis = 1 - smooth(47, 90, p.y)
        p.x += side * ((19.6 if side > 0 else 18.8) - cx) * axis
        p.z += (-4.4 - cz) * axis
        if p.y >= 66:
            continue
        # Leave the whole cuff outside the leather. Keep some of the original
        # folds and let the back hang a little lower than the laced front.
        radius = hypot(x / width, z / depth)
        drape = 1 - smooth(47, 66, p.y)
        scale = (1 / radius - 1) * drape * .8
        p.x += side * x * scale
        p.z += z * scale
        slope = 0 if uniform else 1.4 * z / (depth * radius)
        p.y += (38 - bottom + slope) * (1 - smooth(bottom, 60, p.y))
        if p.y < 55:
            weight(obj, v, deform, 1)
    if uniform:
        turn_up_hem(bm)


def tuck_calf(obj, bm):
    cx, cz, rx, rz = CALVES[obj.name]
    deform = bm.verts.layers.deform.active
    for v in bm.verts:
        p = v.co
        if p.y >= 100:
            continue
        side = 1 if p.x > 0 else -1
        axis = 1 - smooth(43, 100, p.y)
        cuff = 1 - smooth(41, 56, p.y)
        p.x += side * ((19.2 - cx) * axis + (abs(p.x) - cx) * (4.8 / rx - 1) * cuff)
        p.z += (-6.4 - cz) * axis + (p.z - cz) * (6.0 / rz - 1) * cuff
        if p.y < 33:
            p.y = 33 + (p.y - 33) * .22
        if p.y < 50:
            weight(obj, v, deform, smooth(12, 32, p.y))
    ankle(obj, bm)


def hiking_boot(obj, bm):
    # The brown pair was scaled as one object. Its shafts are 8 cm farther
    # apart than the two shins. Move each boot as a unit, including its laces.
    deform = bm.verts.layers.deform.active
    for v in bm.verts:
        p = v.co
        side = 1 if p.x > 0 else -1
        x = p.x - (side * 23.35 + .175)
        z = p.z + 8.0
        shaft = smooth(17, 36, p.y)
        p.x = side * 19.2 + x * (1 + .09 * shaft)
        p.z += 1.6 * shaft
        # Sink the donor's closed insole inside the collar, below the ankle cut.
        r = hypot(x / 8.3, z / 10.7)
        if p.y > 37:
            p.y -= (p.y - 35) * (1 - smooth(.73, .97, r))
        shin = smooth(16, 34, p.y - .45 * max(p.z, 0))
        weight(obj, v, deform, shin, (1 - shin) * .30 * smooth(7, 27, p.z))


def survival_boot(obj, bm):
    # The leather and hide variants share this narrow, sloping collar. Open
    # its lining around the fitted ankle ring without moving the sole or toe.
    deform = bm.verts.layers.deform.active
    for v in bm.verts:
        p = v.co
        if p.y < 20:
            continue
        shaft = smooth(20, 34, p.y)
        x, z = p.x - (19.2 if p.x > 0 else -19.2), p.z + 6.4
        radius = hypot(x, z * .875)
        ease = .5 * max(0, 11 / radius - 1) * shaft
        p.x += x * ease
        p.z += z * ease
        p.y += 4 * shaft
        weight(obj, v, deform, smooth(17, 34, p.y - .45 * max(p.z, 0)))

    # Follow the inside lip from each heel. The tongue and laces have
    # separate open edges at the same height; leave those panels alone.
    bmesh.ops.remove_doubles(bm, verts=[v for v in bm.verts if v.co.y > 34], dist=.0002)
    rim = []
    for side in (-1, 1):
        heel = min((v for v in bm.verts if v.is_boundary and v.co.y > 35 and v.co.x * side > 0),
                   key=lambda v: v.co.z)
        v = heel
        while True:
            edge = next(e for e in v.link_edges if e.is_boundary and e not in rim)
            rim.append(edge)
            v = edge.other_vert(v)
            if v == heel:
                break
    assert len(rim) == 60 and all(v.co.y > 35 for e in rim for v in e.verts)

    # Continue the lining below the shared 38 cm ankle cut. The new ring
    # inherits the shin weights so the heel can rotate without opening it.
    new = bmesh.ops.extrude_edge_only(bm, edges=rim)['geom']
    for v in (v for v in new if isinstance(v, bmesh.types.BMVert)):
        p = v.co
        cx = 19.2 if p.x > 0 else -19.2
        p.x = cx + .87 * (p.x - cx)
        p.z = -6.4 + .87 * (p.z + 6.4)
        p.y = 34
    bottom = [e for e in new if isinstance(e, bmesh.types.BMEdge) and e.is_boundary]
    caps = bmesh.ops.holes_fill(bm, edges=bottom)['faces']
    assert len(caps) == 2
    uv = bm.loops.layers.uv.active
    for f in caps + [f for f in new if isinstance(f, bmesh.types.BMFace)]:
        assert all(e.is_manifold and e.is_contiguous for e in f.edges)
        for loop in f.loops:
            p = loop.vert.co
            loop[uv].uv = (.32 + .006 * (abs(p.x) - 19.2), .13 + .006 * (p.z + 6.4))


def sole(bm, shade):
    # The foot is pitched in the bind pose. A horizontal footprint only
    # catches the toes. Extrude the actual underside, including the heel.
    bottom = [f for f in bm.faces if f.normal.y < -.8 and
              all(v.co.y + .23 * v.co.z < 10.35 for v in f.verts)]
    assert len(bottom) > 150
    # Build the rubber up into the upper, preserving the planted tread.
    for v in bm.verts:
        h = v.co.y + .23 * v.co.z
        v.co.y += 1.8 * (1 - smooth(9, 19, h)) + 1.2 * (1 - smooth(10.35, 21, h))
    for drop, width, tone in [(.38, .69, .54), (2.2, .28, .13), (.25, -.45, .1)]:
        edges = {e for f in bottom for e in f.edges}
        result = bmesh.ops.extrude_face_region(bm, geom=bottom + list(edges))
        bottom = [f for f in result['geom'] if isinstance(f, bmesh.types.BMFace)]
        for v in (v for v in result['geom'] if isinstance(v, bmesh.types.BMVert)):
            p = v.co
            outward = Vector((p.x - (20 if p.x > 0 else -20), 0, (p.z - 6) * .4))
            p += outward.normalized() * width
            p.y -= drop
        for f in {f for e in edges if e.is_valid for f in e.link_faces if len(f.verts) == 4}:
            if all(v not in result['geom'] for v in f.verts):
                continue
            for loop in f.loops:
                loop[shade] = (tone, tone, tone, 1)
    # Inset the actual forefoot and heel faces instead of gluing rigid
    # blocks to a flexing sole. The shank between them stays recessed.
    tread = {v for f in bottom for v in f.verts}
    bmesh.ops.join_triangles(bm, faces=bottom, angle_face_threshold=.45, angle_shape_threshold=1.25)
    # The bevel also faces down. Insetting it folds the outer lugs through
    # the welt, particularly at the toe when the foot bends.
    bottom = [f for f in bm.faces if all(v in tread for v in f.verts)]
    for f in bottom:
        for loop in f.loops:
            loop[shade] = (.18, .18, .18, 1)
    lugs = [f for f in bottom if len(f.verts) == 4 and abs(f.calc_center_median().z + 1) > 5]
    bmesh.ops.inset_individual(bm, faces=lugs, thickness=.34, depth=0, use_even_offset=True)
    for v in {v for f in lugs for v in f.verts}:
        v.co.y -= .78
    for f in lugs:
        f.smooth = False
        for loop in f.loops:
            loop[shade] = (.07, .07, .07, 1)
    assert len(lugs) > 36 and all(e.is_manifold for e in bm.edges if min(v.co.y for v in e.verts) < 11)


def leather_uv(bm):
    # The old overlay islands overlap the shaft in the baked normal map.
    # Project onto clean leather grain, including the extruded tread walls.
    bm.normal_update()
    uv = bm.loops.layers.uv.active
    for f in bm.faces:
        axis = max(range(3), key=lambda k: abs(f.normal[k]))
        for loop in f.loops:
            p = loop.vert.co
            x = abs(p.x) - 20
            u = x if axis == 2 else p.z - 6
            v = x if axis == 1 else p.y - 26
            loop[uv].uv = (.23 + .005 * u, .53 + .0026 * v)


def band(bm, shade, a, b, tone):
    for i in range(len(a)):
        face = bm.faces.new((a[i - 1], b[i - 1], b[i], a[i]))
        face.smooth = True
        for loop in face.loops:
            loop[shade] = (tone, tone, tone, 1)


def collar(bm, shade):
    # The donor turns inward through both calves. Continue the actual shell
    # over a padded roll and back down inside it, below the cut of the ankle.
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if v.co.y > 36], context='VERTS')
    for side in (-1, 1):
        cx = 19.6 if side > 0 else 18.8
        rim = [v for v in bm.verts if v.is_boundary and v.co.x * side > 0]

        def angle(v):
            return atan2((v.co.z + 3.7) / 13, (abs(v.co.x) - cx) / 9.2)

        rim.sort(key=angle)
        assert len(rim) == 30 and all(bm.edges.get((v, rim[i - 1])) for i, v in enumerate(rim))
        step = tau / len(rim)
        angles = [angle(v) for v in rim]
        start = sum(a - step * i for i, a in enumerate(angles)) / len(rim)
        # Height, half-width, half-depth, centre Z and leather shade.
        for y, rx, rz, cz, tone in [
            (37.5, 9.2, 12.6, -3.9, .76), (41.3, 9.2, 11.8, -4.7, .58),
            (42.0, 9.1, 11.5, -4.9, .14), (42.6, 9.7, 11.8, -5.0, .27),
            (43.4, 9.9, 11.8, -5.1, .32), (46.7, 9.8, 11.5, -5.2, .34),
            (47.8, 9.4, 10.9, -5.4, .28), (48.1, 8.9, 10.4, -5.5, .18),
            (47.6, 8.45, 9.9, -5.6, .12), (42.0, 7.8, 9.1, -6.0, .09),
            (35.5, 6.7, 7.9, -6.4, .04),
        ]:
            ring = []
            for i, source in enumerate(angles):
                a = source + (start + step * i - source) * smooth(37.5, 44, y)
                tongue = 2.7 * smooth(.53, 1, sin(a))
                ring.append(bm.verts.new((side * (19.6 + rx * cos(a)), y + tongue, cz + rz * sin(a))))
            if side > 0:
                band(bm, shade, rim, ring, tone)
            else:
                band(bm, shade, ring, rim, tone)
            rim = ring
        lining = bm.faces.new(rim[::-1] if side > 0 else rim)
        for loop in lining.loops:
            loop[shade] = (.025, .025, .025, 1)
        assert all(e.is_manifold and e.is_contiguous for e in lining.edges)


def lace_up(bm, shade):
    # Follow the finished tongue with round cords. Projecting the two sides
    # of each original tube onto the same plane made them disappear.
    surface = BVHTree.FromBMesh(bm)

    def seat(p, lift):
        hit = surface.ray_cast(Vector((p.x, p.y, 40)), Vector((0, 0, -1)))[0]
        assert hit, p
        hit.z += lift
        return bm.verts.new(hit)

    def cord(a, b, over):
        across = Vector((a.y - b.y, b.x - a.x)).normalized()
        last = []
        for j in range(7):
            lift = .12 if j in (0, 6) else .38 + (.51 if over and j in (2, 3, 4) else 0)
            ring = [seat(a.lerp(b, j / 6) + across * (.27 * cos(i * tau / 6)),
                         lift + .23 * sin(i * tau / 6)) for i in range(6)]
            if last:
                band(bm, shade, ring, last, .105)
            last = ring

    circle = [Vector((cos(i * tau / 10), sin(i * tau / 10))) for i in range(10)]
    for side in (-1, 1):
        previous = []
        for row in range(8):
            pair = []
            for offset in (-3.65, 3.65):
                center = Vector((side * 19.65 + offset, 15.5 + row * 3.8))
                pair.append(center)
                inner = [seat(center + d * .38, .28) for d in circle]
                band(bm, shade, [seat(center + d * .29, -.03) for d in circle], inner, .06)
                band(bm, shade, inner, [seat(center + d * .76, .16) for d in circle], .5)
            if previous:
                cord(previous[0], pair[1], True)
                cord(previous[1], pair[0], False)
            else:
                cord(pair[0], pair[1], False)
            previous = pair


def boot(obj, bm):
    # Keep the connected military upper. Refit the hardware after closing
    # the shell instead of keeping the donor's floating straps and sole.
    zones = obj.data.color_attributes[-1].data
    for f in bm.faces:
        f.material_index = round(zones[obj.data.polygons[f.index].loop_start].color[0] * 20)
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.material_index not in (0, 4)],
                     context='FACES')
    bmesh.ops.remove_doubles(bm, verts=list(bm.verts), dist=.0002)
    upper = set()
    stack = [v for v in bm.verts if v.co.y < 8]
    while stack:
        v = stack.pop()
        if v in upper:
            continue
        upper.add(v)
        stack.extend(e.other_vert(v) for e in v.link_edges)
    bmesh.ops.delete(bm, geom=list(set(bm.verts) - upper), context='VERTS')
    bm.normal_update()
    for name in bm.loops.layers.color.keys():
        bm.loops.layers.color.remove(bm.loops.layers.color[name])
    shade = bm.loops.layers.float_color.new('Leather')
    for f in bm.faces:
        for loop in f.loops:
            p = loop.vert.co
            # Let the undivided leather flex across the panel boundaries.
            tone = .22 + .78 * smooth(9.8, 12.3, p.y + .23 * p.z)
            tone *= 1 - .66 * smooth(21, 23, p.z)
            tone *= 1 - .46 * smooth(11, 15, -p.z)
            tone *= 1 - .63 * smooth(32, 35, p.y)
            if f.material_index == 4:
                tone *= .80
            loop[shade] = (tone, tone, tone, 1)
        f.material_index = 0
    for v in upper:
        p = v.co
        shaft = smooth(19, 36, p.y)
        p.x += (p.x - (19 if p.x > 0 else -19)) * .22 * shaft
        p.z += (p.z + 6.4) * .12 * shaft
        p.y += 10.0 * shaft
    collar(bm, shade)
    bm.normal_update()
    sole(bm, shade)
    assert all(e.is_manifold and e.is_contiguous for e in bm.edges)
    lace_up(bm, shade)
    deform = bm.verts.layers.deform.active
    for v in bm.verts:
        p = v.co
        shin = smooth(16, 34, p.y - .45 * max(p.z, 0))
        # Limit toe roll on this stiff sole and give the welt, vamp and
        # tread the same deformation through the ball of the foot.
        toe = .30 * smooth(7, 27, p.z)
        weight(obj, v, deform, shin, (1 - shin) * toe)
    leather_uv(bm)


def pickup(boots):
    # Loose boots have no rig to level the pitched bind pose. Bake the same
    # leather, lining and tread to metres for drops, hands and thumbnails.
    mesh = boots.data.copy()
    mesh.transform(Matrix.Rotation(-atan(.23), 4, 'X') @ boots.matrix_world)
    # Bring the pair together at the collars rather than leaving the
    # character's full stance between them when carried in one hand.
    for side in (-1, 1):
        foot = [v for v in mesh.vertices if side * v.co.x > 0]
        floor = min(v.co.z for v in foot)
        for v in foot:
            v.co.z -= floor
            v.co.x -= side * .065
    mesh.materials.clear()
    obj = bpy.data.objects.new('boots_pickup', mesh)
    bpy.context.collection.objects.link(obj)
    bpy.ops.object.select_all(action='DESELECT')
    obj.select_set(True)
    bpy.ops.export_scene.gltf(filepath=str(OUT / 'pickup_military_boots_fit.glb'), export_format='GLB',
                              use_selection=True, export_animations=False, export_skins=False,
                              export_vertex_color='ACTIVE', export_materials='NONE')


bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=str(ASSETS / 'player_with_clothes.glb'))
rig = bpy.data.objects['military_boots'].find_armature()
for name in ('autumn_pants', 'cargo_kneepad_pants', 'autumn_boots'):
    bpy.ops.import_scene.gltf(filepath=str(ASSETS / 'civil' / (name + '.glb')))
    obj = bpy.data.objects[name]
    assert [g.name for g in obj.vertex_groups] == [b.name for b in rig.data.bones]
    obj.parent = rig
    next(m for m in obj.modifiers if m.type == 'ARMATURE').object = rig

bpy.ops.object.select_all(action='DESELECT')
rig.select_set(True)
for name in ['military_boots', 'autumn_boots', 'cloth_feet', 'Desnudo_feet', *CALVES, *TROUSERS]:
    obj = bpy.data.objects[name]
    assert [g.name for g in obj.vertex_groups] == [b.name for b in rig.data.bones]
    mesh = bmesh.new()
    mesh.from_mesh(obj.data)
    if name == 'military_boots':
        boot(obj, mesh)
    elif name == 'autumn_boots':
        hiking_boot(obj, mesh)
    elif name == 'cloth_feet':
        survival_boot(obj, mesh)
    elif name == 'Desnudo_feet':
        ankle(obj, mesh)
    elif name == 'soldier_legs':
        clean_uniform(mesh)
        for variant, high in [('soldier_legs_loose', False), ('soldier_legs_tucked', True)]:
            other = obj.copy()
            other.data = obj.data.copy()
            other.name = variant
            bpy.context.collection.objects.link(other)
            hem = mesh.copy()
            uniform_hem(other, hem, high)
            hem.to_mesh(other.data)
            hem.free()
            bpy.context.view_layer.objects.active = other
            bpy.ops.mesh.customdata_custom_splitnormals_clear()
            other.select_set(True)
        over_boot(obj, mesh)
    elif name in TROUSERS:
        over_boot(obj, mesh)
    else:
        tuck_calf(obj, mesh)
    mesh.to_mesh(obj.data)
    mesh.free()
    if name not in ('autumn_pants', 'cargo_kneepad_pants', 'autumn_boots', 'cloth_feet'):
        bpy.context.view_layer.objects.active = obj
        bpy.ops.mesh.customdata_custom_splitnormals_clear()
    if name in ('Desnudo_feet', 'Desnudo_legs', 'Body_legs'):
        # The material offsets skin along its normals. Match them across
        # the ankle cut so both halves move by the same amount.
        normals = []
        for v in obj.data.vertices:
            p = v.co
            if abs(p.y - 38) < .001:
                n = Vector(((p.x - (19.2 if p.x > 0 else -19.2)) / 5.7**2, 0, (p.z + 6.4) / 6.5**2))
                normals.append(n.normalized())
            else:
                normals.append(Vector())
        obj.data.normals_split_custom_set_from_vertices(normals)
    obj.select_set(True)
    print('FITTED', obj.name, len(obj.data.polygons))

bpy.ops.export_scene.gltf(filepath=str(OUT / 'military_boots_fit.glb'), export_format='GLB',
                          use_selection=True, export_animations=False, export_skins=True,
                          export_vertex_color='ACTIVE', export_materials='NONE')
pickup(bpy.data.objects['military_boots'])
