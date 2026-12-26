"""Author Base Lince's vehicles in Blender, one GLB per invocation.

blender -b --factory-startup --python-exit-code 1 -P create_lince_fleet.py -- apache
Reuse the transport's vertex paint, contact shading and Godot coordinates:
+Y is up, -Z is forward. All animated parts have identity bind rotations.
"""
import math
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Matrix, Vector as V

sys.path.insert(0, str(Path(__file__).resolve().parent))
from create_rescue_helicopter import (
    ALU, BLACK, CLOTH, DARK, GASKET, GLASS, GREY, OLIVE, RED, ROOT, SAND, STEEL, WHITE, X, Y,
    YELLOW, Z, Part, body, box, color, label, marker, mats, packed_image, patterns, pod, tube,
)

OUT = ROOT / "assets/models/props"
ARMOR, SHADE, EDGE, FABRIC = "818a65", "656e51", "a2ac82", CLOTH
TYRE, TREAD = "191c1c", "282928"
PI = math.pi


def livery(name, swatches, strength):
    """A single UV field runs across all hatches, cowls and bevels. Leave
    rubber, badges, rivets and optics out of the paint pass."""
    old = patterns["Woodland"]
    w, h = old.size
    rgba = np.array(old.pixels[:], dtype=np.float32).reshape(h, w, 4)
    field = rgba[:, :, :3].mean(axis=2)
    rng = np.random.default_rng(8301)
    y, x = np.indices((h, w))
    grain = rng.normal(0, .027, (h, w))
    drip = rng.normal(0, .019, (1, w)) * np.cos(y*.041 + x*.035)
    scuff = .13 * (rng.random((h, w)) < .018) + .085*np.maximum(0, np.sin(y*.522+x*.013)-.82)
    wear = np.clip(.96 - strength*(.55-field) + grain + drip - scuff, .27, 1)
    rgba[:, :, :3] = wear[:, :, None]
    tex = next(n for n in mats["Woodland"].node_tree.nodes if n.type == "TEX_IMAGE")
    tex.image = packed_image(name+"Patina", rgba)
    paints = set(map(color, swatches))
    for index, (rgb, key, smooth) in enumerate(body.data):
        if rgb in paints and key != "Acrylic":
            body.data[index] = (rgb, "Woodland", smooth)


def studs(points, axis, size=.012, tint=ALU):
    for p in map(V, points):
        tube([p, p+axis*size*.8], size, tint, n=6)


def loft(rows, color, part=body):
    """Chamfered armour sections from nose to tail: z, half beam, keel, top."""
    prev = None
    for z, w, low, high in rows:
        h = high - low
        ring = part.ids([(x*w, low+h*t, z) for x, t in (
            (.65, 0), (1, .23), (1, .72), (.67, 1),
            (-.67, 1), (-1, .72), (-1, .23), (-.65, 0))])
        if prev:
            for j in range(8):
                part.face([prev[j-1], prev[j], ring[j], ring[j-1]], color)
        else:
            part.face(ring[::-1], color)
        prev = ring
    part.face(prev, color)


def glazing(corners, radius=.035):
    body.polygon(corners, GLASS, "Acrylic")
    tube(corners + corners[:2], radius, GASKET, "Matte", 6)


def tyre(part, at, r, width, side, blocks=24):
    def axle(x):
        return at + X*(x*width*side)

    tube([axle(x) for x in (-.51, -.47, -.32, .32, .47, .51)],
         [r*a for a in (.69, .83, .955, .955, .83, .69)], TYRE, "Matte", blocks, part)
    for i in range(blocks):
        spin = Matrix.Rotation(2*PI*i/blocks, 3, "X")
        for sign in (-1, 1):
            offset = V((sign*width*.215, .935*r, sign*r*.031))
            rot = spin @ Matrix.Rotation(sign*.23, 3, "Y")
            box(at + spin @ offset, (width*.48, r*.125, r*4.55/blocks), TREAD, rot=rot, part=part)
    for a, b, size, tint in [(.498, .522, .59, GASKET), (.519, .54, .514, GREY),
                             (.538, .549, .46, SHADE), (.545, .583, .212, STEEL), (.58, .61, .139, ARMOR)]:
        tube([axle(a), axle(b)], r*size, tint, n=20, part=part)
    for i in range(8):
        offset = Matrix.Rotation(i*PI/4, 3, "X") @ (Y*r*.335)
        tube([axle(.54)+offset, axle(.58)+offset], r*.047, ALU, n=6, part=part)


def seat(hip):
    box(hip-Y*.18, (.52, .14, .51), GASKET, bevel=.035)
    box(hip-Y*.1, (.495, .1, .48), FABRIC, bevel=.042)
    tilt = Matrix.Rotation(.1, 3, "X")
    box(hip + Z*.27 + Y*.27, (.49, .77, .14), GASKET, rot=tilt, bevel=.052)
    box(hip + Z*.22 + Y*.28, (.45, .69, .12), FABRIC, rot=tilt, bevel=.05)
    box(hip + Z*.32 + Y*.73, (.33, .25, .15), BLACK, bevel=.052)
    for s in [-1, 1]:
        box(hip + Z*.16 + Y*.27 + X*(s*.17), (.046, .65, .027), SHADE, rot=tilt)
        box(hip + Z*.13 + Y*.22 + X*(s*.17), (.065, .057, .03), ALU, bevel=.004)


