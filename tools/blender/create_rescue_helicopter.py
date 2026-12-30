"""Author the Pinos military transport. Run in Blender 4.2 with --background
--factory-startup --python tools/blender/create_rescue_helicopter.py [-- --preview --blend].
All dimensions use Godot metres, nose -Z, Y up. Moving parts have unrotated
origins at their hinges. Keep the historic filename for saved and networked games.
"""

import math
import random
import sys
from itertools import pairwise
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Matrix
from mathutils import Vector as V
from mathutils.bvhtree import BVHTree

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


def packed_image(name, rgba):
    height, width, _ = rgba.shape
    image = bpy.data.images.new(name, width=width, height=height, alpha=False)
    image.pixels.foreach_set(rgba.ravel())
    image.pack()
    return image


def field_paint():
    """Seamless, faded woodland paint. Sample it in airframe space across panel joins."""
    size = 1024
    randoms = np.random.default_rng(71)
    y, x = np.indices((size, size), dtype=np.float32) / size

    def noise(cells, rows=None):
        rows = rows or cells
        seed = randoms.uniform(-1, 1, (rows, cells)).astype(np.float32)
        u, v = x * cells, y * rows
        i, j = np.floor(u).astype(int), np.floor(v).astype(int)
        a, b = u - i, v - j
        a, b = a*a*(3-2*a), b*b*(3-2*b)
        return ((1-b) * ((1-a)*seed[j % rows, i % cells] + a*seed[j % rows, (i+1) % cells])
                + b * ((1-a)*seed[(j+1) % rows, i % cells] + a*seed[(j+1) % rows, (i+1) % cells]))

    x = x + .041*noise(6) + .007*noise(23)
    y = y + .043*noise(5) + .007*noise(27)
    field = noise(5, 7) + .41*noise(9) + .09*noise(23)
    palette = np.array([[52, 61, 52], [83, 93, 63], [118, 123, 83], [143, 130, 93], [76, 71, 57]])
    paint = palette[np.digitize(field, [-.55, -.10, .38, .77])]
    wear = 9*noise(20, 12) + 6*noise(61) + 4*noise(241, 22) + 6*randoms.normal(size=x.shape)
    rgba = np.ones((size, size, 4), dtype=np.float32)
    rgba[:, :, :3] = np.clip((paint + wear[:, :, None])/255, 0, 1)
    return packed_image("PinosWoodland", rgba)


def upholstery():
    """Seamless padded canvas, with recessed seams and a finer stitched edge."""
    size = 512
    y, x = np.indices((size, size), dtype=np.float32)
    distance = np.minimum(abs((x+y) % 128 - 64), abs((x-y) % 128 - 64))
    stitches = (distance == 3) & (x % 8 < 5)
    cloth = .97 - .18*np.exp(-distance/11) - .26*np.exp(-distance/2) + .21*stitches
    cloth += np.random.default_rng(381).normal(0, .043, cloth.shape)
    rgba = np.ones((size, size, 4), dtype=np.float32)
    rgba[:, :, :3] = np.clip(cloth[:, :, None], 0, 1)
    return packed_image("PinosCanvas", rgba)


# One surface per finish, not per rivet, strap or switch.
DRAB = "727951"
OLIVE = "434b38"
SAND = "d1cba6"
WHITE = "e9ebdc"
GREY = "888f81"
RED = "c5402c"
YELLOW = "f4b73d"
BLACK = "212628"
DARK = "101618"
GASKET = "303634"
ALU = "adb3a9"
STEEL = "707875"
CLOTH = "7b8060"
WEBBING = "a19875"
GLASS = "4c7480"
PAINT = "ffffff"
FINISH = {
    "Enamel": (0.56, 0.12),
    "Alloy": (0.42, 0.63),
    "Matte": (0.81, 0.03),
    "Acrylic": (0.15, 0.07),
    "Woodland": (0.64, 0.09),
    "Canvas": (0.95, 0.0),
}
patterns = {"Woodland": field_paint(), "Canvas": upholstery()}
mats = {}
for key, (rough, metal) in FINISH.items():
    material = bpy.data.materials.new("Pines_" + key)
    material.use_nodes = True
    nodes = material.node_tree.nodes
    shader = next(n for n in nodes if n.type == "BSDF_PRINCIPLED")
    link = material.node_tree.links.new
    source = nodes.new("ShaderNodeVertexColor")
    source.layer_name = "Paint"
    albedo = source.outputs["Color"]
    if key in patterns:
        tex = nodes.new("ShaderNodeTexImage")
        tex.image = patterns[key]
        # Blender's glTF exporter recognises a colour Mix as texture * COLOR_0.
        mix = nodes.new("ShaderNodeMix")
        mix.data_type = "RGBA"
        mix.blend_type = "MULTIPLY"
        mix.inputs[0].default_value = 1.0
        link(tex.outputs["Color"], mix.inputs[6])
        link(albedo, mix.inputs[7])
        albedo = mix.outputs[2]
    link(albedo, shader.inputs["Base Color"])
    shader.inputs["Metallic"].default_value = metal
    shader.inputs["Roughness"].default_value = rough
    if key == "Acrylic":
        shader.inputs["Alpha"].default_value = 0.23
        material.surface_render_method = "BLENDED"
        material.use_backface_culling = True
    mats[key] = material


def color(code):
    return tuple(((n / 255.0 + 0.055) / 1.055) ** 2.4 for n in bytes.fromhex(code))


def blender(p):
    return p.x, -p.z, p.y


