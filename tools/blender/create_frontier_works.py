"""Architectural kit for Last Day. Blender 4.2 background, factory startup.
One mesh per prefab; metres, Godot Y up, door at -Z. The two service roofs
and the aircraft bays are shared by La Vega and Lince.
"""
import math
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector as V

sys.path.insert(0, str(Path(__file__).resolve().parent))
from create_rescue_helicopter import (
    ALU, BLACK, DARK, GASKET, GREY, RED, ROOT, SAND, STEEL, WHITE, X, Y, YELLOW, Z,
    Part, box, contact_shade, pod, tube,
)

OUT = ROOT / "assets/models/environment/frontier_works.glb"
SLATE, IRON, BLUE, TEAL = "455056", "555953", "386374", "477c77"
RUST, WOOD, OAK, ZINC = "a05432", "94694c", "724632", "c2c4bc"
GLAZE, PLASTER, CREAM, CHERRY = "608597", "c9c3af", "e8dfc4", "ae4731"
PI = math.pi
# UV2.x in frontier_works.gdshader. Only actual see-through panes need a second surface.
FINISHES = ("Matte", "Enamel", "Alloy", "Brick", "Timber", "Window", "Sheet", "Lamp", "Tile", "Hazard", "Ripstop")


class Building(Part):
    def mesh(self):
        finishes = self.data
        self.data = [(rgb, "Acrylic" if key == "Acrylic" else "Matte", smooth)
                     for rgb, key, smooth in finishes]
        obj = super().mesh()
        mesh = obj.data
        shade = contact_shade(mesh, self.faces, finishes)
        mesh.uv_layers.new(name="Metres")
        mesh.uv_layers.new(name="Finish")
        uv, tag = mesh.uv_layers
        for face, (_, key, _) in zip(mesh.polygons, finishes):
            # Use a consistent elevation across the separate piers, sills and lintels.
            nx, ny, nz = map(abs, face.normal)
            axes = (0, 2) if nz > max(nx, ny) else ((0, 1) if ny > nx else (2, 1))
            code = FINISHES.index(key) if key != "Acrylic" else 0
            for i in face.loop_indices:
                vertex = mesh.loops[i].vertex_index
                p = self.verts[vertex]
                uv.data[i].uv = (p[axes[0]], 1-p[axes[1]])
                tag.data[i].uv = (code, 1-shade[vertex])
        mesh.update()
        return obj

    def block(self, p, size, col, finish="Matte", rot=None, bevel=0):
        box(p, size, col, finish, rot, self, bevel)

    def pipe(self, ends, r, col=STEEL, n=8, finish="Alloy"):
        tube(ends, r, col, finish, n, self)

    def beam(self, a, b, w, col, depth=None):
        d = V(b)-V(a)
        rot = d.to_track_quat("Y", "Z").to_matrix()
        self.block((V(a)+V(b))*.5, (w, d.length, depth or w), col, "Alloy", rot)

    def pane(self, p, width, height, cols, rows, side=False, clear=False):
        x, y, z = p
        def at(u, v):
            return (x, y+v, z+u) if side else (x+u, y+v, z)

        def slot(u, v, w, h, d, color, finish="Enamel"):
            size = (d,h,w) if side else (w,h,d)
            self.block(at(u,v),size,color,finish)

        if clear:
            self.polygon([at(u*width*.5,v*height*.5) for u,v in [(-1,-1),(1,-1),(1,1),(-1,1)]],
                         GLAZE,"Acrylic")
        else:
            slot(0,0,width,height,.092,GLAZE,"Window")
        for i in range(cols+1):
            edge = i in (0,cols)
            slot(width*(i/cols-.5),0,.112 if edge else .052,height+.1,.26 if edge else .159,SLATE)
        for i in range(rows+1):
            slot(0,height*(i/rows-.5),width,.078 if i in (0,rows) else .044,.18,ALU)
        slot(0,-height*.5-.05,width+.23,.124,.38,ZINC)
        slot(0,height*.5+.078,width+.19,.094,.32,IRON)

    def strip_light(self, p, width):
        self.block(p,(width,.122,.315),SLATE,"Enamel")
        self.block(V(p)-Y*.077,(width-.14,.053,.231),"ffeac3","Lamp")


def hangar():
    o = Building("BarrelRoof")
    def arc(a,z,lift=0):
        return (14.46*math.sin(a),8.76+lift+3.59*math.cos(a),z)
    for i in range(24):
        a, b = PI*(i/24-.5), PI*((i+1)/24-.5)
        o.polygon([arc(a,-14.46),arc(a,14.46),arc(b,14.46),arc(b,-14.46)],SLATE if i%3 else IRON,"Enamel")
        o.pipe([arc(a,-14.46,.019),arc(a,14.46,.019)],.03,ALU,6)
        for side in [-1,1]:
            z = side*14.36
            o.polygon([arc(a,z),arc(b,z),(arc(b,z)[0],8.53,z),(arc(a,z)[0],8.53,z)],"526e68","Sheet",
                      flip=side==1)
            o.pipe([(arc(a,z)[0],8.61,z+side*.04),arc(a,z+side*.04)],.046,ZINC,6)
        if i in [8,9,14,15]:
            for bay in [-9,0,9]:
                u, v = bay-3.3, bay+3.3
                o.polygon([arc(a,u,.067),arc(a,v,.067),arc(b,v,.067),arc(b,u,.067)],"73989d","Window")
                for j in range(7):
                    z = u+1.1*j
                    o.pipe([arc(a,z,.096),arc(b,z,.096)],.04,ZINC,6)
    for z in [-14.53,-10.42,-6.22,-2.11,2.11,6.22,10.42,14.53]:
        o.pipe([arc((i/24-.5)*PI,z,.04) for i in range(25)],.097,ZINC)
    for sign in [-1,1]:
        x = 14.31*sign
        o.pipe([(x,8.43,-14.4),(x,8.43,14.4)],.144,STEEL)
        for z in [-13.5,13.5]:
            o.pipe([(x,8.52,z),(x+sign*.21,8.1,z),(x,.43,z),(x,.204,z+sign*.27)],.084,GREY)
        for z in [-11,-7,-3,1,5,9,13]:
            for j in range(9):
                o.block((x-sign*.086,3.95,z-2.8+j*.43),(.093,4.12,.065),GREY,"Alloy")
        for z in [-14.53,14.53]:
            for j in range(6):
                o.block((sign*9.51,9.197+j*.143,z),(2.5,.086,.107),IRON,"Alloy")
    o.pane((0,10.13,-14.523),12.1,1.51,12,2)
    o.pane((0,10.13,14.523),12.1,1.51,12,2)
    o.mesh()


