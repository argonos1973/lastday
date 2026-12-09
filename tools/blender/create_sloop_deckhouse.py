"""Deck furniture only; the animated hull and sails remain the game's sloop."""
import math
from pathlib import Path

import bpy
from mathutils import Vector

OUT = Path(__file__).resolve().parents[2] / "assets/models/props/sloop_deckhouse.glb"
bpy.ops.wm.read_factory_settings(use_empty=True)


def material(name, rgb, metal=0, rough=.42):
    m = bpy.data.materials.new(name)
    m.diffuse_color = (*rgb, 1)
    m.use_nodes = True
    bs = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    for key, val in (("Base Color", (*rgb, 1)), ("Metallic", metal), ("Roughness", rough)):
        bs.inputs[key].default_value = val
    return m


cream = material("Ivory enamel", (.94, .94, .93))
green = material("Petrol enamel", (.73, .77, .77))
wood = material("Varnished iroko", (.32, .115, .038))
brass = material("Weathered brass", (.68, .42, .14), .74)
steel = material("Galvanized steel", (.26, .32, .34), .78)
linen = material("Sailcloth", (.72, .66, .46), rough=.85)
pillowcase = material("Sea mist cotton", (.24, .37, .38), rough=.9)
glass = material("Smoked glazing", (.025, .075, .095), .15, .12)
deckpaint = material("Oyster deck", (.78, .76, .68), rough=.68)


def point(x, y, z):
    return Vector((x, -z, y))


def bevel(o, r):
    mod = o.modifiers.new("Soft edges", "BEVEL")
    mod.width, mod.segments = r, 3
    bpy.ops.object.modifier_apply(modifier=mod.name)
    normals = o.modifiers.new("Normals", "WEIGHTED_NORMAL")
    bpy.ops.object.modifier_apply(modifier=normals.name)


def box(name, p, dims, mat, r=.025):
    bpy.ops.mesh.primitive_cube_add(size=1, location=point(*p))
    o = bpy.context.object
    o.name = name
    o.dimensions = (dims[0], dims[2], dims[1])
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    o.data.materials.append(mat)
    if r:
        bevel(o, r)
    return o


def rod(name, a, b, radius, mat, verts=16):
    a, b = point(*a), point(*b)
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=radius,
                                        depth=(b-a).length, location=(a+b)*.5)
    o = bpy.context.object
    o.name = name
    o.rotation_euler = (b-a).to_track_quat("Z", "Y").to_euler()
    o.data.materials.append(mat)
    return o


def ring(name, p, radius, thickness, mat, axis):
    bpy.ops.mesh.primitive_torus_add(location=point(*p), major_segments=36, minor_segments=8,
                                     major_radius=radius, minor_radius=thickness)
    o = bpy.context.object
    o.name = name
    o.rotation_euler = point(*axis).to_track_quat("Z", "Y").to_euler()
    o.data.materials.append(mat)
    return o


# The big cruiser reuses the sloop's outer hull/rig, but not its cockpit or
# deck: those were sized for the 7 m boat and their forward cockpit bulkhead
# landed exactly in the cruiser companionway. These grids rebuild a cruiser
# deck in final ship-local metres, following the scaled sloop sheer.
def lerp(a, b, t):
    return a + (b - a) * t


def smooth_table(table, t):
    for (t0, v0), (t1, v1) in zip(table, table[1:]):
        if t <= t1:
            u = 0.0 if t1 == t0 else (t - t0) / (t1 - t0)
            u = u * u * (3 - 2 * u)
            return lerp(v0, v1, u)
    return table[-1][1]


BASE_HALF_BEAM = [(0.0, .98), (.15, 1.12), (.35, 1.20), (.50, 1.19), (.65, 1.08),
                  (.80, .82), (.92, .45), (1.0, .015)]
BASE_SHEER = [(0.0, 1.00), (.25, .96), (.45, .94), (.65, .98), (.80, 1.06),
              (.92, 1.16), (1.0, 1.24)]
