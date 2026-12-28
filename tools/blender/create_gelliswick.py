"""Refit Sircher's Svitzer Gelliswick scan. Run in Blender 4.2, --factory-startup.

The scan only covers what was visible from outside the vessel. Keep its UVs,
fenders, winch, bows and shell; replace the fused deckhouse and patch the
unscanned bottom. Emit the walk surfaces and obstacles from the same dimensions
as the render mesh, so the server never needs to open the textured GLB.
"""
import json
import math
import struct
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix

sys.path.insert(0, str(Path(__file__).resolve().parent))
from create_rescue_helicopter import CLOTH, Part, pod
from salinas_yard import (
    ALU, BLACK, DARK, GOLD, INK, NAVY, RED, ROOT, ROPE, STEEL, V, WHITE, X, Y, YELLOW, Z,
    body, box, cleat, export, finish, letter, lifering, light_mount, ring, tube,
)

SOURCE = ROOT / "svitzer_gelliswick_-_fishing_boat_3d_scan.glb"
OUT = ROOT / "assets/models/props"
DECK, CABIN, BRIDGE, ROOF = 2.10, 5.60, 9.10, 12.62
OCHRE, GUNWALE, CREAM = "f4c46e", "182433", "e8e4cf"
PETROL, TEAL, METAL, CARBON = "124946", "227b6e", "bac7bf", "333e45"
TIMBER, HONEY, BLUE, ICE = "7c4830", "b67b4a", "15354b", "9cdbda"
FLOORS, SOLIDS = [], []
WHEEL = Part("Helm", (0, BRIDGE+1.34, 7.45))
RADAR = Part("Radar", (0, 16.34, 6.4))
INSTRUMENTS = Part("PanelLights")
LAMPS = Part("HouseLights")
NAV = Part("RunningLights")
MOUNTS = []


def scan():
    with SOURCE.open("rb") as source:
        source.seek(12)
        size, _ = struct.unpack("<II", source.read(8))
        credits = json.loads(source.read(size))["asset"]["extras"]
    bpy.ops.import_scene.gltf(filepath=str(SOURCE))
    pieces = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    assert len(pieces) == 2 and sum(len(o.data.polygons) for o in pieces) == 150000
    tex = next(n.image for n in pieces[0].data.materials[0].node_tree.nodes if n.type == "TEX_IMAGE")
    tex.name = "GelliswickSurvey"
    mat = bpy.data.materials.new("SvitzerPaint")
    mat.use_nodes = True
    nodes = mat.node_tree.nodes
    bs = next(n for n in nodes if n.type == "BSDF_PRINCIPLED")
    bs.inputs["Roughness"].default_value = .71
    image = nodes.new("ShaderNodeTexImage")
    image.image = tex
    mat.node_tree.links.new(image.outputs["Color"], bs.inputs["Base Color"])
    for obj in pieces:
        mesh = obj.data
        # The two UV batches have the same georeferenced Blender transform.
        mesh.transform(Matrix.Diagonal((-13, -13, 13, 1)) @
                       Matrix.Translation((-11.242, 9.894, -10.248)) @ obj.matrix_world)
        obj.parent = None
        obj.matrix_world = Matrix.Identity(4)
        bm = bmesh.new()
        bm.from_mesh(mesh)

        def keep(p):
            x, z, y = abs(p.x), -p.y, p.z
            if -11.35 < z < -8.75 and y > 1.99 and x > 5.65:
                return False  # boarding gates
            return ((x > 5.88 and y < (3.34 if z < 7 else 5.15)) or
                    (z < -17.13 and y < 3.45) or (z > 11.9 and y < 7.15) or
                    (y < 1.56 and (x > 2 or z < -14 or z > 9)))

        bmesh.ops.delete(bm, geom=[v for v in bm.verts if not keep(v.co)], context="VERTS")
        bm.to_mesh(mesh)
        bm.free()
        mesh.materials.clear()
        mesh.materials.append(mat)
        obj.select_set(True)
    bpy.context.view_layer.objects.active = pieces[0]
    bpy.ops.object.join()
    shell = pieces[0]
    shell.name = "SvitzerGelliswick"
    for k, v in credits.items():
        shell[k] = v
    shell["changes"] = "Waterline, scale, lighting, hull repairs, open decks, interiors and working bridge"
    return shell


def solid(p, size, paint=None, finish="Woodland", bevel=0):
    SOLIDS.append((V(p), V(size)))
    if paint:
        box(p, size, paint, finish, bevel=bevel)


def floor(x, z, width, length, height, paint, depth=.16):
    p, size = V((x, height-depth/2, z)), V((width, depth, length))
    FLOORS.append((p, size))
    box(p, size, paint, "Woodland")