def shop_roof():
    o = Building("Sawtooth")
    for bay in [-10.37,-3.46,3.45]:
        for s in [-1,1]:
            x = s*11.51
            o.polygon([(x,5.39,bay),(x,7.53,bay+5.6),(x,5.39,bay+6.91)],RUST,flip=s>0)
            o.pane((s*11.24,3.36,bay+3.62),5.77,1.52,7,2,True)
            o.pipe([(s*11.28,.08,bay+.61),(s*11.28,5.58,bay+.61)],.078,STEEL)
        for a,b,y1,y2,col in [(0,5.6,5.33,7.53,IRON),(5.6,6.91,7.53,5.33,"74999d")]:
            o.block((0,(y1+y2)/2,bay+(a+b)*.5),(23.14,.14,math.hypot(b-a,y2-y1)),col,
                    "Sheet" if not a else "Window",Matrix.Rotation(-math.atan2(y2-y1,b-a),3,"X"))
            for j in range(-10,11):
                x = j*1.14
                o.pipe([(x,y1+.073,bay+a),(x,y2+.073,bay+b)],.048,ALU,6)
        o.pipe([(-11.621,7.584,bay+5.6),(11.621,7.584,bay+5.6)],.094,STEEL)
    for s in [-1,1]:
        o.block((s*11.035,1.099,-.01),(.437,2.23,20.04),IRON,"Enamel")
        for i in range(6):
            o.block((s*11.15,1.141,-9.917+3.94*i),(.38,2.37,.326),RUST)
    o.mesh()


def tower():
    o = Building("TowerCatwalk")
    for face in range(4):
        rot = Matrix.Rotation(PI/2*face,3,"Y")
        def pt(x,y,z):
            return rot@V((x,y,z))
        for i in range(-5,6):
            o.pipe([pt(i*1.158,14.12,5.98),pt(i*1.158,15.16,5.98)],.035,YELLOW)
        for y in [14.52,15.15]:
            o.pipe([pt(-6,y,5.98),pt(6,y,5.98)],.036,YELLOW)
        for x in [-4.74,-2.43,0,2.43,4.74]:
            o.beam(pt(.63*x,11.46,3.47),pt(x,13.72,5.94),.25,IRON)
        for x in [-2.82,2.82]:
            o.pipe([pt(x,.074,3.61),pt(x,13.42,3.61)],.107,ALU,10)
            for j in range(5):
                o.block(pt(x,.99+j*2.61,3.629),(.33,.114,.36),IRON,rot=rot)
        for y in [4,8,12]:
            for x in [-1.91,-.973,0,.973,1.91]:
                o.block(pt(x,y,3.631),(.071,1.163,.066),ZINC,rot=rot)
    for x in [1.63,2.38]:
        o.pipe([(x,.069,-3.8),(x,12.58,-3.8)],.036,YELLOW)
    for j in range(40):
        y = j*.311+.21
        o.pipe([(1.63,y,-3.8),(2.38,y,-3.8)],.024,IRON)
    for i in range(8):
        y = 2.337+1.35*i
        o.pipe([(2+.526*math.cos(a*PI/8),y,-3.53-.928*math.sin(a*PI/8)) for a in range(9)],.037,YELLOW)
    for x in [-3.87,3.87]:
        o.pipe([(x,18.8,2),(x,24.72,2)],.049,ALU,10)
        o.pipe([(x,19.35,2),(x,21.17,2)],.26,RED,12)
    o.mesh()


def pump():
    o = Building("FuelStation")
    o.block((0,.109,0),(3.74,.219,1.69),GREY,"Enamel",bevel=.067)
    o.pipe([(-1.67,.888,.09),(-1.54,.888,.09),(.466,.888,.09),(.61,.888,.09)], [.43,.624,.624,.43],TEAL,24)
    for x in [-1.27,.172]:
        o.pipe([(x,.888,.09),(x+.078,.888,.09)],.645,SLATE,24)
        o.block((x,.389,.09),(.24,.46,.99),IRON)
    o.pipe([(-.48,1.163,.09),(-.48,1.668,.09)],.184,STEEL,16)
    o.pipe([(-.48,1.653,.09),(-.48,1.716,.09)],.235,RED,16)
    o.block((1.158,.968,-.04),(.873,1.594,.661),CHERRY,"Enamel",bevel=.084)
    o.block((1.158,1.439,-.039),(.905,.736,.708),PLASTER,"Enamel",bevel=.065)
    for s in [-1,1]:
        o.block((1.158,1.536,s*.365-.04),(.675,.289,.051),GASKET,bevel=.019)
        for j in range(7):
            o.block((.936+j*.074,1.536,s*.396-.04),(.043,.147,.013),YELLOW if j<5 else GREY,"Lamp" if j<5 else "Matte")
        o.block((1.158,1.286,s*.331-.04),(.455,.082,.069),SLATE,"Enamel")
        o.block((1.158,.854,s*.331-.04),(.584,.382,.036),GASKET,"Enamel")
        for z in range(3):
            o.block((1.158,.727+z*.119,s*.355-.04),(.503,.057,.051),RUST,"Enamel")
        o.pipe([(1.562,1.283,s*.163),(1.705,1.316,s*.163),(1.7,.497,s*.28),
                (1.398,.346,s*.532),(1.123,.554,s*.496),(1.123,1.121,s*.426)],.029,BLACK)
        o.pipe([(1.119,.935,s*.482),(1.151,1.169,s*.482),(1.223,1.21,s*.408)],.057,YELLOW)
        o.pipe([(-1.666,.233,s*.701),(-1.666,.763,s*.701),(.446,.763,s*.701),(.446,.233,s*.701)],.049,YELLOW)
    o.pipe([(-1.554,.214,.496),(-1.554,3.433,.496)],.061,STEEL)
    o.block((-1.554,3.109,.496),(1.146,.759,.112),TEAL,"Enamel")
    for side in (-1,1):
        o.block((-1.554,3.109+side*.358,.496),(1.18,.066,.157),CREAM,"Lamp")
        o.block((-1.554+side*.558,3.109,.496),(.063,.751,.155),CREAM,"Lamp")
    o.mesh()