def cockpit():
    # Tandem seats and stepped glazing; three folded troop seats aft of the mast.
    pilot, front = V((0, 1.48, -1.10)), V((0, 1.1, -2.5))
    marker("PilotSeat", pilot)
    marker("FrontSeat", front)
    for hip in (pilot, front, V((-.49, 1.04, .1)), V((.49, 1.04, .1)), V((0, 1.04, 1.03))):
        seat(hip)
    for i, hip in enumerate((pilot, front)):
        p = hip + V((0, .385, -.848))
        tilt = Matrix.Rotation(-.38, 3, "X")
        up, face = tilt @ Y, tilt @ Z
        box(p-Y*.172-Z*.07, (1.045, .58, .17), GASKET, bevel=.053)
        box(p, (1.125, .385, .1), BLACK, rot=tilt, bevel=.044)
        box(p+up*.195, (1.177, .053, .19), GASKET, rot=tilt, bevel=.017)
        if i == 0:
            marker("DisplayMount", p+face*.056, tilt=-.38)
        for s in [-1, 1]:
            q = p + X*(s*.274)
            box(q+face*.052, (.413, .241, .015), DARK, rot=tilt)
            if i:
                for j in range(5):
                    box(q+face*.062+up*(.079-.038*j), (.312-.033*j, .011, .007), "5ccba8", rot=tilt)
            for j in range(8):
                for dy in [-.15, .15]:
                    t = q + X*((j-3.5)*.055) + up*dy + face*.056
                    box(t, (.035, .02, .018), GREY if j else YELLOW, rot=tilt, bevel=.003)
            for j in range(4):
                t = p + X*(s*.51) + up*((j-1.5)*.079) + face*.05
                tube([t, t+face*.032], .022, STEEL, n=10)
        pivot = hip + V((.07, -.28, -.43))
        stick = Part("CopilotCyclic" if i else "Cyclic", pivot)
        grip = pivot + V((0, .593, .03))
        tube([pivot-Y*.08, pivot+Y*.11, grip-Y*.105, grip], [.048, .024, .018, .018], STEEL, part=stick)
        tube([grip-Y*.11, grip+Y*.072], .031, BLACK, "Matte", 12, stick)
        box(grip+Y*.081, (.087, .065, .083), GASKET, part=stick, bevel=.017)
        box(grip+Y*.081+Z*.043, (.038, .031, .013), RED, part=stick)
        marker("StickGrip" if not i else "FrontGrip", grip-pivot, stick.mesh())
    pivot = pilot + V((-.41, -.005, .17))
    lift = Part("Collective", pivot)
    grip = pilot + V((-.375, .245, -.395))
    tube([pivot, grip, grip+X*.092], .025, STEEL, part=lift)
    tube([grip-X*.082, grip+X*.082], .029, BLACK, part=lift)
    marker("LiftGrip", grip-pivot, lift.mesh())
    for side, name in [(-1, "PedalLeft"), (1, "PedalRight")]:
        pedal = Part(name, pilot+V((.15*side, -.26, -.79)))
        box(pedal.centre+V((0, -.16, -.16)), (.18, .042, .32), GASKET, part=pedal, bevel=.013)
        pedal.mesh()
    for s in (-1, 1):
        points = [(s*x, y, z) for x, y, z in (
            (.52, 1.38, -3.76), (.55, 2.24, -3.05), (.57, 2.29, -2.02),
            (.63, 2.69, -1.53), (.66, 2.71, -.61), (.83, 2.28, -.29))]
        for i in range(len(points)-1):
            p, q = points[i:i+2]
            y = 1.33 if i < 2 else 1.56
            corners = [(p[0], y, p[2]), p, q, (q[0], y, q[2])]
            glazing(corners if s > 0 else corners[::-1])
        for i in (0, 2):
            p, q = points[i:i+2]
            corners = [(0, p[1], p[2]), (0, q[1], q[2]), q, p]
            glazing(corners if s > 0 else corners[::-1], .022)
        for z, w, y in [(-2.54, .56, 2.26), (-1.07, .65, 2.71)]:
            box((0, y+.012, z), (2*w, .08, 1.025), SHADE, bevel=.032)
            box((s*w, y+.04, z), (.068, .081, 1.02), EDGE, bevel=.018)
        for z, x, y in [(-2.5, .62, 1.26), (-1.19, .69, 1.42)]:
            box((s*x, y, z), (.094, .21, .97), SHADE, bevel=.028)
            box((s*(x+.051), y+.01, z+.2), (.045, .036, .21), SAND, bevel=.01)
        box((s*.82, 1.39, .615), (.084, .61, 1.77), ARMOR, bevel=.032)
        box((s*.82, 1.88, .6), (.073, .44, 1.55), DARK, bevel=.024)
        for z in (.14, .95):
            box((s*.86, 1.87, z), (.024, .39, .69), "304647", bevel=.01)
    box((0, 2.18, .62), (1.71, .26, 1.87), SHADE, bevel=.06)


