"""Aurora's hull, deck, cabin and moving fittings, in ship-local metres.

The sailing rig remains animated in Godot. Hull sections and walk surfaces
are mirrored in LargeSailboat.gd and checked against this exported mesh.
"""
import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
from aurora_hull import BOW, SECTIONS, STERN, hull_beam, hull_sheer, hull_x, keel_y, shell_point
from aurora_instruments import build_dials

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
navy = material("Midnight blue enamel", (.012, .046, .067), .15, .28)
bottom_paint = material("Copper antifouling", (.16, .033, .018), rough=.65)
red = material("Signal red", (.68, .028, .012), rough=.36)
starboard = material("Starboard green", (.008, .36, .087), rough=.19)
glow = material("Opal glass", (.93, .73, .44), rough=.24)
dial = material("Instrument enamel", (.006, .014, .018), .08, .32)
nav_jewel = material("Nav pilot", (.018, .10, .087), rough=.16)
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


def lerp(a, b, t):
    return a + (b - a) * t


def cabin_beam(z):
    return min(1.44, hull_beam(z) - .56)


def floor_beam(z):
    return min(cabin_beam(z) - .06, hull_x(.60,z) - .075)


def deck_y(x, z):
    return hull_sheer(z) + .045 * (1 - (x / hull_beam(z)) ** 2)


def clamp01(v):
    return max(0.0, min(1.0, v))


def roof_width(z):
    # Tumblehome at the shoulders, round into the timber aft bulkhead.
    corner = 1 - math.sqrt(1 - clamp01((1.02-z)/.24)**2)
    return cabin_beam(z) * (.91 - .17*clamp01((z-2.75)/2.45)**2) - .10*corner


def roof_y(x, z):
    # Keep the crown high over the standing aisle and roll off over the bunks.
    t = clamp01((z-1.95)/3.25)
    u = x / roof_width(z)
    crown = 3.82 - .29*t**2.7 - .036*clamp01((1.90-z)/1.12)**2
    # Fade the transverse camber into the sweep of the curved windshield.
    return crown - (.155*u*u+.035*u**6)*(1-.88*t**4)


def fair(x, y, z):
    # Rake the windshield and wrap it around both cheeks. The deformation
    # dies out at deck level, so neither the sole nor the side decks move.
    t = clamp01((z-2.5)/2.70)
    h = clamp01((y-hull_sheer(z))/(roof_y(0,z)-hull_sheer(z)))
    u = abs(x)/cabin_beam(z)
    return x, y, z-t*t*(.32*h**1.45 + 1.30*u**3*h)


def roof_point(x, z):
    return fair(x, roof_y(x,z), z)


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


def build_timber_hull():
    # Both topsides share a keel and the end-caps use the exact same stations.
    # Run a boot stripe through the sections, without a second skin to z-fight.
    def section(z):
        lift = .65*((z-STERN)/(BOW-STERN))**13
        heights = [lerp(keel_y(z), .21+lift, i/6) for i in range(7)]
        heights.extend([.34+lift, .375+lift])
        heights.extend(lerp(.375+lift, hull_sheer(z), i/14) for i in range(1, 15))
        return heights

    parts = []
    stations = [lerp(STERN, BOW, i/SECTIONS) for i in range(SECTIONS+1)]
    for side in (-1, 1):
        rows = [[shell_point(side, y, z) for y in section(z)] for z in stations]
        skin = grid_mesh("Fair topsides", rows, planking, side < 0, "side")
        for mat in (bottom_paint, navy, cream):
            skin.data.materials.append(mat)
        for poly in skin.data.polygons:
            band = poly.index % (len(rows[0])-1)
            poly.material_index = 1 if band < 6 else (2 if band == 6 else 3 if band == 7 else 0)
            poly.use_smooth = True
        parts.append(skin)
    for z in (STERN, BOW):
        rows = [[shell_point(s, y, z) for s in (-1, 1)] for y in section(z)]
        end = grid_mesh("Transom" if z == STERN else "Stem", rows,
                        planking if z == STERN else brass, z == STERN, "front")
        if z == STERN:
            for mat in (bottom_paint, navy, cream):
                end.data.materials.append(mat)
            for poly in end.data.polygons:
                if poly.index < 8:
                    poly.material_index = 1 if poly.index < 6 else poly.index - 4
        parts.append(end)
    hull = combine(parts, "TimberHull")
    bm = bmesh.new()
    bm.from_mesh(hull.data)
    bmesh.ops.remove_doubles(bm, verts=list(bm.verts), dist=.00001)
    # Only the sheer can be open. In particular, no hairline gap at the stem.
    assert sum(e.is_boundary for e in bm.edges) == 2 * SECTIONS + 2
    assert all(e.is_boundary or e.is_contiguous for e in bm.edges)
    bm.to_mesh(hull.data)
    bm.free()
    return hull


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


