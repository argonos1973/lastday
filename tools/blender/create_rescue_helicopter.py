"""Author the Pines utility helicopter. Run in Blender 4.2 with --background
--factory-startup --python tools/blender/create_rescue_helicopter.py [-- --preview --blend].
All dimensions use Godot metres, nose -Z, Y up. Export in a single pass so the
rotors and seat marker are siblings with unrotated, correctly located origins.
"""

import math
import random
import sys
from itertools import pairwise
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix
from mathutils import Vector as V

ROOT = Path(__file__).resolve().parents[2]
ASSET = ROOT / "assets/models/props/rescue_helicopter.glb"
PREVIEW = ROOT / "build/tmp/helicopter"
MAIN = V((0, 3.40, 0))
TAIL = V((0.36, 2.28, 7.30))
PILOT = V((0.43, 1.10, -1.10))
X, Y, Z = V((1, 0, 0)), V((0, 1, 0)), V((0, 0, 1))
pi, cos, sin = math.pi, math.cos, math.sin
rng = random.Random(391)
bpy.ops.wm.read_factory_settings(use_empty=True)

# Pigments share a vertex-coloured finish. One surface per finish instead of
# one draw per rivet, sign, paint stripe or gauge.
BONE = "ded9c6"
WHITE = "fff6df"
GREY = "919592"
ORANGE = "df4820"
YELLOW = "f7b836"
BLACK = "202529"
DARK = "10171b"
GASKET = "2a3031"
NAVY = "293e46"
ALU = "aeb2aa"
STEEL = "696f71"
BRASS = "ab8348"
CLOTH = "544f42"
GLASS = "608f9b"
FINISH = {
    "Enamel": (0.39, 0.13),
    "Alloy": (0.32, 0.74),
    "Matte": (0.72, 0.03),
    "Acrylic": (0.13, 0.06),
}
mats = {}
for key, (rough, metal) in FINISH.items():
    material = bpy.data.materials.new("Pines_" + key)
    material.use_nodes = True
    nodes = material.node_tree.nodes
    shader = nodes["Principled BSDF"]
    vc = nodes.new("ShaderNodeVertexColor")
    vc.layer_name = "Paint"
    material.node_tree.links.new(vc.outputs["Color"], shader.inputs["Base Color"])
    shader.inputs["Metallic"].default_value = metal
    shader.inputs["Roughness"].default_value = rough
    if key == "Acrylic":
        shader.inputs["Alpha"].default_value = 0.30
        material.surface_render_method = "BLENDED"
        material.show_transparent_back = False
    mats[key] = material


def color(code):
    return tuple(((n / 255.0 + 0.055) / 1.055) ** 2.4 for n in bytes.fromhex(code))


def blender(p):
    return p.x, -p.z, p.y


class Part:
    def __init__(self, name, centre=(0, 0, 0)):
        self.name = name
        self.centre = V(centre)
        self.verts, self.faces, self.data = [], [], []

    def ids(self, verts):
        start = len(self.verts)
        self.verts.extend(V(p) for p in verts)
        return list(range(start, len(self.verts)))

    def face(self, ids, pigment, finish="Enamel", smooth=False, flip=False):
        self.faces.append(ids[::-1] if flip else ids)
        self.data.append((color(pigment), finish, smooth))

    def polygon(self, verts, *args, **kwargs):
        self.face(self.ids(verts), *args, **kwargs)

    def mesh(self):
        mesh = bpy.data.meshes.new(self.name + "Mesh")
        mesh.from_pydata([blender(p - self.centre) for p in self.verts], [], self.faces)
        palette = [k for k in mats if any(it[1] == k for it in self.data)]
        for k in palette:
            mesh.materials.append(mats[k])
        paint = mesh.color_attributes.new(name="Paint", type="BYTE_COLOR", domain="CORNER")
        for face, (rgb, key, smooth) in zip(mesh.polygons, self.data):
            face.material_index = palette.index(key)
            face.use_smooth = smooth
            for i in face.loop_indices:
                p = self.verts[mesh.loops[i].vertex_index]
                tone = 1.0
                if key == "Enamel":
                    tone += 0.025 * sin(16 * p.z + p.y) + 0.022 * cos(p.x * 11 + p.y * 7 - p.z * 4)
                    tone *= max(0.68, min(1.0, 0.52 + 0.38 * p.y))
                paint.data[i].color = tuple(v * tone for v in rgb) + (1.0,)
        mesh.update()
        obj = bpy.data.objects.new(self.name, mesh)
        obj.location = blender(self.centre)
        bpy.context.scene.collection.objects.link(obj)
        return obj


body = Part("Airframe")
main = Part("MainRotor", MAIN)
tail = Part("TailRotor", TAIL)