def refinery():
    o = Building("Kilns")
    for x,h,w in [(-6,31,2.33),(0,18,2.57),(6,39,2.19)]:
        o.pipe([(x,0,0),(x,h*.68,0),(x,h,0)],[w,w*.725,w*.59],RUST,22)
        for j in range(6):
            r = w*(.588+.016*j)+.021
            o.pipe([(x,h*(1-.036*j),0),(x,h*(1-.036*(j+1)),0)],[r,r+.049],WHITE if j%2 else RED,22)
        o.pipe([(x,h,0),(x,h+.22,0)],w*.64,SLATE,22)
        o.pipe([(x,h+.224,0),(x,h+.239,0)],w*.53,DARK,22)
        for j in range(1,7):
            y = j*h*.109
            o.pipe([(x,y,0),(x,y+.118,0)],w*(1-j*.044)+.056,SLATE,20)
        for s in [-1,1]:
            o.pipe([(x+s*.36,1,-w-.16),(x+s*.36,h*.68,-w*.725-.16)],.039,ALU)
        for j in range(3,int(h*2)):
            y = j*.335
            z = -w-.16+w*.275*y/(h*.68)
            o.pipe([(x-.36,y,z),(x+.36,y,z)],.033,IRON,6)
    o.block((0,5.22,-.3),(18.613,.59,5.63),GREY,"Enamel")
    for z in [-2.94,2.365]:
        for y in [6.04,6.63]:
            o.pipe([(-9,y,z),(9,y,z)],.055,YELLOW)
        for x in range(-9,10,2):
            o.pipe([(x,5.469,z),(x,6.67,z)],.046,IRON)
    for x in [-8.92,-3.16,3.16,8.92]:
        o.block((x,2.49,-2.693),(.241,5.041,.293),IRON)
    o.mesh()


def lodge():
    rack = Building("TimberRack")
    for z in (-1.83, 1.83):
        rack.block((0,.086,z),(2.43,.18,.245),OAK,"Timber")
        for x in (-1.105,1.105):
            rack.block((x,.805,z),(.126,1.618,.191),RUST,"Alloy")
    for row in range(4):
        for j in range(5-row):
            x, y = (j-2+row*.5)*.416, .385+row*.36
            a, b = -2.55+.163*math.sin(j+row), 2.55+.19*math.cos(j+row*3)
            rack.pipe([(x,y,a),(x+.02,y+.012,0),(x,y,b)],[.195,.212,.203],OAK,12,"Timber")
            for end in (a,b):
                rack.pipe([(x,y,end-.008),(x,y,end+.008)],.165,SAND,12,"Timber")
                rack.pipe([(x,y,end-.012),(x,y,end+.012)],.084,WOOD,12,"Timber")
    rack.mesh()
    o = Building("TimberLodge")
    # Break each course at the reveals instead of hanging dark panes over solid logs.
    for j in range(29):
        o.block((0,-.021,j*.27-3.78),(9.85,.076,.266),WOOD if j%3 else "ad8159","Timber")
    for s in [-1,1]:
        for i in range(17):
            y = .096+i*.2
            glazed = 6 <= i <= 12
            tint = ["a06f46","ba8658","b47a49","8b5d40","ab724b"][i%5]
            end = 5.24 if i%2 else 5.14
            for a,b in ([(1.25,2.24),(3.99,end)] if glazed else [(1.25,end)]):
                o.pipe([(s*a,y,-4),(s*b,y,-4)],.137,tint,10,"Timber")
            for a,b in ([(-4.25,.44),(2.06,4.25)] if glazed else [(-4.25,4.25)]):
                o.pipe([(s*5,y,a),(s*5,y,b)],.144,tint,10,"Timber")
        o.pane((s*3.115,1.9,-4.081),1.75,1.4,3,2,clear=True)
        o.pane((s*5.067,1.9,1.25),1.62,1.4,3,2,True,True)
        for dx in [-1.26,1.26]:
            x = s*3.115+dx
            o.block((x,1.923,-4.158),(.576,1.536,.104),TEAL,"Timber")
            for k in range(9):
                o.block((x,1.36+k*.141,-4.224),(.456,.109,.043),BLUE,"Enamel",Matrix.Rotation(.43,3,"X"))
            for y in [1.34,2.47]:
                o.block((x-math.copysign(.173,dx),y,-4.262),(.295,.067,.031),GASKET)
        for z in [-4.81,-3.78,-1.22,1.22,3.78,4.43]:
            o.beam((0,5.382,z),(s*5.48,3.214,z),.19,OAK)
        o.block((s*2.76,4.404,-.153),(6,.211,9.55),"435650","Sheet",Matrix.Rotation(-s*.379,3,"Z"))
        for i in range(16):
            z = -4.75+i*.613
            o.pipe([(0,5.617,z),(s*5.453,3.455,z)],.043,GREY,6)
        o.block((s*5.526,3.278,-.153),(.19,.275,9.62),OAK,"Timber")
        o.pipe([(s*5.63,3.27,-4.97),(s*5.63,3.27,4.61)],.107,IRON)
        o.pipe([(s*5.62,3.27,3.41),(s*5.216,2.78,3.41),(s*5.216,.29,3.41),(s*5.41,.15,3.41)],.085,STEEL)
        o.block((s*1.302,1.53,-4.022),(.236,3.06,.48),SAND,"Timber")
        o.block((s*1.337,.25,-4.024),(.277,.514,.512),IRON,"Alloy")
        # The drawers and bedding stay within the two existing cot footprints.
        x = s*4.001
        o.block((x,.444,2.08),(1.53,.842,3.325),OAK,"Timber",bevel=.039)
        for z in [1.26,2.87]:
            o.block((s*3.221,.463,z),(.057,.604,1.56),WOOD,"Timber")
            o.block((s*3.176,.59,z),(.052,.039,.34),IRON,"Alloy")
        o.block((x,.92,2.08),(1.609,.172,3.351),SAND,bevel=.07)
        o.block((x,.99,2.08-s*.466),(1.617,.065,2.38),TEAL if s<0 else CHERRY,bevel=.026)
        for z in [-1.47,-1.36,-1.291,.617]:
            o.block((x,1.003,2.08+s*z),(1.621,.049,.035),CREAM)
        o.block((x,1.039,2.08+s*1.076),(1.12,.135,.66),CREAM,bevel=.063)
        o.block((s*3.303,1.708,4),(3.39,3.457,.243),WOOD,"Timber")
    o.block((0,.573,4),(3.29,1.21,.24),WOOD,"Timber")
    o.block((0,3.009,4),(3.29,.857,.24),WOOD,"Timber")
    o.pane((0,1.9,4),3.242,1.429,5,2,clear=True)
    o.block((0,3.19,-4),(2.639,.42,.314),TEAL,"Enamel")
    o.block((0,3.046,-4.025),(2.898,.132,.484),SAND,"Timber")
    o.pipe([(0,5.532,-4.982),(0,5.532,4.658)],.158,IRON)
    for s in [-1,1]:
        o.block((0,3.397,4.034*s),(10.24,.208,.39),OAK,"Timber")
        for j in range(-12,13):
            h = 1.94-abs(j)*.153
            o.block((j*.39,3.412+h*.5,4*s),(.387,h,.191),WOOD if j%3 else OAK,"Timber")
        for j in range(6):
            o.block((0,4.209+j*.098,4.123*s),(1.101,.068,.122),SLATE,"Enamel")
        o.block((0,3.368,1.22*s),(10,.167,.185),OAK,"Timber")
        o.strip_light((0,3.208,1.22*s),1.38)
    o.block((-3.154,5.173,2.194),(.743,2.24,.75),RUST,"Brick")
    o.block((-3.154,6.282,2.194),(.982,.174,.978),BLACK,"Enamel")
    o.mesh()