def turbines_and_wings(s):
    # Outboard turboshafts with recessed intakes, slit exhausts and heat shields.
    x = s*1.06
    tube([(x, 2.15, z) for z in (-.43, -.24, .96, 1.82, 2.3)],
         [.385, .487, .48, .419, .287], ARMOR, "Enamel", 14)
    for a, b, r, col in [(-.45, -.38, .393, GREY), (-.486, -.45, .36, DARK),
                          (-.492, -.486, .245, GASKET), (-.56, -.49, .178, OLIVE)]:
        tube([(x, 2.15, a), (x, 2.15, b)], r, col, n=20)
    for i in range(16):
        spin = Matrix.Rotation(i*PI/8, 3, "Z")
        box(V((x, 2.15, -.488))+spin@(Y*.286), (.012, .135, .018), GREY, rot=spin)
    box((s*1.18, 2.29, 2.08), (.74, .41, .9), SHADE, bevel=.11)
    box((s*1.18, 2.34, 2.521), (.637, .26, .12), STEEL, bevel=.053)
    box((s*1.18, 2.34, 2.581), (.54, .19, .04), DARK, bevel=.017)
    for j in range(9):
        box((s*1.523, 2.17, .08+j*.106), (.036, .27, .047), BLACK,
            rot=Matrix.Rotation(.34, 3, "X"))
    box((s*2.13, 1.43, .985), (2.57, .16, 1.08), ARMOR,
        rot=Matrix.Rotation(-s*.085, 3, "Y"), bevel=.052)
    box((s*3.345, 1.44, 1.11), (.125, .25, 1.46), SHADE, bevel=.054)
    box((s*3.371, 1.45, .534), (.129, .11, .235), RED if s<0 else "5aa897")
    for u in [1.83, 2.8]:
        box((s*u, 1.235, .94), (.17, .41, .83), GASKET, bevel=.04)
    # Static loadout under both wings. Only the chin turret is playable.
    x = s*1.83
    tube([(x, .89, z) for z in (-.188, -.07, 1.88, 2.03)], [.25,.293,.293,.25], SHADE, n=18)
    for z in (-.06, 1.79):
        tube([(x, .89, z), (x, .89, z+.052)], .298, STEEL, n=18)
    for count, radius in [(1, 0), (6, .092), (12, .185)]:
        for i in range(count):
            pt = V((x+radius*math.cos(2*PI*i/count), .89+radius*math.sin(2*PI*i/count), -.188))
            tube([pt, pt-Z*.014], .04, GREY, n=8)
            tube([pt-Z*.013, pt-Z*.019], .032, DARK, n=8)
    for j in (-1, 1):
        for k in (-1, 1):
            p = V((s*2.8+.148*j, .95+.15*k, .9))
            tube([p+Z*z for z in (-1.19, -1.06, -.94, .94)], [.035,.091,.099,.094], OLIVE, n=10)
            tube([p-Z*.917, p-Z*.865], .102, YELLOW)
            for a in [-1, 1]:
                box(p+X*(a*.106)+Z*.791, (.1, .017, .205), SHADE)
                box(p+Y*(a*.102)+Z*.791, (.017, .1, .205), SHADE)


def tail_boom():
    tube([(0, h, z) for z,h in [(1.04,1.47),(2.49,1.51),(4.02,1.54),(6.77,1.69),(7.69,1.79)]],
         [.89,.652,.403,.22,.159], ARMOR, "Enamel", 10)
    tube([(0, 1.8, 7.23), (0, 2.34, 7.55), (0, 3.42, 7.88)], [.329,.239,.1], SHADE, "Enamel")
    box((0, 2.64, 7.69), (.22, 1.79, .59), ARMOR, rot=Matrix.Rotation(.34, 3, "X"), bevel=.062)
    box((0, 3.41, 7.96), (.245, .125, .62), YELLOW, bevel=.032)
    box((0, 1.34, 6.78), (3.76, .112, .83), SHADE, bevel=.045)
    for s in (-1,1):
        box((s*1.763, 1.34, 6.78), (.15, .118, .84), YELLOW, bevel=.033)
        box((s*.427, 1.56, 4.38), (.048, .375, 1.52), SHADE, bevel=.02)
        label("LINCE", lambda u,v: (s*.455,1.56+.29*v,4.38-s*.29*u), SAND)
        tyre(body, V((1.275*s, .359, -1.46)), .36, .275, s)
        tube([(s*.755, 1.04, -1.22), (s*1.091, .36, -1.46), (s*1.254, .36, -1.46)],
             [.092,.065,.099], GASKET)
        tube([(s*.742, 1.135, -.59), (s*1.07, .384, -1.46)], .044, STEEL)
        tube([(s*.89, .84, -1.07), (s*1.127, .41, -1.46)], .052, ALU)
    tyre(body, V((0, .222, 6.4)), .223, .165, 1)
    tube([(0, 1.5, 5.92), (-.12, .219, 6.4), (0, .219, 6.4)], [.075,.052,.05], GASKET)
    tube([(0, 1.56, 6.55), (0, .54, 6.29)], .034, STEEL)
    center = V((.357, 2.706, 7.727))
    tail = Part("TailRotor", center)
    tube([center-X*.39, center], [.186,.075], STEEL)
    for a in (.26, 1.51, PI+.26, PI+1.51):
        spin = Matrix.Rotation(a, 3, "X")
        for low, high, col in [(0,.25,STEEL),(.25,.836,BLACK),(.836,.91,WHITE),(.91,1.05,RED)]:
            box(center+spin@(Y*((low+high)*.5)), (.034,high-low,.127), col, rot=spin, part=tail)
    tail.mesh()


def rotor():
    pivot = V((0, 3.56, 0))
    main = Part("MainRotor", pivot)
    tube([(0, y, 0) for y in [2.38,2.8,2.966,3.065,3.25,3.54]], [.765,.72,.53,.26,.22,.13], SHADE, "Enamel", 12)
    for y, r, h in [(3.09,.33,.08),(3.22,.31,.094),(3.4,.18,.11),(3.5,.267,.11)]:
        tube([(0, y, 0),(0, y+h, 0)], r, STEEL, n=18)
    for i in range(4):
        rot = Matrix.Rotation(.422 + i*PI/2, 3, "Y")
        def point(x, y, z):
            return pivot + rot @ V((x,y,z))
        tube([point(.12,0,0),point(.74,0,0)], [.116,.07], GREY, part=main)
        tube([point(.2,-.27,.12),point(.59,0,.114)], .025, ALU, part=main)
        for a, b, col in [(.66,1.07,GASKET),(1.07,5.94,BLACK),(5.94,6.07,GREY),
                          (6.07,6.47,BLACK),(6.47,6.71,YELLOW)]:
            box(point((a+b)*.5,0,0), (b-a,.045,.303), col, rot=rot, part=main)
        box(point(3.71,0,-.152), (6.0,.024,.027), STEEL, rot=rot, part=main)
    main.mesh()
    # Mast-mounted radar remains still while the four blades rotate under it.
    tube([(0, 3.59, 0),(0, 3.94, 0)], .093, BLACK, n=14)
    tube([(0, y, 0) for y in [3.85,3.94,4.12,4.24,4.27]], [.42,.787,.772,.598,.29], OLIVE, "Enamel", 24)
    tube([(0, 4.026, 0),(0, 4.044, 0)], .788, GASKET, n=24)