def tube(points, radius, pigment, finish="Alloy", n=8, part=body, caps=True):
    points = list(map(V, points))
    if isinstance(radius, (int, float)):
        radius = [radius] * len(points)
    side = prev = None
    for i, (p, r) in enumerate(zip(points, radius)):
        axis = (points[min(i + 1, len(points) - 1)] - points[max(i - 1, 0)]).normalized()
        if side is None:
            side = axis.orthogonal().normalized()
        normal = axis.cross(side).normalized()
        side = normal.cross(axis)
        ring = part.ids([p + (side * cos(2 * pi * j / n) + normal * sin(2 * pi * j / n)) * r for j in range(n)])
        if i:
            for j in range(n):
                part.face([prev[j - 1], prev[j], ring[j], ring[j - 1]], pigment, finish, True)
        elif caps:
            part.face(ring[::-1], pigment, finish)
        prev = ring
    if caps:
        part.face(prev, pigment, finish)


def box(center, size, pigment, finish="Matte", rot=None, part=body, bevel=0):
    if rot is None:
        rot = Matrix.Identity(3)
    a, b, c = size
    if bevel:
        bm = bmesh.new()
        bmesh.ops.create_cube(bm, size=1)
        bmesh.ops.scale(bm, vec=V(size), verts=bm.verts[:])
        bmesh.ops.bevel(bm, geom=bm.edges[:], offset=bevel, segments=2, profile=0.5)
        bm.verts.index_update()
        ids = part.ids([V(center) + rot @ v.co for v in bm.verts])
        for f in bm.faces:
            part.face([ids[v.index] for v in f.verts], pigment, finish)
        bm.free()
        return
    ids = part.ids(
        [
            V(center) + rot @ V((a * x / 2, b * y / 2, c * z / 2))
            for z in (-1, 1)
            for x, y in ((-1, -1), (1, -1), (1, 1), (-1, 1))
        ]
    )
    part.face(ids[:4][::-1], pigment, finish)
    part.face(ids[4:], pigment, finish)
    for j in range(4):
        k = (j + 1) % 4
        part.face([ids[j], ids[k], ids[k + 4], ids[j + 4]], pigment, finish)


def pod(center, size, pigment, finish="Enamel", n=12, steps=7, part=body):
    prev = None
    for i in range(steps + 1):
        a = pi * (0.004 + 0.992 * i / steps)
        ring = part.ids(
            [
                V(center)
                + V(
                    (
                        sin(a) * cos(j * 2 * pi / n) * size[0],
                        cos(a) * size[1],
                        sin(a) * sin(j * 2 * pi / n) * size[2],
                    )
                )
                for j in range(n)
            ]
        )
        if i:
            for j in range(n):
                part.face([prev[j - 1], prev[j], ring[j], ring[j - 1]], pigment, finish, True)
        else:
            part.face(ring[::-1], pigment, finish)
        prev = ring
    part.face(prev, pigment, finish)


def label(text, mapper, pigment, flip=False):
    """Project triangulated Blender lettering onto curved sheet metal."""
    data = bpy.data.curves.new("Stencil", "FONT")
    data.body = text
    data.resolution_u = 3
    data.align_x = "CENTER"
    data.align_y = "CENTER"
    tmp = bpy.data.objects.new("Stencil", data)
    bpy.context.scene.collection.objects.link(tmp)
    bpy.context.view_layer.update()
    obj = tmp.evaluated_get(bpy.context.evaluated_depsgraph_get())
    mesh = obj.to_mesh()

    def paint(points):
        # Short chords keep narrow letter strokes on the tapered tail.
        if max(p.y for p in points) - min(p.y for p in points) > 0.19:
            a, b, c = points
            ab, bc, ca = (a + b) / 2, (b + c) / 2, (c + a) / 2
            for triangle in ((a, ab, ca), (ab, b, bc), (ca, bc, c), (ab, bc, ca)):
                paint(triangle)
        else:
            body.polygon([mapper(p.x, p.y) for p in points], pigment, flip=flip)

    for tri in mesh.loop_triangles:
        paint([mesh.vertices[i].co for i in tri.vertices])
    obj.to_mesh_clear()
    bpy.data.objects.remove(tmp, do_unlink=True)
    bpy.data.curves.remove(data)