lanterns = []


def lantern(name, x, y, z, lens, heading, sector):
    """Stern and sidelights. Keep the lens pivot for Godot's light and flare."""
    rod("Lamp socket", (x,y-.04,z), (x,y+.045,z), .099, navy, 24)
    lanterns.append(rod(name, (x,y+.045,z), (x,y+.185,z), .085, lens, 32))
    rod("Lamp hood", (x,y+.185,z), (x,y+.22,z), .105, navy, 28)
    for h in (.043, .185):
        ring("Lantern rim", (x,y+h,z), .092, .009, brass, (0,1,0))
    shield = []
    for i in range(33):
        a = math.radians(heading + sector/2 + (360-sector)*i/32)
        shield.append([(x+.098*math.sin(a), y+h, z+.098*math.cos(a)) for h in (.042,.187)])
    grid_mesh("Sector screen", shield, navy)


def gunwale_caps():
    for side in (-1, 1):
        rows = []
        for i in range(SECTIONS+1):
            z = lerp(STERN, BOW, i / SECTIONS)
            outer = hull_beam(z) + .025
            inner = max(hull_beam(z) - .12, .01)
            y = hull_sheer(z)
            rows.append([(side * outer, y - .07, z), (side * outer, y + .025, z),
                         (side * inner, y + .025, z), (side * inner, y - .025, z)])
        grid_mesh("Cruiser gunwale", rows, wood, side < 0)
        # Stanchions land on the cap. A stainless pulpit sweeps down toward
        # the roller and a double wire follows the narrowing side decks.
        last = None
        for z in (-7.25, -5.70, -3.80, -1.80, .24, 2.18, 3.96, 5.42, 6.26, 6.94, 7.33):
            x = side*(hull_beam(z)-.054)
            y = hull_sheer(z)+.023
            h = .66 if z < 6.94 else .66-(z-6.94)*.34
            rod("Rail foot", (x,y,z), (x,y+.045,z), .054, steel, 10)
            rod("Stanchion", (x,y,z), (x,y+h,z), .017, steel, 10)
            cap = [(x,y+h*.49,z), (x,y+h,z)]
            if last:
                for a, b in zip(last, cap):
                    rod("Lifeline", a, b, .018 if z > 5.42 or z < -5 else .007, steel, 8)
            last = cap
        rod("Bow pulpit return", last[1], (side*.14,2.16,7.49), .019, steel)
        lantern("PortLens" if side > 0 else "StarboardLens", side*(hull_beam(6.26)-.054),
                hull_sheer(6.26)+.69, 6.26, red if side > 0 else starboard, side*56.25, 112.5)
        rod("Stern arch", (side*.34,1.72,STERN), (side*.085,2.30,STERN), .022, steel)
    rod("Transom cap", (-1.79,1.71,STERN), (1.79,1.71,STERN), .049, wood)
    lantern("SternLens", 0, 2.325, STERN, cream, 180, 135)