def observatory():
    o = Building("WeatherStation")
    for i in range(16):
        a = i*PI/8
        rot = Matrix.Rotation(a,3,"Y")
        def p(y,r,offset=0):
            return rot@V((offset,y,-r))
        if i:
            o.block(p(1.49,8),(3.239,3.023,.286),PLASTER,rot=rot)
            o.block(p(5.066,8),(3.239,1.408,.286),PLASTER,rot=rot)
            o.block(p(3.688,8),(3.203,1.38,.01),GLAZE,"Acrylic",rot)
            for x in [-1.517,-.51,.51,1.517]:
                o.block(p(3.69,8.037,x),(.087,1.391,.204),IRON,"Enamel",rot)
            for y in [3.006,4.013,4.358]:
                o.block(p(y,8.035),(3.23,.075,.186),ZINC,"Enamel",rot)
            o.block(p(1.071,8.069),(3.294,2.163,.231),BLUE,"Sheet",rot)
        else:
            o.block(p(4.507,8),(3.24,2.61,.341),BLUE,"Sheet",rot)
            o.block(p(3.322,8.32),(3.54,.193,.976),IRON,"Enamel")
            o.strip_light(p(3.186,8.514),2.5)
            for s in [-1,1]:
                o.block(p(1.605,8,s*1.541),(.19,3.21,.453),YELLOW,"Enamel")
                o.block(p(3.959,8.184,s*.941),(.92,.126,.08),CREAM,"Enamel")
            for j in range(-3,4):
                o.block(p(3.955+j*.096,8.204),(.083,.099,.081),CREAM,"Enamel",Matrix.Rotation(-j*.27,3,"Z"))
        o.block(p(3,8.152,-1.597),(.221,6,.33),CREAM,rot=rot)
        for y in [2.234,4.564,5.603]:
            if i or y > 3:
                o.block(p(y,8.193),(3.392,.137,.308),ZINC,rot=rot)
        o.pipe([p(6.091,8.292),p(7.214,8.292)],.043,IRON)
        for y in (6.648,7.197):
            o.pipe([p(y,8.292),Matrix.Rotation(PI/8,3,"Y")@p(y,8.292)],.043,YELLOW)
    for y,r,h,col in [(5.742,8.49,.44,STEEL),(6.17,7.556,.401,BLUE),(6.568,7.176,.193,IRON)]:
        o.pipe([(0,y,0),(0,y+h,0)],r,col,40)
    # A hemisphere above the instrument room, not a sphere through its ceiling.
    ribs = [j*PI/24 for j in range(12)] + [PI*.499]
    o.pipe([(0,6.71+6.204*math.sin(t),0) for t in ribs],[7.061*math.cos(t) for t in ribs],WHITE,48,"Enamel")
    for i in range(24):
        a = i*PI/12
        o.pipe([(7.075*math.cos(t)*math.sin(a),6.71+6.223*math.sin(t),7.075*math.cos(t)*math.cos(a))
                for t in ribs[:-1]],.039,ZINC,5)
    for x in [-1.112,1.112]:
        for i in range(16):
            a = (i+.5)*PI/16
            rot = Matrix.Rotation(math.atan2(7.113*math.sin(a),6.273*math.cos(a)),3,"X")
            at = V((x,6.693+6.273*math.sin(a),-7.113*math.cos(a)))
            o.block(at,(.286,1.437,.269),ALU,"Enamel",rot)
            if x<0:
                o.block((0,at.y,at.z),(2.175,1.499,.162),SLATE,"Sheet",rot)
    for x in [-.88,.88]:
        for z in [-.88,.88]:
            o.pipe([(x,6.151,z),(x*.311,18.046,z*.311)],.064,RED)
    for j in range(4):
        rot = Matrix.Rotation(j*PI/2,3,"Y")
        for i in range(4):
            y = 12.95+i*1.27
            w = (18.05-y)*.05+.273
            o.beam(rot@V((w,y,w)),rot@V((w-.064,y+1.27,-w+.064)),.056,WHITE)
        o.strip_light(rot@V((0,5.646,5.46)),2.1)
    o.pipe([(0,16.869,0),(0,20.95,0)],.095,ALU)
    for a in [0,2*PI/3,4*PI/3]:
        p = V((1.349*math.cos(a),20.831,1.349*math.sin(a)))
        o.pipe([(0,20.831,0),p],.052,IRON)
        pod(p,(.332,.278,.273),YELLOW,"Alloy",10,6,o)
    for i in range(3):
        o.block((i*1.46-1.46,.514,5.871),(1.448,1.022,1.001),BLUE,bevel=.048)
        o.block((i*1.46-1.46,1.61,5.92),(1.182,.805,.225),DARK,bevel=.042)
        o.block((i*1.46-1.46,1.59,5.802),(1.105,.728,.036),GLAZE,"Window")
        o.block((i*1.46-1.46,1.06,5.59),(.7,.05,.271),GASKET,"Enamel")
        for j in range(6):
            o.block((i*1.46-1.77+j*.13,.84,5.349),(.073,.048,.036),YELLOW if j%3 else RED,"Enamel")
    o.mesh()