def contact_shade(mesh, faces, finishes):
    """Bake short contact shadows into the static hull, never the glazing or rotating parts."""
    opaque = [f for f, (_, key, _) in zip(faces, finishes) if key != "Acrylic"]
    tree = BVHTree.FromPolygons([v.co for v in mesh.vertices], opaque)
    rays = [V((cos(i*2.4), sin(i*2.4), .33+i*.11)).normalized() for i in range(10)]
    shade = []
    for vertex in mesh.vertices:
        n = vertex.normal
        basis = n.to_track_quat("Z", "Y")
        start = vertex.co + n*.004
        occlusion = 0.0
        for ray in rays:
            distance = tree.ray_cast(start, basis @ ray, .21)[3]
            if distance is not None:
                occlusion += 1.0 - distance/.21
        shade.append(1.0 - .62*occlusion/len(rays))
    return shade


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
        if pigment == PAINT:
            finish = "Woodland"
        elif pigment == CLOTH:
            finish = "Canvas"
        self.data.append((color(pigment), finish, smooth))

    def polygon(self, verts, *args, **kwargs):
        self.face(self.ids(verts), *args, **kwargs)

    def mesh(self):
        mesh = bpy.data.meshes.new(self.name + "Mesh")
        mesh.from_pydata([blender(p - self.centre) for p in self.verts], [], self.faces)
        palette = [k for k in mats if any(it[1] == k for it in self.data)]
        for k in palette:
            mesh.materials.append(mats[k])
        if any(k in patterns for k in palette):
            mesh.uv_layers.new(name="Livery")
        mesh.color_attributes.new(name="Paint", type="BYTE_COLOR", domain="CORNER")
        paint = mesh.color_attributes["Paint"]
        uv = mesh.uv_layers.active
        shade = contact_shade(mesh, self.faces, self.data) if self is body else None
        for face, (rgb, key, smooth) in zip(mesh.polygons, self.data):
            face.material_index = palette.index(key)
            face.use_smooth = smooth
            if key == "Canvas":
                # Blender's Z is up; keep the quilting at the same scale on all panels.
                normal = face.normal
                plane = (0, 2) if abs(normal.z) > .7 else ((2, 1) if abs(normal.x) > .7 else (0, 1))
            for i in face.loop_indices:
                vertex = mesh.loops[i].vertex_index
                p = self.verts[vertex]
                tone = shade[vertex] if shade and key != "Acrylic" else 1.0
                if key == "Woodland":
                    uv.data[i].uv = ((p.z + .61*p.x) * .19, (p.y - .58*p.x) * .23)
                elif key == "Canvas":
                    uv.data[i].uv = (p[plane[0]]/.51, p[plane[1]]/.51)
                if key in ("Enamel", "Woodland"):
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
cyclic = Part("Cyclic", (.43, .82, -1.53))
copilot = Part("CopilotCyclic", (-.43, .82, -1.53))
collective = Part("Collective", (-.144, 1.098, -.947))
pedals = [Part(name, (.43+offset, .84, -1.89)) for name, offset in [("PedalLeft", -.14), ("PedalRight", .14)]]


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
        bmesh.ops.bevel(bm, geom=bm.edges[:], offset=bevel, segments=2 if bevel > .02 else 1, profile=0.5)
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
    (-3.15, 0.29, 0.92, 1.22, 1.26, 1.31),
    (-3.09, 0.49, 0.76, 1.22, 1.31, 1.40),
    (-2.96, 0.66, 0.68, 1.22, 1.42, 1.54),
    (-2.80, 0.76, 0.62, 1.24, 1.56, 1.74),
    (-2.56, 0.87, 0.58, 1.26, 1.79, 2.02),
    (-2.30, 0.957, 0.54, 1.28, 1.98, 2.23),
    (-2.03, 0.995, 0.52, 1.30, 2.09, 2.35),
    (-1.84, 1.008, 0.52, 1.30, 2.135, 2.39),
    (-1.73, 1.019, 0.514, 1.30, 2.16, 2.45),
    (-1.54, 1.036, 0.51, 1.30, 2.18, 2.49),
    (-1.10, 1.045, 0.51, 1.30, 2.18, 2.50),
    (-0.61, 1.045, 0.51, 1.30, 2.18, 2.49),
    (-0.48, 1.045, 0.51, 1.30, 2.18, 2.465),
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
            paint = BLACK if u < 3 else PAINT
            if z <= -1.84 and u >= 8:
                paint = GASKET
            windshield = -3.09 < z <= -1.84 and 8 <= u < 16
            door = (-1.73 < z <= -0.61 or -0.36 < z <= 0.67 or 0.9 < z <= 1.48) and 8 <= u < 10
            if windshield or door:
                paint = GLASS
            body.face(
                [prev[u], prev[u + 1], row[u + 1], row[u]],
                paint,
                "Acrylic" if paint == GLASS else "Enamel",
                True,
                flip=s < 0,
            )
    for end, flip in [(rows[0], s > 0), (rows[-1], s < 0)]:
        body.face(end, OLIVE, flip=flip)

    def rim(z, a, b):
        return [skin(s, z, u) for u in range(a, b + 1)]

    def seam(z1, z2, u):
        return [skin(s, z, u) for z, *_ in sections if z1 <= z <= z2]

    for z1, z2, a, b in [
        (-3.09, -1.84, 8, 16),
        (-1.73, -0.61, 8, 10),
        (-0.36, 0.67, 8, 10),
        (0.9, 1.48, 8, 10),
    ]:
        tube(
            seam(z1, z2, a) + rim(z2, a, b)[1:] + seam(z1, z2, b)[::-1][1:] + rim(z1, a, b)[::-1][1:],
            0.027,
            DARK,
            "Matte",
            6,
        )
    for start, end in [(-1.84, -0.48), (-0.48, 0.79)]:
        tube(
            seam(start, end, 3)
            + rim(end, 3, 11)[1:]
            + seam(start, end, 11)[::-1][1:]
            + rim(start, 3, 11)[::-1][1:],
            0.011,
            BLACK,
            "Matte",
            5,
        )
        z = end - 0.105
        p = skin(s, z, 7.63, 0.016)
        box(p - .07*Z, (.022, .079, .20), OLIVE, bevel=.009)
        tube([p, p + s * 0.052 * X, p + s * 0.052 * X - 0.145 * Z, p - 0.145 * Z], 0.016, BLACK, "Matte")
        tube([p, p + s * 0.058 * X], 0.016, ALU)
        for y in (1.03, 1.99):
            hinge = skin(s, start+.023, 8, .019)
            hinge.y = y
            box(hinge, (.046, .129, .083), OLIVE, "Enamel", bevel=.008)
            tube([hinge-.074*Y, hinge+.074*Y], .017, STEEL, n=6)
    # Rails, rubber skirting and weathering at seams.
    tube(seam(-0.48, 1.48, 11), 0.029, BLACK, n=6)
    tube([p+X*.025*s for p in seam(-0.48, 1.48, 11)], .013, STEEL, n=6)
    tube(seam(-1.73, 1.48, 3), 0.015, GASKET, n=6)
    for z in (1.63, 1.946):
        tube(rim(z, 2, 16), .009, OLIVE, "Matte", 5)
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
    label("EJ\u00c9RCITO", lambda x, y: skin(s, -1.16 - s*x*.195, 6.50 + y*1.27, .009), SAND, s < 0)
    # Winged version of the Pinos garrison's three-wave shield.
    def badge(points, paint, lift):
        body.polygon([skin(s, .045-s*x, 6.67+y, lift) for x, y in points], paint, flip=s < 0)

    for d in [-1, 1]:
        for i in range(3):
            a, b = .46-i*.076, .82-.35*i
            badge([(.14*d, b), (a*d, b), ((a-.063)*d, b-.22), (.14*d, b-.22)], SAND, .010)
    badge([(-.125, 1), (.125, 1), (.125, -.30), (0, -1.11), (-.125, -.30)], YELLOW, .014)
    for v in [.65, .27, -.11]:
        tube([skin(s, .045+z, 6.67+v+dy, .019) for z, dy in
              [(-.105, 0), (-.052, .10), (0, 0), (.052, .10), (.105, 0)]], .008, BLACK, "Matte", 5)
    # Wipers parked at the bottom rather than across the pilot's sight line.
    blade = [skin(s, z, u, .03) - .03*Z for z, u in [(-3.09, 13), (-2.96, 11), (-2.8, 9.8), (-2.56, 9.15)]]
    tube(blade, .016, BLACK, "Matte", 6)
    tube([skin(s, -3.09, 9.7), blade[1]-.04*Y, blade[2]], .013, STEEL, n=6)
    tube(seam(-3.09, -1.84, 7), .012, OLIVE, n=6)
    for z in (-2.85, -2.7, -2.55, -2.4, -2.25, -2.1, -1.95):
        p = skin(s, z, 6.76, .004)
        tube([p, p+s*.008*X], .012, STEEL, n=6)


