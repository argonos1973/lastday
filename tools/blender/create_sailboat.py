"""Build sailboat.glb — the 7.2 m sloop moored at the east pier.

Everything is generated from parameters so the hull, rig and sails stay
consistent with Sailboat.gd (seat heights, tiller grip, boom height, sail
planform). Geometry is written in GODOT boat-local coordinates (+X port,
+Y up, +Z bow, design waterline at y=0.20) and converted to Blender (Z up)
on the way in; the glTF exporter converts back, so node transforms and
vertex positions arrive in Godot unchanged.

Moving parts are separate nodes whose origin is their real pivot:
  Boom (gooseneck)        -> BoomMesh, MainSail, BoomEnd (sheet attachment)
  Jib (tack, +Y along the forestay) -> JibSail, JibClew
  Rudder (pintle axis)    -> RudderMesh (blade+stock), TillerArm, TillerEnd
  TillerExtension (tiller end, +Z along the stick) -> its mesh, ExtensionGrip
  Centerboard (trunk pin) -> CenterboardMesh
  Windvane (masthead)     -> VaneMesh
  Fenders                 (hidden by Godot while sailing)
Sails use UV = (chord 0 at the luff .. 1 at the leech, span 0 foot .. 1 head);
Godot replaces their material with the camber/flutter sail shader.

Run from the repo root:
  Blender --background --factory-startup --python tools/blender/create_sailboat.py [-- --render=<png>]
"""
import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "assets" / "models" / "props" / "sailboat.glb"
WOOD_TEXTURE = ROOT / "assets" / "models" / "props" / "rowboat_animated_rowboat_wood_diff_2k.jpg"

# ---- Principal dimensions (Godot boat-local metres) -------------------------
Z_STERN = -3.55
Z_BOW = 3.65
WATERLINE = 0.20
BOOT_TOP = 0.285          # top of the navy boot stripe
SHELL = 0.035             # hull planking thickness
SOLE_Y = 0.40             # cockpit floor
BENCH_Y = 0.76            # bench top
BENCH_IN = 0.58           # bench inboard edge |x|
BENCH_Z = (-3.15, 0.20)
FOREDECK_Z = 0.35         # aft edge of the foredeck
SIDE_DECK = 0.26          # side deck width
MAST_Z = 1.25
MAST_FOOT_Y = 0.99
MAST_TOP_Y = 9.62
SPREADER_Y = 5.6
FORESTAY_TOP = Vector((0.0, 7.9, MAST_Z))
STEM_HEAD = Vector((0.0, 1.22, 3.58))
GOOSENECK = Vector((0.0, 1.95, 1.18))
BOOM_LENGTH = 3.35
RUDDER_PIVOT = Vector((0.0, 1.06, -3.66))
CENTERBOARD_PIN = Vector((0.0, 0.30, 0.62))

STATIONS = 72
SECTION_POINTS = 20


def C(p):
    """Godot (x, y, z) -> Blender (x, -z, y)."""
    return Vector((p[0], -p[2], p[1]))


def C_matrix(m_godot):
    """Godot-space 4x4 transform -> Blender-space transform."""
    conv = Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))
    return conv @ m_godot @ conv.inverted()


def lerp(a, b, t):
    return a + (b - a) * t


def smooth_table(table, t):
    """Fair the stations with a common tangent, flat only at an extremum."""
    def slope(i):
        return (table[i+1][1] - table[i][1]) / (table[i+1][0] - table[i][0])

    def tangent(i):
        if i == 0 or i == len(table)-1:
            return slope(0 if i == 0 else i-1)
        a, b = slope(i-1), slope(i)
        return 2*a*b/(a+b) if a*b > 0 else 0.0

    for i, ((t0, v0), (t1, v1)) in enumerate(zip(table, table[1:])):
        if t <= t1:
            u = max(0., (t - t0) / (t1 - t0))
            return (lerp(v0, v1, u*u*(3-2*u)) +
                    u*(1-u)*(t1-t0)*((1-u)*tangent(i) - u*tangent(i+1)))
    return table[-1][1]


HALF_BEAM = [(0.0, .98), (.15, 1.12), (.35, 1.20), (.50, 1.19), (.65, 1.08),
             (.80, .82), (.92, .45), (1.0, .015)]
SHEER = [(0.0, 1.00), (.25, .96), (.45, .94), (.65, .98), (.80, 1.06),
         (.92, 1.16), (1.0, 1.24)]
KEEL = [(0.0, .12), (.20, -.12), (.45, -.22), (.70, -.18), (.85, -.02),
        (.95, .25), (1.0, .55)]
# Bottom shape: 0 = flat run aft, 1 = fine V entry forward.
DEADRISE = [(0.0, .10), (.45, .25), (.75, .55), (1.0, .85)]


def station_z(t):
    return lerp(Z_STERN, Z_BOW, t)


def t_of_z(z):
    return (z - Z_STERN) / (Z_BOW - Z_STERN)


def bezier(p0, p1, p2, p3, s):
    a = 1 - s
    return p0 * a * a * a + p1 * 3 * a * a * s + p2 * 3 * a * s * s + p3 * s * s * s