BASE_Z_STERN = -3.55
BASE_Z_BOW = 3.65
SCALE_X = 1.9
SCALE_Y = 1.70
SCALE_Z = 2.1


def base_t_at_z(z):
    return ((z / SCALE_Z) - BASE_Z_STERN) / (BASE_Z_BOW - BASE_Z_STERN)


def hull_beam(z):
    return max(smooth_table(BASE_HALF_BEAM, clamp01(base_t_at_z(z))) * SCALE_X - .07, .02)


def hull_sheer(z):
    return smooth_table(BASE_SHEER, clamp01(base_t_at_z(z))) * SCALE_Y


def clamp01(v):
    return max(0.0, min(1.0, v))


def grid_mesh(name, rows, mat, flip=False):
    verts = []
    uv_vals = []
    faces = []
    for row in rows:
        for p in row:
            uv_vals.append((p[0] * .55, p[2] * .55))
        verts.extend(point(*p) for p in row)
    offsets = []
    count = 0
    for row in rows:
        offsets.append(count)
        count += len(row)
    for r in range(len(rows) - 1):
        row_len = min(len(rows[r]), len(rows[r + 1]))
        for c in range(row_len - 1):
            q = (offsets[r] + c, offsets[r] + c + 1,
                 offsets[r + 1] + c + 1, offsets[r + 1] + c)
            faces.append(tuple(reversed(q)) if flip else q)
    me = bpy.data.meshes.new(name)
    me.from_pydata([Vector(v) for v in verts], [], faces)
    me.materials.append(mat)
    uv_layer = me.uv_layers.new(name="UVMap")
    for poly in me.polygons:
        for li in poly.loop_indices:
            uv_layer.data[li].uv = uv_vals[me.loops[li].vertex_index]
    obj = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def full_deck_panel(name, z0, z1, samples=20, columns=8):
    rows = []
    for i in range(samples + 1):
        z = lerp(z0, z1, i / samples)
        beam = hull_beam(z)
        sheer = hull_sheer(z)
        row = []
        for j in range(columns + 1):
            x = lerp(-beam, beam, j / columns)
            camber = .045 * (1.0 - (x / max(beam, .01)) ** 2)
            row.append((x, sheer + camber, z))
        rows.append(row)
    return grid_mesh(name, rows, deckpaint, True)


def side_deck_panel(name, z0, z1, x_inner, side, samples=18):
    rows = []
    for i in range(samples + 1):
        z = lerp(z0, z1, i / samples)
        outer = hull_beam(z)
        inner = min(abs(x_inner), max(outer - .08, .02))
        sheer = hull_sheer(z)
        rows.append([(side * inner, sheer + .025, z), (side * outer, sheer + .015, z)])
    return grid_mesh(name, rows, deckpaint, side > 0)


def gunwale_caps():
    for side in (-1, 1):
        rows = []
        for i in range(49):
            z = lerp(-7.45, 7.55, i / 48)
            outer = hull_beam(z) + .025
            inner = max(hull_beam(z) - .12, .01)
            y = hull_sheer(z)
            rows.append([(side * outer, y - .07, z), (side * outer, y + .025, z),
                         (side * inner, y + .025, z), (side * inner, y - .025, z)])
        grid_mesh("Cruiser gunwale", rows, wood, side < 0)