def civic_accessories():
    # The wall is the XY plane. No verticals in a doorway or sightline.
    o = Building("Arcade")
    for s in [-1,1]:
        o.beam((s*1.322,.227,0),(s*1.322,-.187,1.397),.085,SLATE)
        o.beam((s*1.322,-.315,0),(s*1.322,-.151,1.013),.067,IRON)
        o.pipe([(s*1.322,.526,.013),(s*1.322,-.154,1.39)],.025,BLACK)
    for i in range(-8,9):
        col = CREAM if i%2 else CHERRY
        o.block((i*.194,.079,.722),(.197,.046,1.556),col,rot=Matrix.Rotation(.278,3,"X"))
        o.block((i*.194,-.217,1.456),(.197,.197,.043),col,bevel=.019)
    o.mesh()
    o = Building("Balconette")
    o.block((0,0,.236),(2.563,.148,.599),PLASTER,"Enamel")
    for x in [-1.159,1.159]:
        o.pipe([(x,.045,.444),(x,1.019,.444),(x,1.019,0)],.039,IRON)
        o.beam((x,-.42,0),(x,-.024,.467),.048,BLACK)
    for y in [.166,.911,1.017]:
        o.pipe([(-1.168,y,.441),(1.168,y,.441)],.027,BLACK)
    for i in range(-7,8):
        x = i*.147
        o.pipe([(x,.112,.436),(x,.967,.436)],.015,IRON,6)
        if not i%2:
            o.pipe([(x+.088*math.sin(j*PI/4),.506+.151*math.cos(j*PI/4),.454)
                    for j in range(9)],.015,IRON,6)
    for x in [-.8,-.333,.493]:
        o.pipe([(x,.069,.253),(x,.294,.253)],[.12,.183],RUST,12)
        for j in range(6):
            pod((x+.107*math.sin(j),.312+.051*j,.248+.093*math.cos(j)),
                (.101,.096,.077),"636936" if j%2 else "435136","Matte",6,4,o)
    o.mesh()
    o = Building("Receiver")
    for x in [-.342,.308]:
        o.pipe([(x,-1.317,.114),(x,1.331,.114)],.033,IRON)
        o.block((x,-.242,.137),(.438,.61,.263),GREY,"Enamel",bevel=.021)
        o.block((x,-.172,.271),(.233,.16,.044),DARK)
        for j in range(7):
            o.block((x,-.443+.024*j,.282),(.282,.009,.015),IRON)
    o.pipe([(-.342,1.337,.114),(-.312,1.623,.461),(0,1.579,.559),
            (.302,1.416,.236),(.308,1.226,.114)],.018,BLACK)
    o.pipe([(.308,.339,.146),(.308,.592,.801)],[.101,.456],ZINC,22)
    o.pipe([(.308,.51,1.146),(.308,.492,1.256)],.065,IRON)
    o.pipe([(.308,.212,.862),(.308,.331,1.164),(.308,.53,1.201)],.028,ALU)
    o.mesh()


def industrial_halls():
    # The workshop opens across the full width of both Humvee lanes.
    for name,w,d,h,gate,lintel,col in [
        ("AircraftBay",14,14,8.64,10,6.9,"526e68"),
        ("RollingMill",11,10,5.38,4.3,4.1,"925944"),
        ("MotorPool",11,10,5.38,11,4.95,"6e775c"),
    ]:
        o = Building(name)
        hangar = name == "AircraftBay"
        sill = 3.55 if hangar else 2.01
        o.block((0,-.04,0),(w*2,.109,d*2),GREY)
        o.block((0,sill*.5,d),(2*w+.4,sill,.38),col,"Sheet")
        o.block((0,(h+sill+1.92)*.5,d),(2*w+.4,h-sill-1.92,.38),col,"Sheet")
        o.block((0,(h+lintel)/2,-d),(2*w+.3,h-lintel,.37),col,"Sheet")
        o.block((0,lintel+.085,-d-.207),(2*w+.7,.169,.255),SLATE,"Enamel")
        o.block((0,h-.076,-d-.197),(2*w+.91,.157,.289),IRON,"Alloy")
        o.block((0,sill+.96,d),(w*.27,1.95,.38),col,"Sheet")
        for s in (-1,1):
            o.block((s*w*.931,sill+.96,d),(w*.14+.4,1.95,.38),col,"Sheet")
            o.pane((s*w*.5,sill+.96,d),w*.741,1.96,7,2,clear=True)
            if hangar:
                o.block((s*w,3.08,0),(.35,6.16,d*2),col,"Sheet")
                o.block((s*w,8.002,0),(.35,1.319,d*2),col,"Sheet")
                for z in range(-12,13,4):
                    o.pane((s*w,6.754,z),4,1.213,4,2,True,True)
            else:
                o.block((s*w,h/2,0),(.35,h,d*2),col,"Sheet")
            o.block((s*w,.76,0),(.47,1.52,d*2),GREY)
            o.block((s*w,1.647,0),(.483,.252,d*2),YELLOW,"Enamel")
            if gate < w:
                x = s*(w+gate)*.5
                o.block((x,lintel/2,-d),(w-gate,lintel,.39),IRON,"Sheet")
                for i in range(18):
                    o.block((x,.14+i*lintel/18,-d-.22),(w-gate-.15,.056,.079),STEEL,"Alloy")
                o.block((x,lintel*.67,-d-.312),(w-gate-.79,.721,.145),SLATE,"Enamel")
                for dx in (-.25,0,.25):
                    o.block((x+dx*(w-gate),lintel*.67,-d-.393),((w-gate)*.199,.459,.041),GLAZE,"Window")
                o.block((s*(gate+.44),1.44,-d-.337),(.293,.461,.189),TEAL,"Enamel")
                for i in range(3):
                    o.pipe([(s*(gate+.44),1.313+.13*i,-d-.42),(s*(gate+.44),1.313+.13*i,-d-.46)],
                           .043,CHERRY if not i else CREAM,8,"Enamel")
            o.block((s*(gate+.13),lintel/2,-d-.31),(.25,lintel,.168),YELLOW,"Hazard")
            o.block((s*(gate+.13),.268,-d-.31),(.34,.546,.21),SLATE,"Alloy")
            o.block((s*(gate-.38),lintel+.302,-d-.312),(.35,.215,.113),YELLOW,"Lamp")
            o.block((s*(gate-.61),.021,-.6),(.137,.01,2*d-1.37),YELLOW,"Enamel")
            for y in (1.824,2.016):
                o.pipe([(s*(w-.298),y,-d+.26),(s*(w-.298),y,d-.396),(s*1.4,y,d-.396)],.041,IRON)
            for i in range(5):
                z = -d+i*d*.5
                o.block((s*w,h*.5,z),(.66,h,.28),SLATE,"Alloy")
                o.beam((s*(w-.22),h-2,z),(s*(w-2.3),h-.17,z),.18,IRON)
                o.block((s*w,.68,z),(.697,1.36,.314),YELLOW,"Hazard")
        for j in range(5):
            z = -d+2+j*(2*d-4)/4
            o.block((0,h-.232,z),(w*2,.265,.19),SLATE,"Alloy")
            for s in (-1,1):
                o.strip_light((s*w*.478,h-.402,z),3.11)
        o.block((0,lintel+(.26 if gate == w else .39),-d-.456),(7.83,.722,.167),SLATE,"Enamel")
        o.block((0,h-.04,0),(2*w,.16,2*d),IRON)
        o.mesh()
    o = Building("FoundryTank")
    o.pipe([(0,0,0),(0,.7,0),(0,11.7,0),(0,12.7,0)], [5.41,5.16,5.16,.55],PLASTER,36)
    for i in range(7):
        h = .68+i*1.83
        o.pipe([(0,h,0),(0,h+.094,0)],5.224,IRON,36)
    o.pipe([(0,7.62,0),(0,9.77,0)],5.18,RUST,36)
    for i in range(20):
        a = i*PI/10
        x,z = 5.1*math.cos(a),5.1*math.sin(a)
        o.pipe([(x,11.47,z),(x,13.03,z)],.038,IRON)
    for h in (12.45,13):
        o.pipe([(5.1*math.cos(i*PI/20),h,5.1*math.sin(i*PI/20)) for i in range(41)],.054,YELLOW)
    for x in (-.44,.44):
        o.pipe([(x,0,-5.49),(x,13,-5.49),(x,13,-4.81)],.06,IRON)
    for j in range(40):
        o.pipe([(-.44,.32*j+.3,-5.49),(.44,.32*j+.3,-5.49)],.032,ZINC)
    o.mesh()