def section(t, inset=0.0):
    """Starboard-agnostic half section: list of (x>=0, y) from keel to sheer."""
    b = smooth_table(HALF_BEAM, t)
    # Thin the inside skin at the fine entry without pinching the two sides
    # together at the keel (which would collapse the inner stem cap).
    inset = min(inset, .45*b)
    s_y = smooth_table(SHEER, t)
    k = smooth_table(KEEL, t)
    v = smooth_table(DEADRISE, t)
    h = s_y - k
    p0 = Vector((0.0, k))
    p1 = Vector((b * lerp(.62, .30, v), k + h * lerp(.02, .20, v)))
    p2 = Vector((b * 1.03, k + h * lerp(.30, .45, v)))
    p3 = Vector((b, s_y))
    points = []
    for i in range(SECTION_POINTS + 1):
        s = i / SECTION_POINTS
        p = bezier(p0, p1, p2, p3, s)
        if inset:
            phi = s * math.pi / 2
            p = p + Vector((-math.sin(phi), math.cos(phi))) * inset
        points.append(p)
    return points


def shell_z(t, height):
    # The forefoot sweeps back from the stem; the deck and forestay stay put.
    u = max(0., (t-.85)/.15)
    return station_z(t) - .32*u*u*(smooth_table(SHEER, t) - height)


def inner_half_width(t, y):
    """|x| of the inner hull surface at height y (linear search on the section)."""
    pts = section(t, SHELL)
    for a, b in zip(pts, pts[1:]):
        if a.y <= y <= b.y and b.y > a.y:
            u = (y - a.y) / (b.y - a.y)
            return lerp(a.x, b.x, u)
    return pts[-1].x if y > pts[-1].y else 0.0


# ---- Materials ---------------------------------------------------------------
MATERIALS = {}


def material(name, color, roughness=.5, metallic=0.0, texture=None):
    if name in MATERIALS:
        return MATERIALS[name]
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (*color, 1.0)
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = metallic
    if texture is not None and texture.exists():
        tex = mat.node_tree.nodes.new("ShaderNodeTexImage")
        tex.image = bpy.data.images.load(str(texture), check_existing=True)
        mix = mat.node_tree.nodes.new("ShaderNodeMix")
        mix.data_type = "RGBA"
        mix.blend_type = "MULTIPLY"
        mix.inputs["Factor"].default_value = 1.0
        mix.inputs[7].default_value = (*color, 1.0)
        mat.node_tree.links.new(tex.outputs["Color"], mix.inputs[6])
        mat.node_tree.links.new(mix.outputs[2], bsdf.inputs["Base Color"])
    MATERIALS[name] = mat
    return mat


def mats():
    return {
        "antifouling": material("SB_Antifouling", (.30, .055, .045), .78),
        "boot": material("SB_BootStripe", (.035, .06, .13), .35),
        "topside": material("SB_Topside", (.86, .85, .80), .32),
        "interior": material("SB_Interior", (.78, .74, .64), .62),
        "teak": material("SB_Teak", (.55, .34, .19), .55),
        "caulk": material("SB_Caulking", (.023, .014, .010), .78),
        "canvas": material("SB_PortCanvas", (.016, .095, .11), .73),
        "spar": material("SB_Spar", (.72, .52, .32), .38),
        "wire": material("SB_Wire", (.72, .74, .76), .32, metallic=.9),
        "metal": material("SB_Metal", (.80, .63, .38), .35, metallic=.85),
        "rope": material("SB_Rope", (.80, .74, .60), .9),
        "sail": material("SB_Sail", (.93, .91, .84), .8),
        "fender": material("SB_Fender", (.92, .92, .90), .55),
        "lettering": material("SB_Lettering", (.80, .62, .26), .3, metallic=.8),
        "vane": material("SB_Vane", (.80, .12, .08), .5),
    }