def collision():
    path = OUT / "gelliswick_deck.tres"
    with path.open("w") as f:
        f.write('[gd_resource type="Resource" format=3]\n\n[resource]\n')
        for key, boxes in (("floors", FLOORS), ("solids", SOLIDS)):
            f.write('metadata/'+key+' = Array[AABB]([\n')
            entries = []
            for centre, size in boxes:
                coords = (*list(centre-size*.5), *list(size))
                entries.append("AABB("+", ".join(str(round(n, 4)) for n in coords)+")")
            f.write(",\n".join(entries)+"\n])\n")


def hull():
    # Closed inner skin behind the photogrammetry and below the scan line.
    stations = [(-18.65, 3), (-18.22, 4.95), (-16.9, 5.86), (-14, 6.25),
                (6, 6.32), (11.8, 6.05), (14, 5.68), (16, 4.75), (17.95, 2.9), (18.6, .61)]
    previous = None
    for z, width in stations:
        keel = -1.57+.015*max(0, abs(z)-10)**2
        beam = width*(.95-.42*max(0, z-9)/10)
        section = [(-width, 2.02), (-beam, .01), (-beam*.71, keel), (beam*.71, keel),
                   (beam, .01), (width, 2.02)]
        indices = body.ids([(x, y, z) for x, y in section])
        if previous:
            for k in range(5):
                body.face([previous[k], indices[k], indices[k+1], previous[k+1]],
                          BLACK if k in [0, 4] else "632d2b", "Woodland", flip=True)
        else:
            body.face(indices, DARK, flip=True)
        previous = indices
    body.face(previous, BLACK)
    # The scan has no paint in the centre of the transom.
    box((0, 1.32, -18.67), (4.52, 1.08, .12), GUNWALE, bevel=.05)
    letter("GELLISWICK", (0, 1.49, -18.736), .54)
    letter("S A L I N A S", (0, 1.01, -18.736), .30, pigment=YELLOW)
    # The survey stops at the bow fender, well above the visible waterline.
    bow = [(10, 6.25), (12, 6.26), (14, 5.77), (16, 4.65), (17.7, 3.28), (18.47, 1.72)]
    for s in [-1, 1]:
        for (a, u), (b, v) in zip(bow, bow[1:]):
            body.polygon([(s*u, 1.65, a), (s*u, 3.82, a), (s*v, 3.82, b),
                          (s*v, 1.65, b)], GUNWALE, "Woodland", flip=s<0)
            body.polygon([(0, 3.82, a), (0, 3.82, b), (s*v, 3.82, b),
                          (s*u, 3.82, a)], BLACK, flip=s<0)
    box((0, 2.727, 18.442), (3.44, 2.206, .073), GUNWALE)
    floor(0, -2.7, 12.4, 30, DECK, "913e33", .25)
    solid((0, .15, -2.8), (12.75, 3.45, 29.8))
    solid((0, 1.7, 13.46), (11.94, 5.36, 3.16))
    solid((0, 2.0, 16.11), (9.42, 4.54, 2.16))
    solid((0, 2.28, 17.84), (5.46, 4.52, 1.30))
    solid((0, .71, -17.53), (10.2, 2.91, 1.87))
    solid((0, 2.67, -17.28), (12.15, 1.16, .28), NAVY)
    for z in range(-17, 12):
        box((0, DECK+.001, z), (12.18, .002, .011), "5a312d")
    for side in [-1, 1]:
        # Restore both towing rails except at the red embarkation marks.
        for a, b in [(-17.42, -11.28), (-8.82, 11.91)]:
            length, mid = b-a, (b+a)*.5
            solid((side*6.16, 2.59, mid), (.24, 1.37, length), GUNWALE)
            box((side*6.23, 3.205, mid), (.49, .13, length+.02), INK, bevel=.04)
            for z in range(math.ceil(a), int(b), 2):
                box((side*5.97, 2.63, z), (.17, 1.13, .13), OCHRE, "Woodland")
        box((side*5.79, 2.107, -2.7), (.10, .012, 29.1), OCHRE)
        box((side*5.99, 2.105, -10.05), (.98, .035, 2.46), YELLOW)
        for z in (-11.33, -8.76):
            tube([(side*6.08, 1.9, z), (side*6.08, 3.44, z)], .083, YELLOW)
        p = V((side*6.08, 3.47, -11.33))
        tube([p-Y*.10, p+Y*.10], .137, NAVY)
        tube([p-Y*.052, p+Y*.052], .139, "ffd378", part=NAV)
        MOUNTS.append(light_mount("BoardingPort" if side > 0 else "BoardingStarboard", p))
        for z in [-10.78, -9.32]:
            tube([(side*6.65, -.84, z), (side*6.65, 2.25, z), (side*6.14, 2.39, z)], .056, YELLOW)
        for k in range(9):
            tube([(side*6.7, -.68+k*.331, z) for z in [-10.78, -9.32]], .055, ALU)
        # Name plates are readable even beside the low-resolution survey atlas.
        box((side*6.65, 2.53, 4.6), (.31, 1.065, 8.65), NAVY, bevel=.055)
        letter("SVITZER GELLISWICK", (side*6.807, 2.56, 4.85), .599, -Z*side)
        for z in [-16.15, 10.95]:
            cleat((side*4.8, 2.15, z))
            solid((side*4.8, 2.32, z), (1.15, .49, .56))
        # Recessed towing drum, fairlead and paired hydraulic cylinders.
        p = V((side*3.57, DECK, -14.86))
        solid(p+Y*.83, (2.16, 1.66, 2.1))
        box(p+Y*.18, (2.23, .36, 2.14), INK, bevel=.046)
        tube([p+Y*1.01+X*t for t in [-1.04, 1.04]], .57, BLACK, n=22)
        for t in [-.87, .87]:
            box(p+Y*.64+X*t, (.17, 1.23, 1.5), OCHRE, "Woodland", bevel=.08)
            tube([p+Y*1.01+X*(t+d) for d in [-.06, .06]], .77, INK, n=24)
        for i in range(14):
            ring(p+Y*1.01+X*(i-6.5)*.111, Y, Z, .58, .055, ROPE, n=16)
        lifering((side*5.88, 2.91, -7.12), Z*side)
        for z in [-14.66, -5.8, -.76]:
            centre = V((side*6.828, 1.42, z))
            ring(centre, Z, Y, .678, .187, BLACK)
            for d in [-1, 1]:
                tube([centre+Z*d*.462+Y*.352, (side*6.25, 3.253, z+d*.498)], .04, ROPE)
    # Working deck markings and stern escape.
    for side in (-1, 1):
        for i in range(7):
            box((side*1.94, DECK+.005, -16+i*1.15), (.105, .009, .71), YELLOW)
    for i in range(5):
        box((0, DECK+.007, -9.72+i*.82), (1.3, .011, .08), "eed490")