def build_cruiser_deck():
    # An uninterrupted cockpit well leads to the companionway. No raised
    # deck spans the corridor where the player's feet remain at .68.
    full_deck_panel("Aft deck", STERN, -5.8, 12)
    full_deck_panel("Foredeck", 5.20, BOW, 32)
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
            box("Cockpit backrest", (side*1.335, 1.42, z), (.085, .36, 1.34), green, .035)
            box("Seat piping", (side*.88, 1.18, z), (.008, .012, 1.29), linen, .003)
            box("Seat locker", (side*.855, .91, z), (.018, .32, 1.22), wood, .008)
            rod("Locker pull", (side*.834,.98,z-.09), (side*.834,.98,z+.09), .017, brass, 10)
        box("Cockpit side coaming", (side*1.40, 1.12, -3.47), (.08, .96, 4.20), cream, .018)
        # Four broad, visible steps up to each side deck at the forward well.
        for i, x in enumerate([.83, 1.04, 1.25, 1.46]):
            top = lerp(.68, deck_y(1.57, .10), (i+1)/4)
            box("Side deck step", (side*x, top-.065, .12), (.23, .13, .94), wood, .012)
        for z in (-.50, .70):
            rod("Cockpit grabrail", (side*.72, 1.48, z), (side*1.75, 2.38, z), .022, steel)
    box("Cockpit aft coaming", (0, 1.12, -5.80), (2.72, .96, .10), cream, .018)
    for side in (-1, 1):
        for i in range(3):
            z = -6.06-i*.41
            box("Lazarette slat", (side*.83, deck_y(.83,z)+.014,z), (1.27,.04,.38), wood, .018)
        for z in (-6.9, -5.96):
            ring("Flush pull", (side*.54,deck_y(.54,z)+.037,z), .065,.012,brass,(0,1,0))


build_cruiser_deck()


def wall_x(z, y):
    sheer = hull_sheer(z)
    if y < sheer:
        return lerp(floor_beam(z), cabin_beam(z), clamp01((y-.6)/(sheer-.6)))
    rim = roof_width(z)
    t = clamp01((y-sheer)/(roof_y(rim,z)-sheer))
    return lerp(cabin_beam(z), rim, t*(.55+.45*t))


def top_station(z):
    # Slanted mullions fan out from the centre window.
    return z + .34*math.sin(math.tau*(z-.78)/4.42)


def glazing(z, u):
    """A single loft from the sole to the roof, including the curved windscreen."""
    def surface(y, at=z):
        return fair(u*wall_x(at,y), y, at)

    def sill(at):
        return 2.065 + .36*clamp01((at-2.1)/3.1)**2 + .12*clamp01((1.9-at)/.88)**2

    def head(at):
        return (roof_y(u*roof_width(at),at) - .18 - .11*clamp01((2.25-at)/1.47)**2
                - .185*clamp01((at-2.5)/2.7)**2)

    top = top_station(z)
    lip = roof_y(u*roof_width(top),top)
    row = [surface(y) for y in (.60, 1.25, hull_sheer(z), sill(z)-.135, sill(z)-.07, sill(z)-.053)]
    radius = .13*clamp01((z-.78)/.26)*clamp01((1.46-z)/.42)**2
    for i in range(9):
        at = lerp(z,top,i/8)
        end = radius*(1-math.sin(math.pi*i/8))**2
        row.append(surface(lerp(sill(at), head(at), i/8), at+end))
    row.extend([surface(head(top)+.055, top), surface(lip-.075, top), roof_point(u*roof_width(top),top)])
    return row


def glazed_panel(name, rows, clear, flip, uv):
    panel = grid_mesh(name, rows, cream, flip, uv)
    for mat in (wood, navy, glass, brass):
        panel.data.materials.append(mat)
    for poly in panel.data.polygons:
        i, band = divmod(poly.index, len(rows[0])-1)
        if band in (0,3):
            poly.material_index = 1
        elif band == 4:
            poly.material_index = 4
        elif 5 <= band <= 14:
            poly.material_index = 3 if 6 <= band <= 13 and clear(i) else 2
        poly.use_smooth = True


pillars = [(2.32, 2.415), (3.62, 3.705)]
z_rows = sorted(set([.78, .796, .83, .89, 1.04, 1.14, 5.20] +
                    [z for pair in pillars for z in pair] +
                    [lerp(.78, 5.20, i/48) for i in range(1,48)]))
