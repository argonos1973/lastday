"""Aurora's fitted deck and cabin, in final ship-local metres.

The sailing rig remains animated in Godot. Hull sections and walk surfaces
are mirrored in LargeSailboat.gd and checked against this exported mesh.
"""
import math
import sys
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


cream = material("Warm ivory paint", (.82, .80, .72), rough=.65)
green = material("Petrol upholstery", (.045, .15, .18), rough=.8)
wood = material("Varnished iroko trim", (.40, .23, .105), rough=.55)
planking = material("Iroko planking", (.48, .28, .12), rough=.62)
brass = material("Weathered brass", (.68, .42, .14), .74)
steel = material("Galvanized steel", (.26, .32, .34), .78)
linen = material("Sailcloth", (.72, .66, .46), rough=.85)
pillowcase = material("Sea mist cotton", (.24, .37, .38), rough=.9)
glass = material("Smoked glazing", (.025, .075, .095), .15, .12)
deckpaint = material("Oyster nonslip deck", (.70, .68, .60), rough=.82)
seam = material("Teak caulking", (.055, .043, .026), rough=.95)
wood_image = bpy.data.images.load(str(OUT.parent / "rowboat_animated_rowboat_wood_diff_2k.jpg"),
                                 check_existing=True)
for finish in (planking,):
    texture = finish.node_tree.nodes.new("ShaderNodeTexImage")
    texture.image = wood_image
    shader = next(n for n in finish.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    finish.node_tree.links.new(texture.outputs["Color"], shader.inputs["Base Color"])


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
    if mat == planking:
        uv = o.data.uv_layers.active
        for face in o.data.polygons:
            for loop in face.loop_indices:
                p = o.matrix_world @ o.data.vertices[o.data.loops[loop].vertex_index].co
                uv.data[loop].uv = (-p.y * .33, p.x * .65)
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
    return (z + 7.45) / 15.0


def hull_beam(z):
    return max(smooth_table(BASE_HALF_BEAM, clamp01(base_t_at_z(z))) * SCALE_X - .07, .02)


def hull_sheer(z):
    return smooth_table(BASE_SHEER, clamp01(base_t_at_z(z))) * SCALE_Y


def cabin_beam(z):
    return min(1.44, hull_beam(z) - .56)


def hull_x(y, z):
    keel = smooth_table([(0, .12), (.2, -.12), (.45, -.22), (.7, -.18),
                         (.85, -.02), (.95, .25), (1, .55)], clamp01(base_t_at_z(z))) * SCALE_Y - .15
    f = clamp01((y - keel) / (hull_sheer(z) - keel)) ** (1 / 1.05)
    return hull_beam(z) * math.sin(f * math.pi * .5) ** .82


def floor_beam(z):
    return min(cabin_beam(z) - .06, hull_x(.60,z) - .075)


def deck_y(x, z):
    return hull_sheer(z) + .045 * (1 - (x / hull_beam(z)) ** 2)


def roof_y(x, z):
    # A low, cambered coachroof with a swept fore end rather than a box.
    crown = 2.66 - .25 * clamp01((z - 3.3) / 1.9)
    return crown - .16 * (x / max(.1, cabin_beam(z) * .88)) ** 2


def clamp01(v):
    return max(0.0, min(1.0, v))


def grid_mesh(name, rows, mat, flip=False, uv_plane="deck"):
    verts = []
    uv_vals = []
    faces = []
    for row in rows:
        for p in row:
            uv_vals.append((p[2] * .33, p[0] * .65) if uv_plane == "deck"
                           else (p[2] * .33, p[1] * .65) if uv_plane == "side"
                           else (p[0] * .33, p[1] * .65))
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


def side_deck_panel(name, z0, z1, x_inner, side, samples=32):
    rows = []
    for i in range(samples + 1):
        z = lerp(z0, z1, i / samples)
        outer = hull_beam(z)
        inner = x_inner(z) if callable(x_inner) else x_inner
        rows.append([(side * inner, deck_y(inner, z), z), (side * outer, deck_y(outer, z), z)])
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
    # An uninterrupted cockpit well leads to the companionway. No raised
    # deck spans the corridor where the player's feet remain at .68.
    full_deck_panel("Aft deck", -7.45, -5.8, 8)
    full_deck_panel("Foredeck", 5.20, 7.48, 20)
    for side in (-1, 1):
        side_deck_panel("Cockpit side deck", -5.8, .78, 1.44, side)
        side_deck_panel("Cabin side deck", .78, 5.20, cabin_beam, side)
    gunwale_caps()
    box("Cockpit sole", (0, .635, -2.51), (2.88, .09, 6.58), planking, .018)
    for x in range(-9, 10):
        box("Cockpit caulking", (x * .145, .681, -2.51), (.006, .002, 6.54), seam, 0)
    for side in (-1, 1):
        box("Cockpit bench", (side*1.10, .91, -3.47), (.48, .48, 4.20), cream, .035)
        for z in [-4.86, -3.47, -2.08]:
            box("Cockpit bench cushion", (side*1.10, 1.18, z), (.44, .08, 1.34), green, .035)
        box("Cockpit side coaming", (side*1.40, 1.12, -3.47), (.08, .96, 4.20), cream, .018)
        # Four broad, visible steps up to each side deck at the forward well.
        for i, x in enumerate([.83, 1.04, 1.25, 1.46]):
            top = lerp(.68, deck_y(1.57, .10), (i+1)/4)
            box("Side deck step", (side*x, top-.065, .12), (.23, .13, .94), wood, .012)
        for z in (-.50, .70):
            rod("Cockpit grabrail", (side*.72, 1.48, z), (side*1.75, 2.38, z), .022, steel)
    box("Cockpit aft coaming", (0, 1.12, -5.80), (2.72, .96, .10), cream, .018)


build_cruiser_deck()

def wall_x(z, y):
    sheer = hull_sheer(z)
    if y < sheer:
        return lerp(floor_beam(z), cabin_beam(z), clamp01((y-.6)/(sheer-.6)))
    return cabin_beam(z) * lerp(1, .88, clamp01((y-sheer)/(roof_y(0,z)-sheer)))


z_rows = sorted(set([.78, 1.22, 2.20, 3.04, 4.35, 5.20] +
                    [lerp(.78, 5.20, i/48) for i in range(49)]))
for s in (-1, 1):
    for za, zb in zip(z_rows, z_rows[1:]):
        for ya, yb in [(.60, 1.78), (1.78, 1.98), (1.98, 2.26), (2.26, 2.60)]:
            window = ya == 1.98 and (1.22 <= za < 2.20 or 3.04 <= za < 4.35)
            rows = []
            for z in (za, zb):
                cap = roof_y(cabin_beam(z)*.88, z)
                rows.append([(s*wall_x(z, min(y,cap)), min(y,cap), z) for y in (ya,yb)])
            obj = grid_mesh("Swept portlight" if window else "Fitted cabin liner", rows,
                            glass if window else cream, s > 0, "side")
            for face in obj.data.polygons:
                face.use_smooth = True
    # Handrails follow the roof taper, with short feet rather than a heavy fence.
    previous = None
    for i in range(21):
        z = lerp(1.02, 4.80, i/20)
        x = s*cabin_beam(z)*.72
        p = (x, roof_y(x,z)+.13, z)
        if previous:
            rod("Roof handrail", previous, p, .024, wood, 10)
        if i % 5 == 0:
            rod("Handrail foot", (x,roof_y(x,z),z), p, .013, steel, 8)
        previous = p

roof_rows = []
for z in z_rows:
    width = cabin_beam(z)*.88
    roof_rows.append([(lerp(-width,width,i/12), roof_y(lerp(-width,width,i/12),z),z)
                      for i in range(13)])
roof = grid_mesh("Cambered coachroof", roof_rows, cream, True)
for poly in roof.data.polygons:
    poly.use_smooth = True
solid = roof.modifiers.new("Coachroof lining", "SOLIDIFY")
solid.thickness = .055
bpy.context.view_layer.objects.active = roof
bpy.ops.object.modifier_apply(modifier=solid.name)
# Tapered forward end: no full-width rectangular panel outside the bow.
grid_mesh("Forward bulkhead", [[(-wall_x(5.2,y),y,5.2), (wall_x(5.2,y),y,5.2)]
                               for y in [.6,1.25,1.78,2.05,roof_y(cabin_beam(5.2)*.88,5.2)]],
          cream, uv_plane="front")
ring("Mast collar", (0, roof_y(0,2.62)+.02, 2.62), .17, .026, steel, (0, 1, 0))
rod("Cabin mast column", (0, .60, 2.62), (0, 2.66, 2.62), .128, wood, 20)
ring("Mast boot", (0, .65, 2.62), .17, .025, brass, (0, 1, 0))
# Puerta baja de compañía: hay que agacharse al pasar. El hueco es ancho para
# el personaje del juego, pero el lintel queda a altura de crucero real.
box("Aft bulkhead port", (-.74, 1.57, .78), (1.40, 1.94, .11), wood)
box("Aft bulkhead starboard", (1.295, 1.57, .78), (.29, 1.94, .11), wood)
box("Companionway lintel", (.55, 2.19, .78), (1.28, .22, .12), wood)
box("Companionway jamb", (1.15, 1.37, .78), (.08, 1.54, .13), wood)
box("Companionway jamb", (-.05, 1.37, .78), (.08, 1.54, .13), wood)
for y in (.88, 1.02, 1.16, 1.30):
    box("Louvre", (-.76, y, .715), (.72, .055, .045), brass)
# Shallow sill into the raised sole; deep stairs previously put the actor
# below the rounded hull, especially at the forward berths.
for z, top in ((.91, .68), (1.13, .64), (1.35, .60)):
    box("Companionway step", (.55, top-.06, z), (1.10, .12, .20), wood, .018)
for side in (-1, 1):
    rod("Companionway handrail", (.55+side*.49, 1.28, .82), (.55+side*.49, 1.42, 1.46), .022, brass)
# Piso interior bajo, dentro del casco. La distribución deja el paso franco
# por estribor: cocina a babor-popa, pequeño sofá a babor y dos literas de
# proa separadas por un pasillo central. El mástil queda en la parte abierta.
grid_mesh("Cabin sole", [[(-floor_beam(z),.60,z),(floor_beam(z),.60,z)] for z in z_rows], planking, True)
for i in range(-7,8):
    x = i*.16
    for a,b in zip(z_rows,z_rows[1:]):
        if abs(x)+.006 < min(floor_beam(a),floor_beam(b)):
            box("Cabin caulking",(x,.602,(a+b)/2),(.005,.002,b-a),seam,0)
box("Galley cabinet", (-.94, .99, 1.48), (.76, .78, .72), wood, .035)
box("Galley worktop", (-.94, 1.405, 1.48), (.82, .08, .78), cream, .025)
box("Galley stove", (-1.04, 1.465, 1.54), (.38, .045, .34), steel, .018)
for z in (1.44,1.65):
    ring("Burner",(-1.04,1.49,z),.085,.012,steel,(0,1,0))
ring("Galley sink", (-.68, 1.465, 1.38), .15, .028, brass, (0, 1, 0))
rod("Sink tap",(-.73,1.45,1.21),(-.73,1.70,1.21),.014,steel,10)
box("Galley locker", (-1.25, 1.96, 1.48), (.22, .62, .72), wood, .025)
box("Port settee base", (-1.00, .84, 2.20), (.66, .48, 1.05), wood, .045)
box("Port settee cushion", (-1.00, 1.14, 2.20), (.64, .12, 1.00), linen, .055)
box("Port backrest", (-1.28, 1.38, 2.20), (.10, .55, 1.05), green, .035)
for s in (-1, 1):
    rows = []
    for i in range(25):
        z = lerp(3.20,5.10,i/24)
        outer = wall_x(z,1.25)-.075
        rows.append([(s*.30,1.25,z),(s*outer,1.25,z)])
    mattress = grid_mesh("Tapered berth cushion",rows,linen,s>0)
    mod = mattress.modifiers.new("Cushion thickness","SOLIDIFY")
    mod.thickness = .13
    bpy.context.view_layer.objects.active=mattress
    bpy.ops.object.modifier_apply(modifier=mod.name)
    grid_mesh("Berth front", [[(s*.30,.60,3.20),(s*.30,1.16,3.20)],
                             [(s*.30,.60,5.1),(s*.30,1.16,5.1)]], wood, s<0)
    box("Bolster", (s*.61, 1.285, 4.72), (.47, .065, .28), pillowcase, .032)
# Flush locker lid keeps the companionway free of knee-high furniture.
box("Hatch coaming", (0, .674, -1.0), (1.10, .018, .85), wood, .008)
rod("Hatch pull", (-.12, .698, -1.24), (.12, .698, -1.24), .012, steel)
box("Binnacle", (0, 1.15, -4.58), (.30, 1.05, .32), green)
wheel_parts = [ring("Helm", (0, 1.78, -4.70), .42, .042, wood, (0, 0, 1))]
for i in range(8):
    a = i * math.tau / 8
    wheel_parts.append(rod("Spoke", (0, 1.78, -4.70),
                           (.48*math.cos(a), 1.78+.48*math.sin(a), -4.70), .023, brass))
# A stock anchor carried over the stem roller. The shackle is the animation
# pivot; Godot rotates the shank down and keeps the crown on the seabed.
anchor_parts = [box("Forged anchor shank", (0, 2.14, 7.67), (.065, .085, .84), steel, .014),
                rod("Anchor crown", (-.32, 2.14, 8.08), (.32, 2.14, 8.08), .050, steel),
                ring("Anchor shackle", (0, 2.14, 7.25), .063, .014, steel, (1, 0, 0))]
for s in (-1, 1):
    fluke = grid_mesh("Forged anchor fluke",
                     [[(s*.03, 2.12, 8.08), (s*.43, 2.12, 8.12)],
                      [(s*.26, 2.24, 7.56), (s*.32, 2.24, 7.56)]], steel, s > 0)
    thickness = fluke.modifiers.new("Forged plate", "SOLIDIFY")
    thickness.thickness = .025
    bpy.context.view_layer.objects.active = fluke
    bpy.ops.object.modifier_apply(modifier=thickness.name)
    bevel(fluke, .008)
    anchor_parts.append(fluke)
    box("Bow roller cheek", (s*.12, 2.10, 7.43), (.045, .16, .72), steel, .018)
    for z in (-5.95, -.55, 5.55):
        x = s * (hull_beam(z)-.15)
        y = deck_y(x,z)
        rod("Mooring cleat foot",(x,y,z),(x,y+.09,z),.028,steel,10)
        rod("Mooring cleat",(x,y+.09,z-.14),(x,y+.09,z+.14),.026,steel,10)
    # Readable nameplates distinguish the cruiser from the little sloop.
    bpy.ops.object.text_add()
    label = bpy.context.object
    label.name = "Aurora nameplate"
    label.data.body = "AURORA"
    label.data.align_x = "CENTER"
    label.data.size = .22
    label.data.extrude = .001
    label.data.materials.append(brass)
    bpy.ops.object.convert(target="MESH")
    for v in label.data.vertices:
        tx,ty,tz=v.co
        y,z=1.38+ty,-5.20-s*tx
        v.co=point(s*(hull_x(y,z)+.012+tz),y,z)
rod("Stern towing cleat foot",(0,deck_y(0,-7.23),-7.23),(0,deck_y(0,-7.23)+.09,-7.23),.028,steel,10)
rod("Stern towing cleat",(-.16,deck_y(0,-7.23)+.09,-7.23),(.16,deck_y(0,-7.23)+.09,-7.23),.026,steel,10)
rod("Stem chain roller", (-.11, 2.12, 7.74), (.11, 2.12, 7.74), .055, brass)
box("Windlass mounting", (0, 2.04, 6.65), (.38, .10, .48), wood)
rod("Windlass spindle", (-.22, 2.20, 6.65), (.22, 2.20, 6.65), .10, steel)
for x in (-.17, .17):
    ring("Windlass gypsy", (x, 2.20, 6.65), .12, .018, brass, (1, 0, 0))
# Sheets run over the coachroof, through outboard guides, then to the cockpit.
ring("Mainsheet traveller block", (0, 2.90, 1.05), .07, .018, steel, (1, 0, 0))
for side in (-1, 1):
    rod("Traveller pedestal", (side*.55, roof_y(side*.55,1.05), 1.05),
        (side*.55, 2.80, 1.05), .024, steel)
    rod("Traveller rail", (side*.55, 2.80, 1.05), (0, 2.80, 1.05), .024, steel)
    ring("Sheet turning block", (side*1.40, 2.90, .50), .055, .014, steel, (1,0,0))
    rod("Turning block stand", (side*1.40, deck_y(side*1.40,.50), .50),
        (side*1.40, 2.84, .50), .022, steel)
    rod("Sheet winch", (side*1.40, 1.78, -.65), (side*1.40, 1.94, -.65), .09, brass)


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
anchor = combine(anchor_parts, "Anchor", (0, 2.14, 7.25))
combine([o for o in bpy.context.scene.objects if o not in (wheel, anchor)], "Deckhouse")
# Runtime uses this same already-imported wood scan. Avoid embedding a second
# 2k texture in the GLB; keep the image links for the Blender inspection scene.
wood_links = []
for finish in (planking,):
    for link in list(finish.node_tree.links):
        if link.to_socket.name == "Base Color":
            wood_links.append((finish, link.from_socket, link.to_socket))
            finish.node_tree.links.remove(link)
bpy.ops.export_scene.gltf(filepath=str(OUT), export_format="GLB")
for finish, source, target in wood_links:
    finish.node_tree.links.new(source, target)

if "--save-blend" in sys.argv:
    # Section-matched exterior for inspection; not a second exported hull.
    for s in (-1,1):
        for low, high, mat in [(0,1,planking)]:
            rows=[]
            for i in range(65):
                z=lerp(-7.45,7.55,i/64)
                t=clamp01(base_t_at_z(z))
                keel=smooth_table([(0,.12),(.2,-.12),(.45,-.22),(.7,-.18),
                                  (.85,-.02),(.95,.25),(1,.55)],t)*SCALE_Y-.15
                rows.append([(s*hull_beam(z)*math.sin(f*math.pi*.5)**.82,
                              lerp(keel,hull_sheer(z),f**1.05),z)
                             for f in [lerp(low,high,j/8) for j in range(9)]])
            hull=grid_mesh("Preview hull",rows,mat,s>0,"side")
            for face in hull.data.polygons: face.use_smooth=True
    scene=bpy.context.scene
    bpy.ops.object.camera_add(location=point(11,8,-13))
    camera=bpy.context.object
    camera.rotation_euler=(point(0,1.2,0)-camera.location).to_track_quat("-Z","Y").to_euler()
    camera.data.type="ORTHO"
    camera.data.ortho_scale=18
    scene.camera=camera
    bpy.ops.object.light_add(type="AREA",location=point(2,12,-4))
    bpy.context.object.data.energy=1800
    bpy.context.object.data.shape="DISK"
    bpy.context.object.data.size=9
    scene.world=bpy.data.worlds.new("Marine daylight")
    scene.world.use_nodes=True
    background=next(n for n in scene.world.node_tree.nodes if n.type=="BACKGROUND")
    background.inputs["Color"].default_value=(.32,.42,.53,1)
    background.inputs["Strength"].default_value=.65
    scene.render.resolution_x=1400
    scene.render.resolution_y=1000
    scene.render.resolution_percentage=100
    preview = OUT.parents[3] / "build/tmp/aurora-preview"
    for arg in sys.argv:
        if arg.startswith("--preview-output="):
            preview = Path(arg.split("=", 1)[1])
    preview.mkdir(parents=True, exist_ok=True)
    scene.render.filepath=str(preview/"aurora-blender.png")
    bpy.ops.wm.save_as_mainfile(filepath=str(preview/"aurora.blend"))
    if "--render" in sys.argv:
        bpy.ops.render.render(write_still=True)