# ---- Mesh builder ------------------------------------------------------------
class MeshBuilder:
    """Accumulates Godot-space quads/tris with a material slot per face."""

    def __init__(self):
        self.verts = []
        self.faces = []
        self.face_mats = []
        self.face_uv = []      # per face: list of (u, v) or None (box mapped later)
        self.slots = []

    def slot(self, mat):
        if mat not in self.slots:
            self.slots.append(mat)
        return self.slots.index(mat)

    def add_vert(self, p):
        self.verts.append(Vector(p))
        return len(self.verts) - 1

    def face(self, idx, mat, uvs=None):
        self.faces.append(list(idx))
        self.face_mats.append(self.slot(mat))
        self.face_uv.append(uvs)

    def quad(self, a, b, c, d, mat, uvs=None):
        ia, ib, ic, id_ = (self.add_vert(p) for p in (a, b, c, d))
        self.face((ia, ib, ic, id_), mat, uvs)

    def grid(self, rows, mat, flip=False, uv_fn=None):
        """rows: list of lists of Godot points (same length); quads between them."""
        base = []
        for row in rows:
            base.append([self.add_vert(p) for p in row])
        for r in range(len(rows) - 1):
            for c in range(len(rows[0]) - 1):
                q = [base[r][c], base[r][c + 1], base[r + 1][c + 1], base[r + 1][c]]
                if flip:
                    q.reverse()
                uvs = None
                if uv_fn is not None:
                    uvs = [uv_fn(r, c), uv_fn(r, c + 1), uv_fn(r + 1, c + 1), uv_fn(r + 1, c)]
                    if flip:
                        uvs.reverse()
                self.face(q, mat, uvs)

    def tube(self, a, b, r0, r1, mat, sides=10, caps=True):
        a = Vector(a)
        b = Vector(b)
        axis = (b - a).normalized()
        ref = Vector((1, 0, 0)) if abs(axis.x) < .9 else Vector((0, 1, 0))
        u = axis.cross(ref).normalized()
        v = axis.cross(u).normalized()
        ring_a = []
        ring_b = []
        for i in range(sides):
            ang = 2 * math.pi * i / sides
            d = u * math.cos(ang) + v * math.sin(ang)
            ring_a.append(self.add_vert(a + d * r0))
            ring_b.append(self.add_vert(b + d * r1))
        length = (b - a).length
        for i in range(sides):
            j = (i + 1) % sides
            self.face((ring_a[i], ring_a[j], ring_b[j], ring_b[i]), mat,
                      [(i / sides, 0), ((i + 1) / sides, 0), ((i + 1) / sides, length), (i / sides, length)])
        if caps:
            self.face(list(reversed(ring_a)), mat)
            self.face(ring_b, mat)

    def box(self, center, size, mat, basis=None):
        cx, cy, cz = center
        sx, sy, sz = (s * .5 for s in size)
        basis = basis or Matrix.Identity(3)
        corners = []
        for dx, dy, dz in ((-1, -1, -1), (1, -1, -1), (1, 1, -1), (-1, 1, -1),
                           (-1, -1, 1), (1, -1, 1), (1, 1, 1), (-1, 1, 1)):
            local = basis @ Vector((dx * sx, dy * sy, dz * sz))
            corners.append(self.add_vert(Vector((cx, cy, cz)) + local))
        for f in ((0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)):
            self.face([corners[i] for i in f], mat)

    def build(self, name, parent=None, frame=None, smooth=True, sharp_angle=40.0, uv_scale=1.2):
        """Create the Blender object; `frame` is the Godot-space world matrix of the
        object (vertices are already expressed in that frame)."""
        me = bpy.data.meshes.new(name)
        me.from_pydata([C(p) for p in self.verts], [], self.faces)
        me.update()
        for m in self.slots:
            me.materials.append(m)
        me.polygons.foreach_set("material_index", self.face_mats)
        me.polygons.foreach_set("use_smooth", [smooth] * len(me.polygons))
        uv_layer = me.uv_layers.new(name="UVMap")
        uv = me.uv_layers["UVMap"]
        for poly, face_uv in zip(me.polygons, self.face_uv):
            if face_uv is not None and len(face_uv) == len(poly.loop_indices):
                for li, val in zip(poly.loop_indices, face_uv):
                    uv.data[li].uv = val
                continue
            # Box mapping in Godot space: project on the plane facing the normal.
            n = poly.normal
            ng = Vector((abs(n.x), abs(n.z), abs(n.y)))  # back to Godot axis order
            for li in poly.loop_indices:
                p = self.verts[me.loops[li].vertex_index]
                if ng.x >= ng.y and ng.x >= ng.z:
                    val = (p.z / uv_scale, p.y / uv_scale)
                elif ng.y >= ng.z:
                    val = (p.z / (uv_scale * 2), p.x / uv_scale)
                else:
                    val = (p.x / uv_scale, p.y / uv_scale)
                uv.data[li].uv = val
        if smooth:
            me.set_sharp_from_angle(angle=math.radians(sharp_angle))
        obj = bpy.data.objects.new(name, me)
        bpy.context.scene.collection.objects.link(obj)
        if parent is not None:
            obj.parent = parent
            obj.matrix_parent_inverse = Matrix.Identity(4)
        if frame is not None and parent is None:
            obj.matrix_world = C_matrix(frame)
        return obj


def empty(name, frame_godot, parent=None):
    obj = bpy.data.objects.new(name, None)
    obj.empty_display_size = .15
    bpy.context.scene.collection.objects.link(obj)
    if parent is not None:
        obj.parent = parent
        obj.matrix_parent_inverse = Matrix.Identity(4)
        obj.matrix_basis = C_matrix(frame_godot)
    else:
        obj.matrix_world = C_matrix(frame_godot)
    return obj


def translation(p):
    return Matrix.Translation(Vector(p))


# ---- Hull --------------------------------------------------------------------
def build_hull(m):
    hull = MeshBuilder()
    outer_rows = []
    inner_rows = []
    for i in range(STATIONS + 1):
        t = i / STATIONS
        for rows, inset in ((outer_rows, 0), (inner_rows, SHELL)):
            pts = section(t, inset)
            setback = inset if i == 0 else (-inset if i == STATIONS else 0.)
            rows.append([Vector((s*p.x, p.y, shell_z(t, p.y) + setback))
                         for s, half in ((-1, reversed(pts)), (1, pts[1:])) for p in half])
    hull.grid(outer_rows, m["topside"])
    hull.grid(inner_rows, m["interior"], flip=True)
    # Both skins close at the transom and the stem.
    for rows, mat in ((outer_rows, m["topside"]), (inner_rows, m["interior"])):
        for i in (0, -1):
            row = rows[i]
            if (i == 0) == (rows is outer_rows):
                row = reversed(row)
            hull.face([hull.add_vert(p) for p in row], mat)
    return hull