# Each station gives the width, keel, glazing sill/crown and roof height.
sections = [
    (-3.15, 0.10, 1.08, 1.22, 1.26, 1.29),
    (-3.09, 0.36, 0.91, 1.22, 1.31, 1.38),
    (-2.96, 0.57, 0.79, 1.22, 1.37, 1.54),
    (-2.80, 0.70, 0.70, 1.24, 1.50, 1.74),
    (-2.56, 0.82, 0.62, 1.26, 1.69, 1.98),
    (-2.30, 0.92, 0.565, 1.28, 1.90, 2.185),
    (-2.03, 0.984, 0.53, 1.30, 2.06, 2.33),
    (-1.84, 1.008, 0.52, 1.30, 2.135, 2.39),
    (-1.73, 1.019, 0.514, 1.30, 2.16, 2.416),
    (-1.54, 1.036, 0.51, 1.30, 2.18, 2.44),
    (-1.10, 1.045, 0.51, 1.30, 2.18, 2.45),
    (-0.61, 1.045, 0.51, 1.30, 2.18, 2.45),
    (-0.48, 1.045, 0.51, 1.30, 2.18, 2.45),
    (-0.36, 1.045, 0.51, 1.30, 2.18, 2.45),
    (0.16, 1.045, 0.51, 1.30, 2.18, 2.45),
    (0.67, 1.035, 0.52, 1.30, 2.17, 2.44),
    (0.79, 1.025, 0.54, 1.30, 2.16, 2.43),
    (0.90, 1.01, 0.57, 1.30, 2.15, 2.42),
    (1.24, 0.947, 0.684, 1.31, 2.14, 2.41),
    (1.48, 0.852, 0.81, 1.34, 2.115, 2.37),
    (1.64, 0.77, 0.897, 1.39, 2.105, 2.35),
    (1.96, 0.61, 1.105, 1.48, 2.10, 2.295),
    (2.34, 0.436, 1.345, 1.58, 2.095, 2.25),
    (2.62, 0.31, 1.55, 1.68, 2.12, 2.2),
]


def station(z):
    for a, b in pairwise(sections):
        if z <= b[0]:
            f = (z - a[0]) / (b[0] - a[0])
            return [x + (y - x) * f for x, y in zip(a[1:], b[1:])]
    return sections[-1][1:]


def skin(s, z, u, lift=0.0):
    w, b, l, h, r = station(z)
    w += lift
    rim = [
        (0, b),
        (0.44, b),
        (0.71, b + 0.045 * (l - b)),
        (0.865, b + 0.17 * (l - b)),
        (0.943, b + 0.39 * (l - b)),
        (0.979, b + 0.52 * (l - b)),
        (0.99, b + 0.61 * (l - b)),
        (0.998, b + 0.76 * (l - b)),
        (1, l),
        (0.994, l + 0.50 * (h - l)),
        (0.943, h),
        (0.90, h + 0.32 * (r - h)),
        (0.825, h + 0.61 * (r - h)),
        (0.69, h + 0.86 * (r - h)),
        (0.50, h + 0.968 * (r - h)),
        (0.28, r),
        (0.07, r),
        (0, r),
    ]
    i = min(16, int(u))
    x, y = rim[i]
    dx, dy = rim[i + 1]
    return V((s * w * (x + (dx - x) * (u - i)), y + (dy - y) * (u - i), z))


