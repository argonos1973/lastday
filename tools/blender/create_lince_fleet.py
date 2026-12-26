"""Build the aircraft and road vehicles in Blender, one GLB per invocation.

blender -b --factory-startup --python-exit-code 1 -P create_lince_fleet.py -- apache
Model in metres (+Y up, -Z forward). Bake the conversion to the game's
character scale on export. Only steering columns have a bind rotation.
"""
import math
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Matrix, Vector as V

sys.path.insert(0, str(Path(__file__).resolve().parent))
from adapt_lince_models import SOURCES, adapt
from create_rescue_helicopter import (
    ALU, BLACK, CLOTH, DARK, GASKET, GLASS, GREY, RED, ROOT, SAND, STEEL, WHITE, X, Y,
    YELLOW, Z, Part, body, box, color, label, marker, mats, packed_image, pod, tube,
)

OUT = ROOT / "assets/models/props"
ROAD_UNIT, AIR_UNIT = 1.4, 1.34  # Humvee.UNIT and Apache.UNIT
TYRE, TREAD, CHROME = "454442", "676054", "c4c5bc"
GOLD, LENS, OAK = "df9c46", "9f211a", "bf9064"
AXLES = (-1.622, 1.59)
PI = math.pi


def finishes(name):
    """Generate patina in the unscaled side elevation, with spray from both axles."""
    w = h = 1024
    rgba = np.ones((h, w, 4), dtype=np.float32)
    rng = np.random.default_rng(8301 if name == "Senda" else 459)
    y, x = np.indices((h, w), dtype=np.float32)

    def grain(nx, ny):
        field = rng.normal(0, 1, (ny, nx)).astype(np.float32)
        u, v = x*nx/w, y*ny/h
        a, b = u.astype(int), v.astype(int)
        c, d = (a+1) % nx, (b+1) % ny
        u, v = u-a, v-b
        return (field[b, a]*(1-u)+field[b, c]*u)*(1-v)+(field[d, a]*(1-u)+field[d, c]*u)*v

    fleck = grain(768, 768)
    dirt = grain(53, 49)*.68 + grain(245, 256)*.49 + fleck*.38
    z, height = (x/w-.5)*5.64, y/h*2.94
    rain = grain(449, 8) + .6*grain(197, 5)
    skin = .935 + .05*grain(18, 16) + .061*dirt + .037*rain
    skin -= .44*(dirt+fleck*.48 > 1.87) + .19*(grain(596, 14)+dirt*.5 > 1.65)
    spray = np.maximum.reduce([np.exp(-((np.hypot(z-a, height-.42)-.54)/.22)**2) for a in AXLES])
    wet = np.clip(.95-height*.82 + .48*spray + .055*rain, 0, .93)
    mud = np.clip((wet+dirt*.33)*1.07, 0, 1)*wet
    skin -= (.25+.18*spray) * (dirt+fleck*.6+2*wet > 2.39)
    rgba[:, :, :3] = np.clip(skin[:, :, None] * (1-mud[:, :, None]*[.32,.51,.64]), .06, 1)
    tex = next(n for n in mats["Woodland"].node_tree.nodes if n.type == "TEX_IMAGE")
    tex.image = packed_image(name+"Patina", rgba)
    mats["Rubber"] = mats["Woodland"].copy()
    mats["Rubber"].name = "DustyRubber"
    for finish, roughness, metal in [("Woodland", .38, .21), ("Alloy", .30, .69),
                                      ("Acrylic", .11, .17), ("Rubber", .85, .0)]:
        shader = next(n for n in mats[finish].node_tree.nodes if n.type == "BSDF_PRINCIPLED")
        shader.inputs["Roughness"].default_value = roughness
        shader.inputs["Metallic"].default_value = metal
        if finish == "Acrylic":
            shader.inputs["Alpha"].default_value = .32
            mats[finish].use_backface_culling = False


def livery(swatches, door):
    """Project a single field across adjacent panels, including the closed door."""
    paints = set(map(color, swatches))
    for panel in [body, door] if door else [body]:
        for index, (rgb, key, smooth) in enumerate(panel.data):
            if rgb in paints and key != "Acrylic":
                panel.data[index] = (rgb, "Woodland", smooth)
        mesh = panel.mesh().data
        uv = mesh.uv_layers.active.data
        for face in mesh.polygons:
            if mesh.materials[face.material_index] != mats["Woodland"]:
                continue
            for i in face.loop_indices:
                u, height, z = panel.verts[mesh.loops[i].vertex_index]
                if abs(face.normal.z) > .68:
                    uv[i].uv = (.5+.175*z, .695+.138*u)
                elif abs(face.normal.y) > .76:
                    uv[i].uv = (.5+.19*u, height/2.94)
                else:
                    uv[i].uv = (.5+z/5.64, height/2.94)


def studs(points, axis, size=.012, tint=ALU):
    for p in map(V, points):
        tube([p, p+axis*size*.8], size, tint, n=6)


def pressed(rows, paint, finish="Enamel"):
    """Loft a crowned stamping through (z, half-width, bottom, top) sections."""
    prev = None
    for z, w, low, high in rows:
        ring = body.ids([(x*w, low+(high-low)*t, z) for x, t in (
            (.91, 0), (.981, .038), (1, .21), (.996, .60), (.97, .818), (.91, .93), (.77, .974),
            (.53, .991), (0, 1), (-.53, .991), (-.77, .974), (-.91, .93), (-.97, .818),
            (-.996, .60), (-1, .21), (-.981, .038), (-.91, 0))])
        if prev:
            for j in range(len(ring)):
                body.face([prev[j-1], prev[j], ring[j], ring[j-1]], paint, finish, smooth=True)
        else:
            body.face(ring[::-1], paint, finish)
        prev = ring
    body.face(prev, paint, finish)