sections = [i/16 for i in range(-16,17)]
for s in (-1, 1):
    rows = [glazing(z,s) for z in z_rows]
    glazed_panel("Panoramic side", rows, lambda i: z_rows[i] >= 1.04 and
                 not any(a <= z_rows[i] < b for a,b in pillars), s < 0, "side")
    for a,b in pillars:
        stile = glazing((a+b)/2,s)
        for v,w in zip(stile[6:14],stile[7:15]):
            rod("Portlight stile", v, w, .013, steel, 8)
    previous = None
    for i in range(21):
        z = lerp(.91, 4.65, i/20)
        foot = Vector(roof_point(s*roof_width(z)*.78,z))
        p = foot + Vector((0, .055+.085*math.sin(math.pi*i/20)**.5, 0))
        if previous:
            rod("Roof handrail", previous, p, .024, wood, 10)
        if i % 5 == 0:
            rod("Handrail foot", foot, p, .015, steel, 8)
        previous = p

glazed_panel("Raked windscreen", [glazing(5.20,u) for u in sections],
             lambda i: i not in (15,16), False, "front")
# A projecting brow shades the instruments. Sweep its ends back inboard of
# the side steps; a full-width overhang would clip sailors on those steps.
roof_rows = []
for i in range(8,0,-1):
    roof_rows.append([(u*roof_width(.78), roof_y(u*roof_width(.78),.78)-.045*(i/8)**2,
                       .78-(.11+.69*(1-u*u)**3)*i/8) for u in sections])
for z in z_rows:
    at = top_station(z)
    roof_rows.append([roof_point(u*roof_width(at),at) for u in sections])
roof = grid_mesh("Cambered coachroof", roof_rows, cream, True)
for poly in roof.data.polygons:
    poly.use_smooth = True
solid = roof.modifiers.new("Coachroof lining", "SOLIDIFY")
solid.thickness = .055
bpy.context.view_layer.objects.active = roof
bpy.ops.object.modifier_apply(modifier=solid.name)
# Continuous rolled drip edge and the thin brass reveal under the brow.
rim = roof_rows[0][:-1] + [row[-1] for row in roof_rows[:-1]] + \
      roof_rows[-1][:0:-1] + [row[0] for row in roof_rows[:0:-1]]
edge = []
for i,p in enumerate(rim):
    tangent = Vector(rim[(i+1)%len(rim)]) - Vector(rim[i-1])
    outward = Vector((tangent.z,0,-tangent.x)).normalized()
    edge.append([Vector(p)+outward*w-Vector((0,h,0)) for w,h in
                 ((-.012,.004), (.050,.003), (.088,.024), (.093,.048),
                  (.087,.076), (.076,.090), (.06,.109), (-.024,.081))])
lip = grid_mesh("Rolled eaves", edge + edge[:1], cream)
lip.data.materials.append(brass)
lip.data.materials.append(navy)
for poly in lip.data.polygons:
    band = poly.index % (len(edge[0])-1)
    poly.material_index = 0 if band < 4 else (1 if band == 4 else 2)
    poly.use_smooth = True

ring("Mast collar", (0, roof_y(0,2.62)+.02, 2.62), .17, .026, steel, (0, 1, 0))
rod("Cabin mast column", (0, .60, 2.62), (0, 3.78, 2.62), .166, wood, 24)
ring("Mast boot", (0, .65, 2.62), .17, .025, brass, (0, 1, 0))
for y in (1.12, 2.26, 3.53):
    ring("Mast band", (0,y,2.62), .166,.011,brass,(0,1,0))
for side, jamb in [(-1,-.05),(1,1.15)]:
    ends = [p for p in glazing(.78,side) if p[1] < 3.50]
    ends.append((side*wall_x(.78,3.50),3.50,.78))
    grid_mesh("Companionway sides", [[(jamb,y,.78), (x,y,z)] for x,y,z in ends], planking, side > 0, "front")
    box("Companionway jamb", (jamb, 2.07, .78), (.08, 2.94, .14), wood, .018)
    rod("Entry grab handle", (jamb,1.73,.67), (jamb,2.56,.67), .021, brass)
    for y in (1.73, 2.56):
        rod("Handle stand", (jamb,y,.66), (jamb,y,.78), .019, brass)
grid_mesh("Companionway crown", [[(x,3.50+.09*(1-clamp01(abs(x-.55)/.60)**3),.78)
          for x in (u*wall_x(.78,3.50) for u in sections)],
          roof_rows[8]], planking, True, "front")