def cabin_skin(s):
    rows = []
    for z, *_ in sections:
        row = body.ids([skin(s, z, u) for u in range(18)])
        rows.append(row)
        if len(rows) == 1:
            continue
        prev = rows[-2]
        for u in range(17):
            paint = BONE
            if u < 4:
                paint = NAVY
            elif u < 6:
                paint = ORANGE
            elif u == 6:
                paint = NAVY
            if (z <= -1.84 and 8 <= u <= 16) or (z <= -2.30 and 2 <= u <= 4):
                paint = ORANGE
            if 1.64 < z <= 1.96:
                paint = ORANGE
            windshield = -3.09 < z <= -1.84 and 8 <= u < 16
            chin = -2.96 < z <= -2.30 and 3 <= u < 5
            door = (-1.73 < z <= -0.61 or -0.36 < z <= 0.67 or 0.9 < z <= 1.48) and 8 <= u < 10
            if windshield or chin or door:
                paint = GLASS
            body.face(
                [prev[u], prev[u + 1], row[u + 1], row[u]],
                paint,
                "Acrylic" if paint == GLASS else "Enamel",
                True,
                flip=s < 0,
            )
    for end, flip in [(rows[0], s > 0), (rows[-1], s < 0)]:
        body.face(end, ORANGE, flip=flip)

    def rim(z, a, b):
        return [skin(s, z, u) for u in range(a, b + 1)]

    def seam(z1, z2, u):
        return [skin(s, z, u) for z, *_ in sections if z1 <= z <= z2]

    for z1, z2, a, b in [
        (-3.09, -1.84, 8, 16),
        (-2.96, -2.30, 3, 5),
        (-1.73, -0.61, 8, 10),
        (-0.36, 0.67, 8, 10),
        (0.9, 1.48, 8, 10),
    ]:
        tube(
            seam(z1, z2, a) + rim(z2, a, b)[1:] + seam(z1, z2, b)[::-1][1:] + rim(z1, a, b)[::-1][1:],
            0.024,
            GASKET,
            "Matte",
            6,
        )
    for start, end in [(-1.84, -0.48), (-0.48, 0.79)]:
        tube(
            seam(start, end, 3)
            + rim(end, 3, 11)[1:]
            + seam(start, end, 11)[::-1][1:]
            + rim(start, 3, 11)[::-1][1:],
            0.009,
            NAVY,
            "Matte",
            5,
        )
        z = end - 0.105
        p = skin(s, z, 7.63, 0.016)
        tube([p, p + s * 0.042 * X, p + s * 0.042 * X - 0.145 * Z, p - 0.145 * Z], 0.016, BLACK, "Matte")
        tube([p + Y * 0.037, p + Y * 0.037 + s * 0.009 * X], 0.016, STEEL)
    # Rails, rubber skirting and weathering at seams.
    tube(seam(-0.48, 1.48, 11), 0.017, STEEL, n=6)
    tube(seam(-1.73, 1.48, 3), 0.015, GASKET, n=6)
    for z in [-1.84, -0.48, 0.79, 1.64, 1.96]:
        for u in [4.1, 5, 6.35, 7, 8, 9, 10, 10.8]:
            p = skin(s, z + 0.018, u, 0.003)
            tube([p, p + s * 0.004 * X], 0.012, STEEL, n=5)
    for _ in range(140):
        z = rng.uniform(-1.73, 0.79)
        u = rng.choice([4.1, 5.08, 5.15, 6.92, 7.7]) + rng.uniform(-0.09, 0.09)
        l = rng.uniform(0.012, 0.065)
        body.polygon(
            [skin(s, z, u, 0.003), skin(s, z, u + 0.035, 0.003), skin(s, z + l, u + 0.007, 0.003)],
            rng.choice([STEEL, GREY, "b7aa92"]),
            flip=s < 0,
        )
    # Project letters on the constant-height belt above the dark stripe.
    label("RESCATE", lambda x, y: skin(s, -1.26 - s * x * 0.192, 7.4 + y * 0.855, 0.006), NAVY, s < 0)
    roundel = skin(s, 0.18, 7.31, 0.013)
    tube([roundel, roundel + s * 0.019 * X], 0.125, ORANGE, "Enamel", 24)
    box(roundel + s * 0.023 * X, (0.012, 0.035, 0.16), WHITE)
    box(roundel + s * 0.027 * X, (0.012, 0.16, 0.035), WHITE)
    # Pair of articulated windshield wipers.
    a = skin(s, -3.09, 12)
    b = skin(s, -2.56, 14)
    c = skin(s, -2.03, 13)
    for d in (a, b, c):
        d.z -= 0.023
    tube([a, b, c], 0.013, BLACK, "Matte", 6)
    tube([b, c], 0.021, GASKET, "Matte", 6)


def flight_deck(s):
    # Canted repeaters are readable over the glare shield from the eye point.
    # The right-hand display is driven by the local pilot in RescueHelicopter.
    p = V((s * 0.39, 1.57, -1.91))
    tilt = Matrix.Rotation(-0.54, 3, "X")
    up, face = tilt @ Y, tilt @ Z
    box(p - 0.036 * Y, (0.694, 0.074, 0.218), GASKET, bevel=0.024)
    box(p, (0.672, 0.144, 0.118), BLACK, rot=tilt, bevel=0.021)
    box(p + face * 0.059, (0.646, 0.124, 0.012), STEEL, rot=tilt)
    box(p + face * 0.066, (0.639, 0.117, 0.012), GASKET, rot=tilt)
    box(p + face * 0.073, (0.378, 0.095, 0.008), "102023", rot=tilt)
    if s < 0:
        # Avionics status bars on the navigator side.
        for i in range(12):
            for j in range(1 + (7*i % 4)):
                q = p + X * (0.028*i - 0.154) + up * (0.02*j - 0.03) + face * 0.079
                box(q, (0.022, 0.014, 0.002), "72ced1" if j < 3 else YELLOW, rot=tilt)
    for sign in (-1, 1):
        q = p + X * sign * 0.25 + face * 0.073
        tube([q, q + face * 0.009], 0.049, STEEL, n=20)
        tube([q + face * 0.009, q + face * 0.012], 0.045, DARK, "Matte", n=20)
        for i in range(11):
            a = (i - 5) * 0.45
            v = up * cos(a) + X * sin(a)
            tick = q + face * 0.013 + v * 0.037
            w = face.cross(v) * 0.0016
            h = v * (0.006 if i % 2 == 0 else 0.003)
            body.polygon([tick-w-h, tick+w-h, tick+w+h, tick-w+h], WHITE if i < 9 else ORANGE, "Matte", flip=True)
        needle = q + face * 0.015
        tube([needle, needle + up * 0.024 + X * sign * 0.021], 0.002, YELLOW, "Matte", n=5)
        tube([needle, needle + face * 0.004], 0.006, STEEL)