def build_cruiser_deck():
    # Cockpit moderno solo en popa: z -5.8..-.85. La caseta empieza en z .75.
    full_deck_panel("Aft deck", -7.45, -5.8, 8)
    full_deck_panel("Fore cockpit deck", -.85, .75, 8)
    full_deck_panel("Foredeck", 4.72, 7.48, 20)
    for side in (-1, 1):
        side_deck_panel("Cockpit side deck", -5.8, -.85, 1.34, side)
        side_deck_panel("Cabin side deck", .75, 4.72, 1.49, side)
    gunwale_caps()
    # Bañera hundida y bancos laterales. El centro queda libre para gobernar y caminar.
    box("Cockpit sole", (0, .625, -3.32), (2.55, .09, 4.85), wood, .018)
    for side in (-1, 1):
        box("Cockpit bench", (side*1.10, .91, -3.32), (.48, .48, 4.50), wood, .035)
        box("Cockpit bench cushion", (side*1.10, 1.18, -3.32), (.44, .08, 4.38), linen, .025)
        box("Cockpit side coaming", (side*1.34, 1.12, -3.32), (.08, .96, 4.85), cream, .018)
    # Dividir el mamparo frontal: el original lo cerraba a lo ancho y el
    # personaje atravesaba un muro visible de camino a la compañía.
    # El acceso libre x=.03..1.15 coincide con los escalones del camarote.
    box("Cockpit forward coaming port", (-.695, 1.12, -.85), (1.33, .96, .10), cream, .018)
    box("Cockpit forward coaming starboard", (1.255, 1.12, -.85), (.21, .96, .10), cream, .018)
    box("Cockpit aft coaming", (0, 1.12, -5.80), (2.72, .96, .10), cream, .018)


build_cruiser_deck()

for s in (-1, 1):
    x = s * 1.42
    # Los costados llegan hasta el piso bajo del camarote; desde fuera quedan
    # enterrados en el casco y solo se ve una caseta baja tipo crucero moderno.
    wall = box("Coachroof side", (x, 1.20, 3.075), (.11, 2.30, 4.65), cream)
    for z, length in ((1.65, 1.20), (3.68, 1.55)):
        cutter = box("Window cut", (x, 1.95, z), (.48, .42, length), steel, 0)
        mod = wall.modifiers.new("Window opening", "BOOLEAN")
        mod.object, mod.operation = cutter, "DIFFERENCE"
        bpy.context.view_layer.objects.active = wall
        bpy.ops.object.modifier_apply(modifier=mod.name)
        bpy.data.objects.remove(cutter, do_unlink=True)
        box("Window glass", (x+s*.064, 1.95, z), (.025, .36, length-.10), glass, .012)
    box("Sheer trim", (x+s*.055, .88, 3.075), (.05, .10, 4.73), wood)
    for z in (1.05, 2.80, 4.55):
        rod("Stanchion", (s*1.24, 2.52, z), (s*1.24, 2.66, z), .030, brass)
    rod("Handrail", (s*1.24, 2.66, 1.00), (s*1.24, 2.66, 5.10), .050, wood)
box("Coachroof", (0, 2.44, 3.075), (3.08, .18, 4.65), green, .08)
box("Roof cap", (0, 2.54, 3.075), (2.94, .08, 4.52), cream, .04)
ring("Mast collar", (0, 2.55, 2.62), .17, .038, brass, (0, 1, 0))
rod("Cabin mast column", (0, .12, 2.62), (0, 2.36, 2.62), .128, wood, 20)
ring("Mast boot", (0, .18, 2.62), .17, .035, brass, (0, 1, 0))
box("Forward bulkhead", (0, 1.20, 5.35), (2.96, 2.30, .10), cream)
# Puerta baja de compañía: hay que agacharse al pasar. El hueco es ancho para
# el personaje del juego, pero el lintel queda a altura de crucero real.
box("Aft bulkhead port", (-.765, 1.20, .78), (1.43, 2.30, .11), wood)
box("Aft bulkhead starboard", (1.315, 1.20, .78), (.33, 2.30, .11), wood)
box("Companionway lintel", (.55, 1.90, .78), (1.28, .24, .12), wood)
box("Companionway jamb", (1.15, .98, .78), (.08, 1.76, .13), wood)
box("Companionway jamb", (-.05, .98, .78), (.08, 1.76, .13), wood)
for y in (.88, 1.02, 1.16, 1.30):
    box("Louvre", (-.76, y, .715), (.72, .055, .045), brass)