def apache():
    loft([(-4.0,.37,.874,1.29),(-3.73,.566,.666,1.403),(-2.04,.721,.58,1.36),
          (-1.84,.776,.58,1.57),(-.34,.912,.515,1.58),(1.53,.92,.54,1.474),(2.38,.636,.9,1.45)], ARMOR)
    for s in (-1,1):
        tube([(s*x,1.0,z) for x,z in [(.52,-3.57),(.72,-3.14),(.95,-.49),(.953,1.25)]],
             [.072,.185,.234,.209], SHADE,"Enamel")
        for z in [-2.88,-2.46,-2.04,-1.62,-1.2,-.78]:
            x = s*(.748+(3.14+z)*.109)
            tube([(x,.996,z),(x,.996,z+.024)], .194+(3.14+z)*.021, OLIVE)
        tube([(s*.82,1.02,-2.63),(s*1.05,.645,-2.61),(s*1.05,.645,-1.927),(s*.854,.988,-1.87)],
             .025, STEEL)
        tube([(s*.55,1.15,-3.5),(s*.97,1.2,-3.93)], [.022,.009], STEEL)
        turbines_and_wings(s)
        # Stepped cheek armour, avionic access covers and an exposed cable run.
        for z, x, h, length in [(-2.76,.66,.45,1.05),(-1.7,.8,.57,.92),(-.76,.91,.58,.89)]:
            rot = Matrix.Rotation(s*.107,3,"Y")
            q = V((s*x,1.076,z))
            box(q,(.114,h,length),SHADE,rot=rot,bevel=.036)
            box(q+X*(s*.048),(.054,h*.84,length-.085),ARMOR,rot=rot,bevel=.019)
            for offset in [-.5,.5]:
                studs([q+rot@V((s*.077,h*.67*offset,t*length*.19)) for t in range(-2,3)],X*s,.011,GREY)
            box(q+X*(s*.082)+Y*(h*.22),(.03,.029,.172),SAND,rot=rot,bevel=.006)
        tube([(s*.596,1.317,-3.4),(s*.727,1.35,-2.0),(s*.825,1.53,-1.62),
              (s*.99,1.53,-.43)],.022,EDGE)
        for j in range(2):
            tube([(s*.91,1.64+j*.054,-.35),(s*.948,1.64+j*.054,.91),
                  (s*.89,1.87+j*.054,1.45)],.017,CLOTH)
        for z in [-2.77,-1.47]:
            p = V((s*(.59 if z < -2 else .693),1.52 if z < -2 else 1.77,z))
            tube([p,p+X*(s*.06),p+X*(s*.06)+Z*.25,p+Z*.25],.015,YELLOW)
        for j in range(3):
            tube([(s*.15,1.51+j*.029,3.69),(s*.16,1.698+j*.029,5.96)],.013,GREY)
        box((s*1.22,2.602,.92),(.265,.079,.52),SHADE,bevel=.026)
        studs([(s*1.563,2.26,.07+i*.127) for i in range(10)],X*s,.014,ALU)
        label("NO STEP",lambda u,v:(s*2.12+.119*u,1.516,.759-.119*v),SAND)
        label("DANGER",lambda u,v:(s*1.551,2.108+.11*v,1.39-s*.11*u),YELLOW)
    cockpit()
    tail_boom()
    rotor()
    pod((0, 1.137, -4.05), (.428,.34,.369), OLIVE)
    pod((0, 1.574, -3.939), (.315,.236,.269), SHADE)
    for p,r in [(V((.157,1.14,-4.379)),.161), (V((-.16,1.09,-4.387)),.122),
                (V((0,1.596,-4.178)),.149)]:
        tube([p+Z*.045,p-Z*.023], r, BLACK, n=20)
        tube([p-Z*.022,p-Z*.03], r*.771, "316877", n=20)
        pod(p-Z*.033+Y*(r*.26)+X*(r*.26), (r*.18,r*.18,.008), "91dad1")
    mount = V((0, .504, -3.68))
    tube([mount, mount+Y*.352], .148, STEEL)
    gun = Part("CannonMount", mount)
    box(mount+Z*.036,(.31,.264,.416), GASKET, part=gun, bevel=.053)
    for low,high,r,col in [(.15,.42,.085,STEEL),(.42,1.1,.049,BLACK),(1.1,1.3,.062,STEEL),(1.3,1.312,.039,DARK)]:
        tube([mount-Z*low, mount-Z*high], r, col, n=12, part=gun)
    marker("Muzzle", -Z*1.312, gun.mesh())
    livery("Cazador", [ARMOR,SHADE,EDGE,OLIVE],.71)
    export("apache")