def freight():
    for name,col in [("Oxide",RUST),("Baltic",TEAL),("Ash",GREY)]:
        o = Building("Freight"+name)
        o.block((0,1.3,0),(12,2.55,2.3),col)
        for s in (-1,1):
            for i in range(45):
                o.block((-5.78+i*.263,1.3,1.17*s),(.115,2.42,.097),col,"Enamel")
            for y in (.073,2.53):
                o.block((0,y,1.17*s),(12.15,.145,.125),IRON)
                o.block((6*s,y,0),(.164,.145,2.45),IRON)
            for z in (-1.13,-.83,-.21,.21,.83,1.13):
                o.pipe([(s*6.06,.18,z),(s*6.06,2.47,z)],.04,ZINC)
                o.block((s*6.09,.86,z),(.075,.11,.28),STEEL)
            o.block((-4.32,1.97,s*1.226),(1.58,.47,.017),CREAM)
        o.mesh()


def arcade(o, trim, wall, brick=False):
    # Same eight-metre opening as SouthSites._block. The piers carry the
    # upper storeys; there is no wall behind the ground-floor shop windows.
    finish = "Brick" if brick else "Matte"
    o.block((0,-.034,0),(34,.1,16),ZINC,"Tile")
    o.block((0,3.957,0),(34,.106,16),PLASTER)
    for side in (-1,1):
        o.block((17*side,2,0),(.37,4,16),wall,finish)
        o.block((16.78*side,.52,0),(.126,1.07,15.73),trim,"Enamel")
        o.block((16.76*side,1.07,0),(.214,.083,15.73),WOOD,"Timber")
        for z in (-5,0,5):
            o.pane((side*17.18,2.16,z),2.4,1.89,3,2,True)
        z = side*8
        spans = [(-17,-4),(4,17)] if side < 0 else [(-17,17)]
        for left,right in spans:
            x, width = (left+right)*.5, right-left
            o.block((x,.419,z),(width,.849,.352),SLATE)
            o.block((x,3.66,z),(width,.692,.363),wall,finish)
            o.block((x,.819,z),(width,.113,.491),SAND)
            o.block((x,3.308,z),(width,.147,.49),trim,"Enamel")
            edge = left
            for j in range(-4,5):
                u = j*3.56
                if not left < u < right:
                    continue
                end = u-1.421
                o.block(((edge+end)*.5,2.07,z),(end-edge,2.54,.349),wall,finish)
                o.pane((u,2.073,z),2.864,2.448,3,2,clear=True)
                o.block((u,2.703,z),(2.856,.108,.28),trim,"Enamel")
                edge = u+1.421
            o.block(((edge+right)*.5,2.07,z),(right-edge,2.54,.349),wall,finish)
        for x in (-12,-5,5,12):
            o.strip_light((x,3.846,side*4.64),2.72)
        o.block((side*4.138,1.742,-8.057),(.271,3.487,.526),trim,"Enamel")
        o.block((side*4.368,1.557,-8.228),(.185,.347,.081),IRON,"Alloy")
        o.beam((side*5.72,4.92,-8.07),(side*5.72,3.72,-10.28),.072,STEEL)
        o.strip_light((side*3.29,3.421,-9.63),2.58)
    o.block((0,3.59,-9.19),(12.5,.26,2.61),trim,"Enamel")
    o.block((0,3.59,-10.412),(12.54,.577,.17),SLATE,"Enamel")
    o.block((0,3.92,-10.386),(12.68,.103,.235),trim,"Enamel")
    for i in range(-5,6):
        o.block((i*1.194,3.757,-9.159),(.055,.12,2.31),ZINC,"Alloy")


def tenement():
    o = Building("WorksFlats")
    arcade(o,TEAL,RUST,True)
    o.block((0,10,0),(34,12,16),"985e47","Brick")
    o.block((0,16.07,0),(34.7,.38,16.55),SLATE)
    for x in (-13,-8,11):
        o.block((x,17.53,2.7),(1,3,1),RUST,"Brick")
        o.block((x,19.09,2.7),(1.28,.23,1.28),IRON)
    for s in (-1,1):
        for z in (-4.1,0,4.1):
            for y in (6,10,14):
                o.pane((s*17.055,y,z),2.1,2.2,2,3,True)
        for y in (4.04,8.03,12.07,15.74):
            o.block((0,y,s*8.018),(34.15,.24,.52),PLASTER)
        for i in range(-4,5):
            x = i*3.63
            for j in range(3):
                y = 6+j*4
                o.pane((x,y,s*8.052),1.86,2.36,3,3)
                if s == -1 and i in (-3,0,3):
                    o.block((x,y-1.34,-8.51),(3.42,.206,1.48),GREY)
                    for dx in (-1.56,1.56):
                        o.pipe([(x+dx,y-.21,-8.03),(x+dx,y-.21,-9.15)],.043,IRON)
                        o.beam((x+dx,y-1.97,-8.04),(x+dx,y-1.417,-9.11),.089,IRON)
                        for k in range(4):
                            z = -8.24-k*.241
                            o.block((x+dx,y-.752,z),(.046,1.068,.052),IRON,"Enamel")
                    for k in range(13):
                        o.pipe([(x+(k-6)*.254,y-1.24,-9.15),(x+(k-6)*.254,y-.22,-9.15)],.024,IRON,5)
                    o.block((x,y-.21,-9.15),(3.2,.084,.12),IRON)
        for x in (-16.6,-9,9,16.6):
            o.pipe([(x,0,s*8.22),(x,15.69,s*8.22),(x,15.97,s*8.14)],.094,IRON)
            o.block((x,1.96,s*8.21),(.47,4,.39),SLATE)
    o.mesh()