def glazing(corners, radius=.024, part=body, tint=GLASS):
    pts = list(map(V, corners))
    edge = []
    for i, p in enumerate(pts):
        a = (pts[i-1]-p).normalized()*.07
        b = (pts[(i+1) % len(pts)]-p).normalized()*.07
        edge.extend([p+a, p+(a+b)*.25, p+b])
    part.polygon(edge, tint, "Acrylic")
    tube(edge + edge[:1], radius, BLACK, "Matte", 8, part, caps=False)


def bead(at, radius, gauge, tint, part=body, n=32):
    tube([at+V((0, math.sin(i*2*PI/n), math.cos(i*2*PI/n)))*radius
          for i in range(n+1)], gauge, tint, "Matte", 5, part, caps=False)


def tyre(part, at, r, side, van):
    width, blocks = (.241, 42) if van else (.285, 32)

    def axle(x):
        return at + X*(x*width*side)

    tube([axle(x) for x in (-.52,-.50,-.41,-.33,.33,.41,.50,.53,.54)],
         [r*a for a in (.66,.81,.916,.957,.957,.916,.81,.73,.59)], TYRE, "Matte", blocks, part)
    for i in range(blocks):
        spin = Matrix.Rotation(2*PI*i/blocks, 3, "X")
        for sign in (-1, 1):
            offset = V((sign*width*.19, .959*r, sign*r*1.33/blocks))
            rot = spin @ Matrix.Rotation(sign*(.17 if van else .37), 3, "Y")
            box(at+spin@offset, (width*.406, r*.078, r*4.15/blocks), TREAD, rot=rot, part=part)
            rot = spin @ Matrix.Rotation(-sign*.69, 3, "Z")
            box(at+spin@V((width*.409*sign, r*.908, 0)), (width*.245,r*.097,r*(4.3 if i%2 else 3.1)/blocks),
                "373735", rot=rot, part=part)
    rim = "b9bab3" if van else "9d988a"
    bead(axle(.522),r*.752,r*.016,TREAD,part,blocks)
    bead(axle(.531),r*.706,r*.008,TYRE,part,blocks)
    bead(axle(.499),r*.81,r*.009,TYRE,part,blocks)
    bead(axle(.547),r*.63,r*.014,GASKET,part,blocks)
    # Rolled rim lip, dished steel centre, countersunk holes and exposed lugs.
    for a, b, size, tint in [(.51,.57,.594,BLACK), (.568,.60,.55,STEEL), (.598,.604,.502,DARK),
                             (.602,.613,.432,rim), (.61,.642,.246,rim), (.64,.69,.136,GASKET)]:
        tube([axle(a), axle(b)], r*size, tint, n=blocks, part=part)
    bead(axle(.602), r*.527, r*.022, CHROME, part)
    for count, x, a, b, size, col in [(12 if van else 8,.355,.61,.618,.063,DARK), (6,.192,.64,.683,.034,CHROME)]:
        for i in range(count):
            offset = Matrix.Rotation(i*2*PI/count, 3, "X") @ (Y*r*x)
            tube([axle(a)+offset,axle(b)+offset], r*size,col,n=8,part=part)
    # The sidewall and blocks use the dirty hem of the existing paint atlas.
    mesh = part.mesh().data
    mesh.materials[list(mesh.materials).index(mats["Matte"])] = mats["Rubber"]
    uv = mesh.uv_layers.new(name="Tread").data
    for loop in mesh.loops:
        p = part.verts[loop.vertex_index]-at
        uv[loop.index].uv = (.79+.3*p.z+.18*p.x, .205-.38*math.hypot(p.y,p.z)+.16*p.x)


def lamp(p, r):
    """Ribbed reflector, projector and glazing, facing -Z."""
    p = V(p)
    for z, size, col in [(0,1,BLACK),(.012,.9,CHROME),(.018,.81,DARK),(.021,.74,ALU),(.027,.43,"eae6c9")]:
        q = p-Z*z
        tube([q+Z*.015,q],r*size,col,n=18)
    for i in range(-3,4):
        box(p-Z*.028+X*(r*i*.19),(.003,r*(1.38-.105*abs(i)),.003),"b2bdba")
    pod(p-Z*.031,(r*.84,r*.84,.011),"a6c7ce","Acrylic",14,5)


def seat(hip):
    tilt = Matrix.Rotation(-.135, 3, "X")
    box(hip-Y*.212, (.56,.192,.536), BLACK, bevel=.037)
    box(hip-Y*.133, (.535,.152,.518), "74716a", "Canvas", bevel=.064)
    box(hip+Z*.263+Y*.241, (.541,.707,.168), GASKET, rot=tilt, bevel=.072)
    box(hip+Z*.216+Y*.241, (.452,.636,.149), "74716a", "Canvas", tilt, bevel=.052)
    box(hip+Z*.324+Y*.735, (.333,.219,.146), "575758", "Canvas", tilt, bevel=.062)
    for s in [-1, 1]:
        tube([hip+V((s*.088,.558,.302)),hip+V((s*.088,.668,.32))],.012,CHROME)
        box(hip+V((s*.232,.215,.151)),(.091,.629,.164),GASKET,rot=tilt,bevel=.043)
        box(hip+V((s*.229,-.119,-.023)),(.102,.146,.496),GASKET,bevel=.049)
    p = hip-X*math.copysign(.30,hip.x)
    box(p-Y*.045,(.052,.193,.082),BLACK,bevel=.018)
    box(p+Y*.054,(.043,.014,.066),LENS,bevel=.005)