def utility_fittings(s):
    # Faired lockers tucked between the rear sliding door and the step.
    x = s*X
    centre = V((s*1.007, .747, .19))
    box(centre, (.37, .383, 1.85), PAINT, bevel=.116)
    box(centre + x*.164, (.073, .305, 1.57), OLIVE, "Enamel", bevel=.035)
    for z in (-.46, .46):
        box(centre + z*Z + x*.201, (.025, .238, .574), DRAB, "Enamel", bevel=.011)
        box(centre + z*Z + x*.213 + .046*Y, (.021, .057, .181), BLACK, bevel=.009)
        box(centre + z*Z + x*.224 + .049*Y, (.011, .017, .121), STEEL, "Alloy")
    for z in (-.792, -.107, .107, .792):
        box(centre+z*Z+x*.095, (.242, .348, .042), GASKET, bevel=.02)
        for y in (-.124, .124):
            p = centre+z*Z+x*.216+y*Y
            tube([p, p+.008*x], .012, STEEL, n=6)
    # Recessed side handhold and two external boarding grips.
    for z in (-1.82, -.47):
        p = V((s*1.045, 1.47, z))
        tube([p, p+.08*x+.05*Y, p+.08*x+.379*Y, p+.425*Y], .017, OLIVE, "Enamel")
        tube([p+.08*x+.082*Y, p+.08*x+.344*Y], .021, GASKET, "Matte")
    # Shallow blister over the nose and ribbed ventilation panels.
    box((s*.74, .993, -2.58), (.25, .299, .778), PAINT, rot=Matrix.Rotation(s*.248, 3, "Y"), bevel=.077)
    for i in range(5):
        box((s*(.824+i*.019), 1, -2.817+.073*i), (.033, .143, .036), BLACK,
            rot=Matrix.Rotation(.17, 3, "X"), bevel=.009)
    box((s*.825, 1.857, 1.652), (.19, .33, .197), OLIVE, bevel=.045)
    for i in range(3):
        box((s*.922, 1.79+i*.067, 1.652), (.01, .03, .148), DARK)


def nose():
    box((0, 1.003, -2.975), (.976, .531, .507), PAINT, bevel=.176)
    box((0, 1.008, -3.19), (.668, .362, .168), GASKET, bevel=.08)
    label("71", lambda x, y: (-x*.315, 1.02+y*.33, -3.277), SAND)
    # Belly landing lamp in a protective yoke, above both skid runners.
    box((0, .672, -2.657), (.416, .194, .332), OLIVE, bevel=.052)
    for s in (-1, 1):
        box((s*.164, .526, -2.67), (.055, .239, .189), BLACK, bevel=.023)
    pivot = V((0, .443, -2.67))
    head = Part("SearchlightPivot", pivot)
    pod(pivot, (.153, .154, .172), GASKET, part=head)
    for a, b, r, c in [(.071, .147, .129, STEEL), (.147, .157, .108, BLACK),
                       (.157, .163, .094, ALU), (.163, .170, .068, WHITE)]:
        tube([pivot - Z*a, pivot - Z*b], r, c, "Enamel", 16, part=head)
    lamp = head.mesh()
    lamp.rotation_euler.x = math.radians(-74)
    marker("SearchlightMount", -Z*.174, parent=lamp)


