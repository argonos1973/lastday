"""Architectural kit for Last Day. Blender 4.2 background, factory startup.
One mesh per prefab; metres, Godot Y up, door at -Z. The two service roofs
also fit Lince's original open hangars. Finishes are projected in Godot.
"""
import math
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector as V

sys.path.insert(0, str(Path(__file__).resolve().parent))
from create_rescue_helicopter import (
    ALU, BLACK, DARK, GASKET, GREY, RED, ROOT, SAND, STEEL, WHITE, X, Y, YELLOW, Z,
    Part, box, pod, tube,
)

OUT = ROOT / "assets/models/environment/frontier_works.glb"
SLATE, IRON, BLUE, TEAL = "455056", "555953", "386374", "477c77"
RUST, WOOD, OAK, ZINC = "a05432", "94694c", "724632", "c2c4bc"
GLAZE, PLASTER, CREAM, CHERRY = "608597", "c9c3af", "e8dfc4", "ae4731"
PI = math.pi


class Building(Part):
    def block(self, p, size, col, finish="Matte", rot=None, bevel=0):
        box(p, size, col, finish, rot, self, bevel)

    def pipe(self, ends, r, col=STEEL, n=8):
        tube(ends, r, col, "Alloy", n, self)

    def beam(self, a, b, w, col, depth=None):
        d = V(b)-V(a)
        rot = d.to_track_quat("Y", "Z").to_matrix()
        self.block((V(a)+V(b))*.5, (w, d.length, depth or w), col, "Alloy", rot)

    def pane(self, p, width, height, cols, rows, side=False, clear=False):
        x, y, z = p
        def slot(u, v, w, h, d, color):
            size = (d,h,w) if side else (w,h,d)
            self.block((x,y+v,z+u) if side else (x+u,y+v,z), size, color,
                       "Acrylic" if clear and color == GLAZE else "Matte")
        slot(0,0,width,height,.105,GLAZE)
        for i in range(cols+1):
            slot(width*(i/cols-.5),0,.063,height+.09,.151,IRON)
        for i in range(rows+1):
            slot(0,height*(i/rows-.5),width,.056,.159,ALU)
        slot(0,-height*.5-.05,width+.23,.11,.29,ZINC)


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
            o.polygon([arc(a,z),arc(b,z),(arc(b,z)[0],8.53,z),(arc(a,z)[0],8.53,z)],TEAL,
                      flip=side==1)
            o.pipe([(arc(a,z)[0],8.61,z+side*.04),arc(a,z+side*.04)],.046,ZINC,6)
        if i in [8,9,14,15]:
            for bay in [-9,0,9]:
                u, v = bay-3.3, bay+3.3
                o.polygon([arc(a,u,.067),arc(a,v,.067),arc(b,v,.067),arc(b,u,.067)],"73989d")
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
            o.pane((x,6.74,z-1),3.73,1.13,4,2,True)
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
                    "Enamel",Matrix.Rotation(-math.atan2(y2-y1,b-a),3,"X"))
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
    o.block((1.158,1.439,-.039),(.905,.736,.708),CREAM,bevel=.065)
    for s in [-1,1]:
        o.block((1.158,1.536,s*.365-.04),(.675,.289,.051),GASKET,bevel=.019)
        for j in range(7):
            o.block((.936+j*.074,1.536,s*.396-.04),(.043,.147,.013),YELLOW if j<5 else GREY)
        o.pipe([(1.562,1.283,s*.163),(1.705,1.316,s*.163),(1.7,.497,s*.28),
                (1.398,.346,s*.532),(1.123,.554,s*.496),(1.123,1.121,s*.426)],.029,BLACK)
        o.pipe([(1.119,.935,s*.482),(1.151,1.169,s*.482),(1.223,1.21,s*.408)],.057,YELLOW)
        o.pipe([(-1.666,.233,s*.701),(-1.666,.763,s*.701),(.446,.763,s*.701),(.446,.233,s*.701)],.049,YELLOW)
    o.pipe([(-1.554,.214,.496),(-1.554,3.433,.496)],.061,STEEL)
    o.block((-1.554,3.109,.496),(1.146,.759,.112),TEAL)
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
        rack.block((0,.086,z),(2.43,.18,.245),OAK)
        for x in (-1.105,1.105):
            rack.block((x,.805,z),(.126,1.618,.191),RUST,"Alloy")
    for row in range(4):
        for j in range(5-row):
            x, y = (j-2+row*.5)*.416, .385+row*.36
            a, b = -2.55+.163*math.sin(j+row), 2.55+.19*math.cos(j+row*3)
            rack.pipe([(x,y,a),(x+.02,y+.012,0),(x,y,b)],[.195,.212,.203],OAK,12)
            for end in (a,b):
                rack.pipe([(x,y,end-.008),(x,y,end+.008)],.165,SAND,12)
                rack.pipe([(x,y,end-.012),(x,y,end+.012)],.084,WOOD,12)
    rack.mesh()
    o = Building("TimberLodge")
    for s in [-1,1]:
        o.block((s*4.97,1.684,0),(.233,3.48,8.13),OAK,"Enamel")
        o.block((s*3.141,1.684,-4),(3.74,3.48,.236),WOOD,"Enamel")
        for i in range(17):
            y = .107+i*.199
            o.pipe([(s*5.051,y,-4.311),(s*5.051,y,4.341)],.124,WOOD if i%4 else OAK)
            o.pipe([(s*1.265,y,-4.058),(s*5.226,y,-4.058)],.121,OAK if i%3 else WOOD)
        o.pane((s*3.119,1.91,-4.202),1.73,1.215,3,2)
        o.pane((s*5.176,1.92,1.254),1.576,1.23,3,2,True)
        for z in [-4.29,4.29]:
            o.beam((0,5.548,z),(s*5.587,3.331,z),.175,CREAM)
        o.block((s*2.76,4.404,-.153),(6,.211,9.55),SLATE,"Enamel",Matrix.Rotation(-s*.379,3,"Z"))
        for i in range(16):
            z = -4.75+i*.613
            o.pipe([(0,5.617,z),(s*5.453,3.455,z)],.043,GREY,6)
        o.block((s*1.296,1.42,-4.219),(.211,2.85,.197),CREAM)
        o.block((s*4.001,.453,2.08),(1.53,.889,3.325),OAK,bevel=.052)
        o.block((s*4.001,.93,2.08),(1.634,.143,3.37),SAND,bevel=.049)
    o.block((0,1.69,4),(10,3.492,.246),WOOD,"Enamel")
    o.block((0,3.096,-4),(2.544,.687,.242),WOOD)
    for s in [-1,1]:
        o.polygon([(-5,3.377,4.04*s),(0,5.573,4.04*s),(5,3.377,4.04*s)],WOOD,flip=s>0)
    o.block((-3.154,4.716,2.194),(.743,3.159,.75),GREY,"Enamel")
    o.block((-3.154,6.282,2.194),(.982,.174,.978),BLACK)
    o.mesh()