def dashboard(hip, van):
    """The rotating part is local to the inclined steering shaft."""
    center = hip + V((0,.323,-.368))
    tilt = Matrix.Rotation(-.39,3,"X")
    shaft = center-tilt@Z*.27
    tube([shaft,center], [.069,.039], BLACK, "Matte", 14)
    wheel = Part("Steering",center)
    tube([center+V((.19*math.cos(i*PI/24),.19*math.sin(i*PI/24),0)) for i in range(49)],
         .0195, "282829", "Matte", 9, wheel, caps=False)
    for a in [.19, PI-.19, -PI/2]:
        spin = Matrix.Rotation(a, 3, "Z")
        box(center+spin@X*.126,(.121,.044,.035),BLACK,rot=spin,part=wheel,bevel=.015)
        box(center+spin@X*.127+Z*.018,(.068,.014,.006),STEEL,"Alloy",spin,wheel,.002)
    box(center,(.187,.127,.074),GASKET,bevel=.033,part=wheel)
    box(center+Z*.035,(.136,.086,.022),BLACK,bevel=.011,part=wheel)
    badge = "569590" if van else GOLD
    tube([center+Z*.046,center+Z*.051],.022,ALU,n=14,part=wheel)
    tube([center+Z*.05,center+Z*.053],.017,badge,n=14,part=wheel)
    wheel.mesh().rotation_euler.x = -.39
    for s in (-1,1):
        end = center+V((s*.199,.015,-.121))
        tube([center-Z*.15,end],.011,BLACK)
        tube([end-X*s*.038,end+X*s*.034],.021,GASKET)
        box(hip+V((s*.14,-.31,-.62)),(.091,.046,.144),BLACK,rot=tilt,bevel=.011)
    dash = V((0,hip.y+.226,hip.z-.704))
    box(dash-Z*.105,(1.97,.315,.437),"625e52" if van else GASKET,bevel=.079)
    box(dash+V((0,.126,-.077)),(1.926,.108,.492),BLACK,bevel=.052)
    box(dash+V((0,.063,.128)),(1.912,.019,.031),badge,"Alloy",bevel=.008)
    box(dash+V((.475,.025,.111)),(.625,.152,.065),"444440",bevel=.026)
    box(dash+V((.475,.05,.143)),(.126,.036,.027),DARK,bevel=.012)
    cluster = dash+V((hip.x,.128,.16))
    box(cluster,(.498,.263,.124),BLACK,bevel=.06)
    box(cluster+V((0,.108,.022)),(.472,.041,.149),GASKET,bevel=.019)
    for i,name in [(-1,"Tachometer"),(1,"Speedometer")]:
        p = cluster+V((i*.109,0,.062))
        for z,r,col in [(0,.101,STEEL),(.003,.096,ALU),(.006,.091,DARK)]:
            tube([p+Z*(z-.01),p+Z*z],r,col,n=32)
        for j in range(33):
            spin = Matrix.Rotation(2.2*(1-j/16),3,"Z")
            major = j%4==0
            box(p+Z*.008+spin@(Y*.079),(.003,.013 if major else .006,.002),
                RED if i<0 and j>25 else WHITE,rot=spin)
            if major:
                tick = p+Z*.01+spin@(Y*.058)
                label(str(j//4 if i<0 else j*5),lambda u,v:tick+V((u,v,0))*.0145,WHITE)
        label("x1000" if i<0 else "km/h",lambda u,v:p+V((u*.012,.026+v*.012,.009)),badge)
        needle = Part(name,p+Z*.012)
        box(needle.centre+Y*.031,(.004,.084,.003),"ff8541",part=needle)
        tube([needle.centre,needle.centre+Z*.005],.01,GASKET,n=14,part=needle)
        needle.mesh().rotation_euler.y = -2.2
    for x in (-.85,-.103,.103,.85):
        p = dash+V((x,.123,.168))
        box(p,(.173,.124,.038),DARK,bevel=.013)
        for j in range(-2,3):
            box(p+V((0,j*.019,.022)),(.151,.006,.012),GREY)
    box(dash+V((0,-.062,.145)),(.399,.253,.081),BLACK,bevel=.036)
    box(dash+V((0,-.009,.188)),(.216,.047,.012),"153532")
    label("S E N D A" if van else "V E G A",lambda u,v:dash+V((u*.032,v*.032-.009,.196)),"8ad2ac")
    for i in range(6):
        box(dash+V(((i-2.5)*.031,-.055,.188)),(.027,.013,.01),STEEL,bevel=.003)
    for x in (-.137,0,.137):
        p = dash+V((x,-.112,.184))
        tube([p,p+Z*.034],.04,STEEL,n=14)
        tube([p+Z*.031,p+Z*.039],.032,BLACK,n=14)
        box(p+V((0,.021,.041)),(.004,.016,.003),WHITE)
    console = V((0,hip.y-.144,hip.z-.173))
    box(console,(.329,.296,.963),BLACK,bevel=.061)
    tube([console+V((0,.119,-.118)),console+Y*.304],[.089,.035],GASKET,"Matte",12)
    pod(console+Y*.314,(.047,.054,.047),DARK)
    for s in [-1,1]:
        p = console+V((s*.073,.148,.194))
        tube([p,p+Y*.007],.055,STEEL,n=14)
        tube([p,p+Y*.009],.048,DARK,n=14)


def undercarriage(van):
    for s in [-1,1]:
        box((s*.52,.487,0),(.125,.213,4.87),BLACK,bevel=.023)
        for z in [-.82,.76]:
            box((s*.82,.398,z),(.607,.066,.105),GASKET)
        box((s*1.069,.415,0),(.237,.092,2.045),GASKET,bevel=.03)
        for k in range(3):
            box((s*(1.047+k*.044),.463,0),(.022,.008,1.938),STEEL,"Alloy")
    box((0,.586,-.353),(1.55,.146,2.676),BLACK,bevel=.06)
    box((0,.756,1.674),(1.989,.119,1.706),GASKET,bevel=.026)
    if van:
        box((0,.814,1.07),(1.966,.084,2.86),GASKET,bevel=.029)
    tube([(.547,.399,.21),(.547,.333,1.906),(.719,.34,2.617)],.046,STEEL,n=12)
    tube([(.714,.34,2.612),(.719,.34,2.621)],.037,DARK,n=12)
    for axle, z in zip(("Front","Rear"),AXLES):
        tube([(-.944,.381,z),(.944,.381,z)],.078,GASKET,n=12)
        pod((0,.39,z),(.227,.17,.215),BLACK)
        for s in [-1,1]:
            tube([(s*.53,.55,z),(s*.799,.284,z)],.04,GREY)
            at = V((s*.965,.377 if van else .414,z))
            tyre(Part(axle+("Left" if s<0 else "Right"),at),at,at.y,s,van)


def fender(s, z, start, stop, top, paint, van):
    """The wheel well is a hole in the skin, not an arch over a solid box."""
    radius = .46 if van else .493
    width = 1.117 if van else 1.139
    lip = []
    for i in range(25):
        a = PI*i/24
        course = []
        for x, r in [(.686,radius-.009),(width-.018,radius-.009),(width,radius+.004),
                     (width,radius+.023),(width-.023,radius+.056),(1.035,radius+.078)]:
            course.append(V((s*x,.442+(r-.022)*math.sin(a),z-r*math.cos(a))))
        lip.append(course)
    for j, (p, q) in enumerate(zip(lip,lip[1:])):
        for k in range(5):
            col = DARK if k==0 else (GASKET if van or k<3 else paint)
            body.polygon([p[k],p[k+1],q[k+1],q[k]],col,"Matte",flip=s<0)
        if not van and j%3==1:
            studs([p[3]],X*s,.012,STEEL)
    base = [V((s*1.035,.442,start)),*[course[-1] for course in lip],V((s*1.035,.442,stop))]
    for p,q in zip(base,base[1:]):
        body.polygon([p,V((p.x,top,p.z)),V((q.x,top,q.z)),q],paint,flip=s<0)
    box((s*.97,.335,z+radius+.015),(.29,.36,.039),BLACK,bevel=.012)


def windscreen(van,paint):
    sill, front, brow, edge = (1.225,-1.831,2.137,-1.072) if van else (1.265,-1.462,1.917,-.845)

    def at(u,v):
        return V((u*(.99-.096*v),sill+v*(brow-sill),front+(edge-front)*v-.076*(1-u*u)))

    for i in range(-6,6):
        a,b = i/6,(i+1)/6
        body.polygon([at(a,0),at(a,1),at(b,1),at(b,0)],"789299","Acrylic")
    for v in [0,1]:
        tube([at(i/6,v) for i in range(-6,7)],.036,BLACK,"Matte")
    # Fill the curved scuttle all the way to the dash, not just the two corners.
    for i in range(-6,6):
        p, q = at(i/6,0), at((i+1)/6,0)
        body.polygon([p,q,q+Z*.185-Y*.024,p+Z*.185-Y*.024],GASKET,flip=True)
    for side in [-1,1]:
        p, q = at(side,0), at(side,1)
        tube([p-Y*.102,p+Y*.012,q+Y*.022], [.047,.081,.071],paint,n=12)
        tube([at(side*.959,0),at(side*.959,1)],.021,GASKET)
        # Both wipers park to the same side of the screen.
        u = .447*side
        arm = at(u,.093)-Z*.027
        tube([at(u+.366,0),arm],.014,BLACK)
        tube([at(u+j*.1,.093+j*.013)-Z*.031 for j in range(-3,4)],.012,DARK)
        tube([at(u+.366,0)-Z*.048,at(u+.366,0)],.028,BLACK)
        m = V((1.235*side,1.559 if van else 1.493,front+.375))
        tube([m-X*(.256*side)-Y*.147,m-Y*.153,m],.031,GASKET)
        height = .32 if van else .198
        box(m,(.22,height,.166),BLACK if van else paint,bevel=.064)
        box(m+Z*.061,(.225,height+.005,.072),GASKET,bevel=.031)
        box(m+Z*.098,(.188,height-.036,.019),"899daa","Alloy",bevel=.009)
        box(m+V((0,-height*.21,-.081)),(.173,.023,.011),GOLD if van else STEEL,bevel=.005)
    tube([at(0,.985),at(0,.985)+V((0,-.059,.122))],.015,BLACK)
    box(at(0,.985)+V((0,-.077,.125)),(.277,.079,.037),BLACK,bevel=.018)
    box(at(0,.985)+V((0,-.077,.145)),(.246,.057,.006),STEEL)


def front(van, paint, trim):
    # A short scuttle and a steep nose on the van; pressed ribs and a long
    # centre bulge on the pickup. Leave a shut line above the radiator.
    if van:
        rows = [(-2.525,.918,1.012,1.061),(-2.459,1.023,.99,1.116),
                (-2.174,1.049,.99,1.177),(-1.83,1.047,.99,1.229)]
    else:
        rows = [(-2.566,.976,1.118,1.155),(-2.512,1.035,1.109,1.211),
                (-2.274,1.046,1.104,1.246),(-1.489,1.05,1.098,1.287)]
        pressed([(-2.426,.45,1.207,1.227),(-2.29,.462,1.219,1.268),
                 (-1.587,.555,1.245,1.307)],paint)
    pressed(rows,paint)
    top = 1.225 if van else 1.265
    scuttle = rows[-1][0]
    box((0,top-.132,(scuttle-1.015)*.5),(2.077,.265,-scuttle-.975),paint,bevel=.028)
    box((0,.798,-2.31),(2.065,.55,.414),paint,bevel=.066)
    box((0,.786,-1.713),(1.341,.644,1.009),BLACK,bevel=.046)
    for s in [-1,1]:
        tube([(s*w*.8,high-.012,z) for z,w,_,high in rows],.009,paint)
        box((s*1.032,1.052 if van else 1.135,-1.285),(.024,.049,.125),GOLD,bevel=.011)
        fender(s,AXLES[0],-2.437,-1.043,1.052 if van else 1.124,paint,van)
    for i in range(2):
        for j in range(13):
            box(((i*2-1)*(.156+.034*j),top+.006,scuttle-.015),(.018,.011,.105),BLACK)

    if van:
        pressed([(-2.656,.777,.351,.645),(-2.612,1.013,.316,.759),
                 (-2.49,1.068,.333,.787),(-2.196,1.065,.414,.722)],GASKET,"Matte")
        box((0,.865,-2.544),(1.195,.351,.118),BLACK,bevel=.047)
        for i in range(5):
            box((0,.75+.064*i,-2.61),(1.048+i*.031,.024,.024),ALU if i in (1,4) else STEEL,"Alloy")
        box((0,.882,-2.626),(.521,.105,.044),DARK,bevel=.021)
        label("S E N D A",lambda u,v:(-.096*u,.882+.096*v,-2.656),CHROME)
        box((0,.429,-2.657),(1.188,.119,.062),DARK,bevel=.026)
        for i in range(-7,8):
            box((.071*i,.425,-2.689),(.019,.087,.013),STEEL)
        box((0,.699,-2.638),(1.816,.032,.033),trim,bevel=.012)
        for s in [-1,1]:
            p = V((s*.793,.891,-2.524))
            box(p,(.465,.284,.163),GASKET,bevel=.056)
            box(p-Z*.078,(.415,.226,.029),ALU,"Alloy",bevel=.014)
            lamp(p+V((s*.048,.001,-.085)),.103)
            lamp(p+V((-s*.122,-.013,-.083)),.077)
            box(p+V((s*.173,.0,-.099)),(.059,.193,.04),GOLD,bevel=.017)
            for j in range(10):
                box(p+V((s*(.114-.033*j),0,-.119)),(.003,.182,.009),CHROME,"Alloy")
            box(p+V((0,0,-.128)),(.421,.232,.018),"b5c2bf","Acrylic",bevel=.009)
            box((s*.819,.533,-2.622),(.284,.209,.087),BLACK,bevel=.039)
            lamp((s*.819,.533,-2.662),.078)
            box((s*.986,.876,-2.412),(.103,.14,.206),GOLD,bevel=.04)
    else:
        pressed([(-2.681,.897,.525,.689),(-2.647,1.011,.479,.756),
                 (-2.529,1.088,.467,.755),(-2.259,1.065,.525,.739)],STEEL,"Alloy")
        box((0,.403,-2.508),(1.517,.176,.271),BLACK,bevel=.052)
        for i in range(-4,5):
            box((i*.086,.403,-2.646),(.051,.081,.012),STEEL,"Alloy",bevel=.006)
        tube([(-.57,.447,-2.667),(-.565,.708,-2.733),(-.537,.775,-2.741),(-.47,.808,-2.741),
              (.47,.808,-2.741),(.537,.775,-2.741),(.565,.708,-2.733),(.57,.447,-2.667)],
             .037,BLACK,"Matte",12)
        box((0,.714,-2.669),(1.424,.033,.031),BLACK,bevel=.01)
        box((0,.918,-2.516),(2.058,.422,.093),GASKET,bevel=.045)
        box((0,.937,-2.564),(1.193,.362,.079),CHROME,"Alloy",bevel=.039)
        box((0,.935,-2.59),(1.123,.299,.064),DARK,bevel=.024)
        for i in range(5):
            box((0,.823+i*.056,-2.625),(1.096,.014,.018),ALU if i!=2 else STEEL,"Alloy")
        box((0,.94,-2.639),(.43,.114,.021),DARK,bevel=.01)
        label("V E G A",lambda u,v:(-.107*u,.94+.107*v,-2.655),CHROME)
        for s in [-1,1]:
            p = V((s*.794,.97,-2.545))
            box(p,(.392,.272,.099),DARK,bevel=.046)
            for x in (.697,.883):
                lamp((s*x,.979,-2.588),.094)
            box((s*1.012,1.002,-2.456),(.073,.161,.151),GOLD,bevel=.026)
            box((s*.83,.798,-2.579),(.358,.068,.078),BLACK,bevel=.025)
            box((s*.83,.798,-2.618),(.325,.045,.026),GOLD,bevel=.011)
            for i in range(7):
                box((s*(.705+i*.04),.798,-2.633),(.004,.039,.003),YELLOW)
            box((s*.811,.607,-2.665),(.273,.163,.063),GASKET,bevel=.029)
            lamp((s*.811,.603,-2.692),.069)
            box((s*.529,.427,-2.636),(.183,.144,.081),GASKET,bevel=.022)
            tube([(s*.46,.47,-2.661),(s*.46,.393,-2.715),(s*.577,.39,-2.715),
                  (s*.577,.47,-2.661)],.019,LENS)
            studs([V((s*x,.617,-2.679)) for x in [.406,.621]],-Z,.018,BLACK)


def cab(s, van, paint, trim):
    bottom, top, a, b = (1.225,2.137,-1.831,-1.072) if van else (1.265,1.917,-1.462,-.845)
    end = -.14 if van else .048
    # Deep recesses for the actual glazing and the continuous A/B pillars.
    tube([(s*.899,top,b),(s*.926,top,end)],.07,paint,n=12)
    tube([(s*.991,bottom,a),(s*1.009,bottom,end)],.044,paint,n=10)
    if van:
        box((s*.996,.654,.493),(.103,.41,1.122),trim,bevel=.023)
        box((s*1.046,.65,.493),(.029,.124,1.121),GASKET,bevel=.013)
        box((s*.942,2.16,-.527),(.115,.165,.899),paint,bevel=.049)
        box((s*.973,2.229,-.277),(.083,.094,.458),paint,bevel=.032)
    doors = [(-1.04,end)] if van else [(-1.04,end),(end,1.009)]
    for i,(lo,hi) in enumerate(doors):
        z, length = (lo+hi)*.5,hi-lo
        box((s*.98,(bottom+.461)*.5,z),(.114,bottom-.461,length),BLACK,bevel=.027)
        box((s*.984,(bottom+.471)*.5,z),(.131,bottom-.483,length-.015),paint,bevel=.032)
        box((s*1.024,bottom-.06,z),(.073,.097,length-.018),paint,bevel=.025)
        box((s*1.029,bottom-.005,z),(.062,.028,length),GASKET,bevel=.009)
        box((s*1.052,.646,z),(.026,.123,length-.015),GASKET,bevel=.013)
        box((s*1.052,.829,z),(.016,.21 if van else .082,length-.018),trim)
        box((s*1.052,.958 if van else .898,z),(.015,.014,length-.018),GOLD)
        box((s*1.051,bottom-.134,hi-.188),(.032,.092,.245),BLACK,bevel=.015)
        box((s*1.078,bottom-.119,hi-.188),(.048,.034,.203),STEEL,"Alloy",bevel=.016)
        box((s*.918,.892,z),(.096,.508,length-.042),GASKET,bevel=.044)
        box((s*.848,.938,z),(.102,.085,.503),BLACK,bevel=.021)
        pane = [(s*1.007,bottom+.019,lo+.077 if i else a+.076),
                (s*.921,top-.025,lo+.088 if i else b+.069),
                (s*.928,top-.025,hi-.063),(s*1.008,bottom+.019,hi-.051)]
        glazing(pane if s>0 else pane[::-1])
        if van:
            tube([(s*1.015,bottom,-1.468),(s*.965,1.603,-1.468)],.017,BLACK)
        elif not i:
            tube([(s*1.008,bottom,hi),(s*.93,top,hi)],.069,BLACK,n=8)
        seat(V((s*.489,1.032 if van else .98,-.681 if van else (.597 if i else -.396))))
    tube([(s*.901,top-.097,end-.055),(s*.846,bottom-.047,end-.176),
          (s*.735,.725,end-.075)],.019,BLACK,"Matte")
    if not van:
        tube([(s*1.01,bottom,.982),(s*.932,1.91,.974)],.091,paint,n=10)
        tube([(s*.925,1.921,-.003),(s*.925,1.921,.994)],.055,paint,n=10)
    else:
        box((s*.979,1.735,-.122),(.152,1.06,.135),paint,bevel=.029)


def pickup(paint, trim):
    pressed([(-.966,.837,1.897,1.96),(-.852,.961,1.89,2.002),
             (-.482,.984,1.895,2.026),(.721,.979,1.896,2.021),(.944,.956,1.891,1.998),
             (1.041,.883,1.883,1.962)],paint)
    box((0,1.009,.987),(2.04,.555,.103),paint,bevel=.039)
    glazing([(-.894,1.28,1.026),(.894,1.28,1.026),(.868,1.909,.977),(-.868,1.909,.977)])
    box((0,1.96,1.048),(.352,.058,.043),LENS,bevel=.015)
    for j in range(-6,7):
        box((j*.116,.823,1.787),(.071,.033,1.323),"474b48",bevel=.013)
    box((0,1.046,2.494),(1.978,.502,.134),paint,bevel=.037)
    box((0,1.041,2.574),(1.588,.279,.032),DARK,bevel=.014)
    box((0,1.041,2.587),(1.568,.251,.028),paint,bevel=.012)
    label("V E G A",lambda u,v:(u*.216,1.039+.216*v,2.606),SAND)
    box((0,1.199,2.578),(.346,.071,.065),BLACK,bevel=.021)
    box((0,1.301,2.49),(2.056,.055,.164),GASKET,bevel=.015)
    box((0,.637,2.536),(2.14,.202,.292),STEEL,"Alloy",bevel=.044)
    for x in (-.453,-.151,.151,.453):
        box((x,2.114,1.158),(.081,.12,.072),DARK,bevel=.015)
        box((x,2.225,1.164),(.246,.203,.146),GASKET,bevel=.061)
        lamp((x,2.226,1.091),.099)
        for j in (-1,1):
            box((x+.054*j,2.226,1.047),(.008,.146,.009),GASKET)
    tube([(.811,1.275,-1.571),(.811,1.399,-1.541),(.808,2.281,-1.359)],
         [.017,.008,.004],DARK,"Matte")
    tube([(0,.572,2.456),(0,.39,2.506),(0,.385,2.718),(0,.476,2.718)],.034,BLACK)
    pod((0,.49,2.718),(.055,.052,.055),ALU,"Alloy")
    # Box liner, corner cutouts, flush filler, tubular sports bar and bed tie-downs.
    for s in [-1,1]:
        fender(s,AXLES[1],1.012,2.512,1.29,paint,False)
        box((s*.953,1.054,1.783),(.163,.478,1.53),paint,bevel=.036)
        box((s*.959,1.285,1.78),(.197,.075,1.541),BLACK,bevel=.026)
        box((s*.822,.868,1.573),(.312,.232,.851),GASKET,bevel=.068)
        box((s*.789,1.212,1.183),(.145,.206,.153),GASKET,bevel=.026)
        tube([(s*.799,1.264,1.183),(s*.795,1.925,1.174),(s*.762,2.004,1.162),
              (s*.663,2.058,1.158),(0,2.058,1.158)],.052,STEEL,n=14)
        tube([(s*.794,1.94,1.17),(s*.832,1.303,1.837)],.047,STEEL,n=12)
        box((s*.836,1.292,1.849),(.122,.074,.215),BLACK,bevel=.023)
        for z in (1.51,2.276):
            tube([(s*.952,1.315,z-.051),(s*.952,1.369,z-.051),
                  (s*.952,1.369,z+.051),(s*.952,1.315,z+.051)],.012,ALU)
        for i,c in enumerate([trim,GOLD]):
            u = 1.014+i*.034
            stripe = [(s*1.041,u,1.03),(s*1.041,u+.025,1.03),
                      (s*1.041,u+.138,2.183),(s*1.041,u+.116,2.16)]
            body.polygon(stripe,c,flip=s<0)
        label("4x4",lambda u,v:(s*1.043,1.138+.109*v,2.321-s*.109*u),SAND)
        box((s*.934,.991,2.534),(.194,.526,.119),BLACK,bevel=.032)
        for y,h,col in [(.818,.112,LENS),(.933,.094,WHITE),(1.044,.094,GOLD),(1.166,.132,LENS)]:
            box((s*.934,y,2.603),(.162,h,.04),col,"Enamel",bevel=.016)
        box((s*.728,.738,2.551),(.631,.049,.281),GASKET,bevel=.017)
    tube([(-1.035,1.098,1.296),(-1.051,1.098,1.296)],.087,BLACK,n=20)
    tube([(-1.046,1.098,1.296),(-1.055,1.098,1.296)],.077,paint,n=20)


def van_body(paint,trim):
    pressed([(-1.194,.892,2.115,2.171),(-1.082,.964,2.081,2.289),
             (-.83,.998,2.091,2.449),(-.541,1.012,2.11,2.541),(-.141,1.029,2.184,2.584),
             (.086,1.033,2.271,2.598),(2.238,1.033,2.271,2.598),
             (2.497,1.021,2.226,2.557),(2.602,.97,2.213,2.46)],paint)
    box((0,.649,2.51),(2.105,.333,.267),BLACK,bevel=.054)
    box((0,.817,2.532),(1.703,.047,.276),STEEL,"Alloy",bevel=.017)
    box((0,2.415,2.594),(.431,.068,.047),LENS,bevel=.019)
    box((0,1.533,2.516),(.086,1.504,.131),GASKET)
    # The fixed sill is above the back tyre; the moving door clears it at any angle.
    door = Part("SlidingDoor")
    for s in [-1,1]:
        fender(s,AXLES[1],1.053,2.548,1.363,paint,True)
        box((s*.963,1.109,1.796),(.143,.491,1.48),paint,bevel=.043)
        box((s*1.036,2.303,1.181),(.054,.049,2.622),GASKET,bevel=.018)
        box((s*1.052,2.32,1.181),(.039,.021,2.621),ALU,bevel=.009)
        for part, a, b in [(door if s>0 else body,-.055,1.063),(body,1.077,2.531)]:
            z, width = (a+b)/2, b-a
            if a<0:
                box((s*.994,1.107,z),(.141,.491,width),paint,part=part,bevel=.031)
                box((s*1.048,.899,z),(.046,.074,width-.009),trim,part=part)
                box((s*1.057,.958,z),(.035,.014,width-.009),GOLD,part=part)
                box((s*1.068,1.14,.136),(.043,.083,.231),BLACK,part=part,bevel=.019)
                box((s*1.089,1.149,.136),(.031,.033,.197),STEEL,part=part,bevel=.016)
            box((s*.974,2.171,z),(.134,.244,width),paint,part=part,bevel=.034)
            for end in [a+.049,b-.049]:
                box((s*.976,1.71,end),(.129,.783,.104),paint,part=part,bevel=.024)
            glass = [(s*1.009,1.36,a+.107),(s*1.009,2.051,a+.107),
                     (s*1.009,2.051,b-.107),(s*1.009,1.36,b-.107)]
            glazing(glass if s>0 else glass[::-1],.037,part,"35505b")
            box((s*1.014,1.708,z),(.027,.684,.036),BLACK,part=part)
            box((s*1.052,1.312,z),(.031,.048,width-.012),trim,part=part)
        box((s*1.048,1.19,1.832),(.039,.062,1.301),GASKET,bevel=.017)
        box((s*1.068,1.185,1.832),(.018,.018,1.273),STEEL)
        # The rear coach line turns up over the wheel arch.
        for y,h,col in [(.858,.07,trim),(.958,.015,GOLD)]:
            for z0,z1,rise,next_rise in [(1.092,1.449,.0,.153),(1.449,2.503,.153,.153)]:
                body.polygon([(s*1.042,y+rise,z0),(s*1.042,y+rise+h,z0),
                              (s*1.042,y+next_rise+h,z1),(s*1.042,y+next_rise,z1)],col,flip=s<0)
        box((s*.99,1.566,2.526),(.114,1.53,.143),paint,bevel=.037)
        box((s*.886,1.59,2.537),(.192,1.511,.139),paint,bevel=.032)
        box((s*.426,1.114,2.508),(.828,.587,.148),paint,bevel=.035)
        box((s*.426,2.167,2.514),(.828,.209,.148),paint,bevel=.029)
        box((s*.426,1.309,2.585),(.818,.057,.013),trim)
        x = s*.426
        glazing([(x-.37,1.415,2.554),(x+.37,1.415,2.554),
                 (x+.37,2.072,2.554),(x-.37,2.072,2.554)],.035,tint="375763")
        for y in [1.013,1.912]:
            box((s*.859,y,2.615),(.14,.07,.051),STEEL,bevel=.012)
            tube([(s*.88,y-.066,2.641),(s*.88,y+.066,2.641)],.018,BLACK)
        box((s*.975,1.397,2.588),(.144,.717,.126),DARK,bevel=.037)
        for y,h,col in [(1.142,.127,LENS),(1.282,.116,WHITE),(1.416,.125,GOLD),(1.612,.23,LENS)]:
            box((s*.975,y,2.647),(.118,h,.052),col,"Enamel",bevel=.023)
    box((.133,1.197,2.595),(.203,.079,.062),BLACK,bevel=.021)
    label("S E N D A",lambda u,v:(-.458+.086*u,1.168+.086*v,2.59),STEEL)
    for i in [-1,1]:
        box((i*1.05,1.522,-.063),(.015,1.331,.018),BLACK)
        label("S E N D A",lambda u,v:(i*1.045,2.17+.101*v,1.814-i*.101*u),trim)
        for z, height, col in [(1.302,.11,trim),(1.438,.074,GOLD)]:
            body.polygon([(i*1.045,2.119,z-.116),(i*1.045,2.119+height,z),
                          (i*1.045,2.119,z+.116)],col,flip=i<0)
        for j in range(5):
            box((i*1.047,2.115+.024*j,2.298),(.024,.011,.153),GASKET)
    return door


def conversion(trim):
    kit = Part("Camper")
    for s in [-1,1]:
        box((s*.697,2.656,.941),(.043,.11,2.631),ALU,part=kit)
        for z in [-.114,.851,2.131]:
            box((s*.681,2.608,z),(.114,.12,.151),GASKET,part=kit)
        # Birch lining, curtains held back at the pillars and a reading strip.
        for j in range(9):
            box((s*(.048+j*.097),.87,1.23),(.094,.029,2.362),"a47753",part=kit)
            box((s*(.05+j*.102),2.259,1.25),(.099,.03,2.366),OAK,part=kit)
        tube([(s*.878,2.078,1.14),(s*.878,2.078,2.427)],.017,STEEL,part=kit)
        for z in [1.218,2.343]:
            for j in range(5):
                x = s*(.9+j%2*.027)
                tube([(x,2.091,z+(j-2)*.027),(s*.884,1.547,z+(j-2)*.013),
                      (x,1.376,z+(j-2)*.022)],.027,SAND,"Canvas",7,kit)
            box((s*.885,1.55,z),(.074,.087,.122),trim,part=kit,bevel=.02)
    for z in [.79,1.81]:
        box((0,2.711,z),(1.393,.08,.99),ALU,part=kit)
        for j in range(8):
            box(((j-3.5)*.164,2.756,z),(.158,.013,.921),"273c52",part=kit)
        for j in range(4):
            box((0,2.764,z+(j-1.5)*.227),(1.321,.002,.006),GREY,part=kit)
    # The curled sleeping clip has its head towards the tailgate and feet
    # towards the aisle. Leave clear space on the right for the kitchenette.
    for i in range(3):
        box((-.394,1.058,.584+i*.703),(1.053,.387,.68),"ac7752",part=kit,bevel=.017)
        box((.149,1.139,.584+i*.703),(.041,.039,.183),ALU,part=kit)
    box((-.383,1.324,1.284),(1.11,.16,2.102),SAND,"Canvas",bevel=.06,part=kit)
    box((-.383,1.416,1.28),(1.112,.052,2.072),CLOTH,"Canvas",bevel=.025,part=kit)
    box((-.507,1.486,1.953),(.651,.114,.443),WHITE,"Canvas",bevel=.056,part=kit)
    box((-.383,1.472,.401),(1.114,.061,.338),"784334","Canvas",bevel=.029,part=kit)
    for i in range(4):
        box((-.383,1.501,.342+i*.04),(1.064,.007,.022),WHITE if i%2 else SAND,"Canvas",part=kit)
    box((-.468,2.103,2.233),(.925,.264,.381),OAK,bevel=.023,part=kit)
    for x in [-.676,-.259]:
        box((x,2.099,2.031),(.395,.198,.04),trim,bevel=.016,part=kit)
        box((x,2.054,1.998),(.151,.018,.032),ALU,part=kit)
    box((.685,1.184,1.901),(.519,.68,.924),trim,bevel=.032,part=kit)
    for j in range(3):
        box((.417,1.021+j*.179,1.908),(.036,.163,.808),OAK,bevel=.011,part=kit)
        box((.391,1.066+j*.179,1.908),(.032,.02,.181),GASKET,part=kit)
    box((.685,1.543,1.901),(.562,.073,.975),"dcb17d",bevel=.025,part=kit)
    box((.685,1.585,1.787),(.377,.019,.372),ALU,"Alloy",part=kit)
    box((.685,1.594,1.787),(.328,.014,.324),STEEL,"Alloy",part=kit,bevel=.006)
    tube([(.713,1.579,2.06),(.713,1.764,2.06),(.713,1.793,2.02),(.713,1.793,1.929),
          (.713,1.756,1.901)],.018,CHROME,part=kit)
    tube([(1.063,2.429,-.303),(1.063,2.429,2.399)],.087,SAND,"Matte",16,kit)
    for z in [-.303,2.399]:
        box((1.022,2.426,z),(.269,.209,.104),GASKET,part=kit,bevel=.037)
    tube([(-.737,2.242,.272),(-.737,2.242,1.948)],.022,"fff6d0",part=kit)
    marker("Mattress",V((-.701,1.484,1.257)))
    marker("Pillow",V((-.507,1.543,1.953)))
    kit.mesh()


def civil(van):
    name = "Senda" if van else "Vega"
    finishes(name)
    paint,trim = ("dfddcd","276b6e") if van else ("a54229","d8b07a")
    undercarriage(van)
    front(van,paint,trim)
    windscreen(van,paint)
    driver = V((-.489,1.032,-.681)) if van else V((-.489,.98,-.396))
    marker("DriverSeat",driver)
    marker("FrontSeat",V((-driver.x,driver.y,driver.z)))
    dashboard(driver,van)
    for s in [-1,1]:
        cab(s,van,paint,trim)
    door = None
    if van:
        door = van_body(paint,trim)
        conversion(trim)
    else:
        pickup(paint,trim)
    for z,y in [(-2.664 if van else -2.688,.573 if van else .607),(2.689,.646)]:
        sign = math.copysign(1,z)
        box((0,y,z),(.592,.159,.041),DARK,bevel=.012)
        box((0,y,z+sign*.022),(.563,.124,.011),WHITE)
        box((-.254*sign,y,z+sign*.03),(.047,.123,.009),"234b89")
        label("7823 SN" if van else "1524 VG",lambda u,v:(sign*(.014+.107*u),y+.107*v,z+sign*.035),BLACK)
    livery([paint,trim],door)
    export(name.lower())


def export(name):
    # Include empties, never a scaled root lost when the simulation rotates a wheel.
    for obj in bpy.context.scene.objects:
        obj.location *= ROAD_UNIT
        if obj.type == "MESH":
            obj.data.transform(Matrix.Scale(ROAD_UNIT, 4))
    bpy.context.view_layer.update()
    path = OUT / (name+".glb")
    bpy.ops.export_scene.gltf(filepath=str(path), export_format="GLB", export_yup=True,
                              export_animations=False, export_apply=True)
    print("LINCE", path, path.stat().st_size, "bytes",
          sum(len(f.vertices)-2 for m in bpy.data.meshes for f in m.polygons), "triangles")


if __name__ == "__main__":
    model = sys.argv[-1]
    if model in SOURCES:
        adapt(model, AIR_UNIT if model == "apache" else ROAD_UNIT, OUT / (model + ".glb"))
    elif model in ("senda", "vega"):
        civil(model == "senda")
    else:
        raise ValueError("Expected apache, humvee, jeep, senda or vega")