def interior():
    box((0, 0.695, -0.505), (1.44, 0.11, 3.19), NAVY, bevel=0.04)
    box((0, 1.52, 1.263), (1.38, 1.398, 0.1), BLACK, bevel=0.04)
    box((0, 2.337, -0.284), (1.254, 0.064, 2.674), CLOTH, bevel=0.026)
    for s in (-1, 1):
        for z in (-1.10, 0.44):
            # Tubular seat frame, leather padding and headrest.
            p = V((s * 0.43, 1.10, z))
            tube([p - Y * 0.38, p - Y * 0.07], 0.092, STEEL)
            box(p - Y * 0.081, (0.49, 0.117, 0.5), GASKET, bevel=0.049)
            box(p - Y * 0.043, (0.47, 0.086, 0.47), CLOTH, bevel=0.042)
            box(
                p + Z * 0.267 + Y * 0.326,
                (0.49, 0.708, 0.127),
                GASKET,
                rot=Matrix.Rotation(0.1, 3, "X"),
                bevel=0.06,
            )
            box(
                p + Z * 0.23 + Y * 0.334,
                (0.413, 0.612, 0.11),
                CLOTH,
                rot=Matrix.Rotation(0.1, 3, "X"),
                bevel=0.045,
            )
            box(p + Z * 0.292 + Y * 0.753, (0.31, 0.172, 0.137), CLOTH, bevel=0.06)
            for x in (-0.175, 0.175):
                tube(
                    [
                        p + X * x + Z * 0.217 + Y * 0.104,
                        p + X * x + Z * 0.19 + Y * 0.638,
                        p + X * x + Z * 0.278 + Y * 0.661,
                    ],
                    0.021,
                    BLACK,
                    "Matte",
                )
        # Raised coaming, flight instruments and switches.
        flight_deck(s)
        p = V((s * 0.39, 1.315, -1.96))
        box(p, (0.763, 0.358, 0.30), GASKET, bevel=0.043)
        box(p + 0.19 * Y, (0.792, 0.049, 0.4), BLACK, bevel=0.018)
        tube([p - 0.10 * Y, p - 0.166 * Y, p - 0.584 * Y], [0.148, 0.111, 0.089], GASKET, "Matte")
        for x in (-0.229, -0.064):
            for y in (-0.073, 0.078):
                center = p + x * X + y * Y + 0.15 * Z
                tube([center, center + 0.011 * Z], 0.067, GREY, n=14)
                tube([center + 0.011 * Z, center + 0.019 * Z], 0.060, DARK, n=14)
                tube([center + 0.022 * Z, center + 0.022 * Z + Y * 0.036 + X * x * 0.12], 0.005, WHITE, n=5)
        box(p + 0.19 * X + 0.163 * Z, (0.252, 0.228, 0.044), DARK)
        box(p + 0.19 * X + 0.187 * Z, (0.22, 0.171, 0.01), "276064")
        for k in range(3):
            box(p + 0.193 * X + 0.195 * Z + (0.044 - 0.04 * k) * Y, (0.132 - 0.03 * k, 0.006, 0.005), "91c4c6")
        for x in (-0.14, 0.14):
            box((0.43 * s + x, 0.826, -1.89), (0.133, 0.026, 0.172), GASKET, rot=Matrix.Rotation(-0.34, 3, "X"))
        # A bent cyclic rising between the pilot's knees. Match rider_pose().
        x = 0.43 * s
        tube([(x, 0.72, -1.53), (x, 0.956, -1.51), (x, 1.32, -1.56), (x, 1.434, -1.56)], 0.018, STEEL)
        tube([(x, 1.411, -1.56), (x, 1.54, -1.56)], 0.026, BLACK, "Matte")
        box((x, 1.562, -1.565), (0.078, 0.066, 0.077), GASKET, bevel=0.014)
        tube([(x, 1.595, -1.565), (x, 1.602, -1.565)], 0.014, ORANGE, "Matte")
    box((0, 0.96, -1.668), (0.242, 0.47, 0.806), BLACK)
    for k in range(8):
        box((0, 1.196, -1.746 + k * 0.057), (0.186, 0.012, 0.021), STEEL)


def landing_gear(s):
    # Both ground runners are tangent to y=0.
    x = 1.12 * s
    tube(
        [
            (x, 0.278, -2.04),
            (x, 0.181, -1.945),
            (x, 0.101, -1.82),
            (x, 0.061, -1.68),
            (x, 0.055, -1.45),
            (x, 0.055, 1.68),
            (x, 0.064, 1.84),
        ],
        0.055,
        GASKET,
    )
    for z in (-1.268, 0.938):
        tube(
            [
                (x, 0.07, z),
                (0.983 * s, 0.34, z),
                (0.845 * s, 0.548, z),
                (0.695 * s, 0.696, z),
                (0.60 * s, 0.752, z),
            ],
            0.064,
            NAVY,
            "Enamel",
            12,
        )
        tube([(x, 0.06, z - 0.115), (x, 0.06, z + 0.115)], 0.06, STEEL)
        box((x, 0.122, z), (0.108, 0.076, 0.133), STEEL, "Alloy")
        tube([(0.972 * s, 0.347, z), (1.274 * s, 0.355, z)], 0.032, STEEL)
    tube([(1.27 * s, 0.355, -1.44), (1.27 * s, 0.355, 1.12)], 0.04, GASKET)
    for z in [-1.23, -0.52, 0.47, 0.914]:
        box((1.27 * s, 0.39, z), (0.104, 0.022, 0.315), STEEL, "Alloy")
    # Wire skid end, belly floodlight and radio aerial.
    tube([(x, 0.278, -2.04), (x, 0.291, -2.054)], 0.047, ALU)
    pod((0.484 * s, 0.503, -1.985), (0.133, 0.12, 0.199), NAVY)
    tube([(0.484 * s, 0.485, -2.08), (0.484 * s, 0.485, -2.176)], 0.09, STEEL)
    tube([(0.484 * s, 0.485, -2.176), (0.484 * s, 0.485, -2.18)], 0.073, WHITE, "Enamel")