def split_hull_paint(obj, m):
    """Cut the outer shell at the waterline and boot top so the paint lines
    are straight, then assign antifouling / boot stripe / topside by height."""
    me = obj.data
    bm = bmesh.new()
    bm.from_mesh(me)
    bmesh.ops.remove_doubles(bm, verts=list(bm.verts), dist=.000001)
    assert sum(e.is_boundary for e in bm.edges) == 4*STATIONS + 4
    assert all(e.is_boundary or e.is_contiguous for e in bm.edges)
    for edge in bm.edges:
        if edge.is_manifold and edge.calc_face_angle() > math.radians(50):
            edge.smooth = False
    for y in (WATERLINE + .035, BOOT_TOP):
        geom = bm.verts[:] + bm.edges[:] + bm.faces[:]
        bmesh.ops.bisect_plane(bm, geom=geom, dist=1e-5, plane_co=(0, 0, y), plane_no=(0, 0, 1))
    slots = [mat.name for mat in me.materials]
    topside = slots.index("SB_Topside")
    for name in ("SB_Antifouling", "SB_BootStripe"):
        if name not in slots:
            me.materials.append(m["antifouling"] if name == "SB_Antifouling" else m["boot"])
            slots.append(name)
    anti = slots.index("SB_Antifouling")
    boot = slots.index("SB_BootStripe")
    for f in bm.faces:
        if f.material_index != topside:
            continue
        cy = f.calc_center_median().z  # Blender z == Godot y
        if cy < WATERLINE + .035:
            f.material_index = anti
        elif cy < BOOT_TOP:
            f.material_index = boot
    bm.to_mesh(me)
    bm.free()
    me.update()


def build_rails_and_deck(m):
    wood = MeshBuilder()
    # Gunwale cap / rub rail swept along both sheers.
    for side in (1.0, -1.0):
        rows = []
        for i in range(STATIONS + 1):
            t = i / STATIONS
            z = station_z(t)
            b = smooth_table(HALF_BEAM, t)
            s = smooth_table(SHEER, t)
            profile = [(b + .024, s - .085), (b + .024, s + .014), (max(b - SHELL - .008, 0), s + .014),
                       (max(b - SHELL - .008, 0), s - .03)]
            rows.append([Vector((side * x, y, z)) for x, y in profile])
        wood.grid(rows, m["teak"], flip=side < 0)
    # Foredeck from FOREDECK_Z to the stem, gently cambered.
    rows = []
    ts = [t for t in (i / STATIONS for i in range(STATIONS + 1)) if station_z(t) > FOREDECK_Z + .0001]
    ts = [t_of_z(FOREDECK_Z)] + ts
    for t in ts:
        z = station_z(t)
        bi = max(smooth_table(HALF_BEAM, t) - SHELL, .01)
        s = smooth_table(SHEER, t)
        row = []
        for j in range(9):
            x = lerp(-bi, bi, j / 8)
            row.append(Vector((x, s - .004 + .035 * (1 - (x / bi) ** 2), z)))
        rows.append(row)
    wood.grid(rows, m["teak"], flip=True)
    # Long caulk seams follow the camber and stop inside the gunwale.
    for j in range(-9, 10):
        seam = []
        for t in ts:
            b = smooth_table(HALF_BEAM, t) - SHELL
            if abs(j*.112) + .03 >= b:
                break
            seam.append([Vector((x, smooth_table(SHEER, t) + .035*(1-(x/b)**2), station_z(t)))
                         for x in (j*.112-.003, j*.112+.003)])
        if len(seam) > 1:
            wood.grid(seam, m["caulk"], flip=True)
    # Side decks along the cockpit, with a coaming on their inner edge.
    for side in (1.0, -1.0):
        deck_rows = []
        coaming_rows = []
        ts = [t for t in (i / STATIONS for i in range(STATIONS + 1)) if station_z(t) < FOREDECK_Z - .0001]
        ts.append(t_of_z(FOREDECK_Z))
        for t in ts:
            z = station_z(t)
            bi = smooth_table(HALF_BEAM, t) - SHELL
            s = smooth_table(SHEER, t)
            xin = bi - SIDE_DECK
            deck_rows.append([Vector((side * xin, s - .004, z)), Vector((side * bi, s - .004, z))])
            coaming_rows.append([Vector((side * xin, s + .10, z)), Vector((side * xin, s - .004, z)),
                                 Vector((side * xin, BENCH_Y + .02, z))])
        wood.grid(deck_rows, m["teak"], flip=side > 0)
        wood.grid(coaming_rows, m["teak"], flip=side < 0)
    # Foredeck bulkhead closing the cockpit forward.
    t_b = t_of_z(FOREDECK_Z)
    s_b = smooth_table(SHEER, t_b)
    bulk = []
    ys = [SOLE_Y + (s_b - SOLE_Y) * k / 6 for k in range(7)]
    for y in ys:
        hw = inner_half_width(t_b, y)
        bulk.append([Vector((-hw, y, FOREDECK_Z)), Vector((hw, y, FOREDECK_Z))])
    wood.grid(bulk, m["interior"], flip=False)
    return wood