def humvee():
    tan, sand, drab = "c1b185", "dbcea0", "978866"
    box((0, .57, 0), (1.34, .36, 4.31), GASKET, bevel=.087)
    box((0, .75, .21), (2.025, .37, 2.02), drab, bevel=.043)
    box((0, .993, .11), (1.81, .182, 4.203), tan, bevel=.036)
    # Wedge bonnet and radiator with the deep inlet between its headlamps.
    tilt = Matrix.Rotation(-.128, 3, "X")
    box((0, 1.151, -1.645), (1.9, .19, 1.338), tan, rot=tilt, bevel=.048)
    box((0, 1.283, -1.38), (.86, .055, .57), drab, rot=tilt, bevel=.022)
    for i in range(13):
        box((0, 1.291+i*.005, -1.62+i*.04), (.78, .024, .017), GASKET, rot=tilt)
    box((0, .87, -2.203), (1.92, .505, .24), tan, bevel=.036)
    for i in range(-3, 4):
        box((i*.149, .878, -2.332), (.092, .342, .057), DARK, bevel=.027)
        for y in range(6):
            box((i*.149,.747+y*.052,-2.362),(.084,.008,.008),GREY)
    box((0, .63, -2.392), (2.222, .205, .211), drab, bevel=.036)
    box((0, .775, -2.459), (.604, .204, .147), GASKET, bevel=.035)
    box((0, .766, -2.538), (.468, .108, .053), STEEL, bevel=.017)
    box((0, .768, -2.567), (.37, .042, .016), DARK)
    tube([(-.69,.52,-2.5),(-.65,1.15,-2.49),(-.55,1.21,-2.49),
          (.55,1.21,-2.49),(.65,1.15,-2.49),(.69,.52,-2.5)], .045, GASKET)
    for h in (.88,1.04):
        tube([(-.621,h,-2.489),(.621,h,-2.489)], .024, GASKET)
    for s in [-1,1]:
        # Bonnet latches, pin retainers, recovery eyes and protected lamps.
        for z in [-2.09,-1.2]:
            box((s*.954,1.132+.12*(z+1.65),z),(.063,.16,.093),BLACK,bevel=.011)
            box((s*.988,1.153+.12*(z+1.65),z),(.019,.104,.069),STEEL,bevel=.006)
        tube([(s*.626,1.238,-1.94),(s*.62,1.293,-1.93),(s*.62,1.318,-1.77),
              (s*.626,1.26,-1.75)],.018,drab)
        tube([(s*.62,.71,-2.432),(s*.644,1.061,-2.432),(s*.893,1.062,-2.432),
              (s*.919,.706,-2.432)],.014,drab)
        for y in [.817,.893,.969]:
            tube([(s*.629,y,-2.434),(s*.916,y,-2.434)],.008,STEEL)
        tube([(s*1.036,.642,-.913),(s*1.228,.543,-.813),(s*1.228,.543,.837),
              (s*1.036,.642,.923)],.035,drab)
        for z in [-.51,.512]:
            box((s*1.123,.555,z),(.192,.037,.593),GASKET,bevel=.012)
            for j in range(-3,4):
                box((s*1.132,.577,z+.076*j),(.146,.009,.025),GREY)
        for i in range(9):
            box((s*.657,1.311,-1.265+i*.027),(.219,.022,.013),GASKET,rot=tilt)
        studs([(s*1.205,1.039,z+i*.101) for i in range(-5,6) for z in [-1.622,1.59]],X*s,.014,STEEL)
        studs([(s*.96,1.216+.12*(i*.137-.58),-2.184+.137*i) for i in range(9)],X*s)
        box((s*1.014,1.324,.056),(.104,.061,2.025),sand,bevel=.012)
        box((s*.878,1.937,-.757),(.104,.072,.127),YELLOW,bevel=.026)
        tube([(s*.838,1.927,-.742),(s*.838,1.951,-.707),(s*.838,1.934,.963)],.016,STEEL)
        for z in [-.91,.032]:
            box((s*1.064,1.006,z),(.053,.615,.041),sand,bevel=.009)
            studs([(s*1.09,.769+i*.114,z) for i in range(5)],X*s,.012,STEEL)
        for y in [.826,1.08]:
            box((s*1.07,y,1.727),(.11,.027,.61),drab,bevel=.008)
        for z,r,col in [(-2.347,.163,drab),(-2.384,.125,BLACK),(-2.407,.103,"eee6b8")]:
            tube([(s*.761,.893,z+.066),(s*.761,.893,z)], r, col, n=18)
        box((s*.94,1.021,-2.314), (.123,.082,.069), YELLOW, bevel=.023)
        box((s*.88,.61,-2.529), (.186,.065,.073), STEEL, bevel=.017)
        tube([(s*.857,.618,-2.55),(s*.861,.477,-2.55),(s*.948,.51,-2.55),(s*.951,.613,-2.55)],.018, RED)
        tube([(s*.94,.795,-1.03),(s*1.093,.533,-.98),(s*1.093,.533,.966),(s*.95,.74,1.032)], .042, drab)
        for idx,z in enumerate((-1.622,1.59)):
            at = V((s*.965,.455,z))
            wheel = Part(("Front" if not idx else "Rear")+("Left" if s<0 else "Right"), at)
            tyre(wheel, at, .455, .383, s, 34)
            wheel.mesh()
            tube([at, at-X*1.02*s], .114, BLACK)
            box((s*.992,1.033,z), (.42,.134,1.21), tan, bevel=.037)
            for sign in [-1,1]:
                box((s*.984, .819, z+.563*sign), (.4,.42,.101), tan,
                    rot=Matrix.Rotation(sign*-.16,3,"X"), bevel=.023)
                box((s*.974, .518, z+.612*sign), (.384,.35,.057), GASKET, bevel=.018)
        # Armoured doors with separate glazing, hinges, handles and window seals.
        for z in (-.454,.558):
            box((s*.993, .992, z), (.103,.647,.99), drab, bevel=.018)
            box((s*1.037,1.01,z), (.058,.594,.947), tan, bevel=.024)
            box((s*1.072,1.223,z+.269), (.036,.053,.207), GASKET, bevel=.014)
            for y in [.84,1.198]:
                box((s*1.071,y,z-.426), (.048,.074,.157), sand, bevel=.011)
            for a in [-.48,.48]:
                box((s*1.071,.995,z), (.018,.039,.82), drab, rot=Matrix.Rotation(a,3,"X"))
            for dz in [-.361,-.14,.14,.36]:
                tube([(s*1.056,.779,z+dz),(s*1.084,.779,z+dz)], .012, STEEL, n=6)
        x = s*.96
        for corners in [
                [(x,1.334,-.936),(x,1.92,-.69),(x,1.92,-.025),(x,1.334,-.025)],
                [(x,1.334,.051),(x,1.92,.051),(x,1.92,1.031),(x,1.334,1.031)]]:
            glazing(corners if s>0 else corners[::-1],.036)
        windscreen = [(0,1.314,-.972),(0,1.918,-.701),(x,1.918,-.701),(x,1.314,-.972)]
        glazing(windscreen if s>0 else windscreen[::-1],.038)
        tube([(x,1.266,-.97),(x,1.939,-.694),(x,1.939,1.04),(x,1.237,2.159)], .057, tan)
        tube([(x,1.258,-.84),(s*1.28,1.378,-.732),(s*1.28,1.706,-.732),
              (x,1.82,-.746)], .019, GASKET)
        box((s*1.28,1.53,-.74),(.158,.28,.064), drab, bevel=.023)
        box((s*1.28,1.53,-.708),(.131,.243,.02),GREY, bevel=.008)
        tube([(s*.095,1.315,-1.02),(s*.36,1.491,-.926),(s*.78,1.547,-.902)],.012,GASKET)
        # Slanted fastback, tool locker and side stencils.
        body.polygon([(x,1.06,1.03),(x,1.919,1.03),(x,1.171,2.222),(x,1.06,2.222)],
                     tan, flip=s<0)
        box((s*.984,1.243,1.487),(.055,.196,.788),drab)
        label("E T   4 x 4", lambda u,v: (s*1.016,1.251+.135*v,1.487-s*.135*u), WHITE)
        box((s*.888, .819, 2.233), (.218,.29,.128), SHADE, bevel=.022)
        for h,col in [(.775,RED),(.881,YELLOW)]:
            box((s*.888, h, 2.301), (.139,.069,.02), col, bevel=.009)
        for z in [-.013,1.063]:
            box((s*.973,1.623,z), (.098,.691,.099), tan)
        for z in [-.396,.597]:
            seat(V((s*.489,.98,z)))
    box((0, 1.986, .18), (2.073,.137,1.919), tan, bevel=.047)
    for s in [-1,1]:
        for z in [-.555,.11,.791]:
            box((s*.871,2.067,z), (.049,.052,.391), sand)
        box((s*.937,2.115,.128), (.036,.078,1.814), drab)
    for y,r,col in [(2.031,.51,drab),(2.112,.472,ARMOR),(2.175,.43,tan)]:
        tube([(0,y,.217),(0,y+.083,.217)],r,col,n=24)
    box((0,2.268,.17), (.089,.067,.673),drab,bevel=.012)
    box((0,1.565,1.603), (1.94,.106,1.44),tan,rot=Matrix.Rotation(.554,3,"X"),bevel=.016)
    for i in range(9):
        box((0,1.875-i*.054,1.248+i*.086),(1.47,.045,.066),drab,rot=Matrix.Rotation(.55,3,"X"))
    box((0,.906,2.128), (2.061,.577,.214),tan,bevel=.033)
    box((0,.598,2.222), (2.215,.177,.21),drab,bevel=.031)
    label("L I N C E", lambda u,v: (.192*u,.95+.192*v,2.237), WHITE)
    for x in [-.58,.58]:
        box((x,1.004,2.271), (.34,.53,.19),ARMOR,bevel=.035)
        box((x,1.296,2.271), (.185,.079,.101),BLACK,bevel=.024)
        for a in [-.6,.6]:
            box((x,1.004,2.37), (.025,.471,.036),SHADE,rot=Matrix.Rotation(a,3,"Z"))
    tube([(-.895,1.062,1.772),(-.895,1.645,1.772),(-.895,2.99,2.175)], [.042,.021,.007], BLACK)
    box((0,1.219,-.851), (1.86,.215,.287),GASKET,bevel=.054)
    box((0,1.165,.02), (.419,.149,1.773),drab,bevel=.033)
    for x in [-.66,-.49,-.32]:
        tube([(x,1.244,-.73),(x,1.244,-.687)],.077,BLACK,n=18)
        box((x,1.244,-.682),(.008,.084,.01),WHITE,rot=Matrix.Rotation(.55,3,"Z"))
    center = V((-.489,1.243,-.593))
    steering(center)
    box((0,.599,-2.507),(.501,.137,.02),sand)
    label("ET  5074",lambda u,v:(-.106*u,.599+.106*v,-2.519),BLACK)
    # Fender intake and convoy snorkel.
    tube([(.824,1.29,-1.132),(.894,1.72,-1.11),(.935,2.127,-.895)],.068,GASKET,n=14)
    tube([(.935,2.116,-.895),(.935,2.221,-.895)],.137,BLACK,n=14)
    box((0,1.101,.017),(.315,.166,.636),sand,bevel=.061)
    box((.146,1.244,-.719),(.282,.115,.042),BLACK)
    for j in range(5):
        box((.032+j*.056,1.263,-.695),(.035,.023,.012),YELLOW if j==3 else GREY)
    livery("Sabana",[tan,drab,sand],.69)
    export("humvee")