def observatory():
    o = Building("WeatherStation")
    for i in range(16):
        a = i*PI/8
        rot = Matrix.Rotation(a,3,"Y")
        def p(y,r,offset=0):
            return rot@V((offset,y,-r))
        if i:
            o.block(p(2.881,8),(3.214,5.812,.286),PLASTER,"Enamel",rot)
            for j in [-1,0,1]:
                o.block(p(3.713,8.152,j*.914),(.816,1.34,.119),GLAZE,rot=rot)
            o.block(p(1.071,8.069),(3.294,2.163,.231),BLUE,"Enamel",rot)
        else:
            o.block(p(4.507,8),(3.24,2.61,.341),BLUE,rot=rot)
        o.block(p(3,8.152,-1.597),(.221,6,.33),CREAM,rot=rot)
        for y in [2.234,4.564,5.603]:
            if i or y > 3:
                o.block(p(y,8.193),(3.392,.137,.308),ZINC,rot=rot)
    for y,r,h,col in [(5.742,8.49,.44,STEEL),(6.17,7.556,.401,BLUE),(6.568,7.176,.193,IRON)]:
        o.pipe([(0,y,0),(0,y+h,0)],r,col,40)
    # A hemisphere above the instrument room, not a sphere through its ceiling.
    ribs = [j*PI/24 for j in range(12)] + [PI*.499]
    o.pipe([(0,6.71+6.204*math.sin(t),0) for t in ribs],[7.061*math.cos(t) for t in ribs],CREAM,40)
    for x in [-1.112,1.112]:
        for i in range(16):
            a = (i+.5)*PI/16
            rot = Matrix.Rotation(-a,3,"X")
            at = V((x,6.693+6.273*math.sin(a),-7.113*math.cos(a)))
            o.block(at,(.286,1.437,.269),ZINC,rot=rot)
            if x<0:
                o.block((0,at.y,at.z),(2.175,1.499,.162),SLATE,rot=rot)
    for x in [-.88,.88]:
        for z in [-.88,.88]:
            o.pipe([(x,6.151,z),(x*.311,18.046,z*.311)],.064,RED)
            for i in range(7):
                y = 6.7+i*1.51
                w = (18.5-y)*.046+.302
                o.beam((w,y,w),(w-.065,y+1.526,-w+.065),.07,WHITE)
    o.pipe([(0,16.869,0),(0,20.95,0)],.095,ALU)
    for a in [0,2*PI/3,4*PI/3]:
        p = V((1.349*math.cos(a),20.831,1.349*math.sin(a)))
        o.pipe([(0,20.831,0),p],.052,IRON)
        pod(p,(.332,.278,.273),YELLOW,"Alloy",10,6,o)
    for i in range(3):
        o.block((i*1.46-1.46,.514,5.871),(1.448,1.022,1.001),BLUE,bevel=.048)
        o.block((i*1.46-1.46,1.61,5.92),(1.182,.805,.225),DARK,bevel=.042)
        o.block((i*1.46-1.46,1.59,5.802),(1.105,.728,.036),GLAZE)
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
    # Leave the central aisle open to the road. The reused roof profiles
    # start at y=5.33 / 8.76 and include the skylights and external gutters.
    for barrel in (False, True):
        o = Building("AircraftBay" if barrel else "RollingMill")
        w, d, h, gate, lintel = (14, 14, 8.64, 10, 6.9) if barrel else (11, 10, 5.38, 4.3, 4.1)
        col = TEAL if barrel else RUST
        o.block((0,h/2,d),(2*w+.4,h,.38),col)
        o.block((0,(h+lintel)/2,-d),(2*w+.3,h-lintel,.37),col)
        for s in (-1,1):
            o.block((s*w,h/2,0),(.35,h,d*2),col)
            o.block((s*w,.76,0),(.47,1.52,d*2),GREY)
            o.block((s*(gate+w)/2,lintel/2,-d),(w-gate,lintel,.39),IRON)
            for i in range(18):
                o.block((s*(gate+w)/2,.14+i*lintel/18,-d-.22),(w-gate-.15,.092,.13),ZINC)
            o.block((s*(gate+.11),lintel/2,-d-.31),(.15,lintel,.135),YELLOW)
            for x in (3,8):
                o.pane((x*s,h*.57,d+.211),3.98,2.53,5,3)
            for i in range(5):
                z = -d+i*d*.5
                o.block((s*w,h*.5,z),(.66,h,.28),SLATE,"Alloy")
                o.beam((s*(w-.22),h-2,z),(s*(w-2.3),h-.17,z),.18,IRON)
            for j in range(4):
                o.block((s*gate*.5,h-.33,-d-.21+j*.02),(gate,.09,.14),STEEL)
        for j in range(5):
            z = -d+2+j*(2*d-4)/4
            o.block((0,h-.26,z),(w*2,.29,.19),SLATE)
            o.block((0,h-.51,z),(5,.14,.43),CREAM)
        o.block((0,lintel+.39,-d-.28),(7.3,.73,.23),SLATE)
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