def stairs(x, z, level):
    n, tread, rise = 14, .35, .25
    # Close the footprint below the flight, including on restored saves.
    solid((x, level+.09, z+n*tread/2), (2.04, .18, (n-2)*tread))
    for i in range(n):
        y, mid = level+(i+1)*rise, z+(i+.5)*tread
        floor(x, mid, 2.04, tread, y, STEEL, .07)
        box((x, y-.146, mid-.16), (2.04, .215, .025), NAVY)
        box((x, y+.002, mid-.131), (2.04, .008, .084), YELLOW)
    for side in (-1, 1):
        a = V((x+side*1.03, level+.04, z))
        b = a+V((0, n*rise, n*tread))
        solid((a+b)*.5+Y*.43, (.12, n*rise+1.28, n*tread))
        for p in range(0, n+1, 2):
            root = a.lerp(b, p/n)
            tube([root-Y*.09, root+Y*1.24], .04, ALU)
        for h in [.64, 1.26]:
            tube([a+Y*h, b+Y*h], .05, YELLOW)
        box((a+b)*.5, (.13, .26, (b-a).length+.14), NAVY, "Woodland",
            rot=Matrix.Rotation(-math.atan2(rise, tread), 3, "X"))
        body.polygon([a, b, b-Y*3.5], INK, flip=side<0)
        body.polygon([a, b, b-Y*3.5], INK, flip=side>0)
    box((x, level+1.68, z+2.49), (2.02, .085, 6.03), NAVY,
        rot=Matrix.Rotation(-math.atan2(rise, tread), 3, "X"))


def lamp(p, size):
    box(p, (size+.17, .103, .36), CARBON, bevel=.025)
    box(V(p)-Y*.066, (size, .073, .231), "f7ecd0", bevel=.027)
    box(V(p)-Y*.071, (size+.009, .08, .242), "ffebc2", part=LAMPS)


def portal(x, y, z, width, title, tone=NAVY, wall=OCHRE):
    solid((x, y+3.142, z), (width, .397, .16), wall)
    for s in [-1, 1]:
        box((x+width*.5*s, y+1.495, z), (.13, 2.99, .29), tone, bevel=.035)
        box((x+width*.5*s, y+.44, z-.157), (.13, .8, .038), YELLOW)
    box((x, y+3.005, z), (width+.16, .12, .29), tone, bevel=.025)
    box((x, y+3.182, z-.291), (width+.26, .338, .128), tone, bevel=.024)
    letter(title, (x, y+3.183, z-.358), min(.263, (width+.1)/len(title)*1.55))