def civic_halls():
    # Shared 8 m opening and covered porch, two distinct roof lines. The
    # narrow glazed lights above the counter stay visible from the street.
    for clinic in (True, False):
        o = Building("Dispensary" if clinic else "Exchange")
        color = "dad4b8" if clinic else "c09b6e"
        trim = TEAL if clinic else RUST
        top = 7.9 if clinic else 10.7
        arcade(o,trim,color)
        o.block((0,(top+4)/2,0),(34,top-4,16),color)
        for s in (-1,1):
            for z in (-5,0,5):
                o.pane((s*17.05,5.9,z),2.5,2.5,3,3,True)
            for j in range(-4,5):
                x = 3.56*j
                o.pane((x,6,s*8.047),1.68 if clinic else 2.48,2.43,3,3)
                if clinic:
                    for side in (-1,1):
                        u = x+side*1.21
                        o.block((u,6,s*8.13),(.64,2.43,.19),trim,"Timber")
                        for k in range(9):
                            o.block((u,5+.25*k,s*8.248),(.51,.135,.12),BLUE,"Enamel",Matrix.Rotation(-s*.42,3,"X"))
                else:
                    o.pane((x,8.5,s*8.052),2.48,1.27,3,2)
                    o.block((x+1.71,6.99,s*8.23),(.42,6.48,.61),PLASTER)
            for x in (-16.71,16.71):
                o.pipe([(x,.12,s*8.27),(x,top,s*8.27),(x,top,s*8.64)],.108,ZINC)
            for y in (4.07,top-.4,top):
                o.block((0,y,s*8.18),(34.8,.27,.69),CREAM)
        if clinic:
            for s in (-1,1):
                x = s*17.13
                o.polygon([(x,7.78,-8.37),(x,10.9,0),(x,7.78,8.37)],PLASTER,flip=s<0)
                angle = math.atan2(3,8.75)
                o.block((0,9.39,s*4.375),(35.76,.3,9.25),"b85e37",rot=Matrix.Rotation(angle*s,3,"X"))
                for j in range(-56,57):
                    x = j*.315
                    o.pipe([(x,11.04,0),(x,8.04,s*8.75)],.086,"b5714c" if j%4 else RUST,6,"Matte")
                o.block((s*12.4,10.4,2.7),(1.27,2.9,1.27),RUST,"Brick")
                o.block((s*12.4,11.86,2.7),(1.54,.27,1.54),SLATE)
            o.pipe([(-17.9,11.08,0),(17.9,11.08,0)],.17,CHERRY,10)
        else:
            o.block((0,10.81,0),(35.1,.46,17.1),SLATE)
            for i in range(3):
                o.block((0,11.6+i*1.23,-5.5),(14-3*i,1.53,6.36),color)
                o.block((0,12.3+i*1.23,-5.5),(14.4-3*i,.22,6.86),CREAM)
            for x in (-4.82,-3.89,3.89,4.82):
                o.block((x,8.33,-8.74),(.51,8.6,.57),CREAM)
            o.block((0,8.61,-8.64),(7,9.27,.95),trim)
            o.pipe([(0,10.17,-9.1),(0,10.17,-9.54)],2.86,SLATE,48)
            o.pipe([(0,10.17,-9.54),(0,10.17,-9.58)],2.61,CREAM,48,"Enamel")
            o.pipe([(0,10.17,-9.58),(0,10.17,-9.85)],.216,IRON,16)
            for j in range(60):
                if j%5:
                    a = j*PI/30
                    o.block((2.393*math.sin(a),10.17+2.393*math.cos(a),-9.61),(.046,.139,.052),
                            IRON,rot=Matrix.Rotation(-a,3,"Z"))
            for j in range(12):
                a = j*PI/6
                o.block((2.27*math.sin(a),10.17+2.27*math.cos(a),-9.63),(.16,.45,.13),
                        IRON,rot=Matrix.Rotation(-a,3,"Z"))
            for x,y in ((1.55,11.33),(-.98,10.84)):
                o.beam((0,10.17,-9.72),(x,y,-9.72),.159,SLATE)
        o.mesh()


def street_fittings():
    o = Building("ConcourseSeats")
    for s in (-1,1):
        o.block((s*1.09,.21,0),(.08,.41,.12),STEEL)
        o.block((s*1.09,.06,0),(.12,.12,.79),IRON)
    o.block((0,.34,0),(3.64,.12,.17),SLATE)
    for i in range(5):
        x = (i-2)*.715
        seat = BLUE if i != 3 else TEAL
        o.block((x,.46,0),(.65,.105,.59),seat,"Enamel",bevel=.047)
        o.block((x,.77,.318),(.65,.66,.102),seat,"Enamel",Matrix.Rotation(.14,3,"X"),.049)
        for s in (-1,1):
            o.pipe([(x+s*.333,.43,.27),(x+s*.333,.71,.27),(x+s*.333,.71,-.215)],.028,ZINC)
        for j in range(-3,4):
            o.block((x+.062*j,.9,.266),(.028,.145,.025),SLATE)
    o.mesh()
    o = Building("TicketDesk")
    o.block((0,.549,0),(4.8,1.1,1.12),TEAL)
    o.block((0,1.132,0),(4.96,.093,1.26),PLASTER,bevel=.029)
    o.block((0,.135,0),(4.85,.27,1.17),IRON)
    for s in (-1,1):
        x = 1.24*s
        o.block((x,1.36,.15),(.29,.38,.19),SLATE)
        o.block((x,1.59,.11),(.69,.43,.15),GREY,"Enamel",bevel=.019)
        o.block((x,1.59,.197),(.62,.38,.03),DARK)
        for j in range(4):
            o.block((x,1.21+j*.042,-.36),(.21,.047,.28),CREAM if j%2 else RUST)
        for j in range(12):
            o.block((x-1.03+.18*j,.65,-.57),(.041,.797,.052),ZINC)
    o.mesh()
    o = Building("StreetLantern")
    o.pipe([(0,.02,0),(0,.76,0),(0,6.21,0),(0,6.6,-.22),(0,6.94,-.83),
            (0,6.94,-2.36)],[.183,.113,.085,.079,.069,.057],IRON,10)
    o.pipe([(0,0,0),(0,.56,0)],.257,SLATE,10)
    o.block((0,6.91,-2.31),(.54,.23,1.34),SLATE,"Alloy",bevel=.09)
    o.block((0,6.78,-2.31),(.424,.098,1.12),CREAM,bevel=.038)
    o.mesh()