def marker(name, point, parent=None, tilt=0):
    obj = bpy.data.objects.new(name, None)
    obj.parent = parent
    obj.location = blender(point)
    obj.rotation_euler.x = tilt
    bpy.context.scene.collection.objects.link(obj)


def flight_deck():
    # The two glass faces share a single live display behind the centre stack.
    p = V((0, 1.456, -1.931))
    angle = -.465
    tilt = Matrix.Rotation(angle, 3, "X")
    up, face = tilt @ Y, tilt @ Z
    box((0, 1.264, -2.064), (1.47, .368, .332), GASKET, bevel=.077)
    box(p, (1.593, .452, .154), BLACK, rot=tilt, bevel=.045)
    box(p+.117*Y-.159*Z, (1.52, .15, .316), GASKET, bevel=.054)
    box(p+.202*up+.018*face, (1.618, .066, .267), GASKET, rot=tilt, bevel=.03)
    box(p+.199*up+.158*face, (1.591, .041, .032), BLACK, rot=tilt, bevel=.015)
    marker("DisplayMount", p+face*.090, tilt=angle)
    for s in (-1, 1):
        q = p+X*s*.398
        box(q+.078*face, (.615, .299, .017), STEEL, "Alloy", tilt, bevel=.007)
        box(q+.086*face, (.607, .291, .006), DARK, rot=tilt)
        tube([q-.27*Y-.22*Z, q-.82*Y-.45*Z], [.106, .055], BLACK, "Matte")
        # Raised side keys, panel screws, silver collars and rotary knobs.
        for y in [-.17, .17]:
            for x in (.106, .69, .757):
                r = p + X*s*x + up*y + face*.076
                tube([r, r+.005*face], .007, ALU, n=6)
                box(r+.006*face, (.009, .002, .001), BLACK, rot=tilt)
        for i in range(4):
            r = p+X*s*.75+up*(i-1.5)*.045+face*.083
            box(r, (.045, .033, .018), STEEL, rot=tilt, bevel=.005)
            box(r+.009*face, (.034, .019, .005), BLACK, rot=tilt)
            box(r+.014*face, (.018, .004, .003), SAND, rot=tilt)
        for y in [-.126, .126]:
            r = p + X*s*.75+up*y+face*.079
            tube([r, r+.011*face], .033, GREY, n=12)
            tube([r+.01*face, r+.037*face], [.029, .026], BLACK, "Matte", 12)
            box(r+.038*face+.016*up, (.006, .015, .003), WHITE, rot=tilt)
        for i in range(9):
            r = q + X*(i-4)*.056 - up*.178 + face*.081
            box(r, (.041, .026, .021), GREY if i != 3 else YELLOW, rot=tilt, bevel=.005)
            box(r+.011*face, (.029, .014, .003), BLACK, rot=tilt)
    box(p+.086*face, (.195, .373, .042), GASKET, rot=tilt, bevel=.018)
    for i, text in enumerate(["ET-071", "P I N O S"]):
        q = p+up*(.145-.033*i)+face*.109
        label(text, lambda x, y: q+.032*x*X+.032*y*up, SAND)
    for i in range(3):
        q = p+face*.111+up*(.046-i*.087)
        box(q, (.153, .072, .012), BLACK, rot=tilt)
        for s in (-1, 1):
            r = q+s*.038*X
            box(r+face*.007+up*.021, (.04, .009, .006), YELLOW if i == 0 else "88d6bd", rot=tilt)
            tube([r, r+face*.02], .014, GREY, n=8)
            tube([r, r+.034*face-.014*up], .007, ALU, n=6)
    # Low pedestal keeps the collective travel and both footwells clear.
    box((-.033, .914, -1.448), (.214, .329, 1.213), GASKET, bevel=.025)
    for i in range(3):
        q = V((-.033, 1.079, -1.589+.265*i))
        box(q, (.189, .022, .246), BLACK, bevel=.007)
        for k in range(3):
            for j in range(3):
                r = q+X*(j-1)*.053+Z*(k-1)*.055
                box(r+.016*Y, (.036, .021, .036), GREY if k else OLIVE, bevel=.006)
                box(r+.029*Y, (.022, .005, .005), SAND if k else YELLOW)