def deckhouse():
    # The two stair flights start on different decks; the second runs
    # through an actual cut in the wheelhouse sole between the cabins.
    stairs(2.91, -9.1, DECK)
    stairs(0, -1.75, CABIN)
    floor(0, 3.15, 8.95, 14.7, CABIN, "786755")
    solid((0, BRIDGE-.08, -2.995), (8.857, .16, 2.41), CREAM)
    for s in [-1, 1]:
        floor(2.699*s, .68, 3.298, 4.94, BRIDGE, "344958")
    floor(0, 6.82, 8.696, 7.34, BRIDGE, "374b55")
    for base in [DECK, CABIN]:
        top = base+3.34
        for s in [-1, 1]:
            x = 4.31*s
            solid((x, base+1.67, 3.15), (.16, 3.34, 14.7))
            for y, h in [(base+.76, 1.52), (base+2.85, .98)]:
                box((x, y, 3.15), (.16, h, 14.7), OCHRE, "Woodland")
            for i in range(6):
                z = -2.975+2.45*i
                for d in [-1, 1]:
                    box((x, base+1.94, z+d*.846), (.16, .84, .758), OCHRE, "Woodland")
                box((x, base+1.94, z), (.032, .84, .94), "9ecdda", "Acrylic")
                for d in [-1, 1]:
                    box((x, base+1.94+d*.43, z), (.248, .114, 1.036), INK, bevel=.015)
                    box((x, base+1.94, z+d*.468), (.248, .86, .10), INK, bevel=.015)
                box((s*4.188, base+1.415, z), (.23, .062, 1.07), TIMBER)
            box((x-s*.097, base+.57, 3.15), (.05, 1.14, 14.7), PETROL if base == DECK else TIMBER)
            for y in [base+1.19, base+3.15]:
                box((x-s*.105, y, 3.15), (.088, .11, 14.7), METAL if base == DECK else HONEY)
            for i in range(7):
                box((x+s*.09, base+1.67, -4.13+2.425*i), (.092, 3.34, .065), "cb9852")
            box((x, top+.035, 3.15), (.65, .18, 14.85), CREAM, "Woodland")
            box((x, base+.23, 3.15), (.234, .432, 14.7), "8d4433", "Woodland")
        solid((0, base+1.67, 10.4), (8.55, 3.34, .17), OCHRE)
        for z in [-3.91, -.35, 3.83, 7.62, 10.1]:
            if base == CABIN and -2 < z < 3.25:
                continue
            box((0, top-.049, z), (8.49, .09, .126), ALU)
        for z in [-4.21, 10.55]:
            box((0, top+.03, z), (9.1, .18, .29), CREAM, "Woodland")
    for s in [-1, 1]:
        solid((s*2.72, DECK+1.67, -4.09), (3.23, 3.34, .16), OCHRE)
        lifering((s*1.788, DECK+1.67, -4.30))
        solid((s*1.132, CABIN+1.67, 5.882), (.147, 3.34, 9.0), CREAM)
        for x in [1.46, 3.92]:
            solid((s*x, CABIN+1.67, 1.55), (.79, 3.34, .16), CREAM)
        portal(s*2.69, CABIN, 1.55, 1.67, "CAMAROTE  0%d" % (1 if s > 0 else 2), wall=CREAM)
        box((s*1.205, CABIN+.54, 5.85), (.056, 1.08, 8.82), TIMBER)
        # Cabin escape lights and rail along the central landing.
        lamp((s*2.79, BRIDGE-.25, -.62), 1.36)
    solid((0, CABIN+1.67, 3.37), (2.14, 3.34, .16), CREAM)
    solid((-1.2375, CABIN+1.67, -4.09), (6.185, 3.34, .16), OCHRE)
    solid((4.1475, CABIN+1.67, -4.09), (.365, 3.34, .16), OCHRE)
    portal(0, DECK, -4.09, 2.21, "MAQUINAS")
    portal(2.91, CABIN, -4.09, 2.11, "CAMAROTES")
    box((0, BRIDGE+.42, -1.92), (2.03, .61, .135), NAVY)
    letter("PUENTE", (0, BRIDGE+.427, -1.991), .379)
    box((0, BRIDGE-.219, -1.924), (2.07, .376, .135), NAVY)
    letter("PUENTE", (0, BRIDGE-.212, -1.994), .313)
    # Fire main, access hatch and life rafts on the forward face.
    box((0, DECK+1.494, 10.536), (1.684, 2.983, .192), NAVY, bevel=.085)
    box((0, DECK+1.47, 10.65), (1.459, 2.788, .119), CREAM, bevel=.046)
    ring((0, DECK+2.163, 10.711), X, Y, .348, .069, INK)
    tube([(0, DECK+2.163, 10.713), (0, DECK+2.163, 10.754)], .33, NAVY, n=20)
    for s in [-1, 1]:
        for h in [.57, 1.04]:
            q = V((s*2.656, CABIN+h, 11))
            tube([q+X*a for a in [-1.18, -1.11, -.95, .95, 1.11, 1.18]],
                 [.16, .26, .309, .309, .26, .16], WHITE, "Woodland", 12)
            for j in [-.64, .64]:
                ring(q+X*j, Y, Z, .309, .05, INK, n=14)
        for dx in [0, .222]:
            tube([(s*(4.07-dx), DECK+.27, 10.673), (s*(4.07-dx), BRIDGE-.26, 10.673),
                  (s*(3.82-dx), BRIDGE-.178, 10.59)], .071, RED if dx else STEEL)
        box((s*2.6, CABIN+2.18, 10.508), (2.16, 1.05, .129), NAVY, bevel=.063)
        for i in range(7):
            box((s*2.6, CABIN+1.82+.118*i, 10.602), (1.99, .048, .117), STEEL)
    # Twin exhaust casings behind the house. Preserve the red variable-pitch
    # propeller motif and dark vents from the original yellow superstructure.
    for s in [-1, 1]:
        p = V((s*3.53, BRIDGE, -2.78))
        for z in [-1.47, 9.97]:
            tube([(s*4.48, DECK+.08, z), (s*4.48, BRIDGE+.19, z)], .071, STEEL)
        tube([p, p+Y*1.82, p+Y*2.03, p+Y*2.35], [.55, .55, .44, .44], OCHRE, "Woodland", 12)
        tube([p+Y*2.31, p+Y*2.64], .477, RED, n=12)
        tube([p+Y*2.45, p+Y*3.02, p+Y*3.26-Z*.21], .342, BLACK, n=12)
        for i in range(9):
            box((s*4.42, CABIN+.94+.188*i, -1.728), (.18, .103, 1.86), INK, bevel=.012)
        box((s*4.458, CABIN+1.75, .31), (.15, 1.6, 1.51), OCHRE)
        for i in range(4):
            a = i*math.pi/2
            box((s*4.555, CABIN+1.75+.36*math.cos(a), .31+.36*math.sin(a)),
                (.04, .64, .28), NAVY, rot=Matrix.Rotation(a+.49, 3, "X"), bevel=.018)
        tube([(s*4.5, CABIN+1.75, .31), (s*4.61, CABIN+1.75, .31)], .16, INK)
    box((-1.06, CABIN+1.6, -4.196), (5.19, 1.08, .12), NAVY, bevel=.04)
    letter("G E L L I S W I C K", (-1.06, CABIN+1.78, -4.262), .54)
    letter("S A L I N A S", (-1.06, CABIN+1.34, -4.262), .31, pigment=YELLOW)
    p = V((0, BRIDGE-.13, -4.62))
    box(p, (1.76, .18, .72), NAVY, bevel=.026)
    box(p-Y*.098, (1.51, .04, .32), "fff2ce", part=NAV)
    MOUNTS.append(light_mount("AftFlood", p-Y*.12))