def build_cockpit(m):
    cockpit = MeshBuilder()
    # Sole (floor) between the inner hull walls.
    rows = []
    ts = [t for t in (i / STATIONS for i in range(STATIONS + 1)) if station_z(t) < FOREDECK_Z - .0001]
    ts.append(t_of_z(FOREDECK_Z))
    for t in ts:
        z = station_z(t)
        hw = max(inner_half_width(t, SOLE_Y) - .005, .05)
        rows.append([Vector((lerp(-hw, hw, j / 6), SOLE_Y, z)) for j in range(7)])
    cockpit.grid(rows, m["teak"], flip=True)
    for i in range(-4, 5):
        cockpit.box((i*.119, SOLE_Y+.001, -1.55), (.005, .004, 3.72), m["caulk"])
    # Benches on both sides: top, front panel and end panels.
    z0, z1 = BENCH_Z
    for side in (1.0, -1.0):
        top_rows = []
        front_rows = []
        n = 20
        for k in range(n + 1):
            z = lerp(z0, z1, k / n)
            t = t_of_z(z)
            out = inner_half_width(t, BENCH_Y) - .01
            top_rows.append([Vector((side * BENCH_IN, BENCH_Y, z)), Vector((side * out, BENCH_Y, z))])
            front_rows.append([Vector((side * BENCH_IN, BENCH_Y, z)), Vector((side * BENCH_IN, SOLE_Y, z))])
        cockpit.grid(top_rows, m["teak"], flip=side > 0)
        cockpit.grid(front_rows, m["teak"], flip=side < 0)
        # Louvered lockers set into the faces of the two cockpit benches.
        for z in (-2.53, -1.48, -.43):
            cockpit.box((side*.575, .587, z), (.013, .245, .90), m["canvas"])
            for dz in (-.31, -.155, 0, .155, .31):
                cockpit.box((side*.566, .565, z+dz), (.012, .115, .017), m["teak"])
            cockpit.box((side*.557, .669, z), (.026, .016, .115), m["metal"])
        # Bench lip (thickness reads from the cockpit).
        cockpit.box((side * (BENCH_IN + .015), BENCH_Y - .02, (z0 + z1) * .5), (.035, .04, z1 - z0), m["teak"])
        for z in (z0, z1):
            t = t_of_z(z)
            # The sides narrow below the seat. A rectangular end panel pokes
            # through the painted hull at both ends of each bench.
            end_rows = []
            for step in range(5):
                y = lerp(SOLE_Y, BENCH_Y, step / 4)
                out = inner_half_width(t, y) - .01
                end_rows.append([Vector((side * BENCH_IN, y, z)), Vector((side * out, y, z))])
            cockpit.grid(end_rows, m["teak"], flip=(side > 0) == (z == z0))
    # Centerboard trunk, its cap and a hiking-strap rail.
    cockpit.box((0, (SOLE_Y + .80) * .5, .10), (.12, .80 - SOLE_Y, 1.30), m["teak"])
    cockpit.box((0, .815, .10), (.16, .03, 1.34), m["teak"])
    for side in (1.0, -1.0):
        cockpit.tube((side * .09, SOLE_Y + .05, -2.9), (side * .09, SOLE_Y + .05, -.6), .012, .012, m["rope"], sides=6)
    return cockpit


def build_hardware(m):
    hw = MeshBuilder()
    # Mast partner ring, chainplates, cleats, traveler track and bow fitting.
    hw.tube((0, MAST_FOOT_Y - .01, MAST_Z), (0, MAST_FOOT_Y + .05, MAST_Z), .11, .095, m["metal"], sides=16)
    for side in (1.0, -1.0):
        t = t_of_z(1.05)
        b = smooth_table(HALF_BEAM, t)
        s = smooth_table(SHEER, t)
        hw.box((side * (b + .03), s - .02, 1.05), (.012, .16, .04), m["metal"])
        for z in (-2.2, -.6):
            tt = t_of_z(z)
            x = side * (smooth_table(HALF_BEAM, tt) - SHELL - SIDE_DECK * .5)
            sy = smooth_table(SHEER, tt)
            hw.box((x, sy + .02, z), (.035, .03, .16), m["metal"])
    sy = smooth_table(SHEER, t_of_z(-3.3))
    hw.box((0, sy + .015, -3.32), (1.4, .03, .05), m["metal"])
    hw.box((0, sy + .05, -3.32), (.08, .05, .07), m["metal"])
    hw.tube(STEM_HEAD + Vector((0, -.05, -.02)), STEM_HEAD + Vector((0, .06, .02)), .035, .03, m["metal"], sides=10)
    # Rudder gudgeons on the transom.
    for y in (.45, .85):
        hw.box((0, y, Z_STERN - .03), (.07, .04, .06), m["metal"])
    # Coiled bow line and a small fisherman anchor on the foredeck.
    z = 2.55
    sy = smooth_table(SHEER, t_of_z(z)) + .03
    for k in range(3):
        r = .16 + k * .025
        prev = None
        for i in range(17):
            a = 2 * math.pi * i / 16
            p = Vector((math.cos(a) * r + .25, sy + .012 * k, z + math.sin(a) * r))
            if prev is not None:
                hw.tube(prev, p, .012, .012, m["rope"], sides=5, caps=False)
            prev = p
    anchor = Vector((-.32, sy + .02, 2.0))
    hw.tube(anchor + Vector((0, 0, -.32)), anchor + Vector((0, 0, .3)), .018, .018, m["metal"], sides=6)
    hw.tube(anchor + Vector((-.22, 0, .22)), anchor + Vector((.22, 0, .22)), .014, .014, m["metal"], sides=6)
    hw.tube(anchor + Vector((-.18, 0, -.30)), anchor + Vector((.18, 0, -.30)), .016, .016, m["metal"], sides=6)
    return hw