arch = []
for u in sections:
    x = .55+.64*u
    y = 3.555-.15*abs(u)**6
    arch.append([(x,y,.711),(x,y+.07,.711),(x,y+.07,.85),(x,y,.85),(x,y,.711)])
grid_mesh("Arched lintel", arch, wood)
# Recessed three-instrument console. Only the moving parts need their own pivots.
box("Console escutcheon", (-.70,2.635,.756), (1.076,1.401,.111), brass, .055)
box("Enamel fascia", (-.70,2.635,.702), (1.055,1.38,.066), navy, .033)
for x in (-1.171,-.229):
    for y in (2.00,3.27):
        rod("Panel screw", (x,y,.68), (x,y,.66), .016, brass, 12)
        box("Screw cut", (x,y,.659), (.022,.004,.002), dial, 0)
for x,y,r in ((-.45,3.01,.205), (-.95,3.01,.205), (-.70,2.35,.236)):
    rod("Instrument body", (x,y,.68), (x,y,.64), r+.022, dial, 64)
    ring("Instrument bezel", (x,y,.642), r+.01, .014, brass, (0,0,1))
    ring("Chapter ring", (x,y,.635), r-.004, .004, steel, (0,0,1))
    read_y = 2.702 if y > 3 else 2.025
    box("Readout rim", (x,read_y,.661), (.443,.122,.025), steel, .012)
    box("Readout glass", (x,read_y,.648), (.426,.106,.018), dial, .008)
    if y > 3:
        rod("Needle hub", (x,y,.634), (x,y,.605), .020, brass, 24)
        rod("Needle cap", (x,y,.606), (x,y,.601), .010, dial, 16)
for x,mat in ((-.326,glow),(-1.074,nav_jewel)):
    ring("Pilot rim", (x,2.385,.656), .035,.008,brass,(0,0,1))
    rod("Pilot lamp", (x,2.385,.663), (x,2.385,.649), .033,mat,24)
box("Switch housing", (-.326,2.201,.656), (.155,.201,.044), dial, .017)
rocker = box("CabinSwitch", (-.326,2.201,.625), (.116,.161,.05), cream, .013)
box("Clinometer", (-1.074,2.12,.66), (.223,.214,.029), dial, .014)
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
box("Galley cabinet", (-.94, 1.12, 1.42), (.76, 1.04, 1.03), wood, .035)
for y in (.84, 1.17, 1.50):
    box("Drawer", (-.55,y,1.42), (.045,.30,.96), green, .016)
    rod("Drawer pull", (-.51,y+.08,1.34), (-.51,y+.08,1.50), .02, brass)
box("Galley worktop", (-.94, 1.68, 1.42), (.82, .08, 1.09), cream, .025)
box("Galley stove", (-.94, 1.747, 1.67), (.65, .055, .51), navy, .018)
for x in (-1.095,-.815):
    ring("Burner",(x,1.78,1.70),.11,.012,steel,(0,1,0))
    rod("Hob control", (x,1.78,1.48), (x,1.82,1.48), .035, steel)
rod("Pan", (-.815,1.787,1.70), (-.815,1.855,1.70), .146, steel, 32)
rod("Pan lining", (-.815,1.854,1.70), (-.815,1.862,1.70), .133, navy, 32)
rod("Pan handle", (-.71,1.84,1.71), (-.52,1.89,1.85), .023, wood)
heat = ring("GalleyHeat", (-.815,1.797,1.70), .151, .012, red, (0,1,0))
ring("Galley sink", (-.89, 1.724, 1.15), .191, .019, steel, (0, 1, 0))
rod("Basin", (-.89,1.72,1.15), (-.89,1.728,1.15), .183, navy, 32)
rod("Sink tap",(-1.14,1.72,1.15),(-1.14,2.0,1.15),.018,steel,10)
rod("Tap neck",(-1.14,2.0,1.15),(-.95,2.0,1.15),.018,steel,10)
rod("Spout",(-.95,2.0,1.15),(-.95,1.94,1.15),.018,steel,10)
box("Galley locker", (-1.16, 2.70, 1.42), (.26, .72, 1.02), wood, .025)
for z in (1.18, 1.66):
    box("Upper locker", (-1.014,2.70,z), (.033,.63,.445), cream, .013)
    rod("Locker knob", (-1.00,2.47,z), (-.96,2.47,z), .023, brass)