def tenement():
    # Old brick works apartments. Open ground-floor arcade, central entry.
    o = Building("WorksFlats")
    o.block((0,10,0),(34,12,16),"985e47")
    o.block((0,16.07,0),(34.7,.38,16.55),SLATE)
    for x in (-13,-8,11):
        o.block((x,17.53,2.7),(1,3,1),RUST)
        o.block((x,19.09,2.7),(1.28,.23,1.28),IRON)
    for s in (-1,1):
        o.block((17*s,2,0),(.37,4,16),GREY)
        o.block((s*10.51,2,-8),(13,4,.33),PLASTER)
        for z in (-4.1,0,4.1):
            for y in (6,10,14):
                o.pane((s*17.055,y,z),2.1,2.2,2,3,True)
        for y in (.25,4.04,8.03,12.07):
            if y < 1 and s < 0:
                continue
            o.block((0,y,s*8.018),(34.15,.24,.52),PLASTER if y>1 else IRON)
        for i in range(-4,5):
            x = i*3.63
            if abs(i)>1 or s>0:
                o.pane((x,2.07,s*8.16),3.1,2.79,3,3)
            for j in range(3):
                y = 6+j*4
                o.pane((x,y,s*8.052),1.86,2.36,3,3)
                if s == -1 and i in (-3,0,3):
                    o.block((x,y-1.34,-8.51),(3.42,.206,1.48),GREY)
                    for k in range(13):
                        o.pipe([(x+(k-6)*.254,y-1.24,-9.15),(x+(k-6)*.254,y-.22,-9.15)],.024,IRON,5)
                    o.block((x,y-.21,-9.15),(3.2,.084,.12),IRON)
        for x in (-16.6,-9,9,16.6):
            o.pipe([(x,0,s*8.22),(x,15.69,s*8.22),(x,15.97,s*8.14)],.094,IRON)
            o.block((x,1.96,s*8.21),(.47,4,.39),SLATE)
    o.block((0,2,8),(34,4,.33),PLASTER)
    o.block((0,3.59,-9.19),(12.5,.26,2.61),TEAL)
    for x in (-5.86,5.86):
        o.beam((x,5.11,-8.07),(x,3.73,-10.28),.061,STEEL)
    o.mesh()