def flight_controls():
    for stick in (cyclic, copilot):
        x = stick.centre.x
        # Flexible boot, curved shaft and a 52 mm hand grip.
        tube([(x, .737, -1.53), (x, .831, -1.53)], [.099, .053], GASKET, "Matte", 12)
        # Keep the thumb switch below the attitude indicator at full forward travel.
        grip = V((x, 1.413 if stick is cyclic else 1.36, -1.50))
        tube([(x, .81, -1.53), (x, 1.02, -1.506), grip-Y*.15, grip-Y*.06],
             .019, STEEL, "Matte", 10, stick)
        tube([grip+Y*y for y in (-.113, -.086, -.077, -.066, .06, .075)],
             [.02, .038, .038, .026, .026, .033], BLACK, "Matte", 12, stick)
        for k in range(-4, 5):
            r = grip+Y*(k*.013)
            tube([r, r+.003*Y], .027, GASKET, "Matte", 10, stick)
        head = grip+Y*.088-.009*Z
        box(head, (.083, .074, .074), GASKET, rot=Matrix.Rotation(-.29, 3, "X"), part=stick, bevel=.021)
        r = head+.032*Z+.011*Y
        tube([r, r+.012*Z], .024, DARK, "Matte", 14, stick)
        tube([r+.011*Z, r+.017*Z], .016, RED, "Matte", 12, stick)
        box(head-.044*X+.011*Z, (.036, .041, .036), BLACK, part=stick, bevel=.009)
        box(head-.048*X+.031*Z, (.015, .018, .012), YELLOW, part=stick, bevel=.004)
        box(head+.039*Y, (.038, .012, .028), STEEL, part=stick, bevel=.005)
        obj = stick.mesh()
        if stick is cyclic:
            marker("StickGrip", grip-stick.centre, obj)
    # An offset lever with a transverse grip keeps the pilot's wrist straight.
    base = collective.centre
    grip = V((-.058, 1.345, -1.495))
    corner = V((base.x, grip.y, grip.z))
    tube([base-.046*X, base+.046*X], .058, GASKET, "Matte", 12)
    tube([base, corner, grip+.087*X], .022, STEEL, "Alloy", 10, collective)
    tube([grip+X*d for d in (-.085, -.067, -.059, .063, .077)], [.037, .037, .026, .026, .036],
         BLACK, "Matte", 12, collective)
    for k in range(-4, 5):
        r = grip+X*(k*.013)
        tube([r, r+.003*X], .027, GASKET, "Matte", 10, collective)
    box(grip+X*.096, (.062, .081, .085), GASKET, part=collective, bevel=.017)
    box(grip+X*.096+Y*.041, (.037, .011, .033), YELLOW, part=collective, bevel=.004)
    marker("LiftGrip", grip-collective.centre, collective.mesh())
    for pedal in pedals:
        # The moving origin is the ankle IK target. The tread sits under the
        # measured forefoot of both the starting shoes and military boots.
        for shift in (-.86, 0):
            foot = pedal.centre + X*shift - Y*.177 - Z*.178
            box(foot-.018*Y, (.202, .026, .48), GASKET, bevel=.008)
            box(foot-.013*Y, (.19, .021, .33), STEEL, "Alloy", part=pedal, bevel=.008)
            for i in range(-3, 4):
                box(foot + Z*i*.046, (.18, .005, .022), BLACK, part=pedal)
            box(foot-.167*Z+.018*Y, (.191, .061, .023), GREY, part=pedal, bevel=.009)
            box(foot-.167*Z+.05*Y, (.149, .005, .016), YELLOW, part=pedal)
        pedal.mesh()


def cabin_door(s):
    x = X*s
    # Interior sheet, reveals and rubber trims separate from the outer paint.
    for (start, *_), (end, *_) in pairwise(sections):
        if start < -1.84 or end > 1.48:
            continue
        for lo, hi in ((3, 6), (6, 8), (8, 10), (10, 11), (11, 12), (12, 13)):
            if lo == 8 and (-1.73 < end <= -.61 or -.36 < end <= .67 or .9 < end <= 1.48):
                continue
            points = [skin(s, z, u, -.043) for z, u in ((start, lo), (end, lo), (end, hi), (start, hi))]
            liner = CLOTH if lo == 6 else ("596056" if lo in (8, 10) else GASKET)
            body.polygon(points, liner, "Matte", flip=s < 0)
    for z in (-1.84, -.48, .792):
        tube([skin(s, z, u, -.081) for u in range(5, 13)], .032, STEEL, n=8)
        for u in (7.25, 8.44, 9.63, 10.5):
            p = skin(s, z, u, -.1)
            tube([p, p-x*.025], .017, ALU, n=6)
    for a, b in [(-1.73, -.61), (-.36, .67)]:
        band = [skin(s, z, u, -.047) for z, u in [(a, 8), (b, 8), (b, 9), (b, 10),
                                                   (a, 10), (a, 9), (a, 8)]]
        tube(band, .024, BLACK, "Matte", 8)
        q = V((s*.991, 1.231, (a+b)*.5))
        box(q, (.038, .097, b-a-.035), OLIVE, bevel=.017)
        tube([q-x*.02+Z*t+.052*Y for t in (-.45, .45)], .016, GASKET, "Matte")
        # Recessed latch with a striped pull, inset fasteners and a red tab.
        p = q-x*.034+Z*.195
        box(p, (.032, .104, .314), GASKET, bevel=.014)
        box(p-x*.017, (.012, .073, .287), DARK, bevel=.005)
        box(p-x*.033, (.038, .037, .211), YELLOW, bevel=.012)
        for i in range(-2, 3):
            box(p-x*.053+Z*i*.037, (.004, .039, .016), BLACK, rot=Matrix.Rotation(s*.42, 3, "X"))
        box(p-x*.041-.119*Z, (.021, .058, .022), RED)
        for sign in [-1, 1]:
            r = p+Z*.146*sign
            tube([r-.01*x, r-.02*x], .007, ALU, n=6)
        q -= .022*x+.214*Z
        box(q, (.012, .067, .274), BLACK)
        label("SALIDA", lambda u, v: q-x*.008+s*Z*u*.065+Y*v*.065, SAND, s > 0)
        for sign in (-1, 1):
            r = q + Z*sign*.122
            tube([r-.006*x, r-.01*x], .006, STEEL, n=6)
    # Recess the outer locker behind a non-slip step on the cabin side.
    step = V((s*.875, .842, .19))
    box(step, (.158, .196, 1.896), GASKET, bevel=.021)
    box(step+.098*Y, (.167, .017, 1.86), STEEL, "Alloy", bevel=.006)
    for i in range(18):
        t = step + Z*(i-8.5)*.101
        box(t+.109*Y, (.132, .009, .066), BLACK, bevel=.003)
    for z in (-.79, 0, .79):
        r = step + z*Z - x*.083
        box(r, (.012, .099, .165), BLACK, bevel=.005)
        box(r-x*.01, (.018, .018, .116), STEEL, "Alloy")
    # Webbing grab loop lives on the pillar, outside the window aperture.
    q = V((s*.895, 1.958, .757))
    tube([q, q-.053*x-.068*Y, q-.053*x-.372*Y, q-.449*Y], .022, BLACK, "Matte")
    tube([q-.053*x-.086*Y, q-.053*x-.354*Y], .028, WEBBING, "Matte")
    for drop in (.08, .36):
        box(q-.05*x-Y*drop, (.05, .049, .081), STEEL, "Alloy", bevel=.01)