def steering(center):
    wheel = Part("Steering",center)
    tube([center,center-Z*.212],.042,BLACK)
    tube([center+V((.188*math.cos(i*PI/16),.188*math.sin(i*PI/16),0)) for i in range(33)],
         .019, BLACK, "Matte", 7, wheel)
    for a in [0, PI, -PI/2]:
        tube([center,center+V((.181*math.cos(a),.181*math.sin(a),0))],.019,GASKET,part=wheel)
    box(center,(.118,.101,.065),BLACK,bevel=.023,part=wheel)
    wheel.mesh()


def civil(van):
    """Senda panel van and Vega crew pickup. Both share the ladder chassis;
    the van's cargo bay starts empty and its conversion kit is a separate node."""
    paint, trim = ("e9e5d8","357e7a") if van else ("b65137","dfc995")
    height = 2.51 if van else 2.0
    bottom = 1.28
    end = 2.58 if van else .998
    box((0,.516,.06),(1.68,.247,4.537),GASKET,bevel=.084)
    box((0,.728,0),(2.038,.184,4.956),paint,bevel=.073)
    box((0,1.004,-1.563),(2.08,.407,1.907),paint,bevel=.129)
    box((0,1.194,-1.678),(1.945,.133,1.742),paint,rot=Matrix.Rotation(-.084,3,"X"),bevel=.053)
    box((0,.661,-2.501),(2.144,.248,.245),GASKET,bevel=.073)
    box((0,.708,-2.611),(.987,.122,.044),DARK,bevel=.018)
    box((0,.976,-2.512),(1.236,.409,.093),BLACK,bevel=.046)
    for i in range(6):
        box((0,.822+.057*i,-2.561),(1.133,.015,.027),GREY if i!=3 else ALU)
    label("S E N D A" if van else "V E G A",lambda u,v:(-.097*u,.988+.097*v,-2.58),WHITE)
    box((0,1.176,-1.019),(1.99,.278,.28),GASKET,bevel=.064)
    box((0,1.19,-.85),(.474,.18,.085),DARK,bevel=.023)
    for j in range(3):
        box((0,1.23-j*.042,-.802),(.36,.012,.011),"6bd1dc")
    for ax in [-.632,-.437]:
        tube([(ax,1.27,-.91),(ax,1.27,-.837)],.083,BLACK,n=20)
        for i in range(9):
            spin = Matrix.Rotation((i-4)*.44,3,"Z")
            box(V((ax,1.27,-.833))+spin@(Y*.062),(.006,.017,.009),WHITE,rot=spin)
        box((ax,1.27,-.831),(.007,.105,.007),RED,rot=Matrix.Rotation(.68,3,"Z"))
    steering(V((-.489,1.293,-.688)))
    glazing([(-.975,bottom,-1.347),(-.906,1.944,-.839),(.906,1.944,-.839),(.975,bottom,-1.347)])
    box((0,(height+1.949)/2,-.75),(1.88,height-1.92,.225),paint,bevel=.036)
    box((0,height,(end-.774)*.5),(1.994,.135,end+.914),paint,bevel=.065)
    box((0,1.783,-.841),(.31,.074,.049),GASKET,bevel=.02)
    for s, side in [(-1,"Left"),(1,"Right")]:
        for z, axle in [(-1.622,"Front"),(1.59,"Rear")]:
            at = V((s*.965,.39,z))
            wheel = Part(axle+side, at)
            tyre(wheel,at,.39,.281,s,30)
            tube([at+X*(s*.146),at+X*(s*.167)],.204,ALU,n=24,part=wheel)
            for j in range(6):
                hub = at+X*(s*.168)+Matrix.Rotation(j*PI/3,3,"X")@(Y*.149)
                tube([hub,hub+X*(s*.008)],.036,GASKET,n=8,part=wheel)
            tube([at+X*(s*.167),at+X*(s*.196)],.084,STEEL,n=16,part=wheel)
            wheel.mesh()
            tube([at,at-X*s*.994],.099,BLACK)
            arch = [(s*1.066,.433+.435*math.sin(t*PI/16),z+.484*math.cos(t*PI/16)) for t in range(17)]
            tube(arch,.054,GASKET,n=7)
            box((s*.954,.366,z+.484),(.29,.349,.047),BLACK)
        box((s*.841,1.019,-2.478),(.481,.229,.138),STEEL,bevel=.049)
        for i in range(3):
            box((s*(.704+.133*i),1.043,-2.548),(.121,.132,.051),YELLOW if i==2 else "e4e9df",bevel=.024)
        box((s*.84,.673,-2.589),(.156,.091,.05),WHITE,bevel=.023)
        tube([(s*.858,.628,-2.569),(s*.878,.635,-2.321),(s*.901,.639,-2.251)],.018,BLACK)
        tube([(s*.973,bottom,-1.353),(s*.91,1.96,-.831),(s*.909,1.969,end-.049)],.066,paint)
        tube([(s*.764,1.296,-1.362),(s*.393,1.378,-1.304),(s*.135,1.431,-1.269)],.014,BLACK)
        tube([(s*.96,1.35,-1.066),(s*1.229,1.421,-1.045),(s*1.226,1.525,-1.051)],.036,GASKET)
        box((s*1.226,1.54,-1.053),(.171,.234,.119),BLACK,bevel=.051)
        box((s*1.226,1.54,-.991),(.14,.203,.018),"94a7ad",bevel=.008)
        for i, (z,length) in enumerate([(-.57,1.27)] if van else [(-.57,1.27),(.559,.94)]):
            a, b = z-length*.5, z+length*.5
            box((s*1.005,.902,z),(.113,.801,length),GASKET,bevel=.036)
            box((s*1.014,.917,z),(.131,.753,length-.028),paint,bevel=.028)
            box((s*1.079,.853,z),(.016,.135,length-.026),trim)
            box((s*1.085,1.172,b-.188),(.058,.048,.221),BLACK,bevel=.013)
            box((s*1.071,1.292,z),(.039,.038,length),GASKET)
            corners = [(s*.976,bottom,a), (s*.912,1.954,a+(.42 if not i else .03)),
                       (s*.912,1.954,b), (s*.976,bottom,b)]
            glazing(corners if s==1 else corners[::-1],.032)
            box((s*.968,1.606,b),(.123,.685,.093),paint,bevel=.032)
            seat(V((s*.489,.98,.597 if i else -.396)))
        box((s*.998,.536,.004),(.172,.12,2.134),GASKET,bevel=.043)
        box((s*1.03,1.012,1.718),(.118,.52,1.652),paint,bevel=.046)
        box((s*.958,1.081,2.561),(.203,.399,.116),GASKET,bevel=.029)
        for j, col in enumerate([RED,WHITE,YELLOW,RED]):
            box((s*.958,.967+j*.081,2.627),(.159,.071,.02),col,bevel=.01)
    box((0,.55,2.568),(2.19,.21,.236),GASKET,bevel=.041)
    for z in [-2.645,2.694]:
        box((0,.656,z),(.569,.141,.019),WHITE)
        label("7823 SN" if van else "1524 VG",lambda u,v:(math.copysign(.123,z)*u,.656+.123*v,z*1.005),BLACK)
    if van:
        conversion(paint,trim)
    else:
        box((0,1.032,2.489),(2.066,.536,.145),paint,bevel=.044)
        box((0,1.113,2.578),(.29,.061,.053),GASKET,bevel=.019)
        box((0,1.003,1.092),(1.99,.559,.145),paint,bevel=.031)
        glazing([(-.914,1.28,1.06),(.914,1.28,1.06),(.91,1.969,1.013),(-.91,1.969,1.013)])
        for i in range(16):
            box(((i-7.5)*.123,.851,1.796),(.092,.041,1.321),GASKET,bevel=.014)
        for s in [-1,1]:
            box((s*1.092,.853,1.749),(.014,.135,1.489),trim)
            tube([(s*.823,1.136,1.19),(s*.817,2.094,1.222),(0,2.094,1.222)],.046,STEEL)
            tube([(s*.811,2.038,1.219),(s*.817,1.263,1.821)],.041,STEEL)
            box((s*1.023,1.289,1.786),(.132,.051,1.445),GASKET,bevel=.015)
        label("V E G A",lambda u,v:(u*.146,.953+.146*v,2.569),WHITE)
    livery("Senda" if van else "Vega",[paint,trim],.19)
    export("senda" if van else "vega")