box("Port settee base", (-1.00, .84, 2.20), (.66, .48, 1.05), wood, .045)
box("Port settee cushion", (-1.00, 1.14, 2.20), (.64, .12, 1.00), linen, .055)
box("Port backrest", (-1.28, 1.38, 2.20), (.10, .55, 1.05), green, .035)
for s in (-1, 1):
    rows = []
    for i in range(25):
        z = lerp(3.20,5.10,i/24)
        outer = wall_x(z,1.25)-.075
        rows.append([(s*.385,1.25,z),(s*outer,1.25,z)])
    mattress = grid_mesh("Tapered berth cushion",rows,linen,s>0)
    mod = mattress.modifiers.new("Cushion thickness","SOLIDIFY")
    mod.thickness = .13
    bpy.context.view_layer.objects.active=mattress
    bpy.ops.object.modifier_apply(modifier=mod.name)
    grid_mesh("Berth front", [[(s*.385,.60,3.20),(s*.385,1.16,3.20)],
                             [(s*.385,.60,5.1),(s*.385,1.16,5.1)]], wood, s<0)
    rod("Berth rail", (s*.384,1.15,3.21), (s*.384,1.15,5.09), .018, wood)
    box("Bolster", (s*.61, 1.285, 4.72), (.42, .065, .28), pillowcase, .032)
    for z in (3.45,3.50,3.55):
        box("Breton stripe", (s*.77,1.253,z), (.752,.005,.02), green, 0)
    rod("Reading lamp bracket", fair(s*.55,2,5.18), (s*.55,2,5.04), .024, brass)
    rod("Reading lamp base", (s*.55,2,5.07), (s*.55,2,5.035), .083, brass)
    rod("Reading lamp", (s*.55,2,5.035), (s*.55,1.90,4.955), .054, glow)
for z in (1.72, 3.60, 4.68):
    _, peak, z = roof_point(0,z)
    h = peak-.075
    ring("Dome bezel", (0,h,z),.138,.019,brass,(0,1,0))
    rod("Cabin light",(0,h-.01,z),(0,h+.01,z),.13,glow,24)
# Flush locker lid keeps the companionway free of knee-high furniture.
box("Hatch coaming", (0, .674, -1.0), (1.10, .018, .85), wood, .008)
rod("Hatch pull", (-.12, .698, -1.24), (.12, .698, -1.24), .012, steel)
box("Binnacle", (0, 1.15, -4.58), (.30, 1.05, .32), green)
# Raise the card above the tips of the spokes, even when turning the wheel.
binnacle = (0, 2.28, -4.50)
rod("Binnacle neck", (0,1.65,-4.5), (0,2.12,-4.5), .12, navy, 28)
for y in (1.69, 2.07):
    ring("Binnacle ferrule", (0,y,-4.5), .12,.013,brass,(0,1,0))
rod("Binnacle compass", (0,2.10,-4.5), binnacle, .17, navy, 36)
ring("Compass rim", binnacle, .17,.016,brass,(0,1,0))
wheel_parts = [ring("Helm", (0, 1.78, -4.70), .42, .042, wood, (0, 0, 1))]
for i in range(8):
    a = i * math.tau / 8
    wheel_parts.append(rod("Spoke", (0, 1.78, -4.70),
                           (.48*math.cos(a), 1.78+.48*math.sin(a), -4.70), .023, brass))
wheel_parts.append(rod("Helm boss", (0,1.78,-4.76), (0,1.78,-4.56), .088, brass, 24))
# Trolling rod on the aft coaming. Its pivot and last eye also drive the
# line in Godot; keep the fixed socket in the non-animated deck batch.
rod_socket = Vector((-.87, 1.74, -5.80))
rod("Rod bracket", (-.87,1.56,-5.80), rod_socket, .065, steel)
ring("Deck flange", (-.87,1.60,-5.80), .085,.019,brass,(0,1,0))
rod_axis = Vector((-.61, 2.14, -1.70))


def on_rod(t):
    return rod_socket + t*rod_axis