def engine():
    # Keep the engine cowling above the rear passengers' heads.
    pod((0, 2.546, 0.799), (0.686, 0.350, 1.428), BONE, n=28, steps=12)
    pod((0, 2.632, 0.072), (0.506, 0.393, 0.903), GREY, n=20)
    # Twin intakes with inset slats, sheet-metal cowls and exhaust lips.
    for s in (-1, 1):
        x = 0.426 * s
        pod((x, 2.544, 0.776), (0.369, 0.347, 1.323), ORANGE, n=18, steps=9)
        tube([(x, 2.596, -0.265), (x, 2.603, -0.604)], [0.25, 0.214], NAVY, "Enamel", 20)
        tube([(x, 2.603, -0.604), (x, 2.603, -0.631)], 0.206, STEEL, n=20)
        tube([(x, 2.603, -0.631), (x, 2.603, -0.638)], 0.184, DARK, "Matte", 20)
        for k in range(-4, 5):
            box(
                (x + k * 0.037, 2.603, -0.643),
                (0.012, 2 * math.sqrt(0.18**2 - (k * 0.037) ** 2), 0.013),
                STEEL,
                "Alloy",
            )
        # Screened cooling louvres.
        for i in range(8):
            z = 0.545 + i * 0.075
            tube([(0.772 * s, 2.482, z), (0.808 * s, 2.625, z + 0.02)], 0.022, GASKET, "Matte", 6)
        start = V((x, 2.541, 1.623))
        end = V((x + 0.094 * s, 2.61, 2.209))
        tube([start, end], [0.236, 0.161], STEEL, n=20, caps=False)
        tube([end - (end - start) * 0.20, end], [0.17, 0.169], ALU, n=20, caps=False)
        tube([end, end - (end - start) * 0.45], [0.153, 0.183], DARK, "Matte", 20)
        # Side service hatch and breather vents.
        for j in range(4):
            z = 1.50 + j * 0.044
            tube([skin(s, z, 8.52, 0.003), skin(s, z, 9.295, 0.003)], 0.012, BLACK, "Matte", 6)
        a = skin(s, 1.165, 7.165)
        tube([a, a + 0.05 * s * X], 0.074, STEEL, n=14)
        tube([a + 0.047 * s * X, a + 0.058 * s * X], 0.054, DARK, "Matte", 14)
    tube([(0, 0.58, 0.9), (0, 0.247, 1.112)], [0.023, 0.008], BLACK)
    tube([(0, 2.396, -1.28), (0, 2.911, -1.106)], [0.023, 0.006], BLACK)