def conversion(paint,trim):
    kit = Part("Camper")
    door = Part("SlidingDoor")
    for s in [-1,1]:
        box((s*.958,2.197,-.303),(.138,.515,.966),paint,bevel=.044)
        # A recessed sliding panel opens at rest to reveal the converted bay.
        part = door if s>0 else body
        box((s*1.006,1.363,.664),(.102,1.986,1.144),paint,part=part,bevel=.043)
        box((s*1.024,1.678,1.908),(.11,1.585,1.372),paint,bevel=.051)
        box((s*.994,2.406,.667),(.13,.184,1.207),paint,bevel=.038)
        for p,z,width in [(part,.663,1.147),(body,1.916,1.349)]:
            box((s*1.084,1.245,z),(.021,.119,width),trim,part=p)
            box((s*1.084,1.338,z),(.021,.023,width),trim,part=p)
            box((s*1.084,1.781,z),(.031,.623,width-.144),GASKET,part=p,bevel=.015)
            box((s*1.103,1.781,z),(.017,.563,width-.217),"405861",part=p)
        box((s*1.084,1.128,.327),(.055,.052,.177),BLACK,part=part)
        box((s*1.099,1.102,1.901),(.015,.04,1.211),ALU)
        box((s*.487,1.587,2.531),(.946,1.756,.117),paint,bevel=.041)
        box((s*.469,1.873,2.593),(.792,.715,.047),"374448",bevel=.019)
        box((s*.477,1.232,2.595),(.926,.114,.013),trim)
        box((s*.697,2.628,.941),(.043,.11,2.631),ALU,part=kit)
        for z in [-.114,.851,2.131]:
            box((s*.681,2.594,z),(.114,.111,.151),GASKET,part=kit)
        # Slatted timber sole and insulated walls.
        for j in range(9):
            box((s*(.048+j*.097),.847,1.273),(.094,.045,2.302),"a47753",part=kit)
    for z in [.79,1.81]:
        box((0,2.711,z),(1.393,.08,.99),ALU,part=kit)
        for j in range(8):
            box(((j-3.5)*.164,2.756,z),(.158,.013,.921),"273c52",part=kit)
        for j in range(4):
            box((0,2.764,z+(j-1.5)*.227),(1.321,.002,.006),GREY,part=kit)
    for i in range(3):
        box((-.496,1.058,.584+i*.703),(.821,.387,.68),"ac7752",part=kit,bevel=.017)
        box((-.07,1.139,.584+i*.703),(.041,.039,.183),ALU,part=kit)
    box((-.481,1.324,1.284),(.882,.16,2.102),SAND,bevel=.06,part=kit)
    box((-.478,1.432,.501),(.641,.145,.394),WHITE,bevel=.061,part=kit)
    box((-.481,1.424,1.633),(.891,.084,1.36),CLOTH,bevel=.039,part=kit)
    box((.685,1.184,1.901),(.519,.68,.924),trim,bevel=.032,part=kit)
    box((.685,1.543,1.901),(.562,.073,.975),"dcb17d",bevel=.025,part=kit)
    box((.685,1.585,1.787),(.377,.019,.372),STEEL,part=kit)
    tube([(.713,1.579,2.06),(.713,1.764,2.06),(.713,1.764,1.929)],.018,ALU,part=kit)
    box((1.02,2.479,.96),(.16,.127,2.826),trim,part=kit,bevel=.041)
    tube([(-.906,2.444,.272),(-.906,2.444,2.402)],.037,"fff6d0",part=kit)
    marker("Mattress",V((-.481,1.466,1.33)))
    kit.mesh()
    door.mesh()


def export(name):
    body.mesh()
    bpy.context.view_layer.update()
    path = OUT / (name+".glb")
    bpy.ops.export_scene.gltf(filepath=str(path), export_format="GLB", export_yup=True,
                              export_animations=False, export_apply=True)
    print("LINCE", path, path.stat().st_size, "bytes",
          sum(len(f.vertices)-2 for m in bpy.data.meshes for f in m.polygons), "triangles")


if __name__ == "__main__":
    {"apache": apache, "humvee": humvee, "senda": lambda: civil(True), "vega": lambda: civil(False)}[sys.argv[-1]]()