def seat_equipment(p, s):
    for d in (-1, 1):
        # Wide harness on the upholstery and webbing over the seat shell.
        q = p+X*d*.113
        belt = Matrix.Rotation(.10, 3, "X") @ Matrix.Rotation(-d*.155, 3, "Z")
        box(q+Y*.341+Z*.161, (.058, .57, .018), OLIVE, rot=belt)
        box(q+Y*.341+Z*.151, (.041, .562, .005), WEBBING, rot=belt)
        box(q+Y*.31+Z*.146, (.069, .055, .024), STEEL, "Alloy", bevel=.007)
        box(q+Y*.31+Z*.131, (.049, .023, .009), BLACK)
        tube([q+.62*Y+.321*Z, q+.773*Y+.321*Z], .014, STEEL, n=8)
    if p.z > 0:
        box(p+.079*Y+.121*Z, (.312, .056, .04), OLIVE, bevel=.012)
        box(p+.078*Y+.092*Z, (.098, .074, .035), STEEL, "Alloy", bevel=.008)
        box(p+.078*Y+.07*Z, (.058, .029, .012), RED)
        return
    panel = p + Y*.348 + Z*.342
    box(panel, (.414, .595, .061), OLIVE, bevel=.028)
    for d in (-1, 1):
        q = panel+X*d*.168
        box(q+.032*Z, (.035, .556, .024), WEBBING, bevel=.009)
        for y in (-.198, .18):
            box(q+.045*Z+y*Y, (.051, .038, .012), ALU, "Alloy")
            box(q+.052*Z+y*Y, (.033, .02, .006), BLACK)
    # Folded charts and strapped utility pouches face the rear cabin.
    box(panel+Z*.041+Y*.163, (.215, .103, .022), BLACK, bevel=.009)
    label("P-01" if s > 0 else "P-02", lambda u, v: panel+Z*.054+Y*(.165+.071*v)+X*.071*u, SAND)
    box(panel+Z*.048, (.239, .173, .021), SAND, rot=Matrix.Rotation(-.086*s, 3, "Z"))
    for i in range(3):
        box(panel+Z*.06+Y*(.07-i*.022), (.16-i*.027, .007, .004), DRAB)
    pocket = panel + Z*.072-Y*.098
    box(pocket, (.281, .227, .105), CLOTH, bevel=.034)
    box(pocket+Z*.024+Y*.071, (.291, .088, .081), DRAB, bevel=.019)
    for d in (-1, 1):
        r = pocket+X*d*.082+Z*.062
        box(r, (.039, .208, .017), GASKET, bevel=.005)
        box(r+.013*Z, (.052, .054, .019), STEEL, "Alloy", bevel=.007)
        box(r+.026*Z, (.034, .042, .009), BLACK)


def overhead():
    box((0, 2.384, -.284), (1.334, .036, 2.739), GASKET, bevel=.015)
    for s in (-1, 1):
        for j in range(2, 5):
            box((s*.437, 2.351, -1.392+j*.544), (.46, .065, .526), CLOTH, bevel=.029)
        for x, r in [(.622, .019), (.688, .013), (.719, .014)]:
            tube([(s*x, 2.272, -1.72), (s*x, 2.272, 1.276)], r, BLACK, "Matte")
        for z in (-1.68, -.77, .088, .821):
            box((s*.675, 2.261, z), (.174, .026, .046), STEEL, "Alloy", bevel=.007)
        tube([(s*.696, 2.275, -.711), (s*.696, 2.123, -.711),
              (s*.696, 2.123, -.379), (s*.696, 2.275, -.379)], .019, BLACK, "Matte")
    box((0, 2.302, -.468), (.409, .139, 2.576), OLIVE, bevel=.043)
    for z in (-1.487, -.552, .44):
        box((0, 2.224, z), (.354, .051, .25), BLACK, bevel=.019)
        box((0, 2.194, z), (.236, .021, .105), "ddd8b0", bevel=.009)
        for s in (-1, 1):
            box((s*.148, 2.194, z), (.022, .018, .055), RED if s < 0 else YELLOW)
    for i in range(6):
        z = -1.267+i*.096
        for x in (-.138, -.05, .05, .138):
            box((x, 2.223, z), (.066, .028, .073), BLACK, bevel=.008)
            box((x, 2.204, z), (.029, .017, .051), GREY if i else RED, rot=Matrix.Rotation(.19, 3, "X"))
            box((x, 2.204, z+.032), (.023, .016, .005), YELLOW)