def boom():
    def at(z):
        return V((0, 1.838 + (z - 2.23) * 0.082, z))

    def rad(z):
        return 0.406 - (z - 2.23) * 0.057

    marks = [
        (2.23, BONE),
        (3.04, ORANGE),
        (3.24, BONE),
        (3.335, NAVY),
        (3.39, BONE),
        (5.175, NAVY),
        (5.262, ORANGE),
        (6.342, BONE),
        (6.467, ORANGE),
        (7.276, ORANGE),
        (7.459, None),
    ]
    for (a, paint), (b, _) in pairwise(marks):
        tube([at(a), at(b)], [rad(a), rad(b)], paint, "Enamel", 24, caps=False)
    for z in [2.78, 3.28, 5.222, 6.508, 7.17]:
        tube([at(z), at(z + 0.028)], rad(z) + 0.006, STEEL, n=24, caps=False)
    tube([at(2.6) + Y * rad(2.6), at(7.33) + Y * rad(7.33)], [0.076, 0.042], NAVY, "Enamel")
    for s in (-1, 1):

        def place_letter(x, y, s=s):
            z = 4.256 - s * x * 0.336
            r = rad(z)
            y *= 0.336
            return at(z) + X * (s * (math.sqrt(max(0.0002, r * r - y * y)) + 0.009)) + Y * y

        label("EC-P71", place_letter, BLACK, flip=s < 0)
        # Stabilizer with tip fairings and different port/starboard lights.
        for d, e, paint in [(0, 1.035, BONE), (1.035, 1.33, ORANGE)]:
            v = []
            for x in (d, e):
                w = 0.428 - 0.101 * x
                center = at(5.83 + 0.185 * x) + X * s * x - Y * 0.045
                v.append(
                    body.ids(
                        [
                            center - Z * w,
                            center + Y * 0.069 - Z * w * 0.26,
                            center + Z * w,
                            center - Y * 0.025 - Z * w * 0.514,
                        ]
                    )
                )
            for j in range(4):
                body.face([v[0][j - 1], v[0][j], v[1][j], v[1][j - 1]], paint, flip=s < 0)
            body.face(v[1], paint, flip=s < 0)
        pod((s * 1.337, 2.096, 6.04), (0.073, 0.092, 0.344), NAVY)
        pod((s * 1.377, 2.124, 5.842), (0.04, 0.053, 0.106), "ad2020" if s < 0 else "279555")
    # Swept fin foot, broad root and high-visibility band.
    levels = [
        (1.48, 7.31, 7.54, NAVY),
        (1.677, 7.109, 7.51, ORANGE),
        (2.18, 6.658, 7.443, ORANGE),
        (2.583, 6.91, 7.54, BONE),
        (2.68, 6.958, 7.566, ORANGE),
        (3.115, 7.224, 7.729, NAVY),
        (3.234, 7.303, 7.766, BONE),
        (3.29, 7.356, 7.767, WHITE),
    ]
    prev = prevpaint = None
    for y, a, b, paint in levels:
        ids = body.ids([(0, y, a), (0.075, y, a + 0.12), (0.026, y, b), (-0.026, y, b), (-0.075, y, a + 0.12)])
        if prev is not None:
            for j in range(5):
                body.face([prev[j - 1], ids[j - 1], ids[j], prev[j]], prevpaint)
        else:
            body.face(ids, paint)
        prev, prevpaint = ids, paint
    body.face(ids[::-1], paint)
    pod((0, 3.315, 7.483), (0.043, 0.062, 0.07), "bd2b1d")
    pod((0, 2.264, 7.425), (0.114, 0.112, 0.11), ORANGE)
    tube([(0, 2.28, 7.30), TAIL], [0.177, 0.075], NAVY, "Enamel", 14)
    tube([(0, 1.49, 7.34), (0, 1.063, 7.896), (0, 1.44, 7.522)], 0.021, STEEL)


def transmission():
    for a, b, r, c in [
        (2.88, 3.039, 0.266, GASKET),
        (3.039, 3.102, 0.193, STEEL),
        (3.102, 3.184, 0.265, NAVY),
        (3.184, 3.221, 0.188, ALU),
        (3.221, 3.354, 0.104, STEEL),
    ]:
        tube([(0, a, 0), (0, b, 0)], r, c, n=18)
    for y, r, tint in [(0, 0.228, STEEL), (0.081, 0.163, ALU), (0.119, 0.087, ORANGE)]:
        tube([MAIN + (y - 0.078) * Y, MAIN + y * Y], r, tint, n=16, part=main)
    for i in range(4):
        blade = Matrix.Rotation(0.252 + i * pi / 2, 3, "Y")

        def pt(x, y, z, blade=blade):
            return MAIN + blade @ V((x, y, z))

        tube([pt(0.09, 0, 0), pt(0.672, 0, 0)], [0.095, 0.055], STEEL, n=10, part=main)
        for x, r, col in [(0.311, 0.084, ALU), (0.403, 0.084, DARK), (0.504, 0.079, ALU)]:
            tube([pt(x, 0, 0), pt(x + 0.072, 0, 0)], r, col, n=10, part=main)
        tube([pt(0.153, -0.256, 0.089), pt(0.458, -0.015, 0.128)], 0.021, ALU, part=main)
        tube([pt(0.481, 0, 0), pt(0.458, -0.015, 0.142)], 0.022, STEEL, part=main)
        prev = lastpaint = None
        for x, w, y, z, paint in [
            (0.56, 0.055, 0.00, 0, STEEL),
            (0.712, 0.141, 0.00, 0, BLACK),
            (1.15, 0.152, 0.013, 0, BLACK),
            (4.62, 0.135, 0.076, 0.018, BONE),
            (4.72, 0.134, 0.078, 0.018, BLACK),
            (5.026, 0.127, 0.080, 0.027, YELLOW),
            (5.28, 0.116, 0.078, 0.049, YELLOW),
            (5.346, 0.077, 0.075, 0.086, None),
        ]:
            ids = main.ids(
                [
                    pt(x, y, z - w),
                    pt(x, y + 0.027, z - 0.43 * w),
                    pt(x, y + 0.017, z + w),
                    pt(x, y - 0.013, z + w),
                    pt(x, y - 0.018, z - 0.62 * w),
                ]
            )
            if prev:
                for j in range(5):
                    main.face([prev[j - 1], prev[j], ids[j], ids[j - 1]], ALU if j == 1 else lastpaint)
            else:
                main.face(ids[::-1], STEEL)
            prev, lastpaint = ids, paint
        main.face(ids, YELLOW)
    tube([TAIL - 0.072 * X, TAIL + 0.073 * X], 0.074, ALU, n=14, part=tail)
    for i in range(2):
        rot = Matrix.Rotation(0.635 + i * pi, 3, "X")
        for a, b, c in [
            (0, 0.165, STEEL),
            (0.165, 0.615, BLACK),
            (0.615, 0.704, WHITE),
            (0.704, 0.802, ORANGE),
            (0.802, 0.866, WHITE),
        ]:
            p = TAIL + rot @ V((0, (a + b) * 0.5, 0))
            box(p, (0.037, b - a, 0.124), c, "Enamel", rot, tail)
        tube([TAIL + rot @ V((0.081, 0.059, 0)), TAIL + rot @ V((0, 0.235, 0.05))], 0.012, STEEL, n=6, part=tail)