def civic_halls():
    # Shared 8 m opening and covered porch, two distinct roof lines. The
    # narrow glazed lights above the counter stay visible from the street.
    for clinic in (True, False):
        o = Building("Dispensary" if clinic else "Exchange")
        color = CREAM if clinic else "d6a468"
        trim = TEAL if clinic else RUST
        top = 7.9 if clinic else 10.7
        o.block((0,(top+4)/2,0),(34,top-4,16),color)
        o.block((0,2,8),(34,4,.33),PLASTER)
        o.block((0,3.59,-9.19),(12.5,.26,2.61),trim,"Enamel")
        for s in (-1,1):
            o.block((17*s,2,0),(.37,4,16),color)
            o.block((s*10.51,2,-8),(13,4,.33),PLASTER)
            o.block((s*10.51,.46,-8.17),(13,.92,.21),IRON)
            for z in (-5,0,5):
                o.pane((s*17.17,2,z),2.4,1.8,3,2,True)
                o.pane((s*17.05,5.9,z),2.5,2.5,3,3,True)
            for j in range(-4,5):
                x = 3.56*j
                o.pane((x,6,s*8.047),1.68 if clinic else 2.48,2.43,3,3)
                if abs(j) >= 2 or s > 0:
                    o.pane((x,2.12,s*8.18),2.48,2.15,3,2)
                if clinic:
                    for side in (-1,1):
                        u = x+side*1.21
                        o.block((u,6,s*8.13),(.64,2.43,.19),trim)
                        for k in range(9):
                            o.block((u,5+.25*k,s*8.248),(.51,.076,.12),SLATE)
                else:
                    o.pane((x,8.5,s*8.052),2.48,1.27,3,2)
                    o.block((x+1.71,6.99,s*8.23),(.42,6.48,.61),PLASTER)
            for x in (-16.71,16.71):
                o.pipe([(x,.12,s*8.27),(x,top,s*8.27),(x,top,s*8.64)],.108,ZINC)
            for y in (4.07,top-.4,top):
                o.block((0,y,s*8.18),(34.8,.27,.69),CREAM)
            o.beam((s*5.7,4.85,-8.32),(s*5.7,3.6,-10.42),.086,STEEL)
        if clinic:
            for s in (-1,1):
                x = s*17.13
                o.polygon([(x,7.78,-8.37),(x,10.9,0),(x,7.78,8.37)],PLASTER,flip=s<0)
                angle = math.atan2(3,8.75)
                o.block((0,9.39,s*4.375),(35.76,.3,9.25),"b85e37",rot=Matrix.Rotation(angle*s,3,"X"))
                for j in range(-56,57):
                    x = j*.315
                    o.pipe([(x,11.04,0),(x,8.04,s*8.75)],.086,"dc8753" if j%4 else RUST,6)
                o.block((s*12.4,10.4,2.7),(1.27,2.9,1.27),RUST)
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
            o.pipe([(0,10.17,-9.54),(0,10.17,-9.58)],2.61,CREAM,48)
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
    for s in (-1,1):
        o.block((s*29,.99,0),(.36,1.98,24),PLASTER)
        o.block((s*29,8.55,0),(.39,2.94,24),BLUE)
        for z in range(-12,13,4):
            o.block((s*29,5,z),(.46,10,.35),PLASTER)
        for x in (-26,-20,-14,-8,8,14,20,26):
            o.pane((x,3.44,s*12),5.99,6.87,3,4,clear=True)
            o.block((x,7.36,s*12),(6.08,1.1,.26),BLUE)
            o.block((x,.34,s*12),(6,.68,.32),IRON)
            o.beam((x,2.8,s*12.14),(x,7.98,s*14.55),.27,SLATE)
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
        o.block((0,6.46,s*12),(10.01,3.1,.42),TEAL)
        o.block((0,4.76,s*14),(21.43,.34,4.43),PLASTER)
        for x in (-9,9):
            o.pipe([(x,0,s*15.32),(x,4.68,s*15.32)],.14,IRON,10)
        o.block((s*15.5,9.24,0),(31.42,.42,31),ZINC,"Enamel",Matrix.Rotation(s*.069,3,"Z"))
        for j in range(13):
            x = s*(.6+2.5*j)
            o.block((x,8.44+abs(x)*.069,0),(.083,.12,31.13),IRON)
        for z in range(-14,15,4):
            o.beam((0,8,z),(31*s,10.11,z),.34,SLATE)
            o.block((15*s,7.86,z),(31,.24,.34),GREY)
            for i in range(7):
                x = s*(3.75+i*4)
                o.beam((x,7.85,z),(x+s*2,8.18+abs(x)*.069,z),.14,IRON)
        # Suspended check-in and departure screens above the two banks of desks.
        for x in (-21,-14):
            for dx in (-1.5,1.5):
                o.pipe([(x+dx,4.02,s*5),(x+dx,7.98,s*5)],.046,ALU)
            o.block((x,3.62,s*5),(4.22,1.14,.22),SLATE)
            for side in (-1,1):
                o.block((x,3.62,s*5+.115*side),(4.05,.97,.027),BLUE)
                for j in range(4):
                    for dx,w in [(-1.4,.71),(-.16,1.14),(1.4,.87)]:
                        o.block((x+dx,3.31+j*.21,s*5+.14*side),(w,.069,.039),YELLOW if j==3 else CREAM)
    o.mesh()
    o = Building("TowerCab")
    o.block((0,7,0),(7,14,7),PLASTER)
    o.block((0,14.13,0),(12.35,.61,12.35),IRON)
    o.block((0,15,0),(10.93,1.5,10.93),GREY)
    o.block((0,16.82,0),(11.05,2.77,11.05),GLAZE)
    o.block((0,18.66,0),(12.18,.46,12.18),IRON)
    for j in range(4):
        rot = Matrix.Rotation(PI*j/2,3,"Y")
        for i in range(-5,6):
            o.block(rot@V((i,18.12,5.57)),(1,.83,.13),RED if i%2 else CREAM,rot=rot)
            o.block(rot@V((i,16.43,5.56)),(.107,2.52,.17),ZINC,rot=rot)
        for h in (4,8,12):
            o.block(rot@V((0,h,3.51)),(4.8,1.22,.11),GLAZE,rot=rot)
    o.pipe([(0,18.91,0),(0,26.6,0)],.13,RED)
    for h in (20,22,24):
        o.pipe([(-1.21,h,0),(1.21,h,0)],.05,ZINC)
    o.mesh()


if __name__ == "__main__":
    for build in [hangar,shop_roof,tower,pump,refinery,lodge,observatory,civic_accessories,
                  industrial_halls,freight,tenement,civic_halls,street_fittings,passenger_hall]:
        build()
    bpy.context.view_layer.update()
    bpy.ops.export_scene.gltf(filepath=str(OUT),export_format="GLB",export_yup=True,
                              export_animations=False,export_apply=True)
    print("FRONTIER",OUT,OUT.stat().st_size,"bytes",len(bpy.data.objects),"pieces")