# Escalones de la compañía: cockpit .68 -> .54/.40/.26 -> piso .12.
for z, top in ((.91, .54), (1.11, .40), (1.31, .26)):
    box("Companionway step", (.55, top-.06, z), (1.10, .12, .20), wood, .018)
for side in (-1, 1):
    rod("Companionway handrail", (.55+side*.49, .42, .82), (.55+side*.49, .92, 1.46), .022, brass)
# Piso interior bajo, dentro del casco. La distribución deja el paso franco
# por estribor: cocina a babor-popa, pequeño sofá a babor y dos literas de
# proa separadas por un pasillo central. El mástil queda en la parte abierta.
box("Cabin sole", (0, .075, 3.05), (2.62, .09, 4.40), wood, .018)
box("Galley cabinet", (-.94, .51, 1.48), (.76, .78, .72), wood, .035)
box("Galley worktop", (-.94, .925, 1.48), (.82, .08, .78), cream, .025)
box("Galley stove", (-1.04, .985, 1.54), (.38, .045, .34), steel, .018)
ring("Galley sink", (-.68, .985, 1.38), .15, .028, brass, (0, 1, 0))
box("Galley locker", (-1.25, 1.48, 1.48), (.22, .78, .72), wood, .025)
box("Port settee base", (-1.00, .36, 2.20), (.66, .48, 1.05), wood, .045)
box("Port settee cushion", (-1.00, .66, 2.20), (.64, .12, 1.00), linen, .055)
box("Port backrest", (-1.28, .90, 2.20), (.10, .55, 1.05), green, .035)
for s in (-1, 1):
    box("Forward berth", (s*.89, .42, 4.15), (.90, .48, 2.20), green, .075)
    box("Berth cushion", (s*.89, .72, 4.15), (.86, .12, 2.14), linen, .055)
    # Low compressed pillow under the cheek; leave the forward hand on the mattress.
    box("Bolster", (s*.96, .812, 4.99), (.55, .064, .28), pillowcase, .032)
box("Hatch coaming", (0, .82, -1.0), (1.10, .22, .85), green)
for i in range(7):
    box("Hatch slat", (-.45+i*.15, .96, -1.0), (.14, .065, .78), wood, .008)
rod("Hatch pull", (-.20, 1.02, -1.24), (.20, 1.02, -1.24), .024, brass)
box("Binnacle", (0, 1.15, -4.58), (.30, 1.05, .32), green)
wheel_parts = [ring("Helm", (0, 1.78, -4.70), .42, .042, wood, (0, 0, 1))]
for i in range(8):
    a = i * math.tau / 8
    wheel_parts.append(rod("Spoke", (0, 1.78, -4.70),
                           (.48*math.cos(a), 1.78+.48*math.sin(a), -4.70), .023, brass))
anchor_parts = [rod("Stock", (-.38, 1.50, 6.92), (.38, 1.50, 6.92), .040, steel),
                rod("Shank", (0, 1.50, 6.55), (0, 1.50, 7.62), .055, steel),
                ring("Shackle", (0, 1.50, 6.55), .09, .022, brass, (0, 1, 0))]
for s in (-1, 1):
    anchor_parts.append(rod("Fluke", (0, 1.50, 7.62), (s*.45, 1.65, 7.18), .070, steel))


def combine(parts, name, pivot=None):
    bpy.ops.object.select_all(action="DESELECT")
    for obj in parts:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    bpy.ops.object.join()
    obj = bpy.context.object
    obj.name = name
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    if pivot:
        bpy.context.scene.cursor.location = point(*pivot)
        bpy.ops.object.origin_set(type="ORIGIN_CURSOR")
    return obj


wheel = combine(wheel_parts, "Wheel", (0, 1.78, -4.70))
anchor = combine(anchor_parts, "Anchor", (0, 1.50, 6.85))
combine([o for o in bpy.context.scene.objects if o not in (wheel, anchor)], "Deckhouse")
bpy.ops.export_scene.gltf(filepath=str(OUT), export_format="GLB")