def passenger_hall():
    o = Building("Terminal")
    o.block((0,-.036,0),(58,.106,24),"bdbbab","Tile")
    for x in (-4.46,4.46):
        o.block((x,.021,0),(.274,.006,24),BLUE,"Tile")
        o.block((x,.0245,0),(.077,.003,24),SAND,"Tile")
    for s in (-1,1):
        o.block((s*29,.99,0),(.36,1.98,24),PLASTER)
        o.block((s*29,8.55,0),(.39,2.94,24),BLUE)
        for z in range(-12,13,4):
            o.block((s*29,5,z),(.46,10,.35),PLASTER)
        for x in (-26,-20,-14,-8,8,14,20,26):
            o.pane((x,3.44,s*12),5.99,6.87,3,4,clear=True)
            o.block((x,7.36,s*12),(6.08,1.1,.26),BLUE,"Sheet")
            o.block((x,.34,s*12),(6,.68,.32),IRON)
            o.block((x,1.29,s*12),(6,.099,.079),YELLOW,"Enamel")
            if abs(x) > 10:
                o.beam((x,2.8,s*12.04),(x,7.98,s*14.02),.27,SLATE)
        for z in range(-10,11,4):
            o.pane((s*29,4.53,z),4,5.14,3,2,True,True)
        # Raked transom above the glazing, following the butterfly roof.
        for side in (-1,1):
            o.polygon([(0,7.89,s*12),(29*side,7.89,s*12),(29*side,10.1,s*12),
                       (0,8.01,s*12)],ZINC,flip=s*side<0)
            for i in range(1,15):
                x = side*i*2
                o.beam((x,7.87,s*12),(x,7.99+abs(x)*.069,s*12),.13,IRON)
            o.beam((0,8.01,s*12),(side*29,10.04,s*12),.22,IRON)
        o.block((0,6.46,s*12),(10.01,3.1,.42),TEAL,"Sheet")
        o.block((0,6.55,s*12.245),(9.14,1.574,.111),BLUE,"Enamel")
        o.block((0,4.76,s*14),(21.43,.34,4.43),PLASTER,"Enamel")
        o.block((0,4.773,s*16.227),(21.67,.422,.113),SLATE,"Alloy")
        o.block((0,4.706,s*16.298),(21.66,.088,.042),YELLOW,"Lamp")
        for x in range(-9,10,3):
            o.strip_light((x,4.539,s*14.93),1.77)
        for x in (-9,9):
            o.pipe([(x,0,s*15.32),(x,4.68,s*15.32)],.14,IRON,10)
            o.pipe([(x,.17,s*15.32),(x,1.201,s*15.32)],.18,YELLOW,10,"Enamel")
            o.beam((x,3.381,s*15.32),(x,4.68,s*13.78),.11,STEEL)
            o.beam((x,3.381,s*15.32),(x*.84,4.68,s*15.32),.11,STEEL)
        o.block((s*15.5,9.24,0),(31.42,.42,31),ZINC,"Enamel",Matrix.Rotation(s*.069,3,"Z"))
        for j in range(13):
            x = s*(.6+2.5*j)
            o.block((x,8.44+abs(x)*.069,0),(.083,.12,31.13),IRON)
        for z in range(-14,15,4):
            o.beam((0,8,z),(31*s,10.11,z),.34,SLATE)
            o.block((15*s,7.86,z),(31,.24,.34),GREY)
            if abs(z)<12:
                for x in (5,13,21):
                    o.strip_light((x*s,7.687,z),4.826)
            for i in range(7):
                x = s*(3.75+i*4)
                o.beam((x,7.85,z),(x+s*2,8.18+abs(x)*.069,z),.14,IRON)
        # Suspended check-in and departure screens above the two banks of desks.
        for x in (-21,-14):
            for dx in (-1.5,1.5):
                o.pipe([(x+dx,4.02,s*5),(x+dx,7.98,s*5)],.046,ALU)
            o.block((x,3.62,s*5),(4.22,1.14,.22),SLATE)
            for side in (-1,1):
                o.block((x,3.62,s*5+.115*side),(4.05,.97,.027),DARK,"Enamel")
                for j in range(4):
                    for dx,w in [(-1.4,.71),(-.16,1.14),(1.4,.87)]:
                        o.block((x+dx,3.31+j*.21,s*5+.14*side),(w,.069,.039),YELLOW if j==3 else CREAM,"Lamp")
    o.mesh()
    o = Building("TowerCab")
    o.block((0,7,0),(7,14,7),PLASTER)
    o.block((0,14.13,0),(12.35,.61,12.35),IRON)
    o.block((0,15,0),(10.93,1.5,10.93),GREY)
    o.block((0,16.82,0),(11.05,2.77,11.05),GLAZE,"Window")
    o.block((0,18.252,0),(11.18,.47,11.18),SLATE,"Alloy")
    o.block((0,18.66,0),(12.18,.46,12.18),IRON)
    for j in range(4):
        rot = Matrix.Rotation(PI*j/2,3,"Y")
        for i in range(-5,6):
            o.block(rot@V((i,18.12,5.57)),(1,.83,.13),RED if i%2 else CREAM,rot=rot)
            o.block(rot@V((i,16.43,5.56)),(.107,2.52,.17),ZINC,rot=rot)
        for h in (4,8,12):
            o.block(rot@V((0,h,3.51)),(4.8,1.22,.11),GLAZE,"Window",rot)
            o.block(rot@V((0,h-.644,3.51)),(5,.144,.264),ZINC,"Enamel",rot)
    o.pipe([(0,18.91,0),(0,26.6,0)],.13,RED)
    for h in (20,22,24):
        o.pipe([(-1.21,h,0),(1.21,h,0)],.05,ZINC)
    o.mesh()
    o = Building("GuardPost")
    o.block((0,1.55,0),(5,3.1,5),"767d67","Sheet")
    o.block((0,.39,0),(5.13,.788,5.13),GREY)
    o.block((0,3.109,0),(5.684,.195,5.684),SLATE,"Enamel")
    o.block((0,3.238,0),(5.768,.085,5.768),ALU,"Alloy")
    for s in (-1,1):
        o.pane((0,2.057,s*2.521),4.339,1.279,5,2)
        o.pane((s*2.522,2.057,0),4.339,1.279,5,2,True)
        for side in (-1,1):
            o.block((s*2.49,1.87,side*2.49),(.174,2.467,.174),IRON,"Alloy")
        o.strip_light((0,2.97,s*2.687),1.228)
    o.mesh()


if __name__ == "__main__":
    for build in [hangar,shop_roof,tower,pump,refinery,lodge,observatory,civic_accessories,
                  industrial_halls,freight,tenement,civic_halls,street_fittings,passenger_hall]:
        build()
    bpy.context.view_layer.update()
    bpy.ops.export_scene.gltf(filepath=str(OUT),export_format="GLB",export_yup=True,
                              export_animations=False,export_apply=True)
    print("FRONTIER",OUT,OUT.stat().st_size,"bytes",len(bpy.data.objects),"pieces")