def sleepers():
    for s in [-1, 1]:
        p = V((s*3.44, CABIN, 7.72))
        solid(p+Y*.34, (1.464, .68, 3.61), TIMBER, bevel=.076)
        box(p+Y*.68, (1.38, .21, 3.49), "ede6d2", bevel=.086)
        box(p+Y*.79-Z*.44, (1.43, .135, 2.58), CLOTH, bevel=.052)
        for z, c in [(-1.28, NAVY), (-1.13, WHITE), (.7, "426269")]:
            box(p+Y*.863+Z*z, (1.40, .06, .11), c, bevel=.016)
        pod(p+Y*.889+Z*1.12, (.614, .144, .372), "ffefce", steps=10)
        for k in [-1.16, 0, 1.16]:
            box(p+Y*.34-X*s*.746+Z*k, (.07, .445, 1.03), HONEY, bevel=.02)
            box(p+Y*.39-X*s*.824+Z*k, (.09, .044, .27), ALU)
        q = V((s*3.66, CABIN, 2.69))
        solid(q+Y*1.39, (1.014, 2.78, 1.66), PETROL, bevel=.042)
        for d in [-1, 1]:
            door = q-X*s*.532+Z*d*.408
            box(door+Y*1.42, (.08, 2.63, .761), "417470", bevel=.027)
            for h in [.42, 2.22]:
                for i in range(4):
                    box(door-X*s*.043+Y*(h+i*.071), (.053, .039, .487), INK)
            box(door+Y*1.51-X*s*.07+Z*d*.215, (.12, .25, .048), GOLD)
        solid((s*3.655, CABIN+.59, 4.67), (1.11, 1.18, 1.80), TIMBER, bevel=.034)
        box((s*3.61, CABIN+1.19, 4.67), (1.247, .115, 1.89), HONEY, bevel=.034)
        for i, color in enumerate([BLUE, RED, CREAM]):
            box((s*3.59, CABIN+1.28+i*.071, 4.24), (.527, .071, .38), color,
                rot=Matrix.Rotation(.17*i, 3, "Y"))
        tube([(s*3.52, CABIN+h, 5.22) for h in [1.24, 1.48, 1.52]], [.106, .118, .12], CREAM)
        # Navigation print and bunk light on the forward bulkhead.
        box((s*2.65, CABIN+2.19, 10.252), (1.94, 1.13, .091), TIMBER)
        box((s*2.65, CABIN+2.19, 10.201), (1.77, .98, .04), ICE)
        for i, rgb in enumerate([NAVY, TEAL, BLUE]):
            box((s*2.65, CABIN+1.93+i*.13, 10.16), (1.68, .122, .022), rgb)
        pod((s*2.30, CABIN+2.44, 10.15), (.166, .166, .019), YELLOW)
        lamp((s*2.74, BRIDGE-.22, 5.31), 1.32)
        lamp((s*3.14, BRIDGE-.22, 8.98), 1.49)
        for z in [3.76, 6.95]:
            box((s*1.25, CABIN+1.14, z), (.147, .116, .55), GOLD)
        for i in range(26):
            box((s*2.72, CABIN+.003, 1.925+i*.322), (2.99, .005, .015), "3f352f")