def build_rig(m):
    rig = MeshBuilder()
    rig.tube((0, MAST_FOOT_Y, MAST_Z), (0, MAST_TOP_Y, MAST_Z), .068, .042, m["spar"], sides=14)
    # Spreaders, masthead crane and halyard sheaves.
    rig.tube((-.56, SPREADER_Y, MAST_Z - .02), (.56, SPREADER_Y, MAST_Z - .02), .018, .018, m["spar"], sides=8)
    rig.tube((0, MAST_TOP_Y - .02, MAST_Z + .05), (0, MAST_TOP_Y - .02, MAST_Z - .18), .02, .02, m["metal"], sides=8)
    rig.box((0, SPREADER_Y, MAST_Z), (.10, .08, .10), m["metal"])
    for y in (1.18, 1.9, 2.01, SPREADER_Y, FORESTAY_TOP.y, MAST_TOP_Y-.12):
        r = lerp(.068, .042, (y-MAST_FOOT_Y)/(MAST_TOP_Y-MAST_FOOT_Y)) + .009
        rig.tube((0, y-.02, MAST_Z), (0, y+.02, MAST_Z), r, r, m["metal"], sides=16)
    # Shrouds: masthead -> spreader tip -> chainplate; forestay to the stem head.
    for side in (1.0, -1.0):
        t = t_of_z(1.05)
        b = smooth_table(HALF_BEAM, t)
        s = smooth_table(SHEER, t)
        chain = Vector((side * (b + .03), s + .05, 1.05))
        tip = Vector((side * .56, SPREADER_Y, MAST_Z - .02))
        top = Vector((side * .03, MAST_TOP_Y - .35, MAST_Z))
        rig.tube(top, tip, .0055, .0055, m["wire"], sides=5)
        rig.tube(tip, chain, .0055, .0055, m["wire"], sides=5)
        # Lower shroud straight to the chainplate.
        rig.tube(Vector((side * .04, SPREADER_Y - .05, MAST_Z)), chain + Vector((0, 0, .08)), .005, .005, m["wire"], sides=5)
    rig.tube(FORESTAY_TOP, STEM_HEAD, .006, .006, m["wire"], sides=6)
    # Halyards along the mast.
    rig.tube((.05, 1.3, MAST_Z + .02), (.03, MAST_TOP_Y - .1, MAST_Z + .02), .005, .005, m["rope"], sides=4, caps=False)
    rig.tube((-.05, 1.3, MAST_Z + .02), (-.03, FORESTAY_TOP.y, MAST_Z + .03), .005, .005, m["rope"], sides=4, caps=False)
    return rig


def build_boom(m, parent):
    """Boom and mainsail in Boom-local coordinates (origin at the gooseneck)."""
    boom = MeshBuilder()
    boom.tube((0, 0, -.03), (0, 0, -BOOM_LENGTH), .05, .042, m["spar"], sides=12)
    boom.box((0, 0, 0), (.08, .09, .08), m["metal"])
    boom.box((0, -.06, -BOOM_LENGTH + .12), (.05, .06, .05), m["metal"])
    boom.build("BoomMesh", parent=parent)
    sail = MeshBuilder()
    nu, nv = 18, 36
    tack = Vector((0, .06, -.07))
    head = Vector((0, 7.30, -.07))
    clew = Vector((0, .06, -BOOM_LENGTH + .07))
    head_aft = Vector((0, 7.30, -.20))
    rows = []
    for j in range(nv + 1):
        v = j / nv
        luff = lerp(tack, head, v)
        leech = lerp(clew, head_aft, v)
        leech.z -= .38 * math.sin(math.pi * v) * (1 - .25 * v)   # roach
        rows.append([lerp(luff, leech, i / nu) for i in range(nu + 1)])
    sail.grid(rows, m["sail"], uv_fn=lambda r, c: (c / nu, r / nv))
    sail.build("MainSail", parent=parent, sharp_angle=180.0)
    empty("BoomEnd", translation((0, -.05, -BOOM_LENGTH + .15)), parent=parent)


def forestay_frame():
    """Jib node frame: origin at the tack, +Y along the forestay, +X to port."""
    y_axis = (FORESTAY_TOP - STEM_HEAD).normalized()
    x_axis = Vector((1, 0, 0))
    z_axis = x_axis.cross(y_axis).normalized()
    basis = Matrix((x_axis, y_axis, z_axis)).transposed()
    frame = basis.to_4x4()
    frame.translation = STEM_HEAD
    return frame


def build_jib(m, parent):
    sail = MeshBuilder()
    nu, nv = 16, 32
    tack = Vector((0, .16, -.05))
    head = Vector((0, 6.55, -.05))
    clew = Vector((0, 1.0, -2.30))
    rows = []
    for j in range(nv + 1):
        v = j / nv
        luff = lerp(tack, head, v)
        leech = lerp(clew, head, v)
        # Slightly hollow leech so it never crosses the mast.
        leech.z += .10 * math.sin(math.pi * v)
        rows.append([lerp(luff, leech, i / nu) for i in range(nu + 1)])
    sail.grid(rows, m["sail"], uv_fn=lambda r, c: (c / nu, r / nv))
    sail.build("JibSail", parent=parent, sharp_angle=180.0)
    empty("JibClew", translation((0, 1.0, -2.24)), parent=parent)