def interior():
    box((0, 0.695, -0.222), (1.76, 0.11, 2.625), GASKET, bevel=0.04)
    box((0, .609, -1.961), (1.44, .051, .893), BLACK, bevel=.016)
    box((0, 1.52, 1.263), (1.38, 1.398, 0.1), BLACK, bevel=0.04)
    overhead()
    flight_deck()
    flight_controls()
    for s in (-1, 1):
        cabin_door(s)
        for x in (.194, .663):
            box((x*s, .754, -.22), (.044, .012, 2.566), STEEL, "Alloy")
        for i in range(7):
            box((s*.486, .753, -.632+.207*i), (.389, .009, .047), BLACK)
        for i in range(4):
            box((s*(.089+i*.162), 1.617, 1.184), (.029, 1.266, .018), WEBBING)
            box((s*.332, 1.246+i*.227, 1.177), (.66, .036, .014), OLIVE)
        for z in (-1.10, 0.44):
            # Deeper front seats take the pilot's jacket behind the fixed hip anchor.
            extra = .125 if z < 0 else 0
            p = V((s * 0.43, .995 if z < 0 else 1.10, z + extra))
            cushion = p - Y*.102 - Z*extra*.5 if z < 0 else p
            tube([V((p.x, .73, cushion.z)), cushion - Y * .07], 0.092, STEEL)
            box(cushion - Y * 0.081, (0.49, 0.117, 0.50 + extra), GASKET, bevel=0.049)
            box(cushion - Y * 0.043, (0.47, 0.086, 0.47 + extra), CLOTH, bevel=0.042)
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
                if z < 0:
                    bracket = p + x*X + .224*Z
                    tube([bracket-.192*Y, bracket+.138*Y], .033, STEEL)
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
            seat_equipment(p, s)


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
            OLIVE,
            "Enamel",
            12,
        )
        tube([(x, 0.06, z - 0.115), (x, 0.06, z + 0.115)], 0.06, STEEL)
        box((x, 0.122, z), (0.108, 0.076, 0.133), STEEL, "Alloy")
        tube([(0.972 * s, 0.347, z), (1.274 * s, 0.355, z)], 0.032, STEEL)
    tube([(1.27 * s, 0.355, -1.44), (1.27 * s, 0.355, 1.12)], 0.04, GASKET)
    for z in [-1.23, -0.52, 0.47, 0.914]:
        box((1.27 * s, 0.39, z), (0.122, 0.022, 0.315), STEEL, "Alloy")
        for j in range(-2, 3):
            box((1.27*s, .403, z+j*.059), (.105, .007, .027), BLACK)
    # Wire skid end, belly floodlight and radio aerial.
    tube([(x, 0.278, -2.04), (x, 0.291, -2.054)], 0.047, ALU)
    pod((0.484 * s, 0.503, -1.985), (0.133, 0.12, 0.199), OLIVE)
    tube([(0.484 * s, 0.485, -2.08), (0.484 * s, 0.485, -2.176)], 0.09, STEEL)
    tube([(0.484 * s, 0.485, -2.176), (0.484 * s, 0.485, -2.18)], 0.073, WHITE, "Enamel")


def engine():
    # Keep the engine cowling above the rear passengers' heads.
    pod((0, 2.664, 0.799), (0.686, 0.287, 1.428), OLIVE, n=24, steps=9)
    pod((0, 2.709, 0.072), (0.506, 0.333, 0.903), DRAB, n=20)
    # Broad filter housings, armoured fairings and heat-stained exhaust lips.
    for s in (-1, 1):
        x = .482*s
        box((x, 2.674, .415), (.75, .614, 2.60), PAINT, bevel=.201)
        box((x, 2.665, -.786), (.659, .502, .526), OLIVE, "Enamel", bevel=.116)
        box((x, 2.59, -1.031), (.593, .447, .078), STEEL, "Alloy", bevel=.036)
        box((x, 2.59, -1.067), (.533, .381, .037), DARK, bevel=.017)
        for i in range(-5, 6):
            box((x+i*.047, 2.59, -1.09), (.014, .378, .017), GASKET)
        for y in (2.52, 2.66):
            box((x, y, -1.099), (.52, .011, .011), GREY)
        for z in (-.46, .16, 1.25):
            box((x, 2.656, z), (.762, .603, .039), OLIVE, bevel=.013)
        box((.855*s, 2.557, .683), (.021, .236, .897), DARK)
        for i in range(11):
            z = .26+i*.081
            box((.878*s, 2.561, z), (.042, .222, .032), OLIVE, "Enamel", Matrix.Rotation(.17, 3, "X"))
        label("NO PISAR", lambda u, v: (.863*s, 2.68+v*.116, -.15-s*u*.116), SAND, s < 0)
        start = V((x, 2.541, 1.534))
        end = V((x + 0.125 * s, 2.61, 2.209))
        tube([start, end], [0.27, 0.161], "514d46", n=20, caps=False)
        for k in (.06, .21, .9):
            d = end-start
            r = .276-k*.109
            tube([start+d*k, start+d*(k+.045)], [r, r-.004], STEEL, n=20, caps=False)
        tube([end, end - (end - start) * 0.45], [0.153, 0.183], DARK, "Matte", 20)
        # Access cover, cap and locking tabs.
        a = skin(s, 1.165, 7.165)
        tube([a, a + .05*s*X], .089, STEEL, n=16)
        tube([a + .047*s*X, a + .058*s*X], .069, DARK, "Matte", 16)
        box(a+.059*s*X, (.013, .021, .118), RED)
    tube([(0, 0.58, 0.9), (0, 0.247, 1.112)], [0.023, 0.008], BLACK)
    box((0, 2.49, -1.327), (.604, .129, .36), OLIVE, bevel=.057)
    for s in (-1, 1):
        tube([(s*.222, 2.53, -1.28), (s*.237, 2.975, -1.106)], [.026, .006], BLACK)
    # Roof hoist with a stowed cable. Kept over the sliding door, clear of the view.
    box((.949, 2.416, .11), (.46, .121, .352), GASKET, bevel=.027)
    box((1.098, 2.467, .094), (.305, .293, .621), DRAB, "Enamel", bevel=.09)
    for z in (-.163, .345):
        box((1.101, 2.469, z), (.31, .298, .036), BLACK, bevel=.014)
    tube([(1.171, 2.372, -.061), (1.171, 2.205, -.061)], [.059, .034], STEEL)
    tube([(1.171, 2.205, -.061), (1.171, 2.168, -.061), (1.171, 2.14, -.028),
          (1.171, 2.143, .009), (1.171, 2.18, .03)], .014, YELLOW, "Enamel", 6)