def valve(c, radius, part=body):
    ring(c, X, Y, radius, radius*.115, RED, part, 18)
    for i in range(3):
        d = X*math.cos(i*2.094)+Y*math.sin(i*2.094)
        tube([c, c+d*radius], radius*.087, RED, part=part, n=6)
    tube([c-Z*.04, c+Z*.17], radius*.224, STEEL, part=part)


def dial(c, r, angle):
    p = V(c)
    tube([p+Z*.077, p], r, INK, n=24)
    tube([p, p-Z*.009], r*.868, CREAM, n=24)
    for i in range(13):
        a = (i-6)*.38
        d = X*math.sin(a)+Y*math.cos(a)
        tube([p-Z*.016+d*f*r for f in [.66, .843]], .011, RED if i >= 10 else INK, n=4)
    tube([p-Z*.024, p-Z*.024+(X*math.sin(angle)+Y*math.cos(angle))*r*.63], .017, RED, n=5)


def machinery():
    for s in [-1, 1]:
        p = V((s*2.425, DECK, 2.82))
        solid(p+Y*1.21, (2.19, 2.42, 6.31))
        for y, w, h, l, c in [(.155, 2.23, .31, 6.43, INK), (.51, 1.88, .40, 6.15, METAL),
                              (1.20, 1.71, 1.19, 5.86, PETROL), (1.72, 1.885, .28, 5.71, TEAL)]:
            box(p+Y*y, (w, h, l), c, "Woodland", bevel=.079)
        for i in range(6):
            q = p+Z*(i-2.5)*.868
            box(q+Y*1.97, (1.79, .39, .758), "398d82", "Woodland", bevel=.054)
            box(q+Y*2.19, (1.61, .076, .592), TEAL, "Enamel", bevel=.025)
            tube([q-X*s*.43+Y*2.26, q-X*s*.46+Y*2.49, q-X*s*.93+Y*2.63], .106, ALU)
            tube([q-X*s*.91+Y*.73, q-X*s*.964+Y*1.34, q-X*s*.89+Y*1.62], .088, GOLD)
            for h in [.82, 1.29, 1.9]:
                tube([q-X*s*.852+Y*h, q-X*s*.98+Y*h], .073, BLACK, n=6)
        for h, dx, radius, color in [(2.61, -.92, .19, METAL), (1.55, -1.024, .055, RED),
                                      (1.12, -1.037, .051, YELLOW), (.66, -1.028, .062, METAL)]:
            q = p+Y*h+X*s*dx
            tube([q-Z*2.816, q+Z*2.96, q+Z*3.38+Y*.43], radius, color, n=10)
            for i in range(4):
                tube([q+Z*(i*1.756-2.56+d) for d in [-.058, .058]], radius*1.21, BLACK)
        front = p-Z*2.84+Y*1.19
        for radius, l, color in [(.743, .183, CARBON), (.621, .256, ALU), (.52, .31, NAVY)]:
            tube([front, front-Z*l], radius, color, n=24)
        for i in range(9):
            a = i*.69813
            b = front-Z*.274+(Y*math.cos(a)+X*math.sin(a))*.572
            tube([b, b-Z*.04], .061, INK, n=6)
        valve(front-Z*.42, .3)
        for z in [7.54, 8.82]:
            q = V((s*3.54, DECK, z))
            solid(q+Y*1.32, (1.23, 2.65, 1.25))
            tube([q+Y*h for h in [.02, .24, 2.31, 2.58]], [.46, .59, .59, .41], STEEL, n=16)
            for h in [.46, 2.08]:
                tube([q+Y*h, q+Y*(h+.18)], .603, YELLOW if z<8 else RED, n=16)
            tube([q+Y*2.47, q+Y*2.87, q+Y*3-Z*.12, q+Y*3-Z*1.74], .078, GOLD)
        for z in [-1.78, 1.79, 5.72, 8.7]:
            lamp((s*1.65, CABIN-.248, z), 1.84)
        for h, col in [(.32, GOLD), (1.22, RED), (2.95, ALU)]:
            tube([(s*4.039, DECK+h, z) for z in [-3.99, 10.26]], .077, col)
        for k in range(2):
            tube([(s*(.78+.257*k), DECK+3.149, z) for z in [-3.98, 10.28]], .054, RED if k else METAL)
        for z in [-2.8, 6.87]:
            box((s*3.98, DECK+1.81, z), (.32, .82, .66), RED, bevel=.061)
            box((s*3.81, DECK+1.81, z), (.025, .44, .44), CREAM)
    box((0, DECK+.008, 3.09), (2.35, .013, 14.20), CARBON)
    for i in range(128):
        box((0, DECK+.02, -3.98+i*.111), (2.25, .018, .046), STEEL)
    for s in [-1, 1]:
        box((s*1.18, DECK+.021, 3.117), (.107, .03, 14.26), YELLOW)
    solid((0, DECK+1.39, 9.96), (4.5, 2.78, .72), PETROL, bevel=.052)
    for i in range(6):
        x = (i-2.5)*.70
        box((x, DECK+1.41, 9.58), (.654, 2.45, .12), "56726d", bevel=.028)
        dial((x, DECK+2.07, 9.49), .248, .82*math.sin(i*4))
        for j in range(3):
            box((x, DECK+.60+j*.21, 9.489), (.42, .087, .096), CARBON)
            tube([(x+(j-1)*.168, DECK+1.49, z) for z in [9.52, 9.402]], .06,
                 [RED, GOLD, "65ed85"][j], part=INSTRUMENTS)
    letter("CONTROL    /    DIESEL", (0, DECK+2.956, 10.28), .33, pigment=NAVY)