rod_parts = []
for i, (a,b,r,mat) in enumerate([(0,.19,.034,wood),(.19,.25,.032,navy),(.25,.30,.032,wood),
                                  (.30,.54,.018,navy),(.54,.81,.013,navy),(.81,.98,.009,navy),
                                  (.98,1,.011,red)]):
    rod_parts.append(rod("Rod blank", on_rod(a), on_rod(b), r, mat, 10))
for t in (.19,.30,.45,.61,.76,.89,1.0):
    rod_parts.append(ring("Guide", on_rod(t)+Vector((0,-.016,-.022)),.024,.006,brass,rod_axis))
spool = on_rod(.205) + Vector((0,-.048,-.058))
for dx, r, mat in [(0,.064,navy),(-.045,.079,brass),(.045,.079,brass)]:
    half = .044 if not dx else .009
    rod_parts.append(rod("Reel", spool+Vector((dx-half,0,0)), spool+Vector((dx+half,0,0)),r,mat))
rod_parts.append(rod("Crank", spool+Vector((.06,0,0)),spool+Vector((.085,-.118,0)),.014,steel))
rod_parts.append(rod("Grip", spool+Vector((.085,-.118,0)),spool+Vector((.15,-.118,0)),.02,wood))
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
ring("Mainsheet traveller block", (0, 4.02, 1.05), .07, .018, steel, (1, 0, 0))
for side in (-1, 1):
    rod("Traveller pedestal", (side*.55, roof_y(side*.55,1.05), 1.05),
        (side*.55, 3.92, 1.05), .024, steel)
    rod("Traveller rail", (side*.55, 3.92, 1.05), (0, 3.92, 1.05), .024, steel)
    ring("Sheet turning block", (side*1.40, 4.02, .50), .055, .014, steel, (1,0,0))
    rod("Turning block stand", (side*1.40, deck_y(side*1.40,.50), .50),
        (side*1.40, 3.96, .50), .022, steel)
    rod("Block brace", (side*1.40, 3.72, .50), roof_point(side*1.18, .82), .021, steel)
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
fishing_rod = combine(rod_parts, "FishingRod", rod_socket)
moving = (wheel, anchor, fishing_rod, heat, rocker, *lanterns)
combine([o for o in bpy.context.scene.objects if o not in moving], "Deckhouse")
combine(build_dials(material, binnacle), "PanelPrint", (-.70,2.635,.633))
build_timber_hull()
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
    # Assemble the separate animated rig and brasswork for inspection only.
    bpy.ops.import_scene.gltf(filepath=str(OUT.with_name("cruiser_details.glb")))
    bpy.ops.import_scene.gltf(filepath=str(OUT.with_name("sailboat.glb")))
    parts = bpy.data.objects
    for name in ("Hull","DeckAndRails","Cockpit","Hardware","QuarterNamePort",
                 "QuarterNameStarboard","TillerArm","TillerExtensionMesh","Fenders"):
        parts[name].hide_render = parts[name].hide_viewport = True
    parts["Sailboat"].scale = (1.9,2.1,1.70)
    parts["Boom"].location.z += .66
    parts["MainSail"].scale.z = .92
    parts["Jib"].location += parts["Jib"].rotation_quaternion @ Vector((0,0,1.15))
    parts["Jib"].scale.z = .86
    heat.hide_render = heat.hide_viewport = True
    scene=bpy.context.scene
    bpy.ops.object.camera_add(location=point(22,15,16))
    camera=bpy.context.object
    camera.rotation_euler=(point(0,7,0)-camera.location).to_track_quat("-Z","Y").to_euler()
    camera.data.type="ORTHO"
    camera.data.ortho_scale=26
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
    scene.render.engine="CYCLES"
    scene.cycles.samples=8
    scene.cycles.use_denoising=True
    preview = OUT.parents[3] / "build/tmp/aurora-preview"
    for arg in sys.argv:
        if arg.startswith("--preview-output="):
            preview = Path(arg.split("=", 1)[1])
    preview.mkdir(parents=True, exist_ok=True)
    scene.render.filepath=str(preview/"aurora-blender.png")
    bpy.ops.wm.save_as_mainfile(filepath=str(preview/"aurora.blend"))
    if "--render" in sys.argv:
        bpy.ops.render.render(write_still=True)