def boom():
    def at(z):
        return V((0, 1.838 + (z - 2.23) * 0.082, z))

    def rad(z):
        return 0.406 - (z - 2.23) * 0.057

    marks = [
        (2.23, PAINT),
        (3.04, OLIVE),
        (3.24, PAINT),
        (5.175, OLIVE),
        (5.262, PAINT),
        (6.342, BLACK),
        (6.39, YELLOW),
        (6.457, BLACK),
        (6.55, PAINT),
        (7.276, OLIVE),
        (7.459, None),
    ]
    for (a, paint), (b, _) in pairwise(marks):
        tube([at(a), at(b)], [rad(a), rad(b)], paint, "Enamel", 24, caps=False)
    for z in [2.78, 3.28, 5.222, 6.508, 7.17]:
        tube([at(z), at(z + 0.028)], rad(z) + 0.006, STEEL, n=24, caps=False)
    tube([at(2.6) + Y * rad(2.6), at(7.33) + Y * rad(7.33)], [0.076, 0.042], OLIVE, "Enamel")
    for z in (2.78, 3.26, 5.27):
        for a in range(12):
            d = Matrix.Rotation(a*pi/6, 3, "Z") @ X
            p = at(z) + d*rad(z)
            tube([p, p+d*.014], .011, GREY, n=5)
    tube([at(3.007), at(3.007)-.675*Y+.193*Z], [.055, .013], OLIVE)
    for s in (-1, 1):

        def place_letter(x, y, s=s):
            z = 4.256 - s * x * 0.336
            r = rad(z)
            y *= 0.336
            return at(z) + X * (s * (math.sqrt(max(0.0002, r * r - y * y)) + 0.009)) + Y * y

        label("ET-071", place_letter, SAND, flip=s < 0)
        # Stabilizer with tip fairings and different port/starboard lights.
        for d, e, paint in [(0, 1.135, PAINT), (1.135, 1.33, OLIVE)]:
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
        pod((s * 1.337, 2.096, 6.04), (0.073, 0.092, 0.344), OLIVE)
        box((s*1.338, 2.029, 6.13), (.035, .406, .364), DRAB, "Enamel", Matrix.Rotation(.26, 3, "X"), bevel=.015)
        pod((s * 1.377, 2.124, 5.842), (0.04, 0.053, 0.106), "ad2020" if s < 0 else "279555")
    # Swept fin foot, broad root and high-visibility band.
    levels = [
        (1.48, 7.31, 7.54, OLIVE),
        (1.677, 7.109, 7.51, PAINT),
        (2.18, 6.658, 7.443, PAINT),
        (2.583, 6.91, 7.54, PAINT),
        (2.68, 6.958, 7.566, PAINT),
        (3.115, 7.169, 7.729, BLACK),
        (3.205, 7.216, 7.761, YELLOW),
        (3.276, 7.26, 7.794, BLACK),
        (3.319, 7.29, 7.798, BLACK),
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
    pod((0, 3.34, 7.483), (0.043, 0.062, 0.07), RED)
    pod((0, 2.264, 7.425), (0.114, 0.112, 0.11), OLIVE)
    tube([(0, 2.28, 7.30), TAIL], [0.177, 0.075], OLIVE, "Enamel", 14)
    tube([(0, 1.49, 7.34), (0, 1.063, 7.896), (0, 1.44, 7.522)], 0.021, STEEL)


def transmission():
    for a, b, r, c in [
        (2.88, 3.039, 0.266, GASKET),
        (3.039, 3.102, 0.193, STEEL),
        (3.102, 3.184, 0.265, OLIVE),
        (3.184, 3.221, 0.188, ALU),
        (3.221, 3.354, 0.104, STEEL),
    ]:
        tube([(0, a, 0), (0, b, 0)], r, c, n=18)
    for y, r, tint in [(0, 0.228, STEEL), (0.081, 0.163, ALU), (0.119, 0.087, OLIVE)]:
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
            (4.62, 0.135, 0.076, 0.018, GREY),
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
                    main.face([prev[j - 1], prev[j], ids[j], ids[j - 1]], STEEL if j == 1 else lastpaint)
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
            (0.704, 0.802, RED),
            (0.802, 0.866, WHITE),
        ]:
            p = TAIL + rot @ V((0, (a + b) * 0.5, 0))
            box(p, (0.037, b - a, 0.124), c, "Enamel", rot, tail)
        tube([TAIL + rot @ V((0.081, 0.059, 0)), TAIL + rot @ V((0, 0.235, 0.05))], 0.012, STEEL, n=6, part=tail)


def build():
    for s in (-1, 1):
        cabin_skin(s)
        utility_fittings(s)
        landing_gear(s)
    nose()
    interior()
    engine()
    boom()
    transmission()
    for part in (body, main, tail):
        part.mesh()
    marker("PilotSeat", PILOT)
    bpy.context.view_layer.update()
    bpy.ops.export_scene.gltf(
        filepath=str(ASSET), export_format="GLB", export_yup=True, export_animations=False, export_apply=True
    )
    print(
        "HELICOPTER",
        ASSET,
        ASSET.stat().st_size,
        "bytes",
        sum(len(f) - 2 for p in (body, main, tail, cyclic, copilot, collective, *pedals) for f in p.faces),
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