def build_rudder(m, parent):
    """Blade, stock and tiller in Rudder-local coords (origin on the pintle axis).
    The cheeks above the waterline are varnished; only the submerged blade is
    painted, so the white plane no longer stands above the water."""
    r = MeshBuilder()
    water_local = WATERLINE - RUDDER_PIVOT.y
    sections = [(-.22, .17, "teak"), (water_local + .10, .19, "teak"), (water_local + .02, .44, "antifouling"),
                (-1.05, .46, "antifouling"), (-1.35, .40, "antifouling"), (-1.62, .30, "antifouling")]
    for side in (1.0, -1.0):
        for (y0, c0, m0), (y1, c1, _m1) in zip(sections, sections[1:]):
            rows = []
            for y, chord in ((y0, c0), (y1, c1)):
                thick = .03 if m0 == "teak" else .026
                rows.append([Vector((side * thick * math.sin(math.pi * u), y, .05 - chord * u)) for u in
                             (i / 6 for i in range(7))])
            r.grid(rows, m[m0], flip=side < 0)
    r.tube((0, .12, 0), (0, -.25, 0), .025, .025, m["metal"], sides=8)
    r.box((0, .06, -.02), (.06, .14, .14), m["teak"])
    r.build("RudderMesh", parent=parent)
    # Aurora uses the same animated rudder but steers with a wheel.
    arm = MeshBuilder()
    tiller_end = Vector((0, -.08, 1.40))
    arm.tube((0, .07, .02), tiller_end, .03, .022, m["teak"], sides=10)
    arm.build("TillerArm", parent=parent)
    empty("TillerEnd", translation(tiller_end), parent=parent)
    return tiller_end


def build_tiller_extension(m, parent):
    ext = MeshBuilder()
    ext.tube((0, 0, 0), (0, 0, .78), .012, .012, m["metal"], sides=8)
    ext.tube((0, 0, .66), (0, 0, .80), .019, .019, m["fender"], sides=8)
    ext.build("TillerExtensionMesh", parent=parent)
    empty("ExtensionGrip", translation((0, 0, .74)), parent=parent)


def build_centerboard(m, parent):
    cb = MeshBuilder()
    for side in (1.0, -1.0):
        rows = []
        for k in range(7):
            v = k / 6
            y = lerp(0.0, -1.26, v)
            chord = lerp(.40, .26, v * v)
            rows.append([Vector((side * .018 * math.sin(math.pi * u), y, -chord * u)) for u in
                         (i / 6 for i in range(7))])
        cb.grid(rows, m["teak"], flip=side < 0)
    cb.build("CenterboardMesh", parent=parent)


def build_vane(m, parent):
    vane = MeshBuilder()
    vane.tube((0, 0, 0), (0, .12, 0), .006, .006, m["metal"], sides=6)
    vane.tube((0, .12, .10), (0, .12, -.22), .004, .004, m["metal"], sides=5)
    a, b, c = Vector((0, .07, -.22)), Vector((0, .2, -.22)), Vector((0, .12, -.05))
    vane.face([vane.add_vert(a), vane.add_vert(b), vane.add_vert(c)], m["vane"])
    vane.face([vane.add_vert(c), vane.add_vert(b), vane.add_vert(a)], m["vane"])
    vane.build("VaneMesh", parent=parent, smooth=False)


def build_fenders(m):
    f = MeshBuilder()
    profile = [(.15, .025), (.12, .068), (.08, .085), (-.34, .085), (-.39, .067), (-.42, .023)]
    for z in (-1.1, 1.0):
        t = t_of_z(z)
        beam = smooth_table(HALF_BEAM, t)
        sheer = smooth_table(SHEER, t)
        origin = Vector((-beam - .12, sheer - .18, z))
        for i, ((y0, r0), (y1, r1)) in enumerate(zip(profile, profile[1:])):
            f.tube(origin + Vector((0, y0, 0)), origin + Vector((0, y1, 0)), r0, r1,
                   m["fender" if i == 2 else "boot"], sides=12, caps=i in (0, 4))
        rail = Vector((-beam + .02, sheer + .01, z))
        f.tube(rail, origin + Vector((0, profile[0][0], 0)), .006, .006, m["rope"], sides=4)
    return f


def outer_half_width(t, y):
    pts = section(t)
    for a, b in zip(pts, pts[1:]):
        if a.y <= y <= b.y and b.y > a.y:
            return lerp(a.x, b.x, (y - a.y) / (b.y - a.y))
    return pts[-1].x


def build_name(m):
    """ESPERANZA on both quarters, reading left to right from outside."""
    curve = bpy.data.curves.new("SailboatName", "FONT")
    curve.body = "ESPERANZA"
    curve.size = .12
    curve.extrude = .002
    curve.align_x = "CENTER"
    curve.align_y = "CENTER"
    obj = bpy.data.objects.new("SailboatNameText", curve)
    bpy.context.scene.collection.objects.link(obj)
    depsgraph = bpy.context.evaluated_depsgraph_get()
    text = bpy.data.meshes.new_from_object(obj.evaluated_get(depsgraph))
    bpy.data.objects.remove(obj)
    z = -2.35
    t = t_of_z(z)
    y = smooth_table(SHEER, t) - .19
    x = outer_half_width(t, y) + .004
    names = []
    for side in (1.0, -1.0):
        me = text.copy()
        me.materials.append(m["lettering"])
        origin = Vector((side * x, y, z))
        normal = Vector((side, 0, 0))
        read = Vector((0, 0, -side))
        up = Vector((0, 1, 0))
        for v in me.vertices:
            tx, ty, tz = v.co
            p = origin + read * tx + up * ty
            # Wrap onto the curved topside instead of a flat plane through it.
            p.x = side * (outer_half_width(t_of_z(p.z), p.y) + .004 + tz)
            v.co = C(p)
        me.update()
        name_obj = bpy.data.objects.new("QuarterName" + ("Port" if side > 0 else "Starboard"), me)
        bpy.context.scene.collection.objects.link(name_obj)
        names.append(name_obj)
    bpy.data.meshes.remove(text)
    return names