def bridge():
    # Canted wheelhouse glazing with separately painted mullions.
    rail = [(-3.9, -1.73), (-3.9, 8.63), (-2.26, 10.34), (2.26, 10.34),
            (3.9, 8.63), (3.9, -1.73), (-3.9, -1.73)]
    solid((0, BRIDGE+1.68, -1.726), (7.8, 3.36, .164))
    solid((0, BRIDGE+1.68, 10.36), (7.81, 3.36, .164))
    for s in [-1, 1]:
        solid((s*3.914, BRIDGE+1.68, 4.32), (.167, 3.36, 12.06))
        solid((s*3.276, BRIDGE+.84, 9.51), (1.24, 1.68, 1.62))
    for (x1, z1), (x2, z2) in zip(rail, rail[1:]):
        a, b = V((x1, BRIDGE, z1)), V((x2, BRIDGE, z2))
        d = (b-a).normalized()
        normal = d.cross(Y)
        rot = Matrix.Rotation(-math.atan2(d.z, d.x), 3, "Y")
        w = (b-a).length
        panes = max(1, round(w/1.545))
        for y, h, depth, c in [(.491, .982, .196, OCHRE), (1.008, .13, .274, INK),
                                (3.158, .41, .356, OCHRE), (3.407, .108, .88, CREAM)]:
            box((a+b)*.5+Y*y, (w+.21, h, depth), c, "Woodland", rot=rot, bevel=.016)
        for i in range(panes):
            p, q = a.lerp(b, i/panes), a.lerp(b, (i+1)/panes)
            box(p+Y*2.007, (.16, 2.007, .21), NAVY, rot=rot, bevel=.022)
            box(p+Y*2.007+normal*.112, (.11, 2.007, .099), OCHRE, rot=rot, bevel=.018)
            box((p+q)*.5+Y*2.0, (w/panes-.092, 1.95, .018), "8fced5", "Acrylic", rot=rot)
            box((p+q)*.5+Y*2.926, (w/panes-.021, .146, .214), INK, rot=rot)
    solid((0, ROOF-.091, 4.31), (8.32, .182, 12.52), CREAM)
    for s in [-1, 1]:
        # Chart benches, binoculars and a marked stair opening.
        solid((3.16*s, BRIDGE+.617, 1.89), (1.32, 1.234, 4.54), TIMBER, bevel=.041)
        box((3.127*s, BRIDGE+1.248, 1.89), (1.44, .11, 4.64), HONEY, bevel=.047)
        box((3.13*s, BRIDGE+1.31, 2.38), (1.16, .016, 1.86), CREAM)
        for i in range(6):
            box(((2.72+.16*i)*s, BRIDGE+1.323, 2.38), (.008, .006, 1.79), BLUE)
        tube([(2.9*s, BRIDGE+1.334, 1.62), (3.42*s, BRIDGE+1.334, 2.39),
              (2.87*s, BRIDGE+1.334, 3.22)], .018, RED)
        for h in [.55, 1.23]:
            tube([(s*1.053, BRIDGE+h, z) for z in [-1.63, 3.16]], .05, GOLD)
        for i in range(5):
            tube([(s*1.053, BRIDGE+h, -1.62+i*1.185) for h in [0, 1.23]], .037, STEEL)
        for z in [1, 5.1, 8.7]:
            lamp((s*2.32, ROOF-.244, z), 1.57)
    # Helm, wheel and engine telegraphs.
    solid((0, BRIDGE+.574, 8.67), (5.49, 1.148, 1.70), INK, bevel=.139)
    box((0, BRIDGE+1.122, 8.68), (5.61, .102, 1.815), HONEY, bevel=.044)
    box((0, BRIDGE+1.305, 7.994), (1.32, .76, .575), NAVY, bevel=.055)
    for s in [-1, 1]:
        p = V((s*1.836, BRIDGE+1.528, 8.53))
        box(p, (1.05, .766, .244), BLACK, bevel=.064)
        box(p-Z*.13, (.922, .624, .034), "08211f")
        for i in range(3):
            ring(p-Z*.152, X, Y, .098*(i+1), .008, "3ca97f", INSTRUMENTS, 24)
        for i in range(8):
            q = p-Z*.172+X*(math.cos(i*8)*.322)+Y*(math.sin(i*4)*.226)
            box(q, (.041, .033, .014), YELLOW, part=INSTRUMENTS)
        for i in range(6):
            box((s*(1.436+i*.166), BRIDGE+1.226, 7.995), (.092, .099, .118),
                ["4df6a1", YELLOW, WHITE][i%3], part=INSTRUMENTS)
        dial((s*.991, BRIDGE+1.366, 8.02), .225, -.62*s)
        tube([(s*.932, BRIDGE+1.162, 7.95), (s*.932, BRIDGE+1.42, 7.73)], .034, STEEL)
        pod((s*.932, BRIDGE+1.42, 7.73), (.081, .082, .082), RED)
    c = WHEEL.centre
    solid(c, (1.0, 1.0, .135))
    tube([c+Z*.006, c+Z*.5], .101, ALU)
    ring(c, X, Y, .456, .041, "3f2820", WHEEL, 48)
    for i in range(6):
        r = X*math.cos(i*math.pi/3)+Y*math.sin(i*math.pi/3)
        tube([c, c+r*.45], .023, ALU, part=WHEEL)
    tube([c+Z*.031, c-Z*.076], .123, GOLD, part=WHEEL, n=18)
    tube([c-Z*.058, c-Z*.093], .081, NAVY, part=WHEEL, n=18)
    letter("SVITZER    /    02", (0, BRIDGE+1.598, 7.698), .119)