def build():
    for s in (-1, 1):
        cabin_skin(s)
        landing_gear(s)
    interior()
    tube([(0.145, 0.805, -0.962), (0.145, 1.128, -1.249)], 0.022, STEEL)
    tube([(0.145, 1.117, -1.242), (0.145, 1.281, -1.419)], 0.029, GASKET, "Matte")
    engine()
    boom()
    transmission()
    for part in (body, main, tail):
        part.mesh()
    seat = bpy.data.objects.new("PilotSeat", None)
    seat.location = blender(PILOT)
    bpy.context.scene.collection.objects.link(seat)
    bpy.context.view_layer.update()
    bpy.ops.export_scene.gltf(
        filepath=str(ASSET), export_format="GLB", export_yup=True, export_animations=False, export_apply=True
    )
    print(
        "HELICOPTER",
        ASSET,
        ASSET.stat().st_size,
        "bytes",
        sum(len(f) - 2 for p in (body, main, tail) for f in p.faces),
        "triangles",
    )


def preview():
    PREVIEW.mkdir(exist_ok=True, parents=True)
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 6
    scene.cycles.use_denoising = True
    scene.cycles.max_bounces = 4
    scene.render.resolution_x = 1440
    scene.render.resolution_y = 900
    scene.render.resolution_percentage = 100
    scene.world = bpy.data.worlds.new("Overcast")
    scene.world.use_nodes = True
    bg = scene.world.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = (0.636, 0.761, 0.905, 1)
    bg.inputs["Strength"].default_value = 0.73
    sun = bpy.data.lights.new("Sun", "SUN")
    sun.energy = 3.25
    sun.angle = 0.15
    sunob = bpy.data.objects.new("Sun", sun)
    sunob.rotation_euler = (0.46, -0.57, 0.984)
    scene.collection.objects.link(sunob)
    bpy.ops.mesh.primitive_plane_add(size=3000, location=(0, 0, -0.0001))
    concrete = bpy.data.materials.new("Apron")
    concrete.diffuse_color = (0.174, 0.193, 0.193, 1)
    bpy.context.object.data.materials.append(concrete)
    camera = bpy.data.cameras.new("Camera")
    cam = bpy.data.objects.new("Camera", camera)
    scene.collection.objects.link(cam)
    scene.camera = cam
    for name, p, target, lens in [
        ("helicopter", (11.9, 5.23, -10.0), (0, 1.31, 0.59), 43),
        ("details", (5.6, 2.273, -5.7), (0, 1.55, -0.56), 41),
        ("flight", (-6.48, 5.56, 13.61), (0, 1.4, 1.25), 43),
    ]:
        cam.location = blender(V(p))
        cam.rotation_euler = (V(blender(V(target))) - cam.location).to_track_quat("-Z", "Y").to_euler()
        camera.lens = lens
        scene.render.filepath = str(PREVIEW / (name + ".png"))
        bpy.ops.render.render(write_still=True)


def save_editable():
    PREVIEW.mkdir(exist_ok=True, parents=True)
    for screen in bpy.data.screens:
        for area in screen.areas:
            if area.type != "VIEW_3D":
                continue
            view = area.spaces.active
            view.overlay.show_overlays = False
            view.shading.color_type = "VERTEX"
            view.region_3d.view_location = (0, -0.75, 1.65)
            view.region_3d.view_distance = 15.5
            view.region_3d.view_rotation = V((-11, -9, -4.8)).to_track_quat("-Z", "Y")
    bpy.ops.wm.save_as_mainfile(filepath=str(PREVIEW / "rescue_helicopter.blend"), compress=True)


if __name__ == "__main__":
    build()
    if "--blend" in sys.argv:
        save_editable()
    if "--preview" in sys.argv:
        preview()