def main() -> int:
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    render_path = None
    for arg in argv:
        if arg.startswith("--render="):
            render_path = arg.split("=", 1)[1]
    bpy.ops.wm.read_factory_settings(use_empty=True)
    m = mats()
    root = empty("Sailboat", Matrix.Identity(4))
    hull_obj = build_hull(m).build("Hull", sharp_angle=50.0)
    split_hull_paint(hull_obj, m)
    hull_obj.parent = root
    for builder, name in ((build_rails_and_deck(m), "DeckAndRails"), (build_cockpit(m), "Cockpit"),
                          (build_hardware(m), "Hardware"), (build_rig(m), "Rig"),
                          (build_fenders(m), "Fenders")):
        obj = builder.build(name)
        obj.parent = root
    for name_obj in build_name(m):
        name_obj.parent = root
    boom = empty("Boom", translation(GOOSENECK), parent=root)
    build_boom(m, boom)
    jib = empty("Jib", forestay_frame(), parent=root)
    build_jib(m, jib)
    rudder = empty("Rudder", translation(RUDDER_PIVOT), parent=root)
    tiller_end = build_rudder(m, rudder)
    extension = empty("TillerExtension", translation(RUDDER_PIVOT + tiller_end), parent=root)
    build_tiller_extension(m, extension)
    board = empty("Centerboard", translation(CENTERBOARD_PIN), parent=root)
    build_centerboard(m, board)
    vane = empty("Windvane", translation((0, MAST_TOP_Y, MAST_Z)), parent=root)
    build_vane(m, vane)
    empty("Traveler", translation((0, smooth_table(SHEER, t_of_z(-3.32)) + .06, -3.32)), parent=root)
    for side, label in ((1.0, "Port"), (-1.0, "Starboard")):
        t = t_of_z(-.45)
        x = side * (smooth_table(HALF_BEAM, t) - SHELL - SIDE_DECK * .45)
        empty("JibFairlead" + label, translation((x, smooth_table(SHEER, t) + .03, -.45)), parent=root)
    bpy.context.view_layer.update()

    OUT.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    for obj in bpy.context.scene.objects:
        obj.select_set(True)
    bpy.ops.export_scene.gltf(filepath=str(OUT), use_selection=True, export_animations=False,
                              export_yup=True, export_apply=True, export_image_format="JPEG",
                              export_jpeg_quality=88)
    tris = 0
    for o in bpy.context.scene.objects:
        if o.type == "MESH":
            o.data.calc_loop_triangles()
            tris += len(o.data.loop_triangles)
    print(f"SAILBOAT_EXPORT {OUT} triangles={tris}")

    if render_path:
        render_preview(render_path)
    return 0


def render_preview(path):
    scene = bpy.context.scene
    world = bpy.data.worlds.new("PreviewSky")
    world.use_nodes = True
    background = next(n for n in world.node_tree.nodes if n.type == "BACKGROUND")
    background.inputs["Color"].default_value = (.55, .68, .82, 1)
    background.inputs["Strength"].default_value = .8
    scene.world = world
    sun_data = bpy.data.lights.new("Sun", "SUN")
    sun_data.energy = 3.5
    sun = bpy.data.objects.new("Sun", sun_data)
    sun.rotation_euler = (math.radians(50), 0, math.radians(35))
    scene.collection.objects.link(sun)
    sea = bpy.data.meshes.new("PreviewSea")
    sea.from_pydata([(-30, -30, WATERLINE), (30, -30, WATERLINE), (30, 30, WATERLINE), (-30, 30, WATERLINE)], [], [(0, 1, 2, 3)])
    sea_obj = bpy.data.objects.new("PreviewSea", sea)
    sea_mat = material("PreviewWater", (.06, .16, .2), .15)
    sea_mat.blend_method = "BLEND" if hasattr(sea_mat, "blend_method") else None
    sea.materials.append(sea_mat)
    scene.collection.objects.link(sea_obj)
    cam_data = bpy.data.cameras.new("Cam")
    cam_data.lens = 32
    cam = bpy.data.objects.new("Cam", cam_data)
    scene.collection.objects.link(cam)
    scene.camera = cam
    scene.render.engine = "BLENDER_EEVEE_NEXT"
    scene.render.resolution_x = 1280
    scene.render.resolution_y = 720
    shots = [((9.5, 7.5, 3.2), (0, 4.0, .4)), ((-4.5, 7.5, -4.0), (0, .6, -.8)), ((2.4, 1.6, -8.0), (0, .7, -2.5)),
             ((0.0, -3.0, 2.0), (0, .2, 0.0))]
    base = Path(path)
    for i, (eye, target) in enumerate(shots):
        cam.location = C(eye)
        direction = C(target) - C(eye)
        cam.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
        scene.render.filepath = str(base.with_name(base.stem + f"_{i}" + base.suffix))
        bpy.ops.render.render(write_still=True)
        print("RENDERED", scene.render.filepath)


if __name__ == "__main__":
    raise SystemExit(main())