def rig():
    for s in [-1, 1]:
        for x in [2.86, 3.75]:
            tube([(s*x, ROOF, 5.4), (s*x, ROOF+.76, 5.4)], .064, INK)
            pod((s*x, ROOF+.862, 5.4), (.262, .297, .262), CREAM)
        p = V((s*3.91, ROOF+.137, 8.54))
        box(p, (.496, .31, .58), NAVY)
        pod(p+Y*.32, (.19, .251, .19), RED if s>0 else "00ce80", part=NAV)
        MOUNTS.append(light_mount("BowPort" if s > 0 else "BowStarboard", p+Y*.32))
        tube([(s*2.022, ROOF, 3.04), (s*2.022, ROOF+3.603, 3.04)], [.068, .021], WHITE)
        for z in [-.97, 2.31, 9.57]:
            tube([(s*3.81, ROOF, z), (s*3.81, ROOF+.735, z)], .042, STEEL)
        for h in [.377, .74]:
            tube([(s*3.81, ROOF+h, -1.05), (s*3.81, ROOF+h, 9.6), (0, ROOF+h, 10.28)], .038, ALU)
        # Red fire monitors characteristic of the original tug.
        p = V((s*2.204, ROOF, 7.71))
        tube([p, p+Y*.35, p+Y*.56, p+Y*1.05, p+Y*1.39+Z*.4, p+Y*1.64+Z*1.2],
             [.36, .36, .174, .174, .201, .166], RED, "Enamel", 14)
        tube([p+Y*1.64+Z*1.18, p+Y*1.74+Z*1.53], [.19, .115], INK)
        valve(p+Y*.802-Z*.37, .228)
    p = V((0, ROOF, 4.85))
    tube([p, p+Y*1.21, p+Y*8.85, p+Y*9.14], [.36, .22, .102, .092], INK, n=16)
    for i, h in enumerate([1.13, 3.17, 4.62, 6.32, 8.71]):
        half = 2.39-i*.39
        q = p+Y*h
        tube([q-X*half, q+X*half], .075, INK)
        for s in [-1, 1]:
            r = q+X*s*half
            tube([q-Y*.481, r, r+Y*.246], .038, METAL)
            pod(r+Y*.336, (.133, .174, .133), WHITE)
    q = RADAR.centre
    tube([p+Y*2.94, q-Y*.533, q], .143, NAVY)
    box(q, (3.562, .285, .391), CREAM, part=RADAR, bevel=.049)
    box(q-Z*.192, (2.622, .173, .053), NAVY, part=RADAR)
    pod(p+Y*9.264, (.114, .154, .114), WHITE, part=NAV)
    MOUNTS.append(light_mount("Masthead", p+Y*9.264))


def build():
    finish()
    shell = scan()
    body.name = "GelliswickRefit"
    hull()
    deckhouse()
    machinery()
    sleepers()
    bridge()
    rig()
    collision()
    export(OUT / "gelliswick.glb",
           [shell]+[part.mesh() for part in (body, WHEEL, RADAR, INSTRUMENTS, LAMPS, NAV)]+MOUNTS)


if __name__ == "__main__":
    build()
