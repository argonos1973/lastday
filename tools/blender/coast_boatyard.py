"""Metre-scale clinker dinghy and tidal landing. Blender coordinates: bow -Y, up Z."""
import math
import random

import bpy
import numpy as np
from mathutils import Vector


TAU = math.tau
TIMBER = "Carpinteria de ribera"
IRON = "Grafito"
ROPE = "Cabo de canamo"
RED = "Bermellon de salvamento"
WHITE = "Marfil"
BRASS = "Laton"


def timber_material(root, palette):
    # Bake finishes from individual boards of the existing wood_floor_deck scan.
    # UV.x always follows the fibre; UV.y selects a finish, never a different board.
    src = bpy.data.images.load(str(root / "assets/external/textures/wood_floor_deck/wood_floor_deck_diff_4k.jpg"))
    src.scale(1024, 1024)
    px = np.empty(1024*1024*4, dtype=np.float32)
    src.pixels.foreach_get(px)
    rgb = px.reshape((1024, 1024, 4))[:, :, :3]
    atlas = np.ones((512,1024,4),dtype=np.float32)
    for i, tint in enumerate([
            (.26,.22,.165), (.23,.135,.057), (.018,.095,.099), (.64,.59,.46),
            (.14,.058,.038), (.18,.195,.177), (.095,.071,.046), (.105,.15,.122)]):
        patch = rgb[10+85*i:74+85*i]
        grain = patch @ np.array([.30,.55,.15])
        grain = np.clip(grain/np.mean(grain),.24,2.35)
        base = np.asarray(tint) * (.26+.74*grain[:,:,None])
        if i in (2,3,7):
            worn = (np.clip((grain-1.36)*1.6,0,.92) *
                    (.20+.80*(np.abs(np.linspace(-1,1,64))**3)[:,None]))[:,:,None]
            base = base*(1-worn) + np.asarray([.32,.23,.145])*worn
        atlas[i*64:(i+1)*64,:,:3] = np.clip(base,0,1)
    img = bpy.data.images.new("harbour_timber",1024,512,alpha=False)
    img.pixels.foreach_set(atlas.ravel())
    img.pack()
    bpy.data.images.remove(src)
    mat = bpy.data.materials.new(TIMBER)
    mat.use_nodes=True
    p=next(n for n in mat.node_tree.nodes if n.type=="BSDF_PRINCIPLED")
    tex=mat.node_tree.nodes.new("ShaderNodeTexImage")
    tex.image=img
    mat.node_tree.links.new(tex.outputs["Color"],p.inputs["Base Color"])
    p.inputs["Roughness"].default_value=.81
    palette[TIMBER]=mat


class Yard:
    def __init__(self):
        self.v, self.f, self.mats, self.ids, self.uv = [], [], [], [], []
        self.rng = random.Random(8801)

    def face(self, pts, mat, uv=None):
        if mat not in self.mats:
            self.mats.append(mat)
        start=len(self.v)
        self.v.extend(pts)
        self.f.append(tuple(range(start,start+len(pts))))
        self.ids.append(self.mats.index(mat))
        self.uv.extend(uv or [(0,0)]*len(pts))

    def strip(self,a,b,c,d,finish,u0,u1):
        lo,hi=(finish+.04)/8,(finish+.96)/8
        self.face((a,b,c,d),TIMBER,[(u0,lo),(u1,lo),(u1,hi),(u0,hi)])

    def beam(self, a,b,width,height,finish):
        a,b=Vector(a),Vector(b)
        axis=(b-a).normalized()
        h=axis.cross(Vector((0,0,1)))
        if h.length<.001:
            h=Vector((1,0,0))
        h.normalize()
        k=axis.cross(h).normalized()
        offset=[h*(x*width)+k*(y*height) for x,y in [(-.5,-.5),(.5,-.5),(.5,.5),(-.5,.5)]]
        p,q=[[v+o for o in offset] for v in (a,b)]
        u=self.rng.random()
        for j in range(4):
            t=(j+1)%4
            self.strip(p[t],q[t],q[j],p[j],finish,u,u+(b-a).length/2.1)
        for ring in [list(reversed(p)),q]:
            self.strip(*ring,finish,u,u+width/2)

    def tube(self, pts, r, mat, sides=8, closed=False, finish=0):
        pts=[Vector(p) for p in pts]
        rings=[]
        for i,p in enumerate(pts):
            tangent=(pts[(i+1)%len(pts)]-pts[i-1] if closed else
                     pts[min(i+1,len(pts)-1)]-pts[max(0,i-1)]).normalized()
            normal=tangent.cross(Vector((0,0,1)))
            if normal.length<.01:
                normal=tangent.cross(Vector((0,1,0)))
            normal.normalize()
            binormal=tangent.cross(normal)
            rad=r if isinstance(r,(int,float)) else r[i]
            rings.append([p+rad*(normal*math.cos(j*TAU/sides)+binormal*math.sin(j*TAU/sides)) for j in range(sides)])
        along=0.0
        for i in range(len(pts) if closed else len(pts)-1):
            k=(i+1)%len(pts)
            u=along
            along+=(pts[k]-pts[i]).length/2
            for j in range(sides):
                t=(j+1)%sides
                quad=(rings[i][t],rings[k][t],rings[k][j],rings[i][j])
                if mat==TIMBER:
                    self.strip(*quad,finish,u,along)
                else:
                    self.face(quad,mat)
        if not closed:
            for ring in [list(reversed(rings[0])),rings[-1]]:
                self.face(ring,mat,[(j/sides,(finish+.5)/8) for j in range(sides)])

    def emit(self, make_mesh, name):
        obj=make_mesh(name,self.v,self.f,self.mats,self.ids)
        uv=obj.data.uv_layers.active.data
        for i,coords in enumerate(self.uv):
            uv[i].uv=coords
        obj["batched"]=True
        return obj


def width(y):
    t=max(0,min(1,(y+2.34)/4.48))
    return .024+.90*math.sin(t*math.pi*.76)**.80


def hull(y,t,side):
    f=(y+2.34)/4.48
    sheer=.66+.23*(1-f)**4+.13*f**4
    keel=-.215+.41*(1-f)**4+.19*f**4
    return Vector((side*width(y)*(.028+.972*math.sin(t*math.pi*.47)**.72),y,
                   keel+(sheer-keel)*t))


def launch(make_mesh):
    s=Yard()
    ys=[-2.34+j*4.48/22 for j in range(23)]
    for side in [-1,1]:
        for course in range(7):
            for j,(a,b) in enumerate(zip(ys,ys[1:])):
                t,h=course/7,(course+1)/7
                p,q=hull(a,t,side),hull(b,t,side)
                c,d=hull(b,h,side),hull(a,h,side)
                lip=Vector((side*.013,0,-.012))
                inner=Vector((-side*.024,0,.006))
                u,v=(a+2.34)/2.4+.27*course,(b+2.34)/2.4+.27*course
                s.strip(p+lip,q+lip,c,d,4 if course<2 else (3 if course==5 else 2),u,v)
                s.strip(p,q,q+lip,p+lip,6,u,v)
                s.strip(d+inner,c+inner,q+inner,p+inner,0,u,v)
        s.tube([hull(y,1,side) for y in ys],.036,TIMBER,8,finish=1)
        s.tube([hull(y,.83,side)+Vector((.018*side,0,0)) for y in ys],.019,TIMBER,6,finish=3)
    # Transom planks follow the section of the hull instead of a rectangular cap.
    for end in (ys[0],ys[-1]):
        for k in range(7):
            t,h=k/7,(k+1)/7
            s.strip(hull(end,t,-1),hull(end,t,1),hull(end,h,1),hull(end,h,-1),1,k*.2,k*.2+width(end))
        s.beam(hull(end,1,-1),hull(end,1,1),.062,.048,1)
    s.tube([hull(y,0,1)-Vector((0,0,.025)) for y in ys],.042,TIMBER,8,finish=6)
    # Steam-bent frames and floorboards are visible between the three thwarts.
    for y in np.linspace(-2.06,1.94,12):
        for side in (-1,1):
            points=[hull(y,t,side)+Vector((-.037*side,0,.014)) for t in np.linspace(.06,.97,9)]
            s.tube(points,.028,TIMBER,6,finish=1)
    for x in [-.36,-.18,0,.18,.36]:
        s.beam((x,-1.46+abs(x)*.9,.13),(x,1.77-abs(x)*.55,.13),.17,.035,0)
    for y in (-1.28,-.03,1.18):
        w=hull(y,.78,1).x
        for dy in [-.071,.071]:
            s.beam((-w,y+dy,.47),(w,y+dy,.47),.136,.046,1)
        for side in (-1,1):
            s.beam((side*(w-.18),y,.44),(side*(w-.035),y,.23),.06,.065,1)
    for y in (-2.07,1.99):
        a=width(y)*.90
        s.beam((-a,y,.69),(a,y,.69),.19,.045,1)
    for side in [-1,1]:
        x=side*width(.13)
        s.tube([(x+side*(j-2)*.019,.13,.75-.064*math.sin(j*math.pi/4)) for j in range(5)],.009,BRASS)
    # A matched pair of stowed oars, with tapered looms, leather collars and blades.
    for side in (-1,1):
        a=Vector((side*.40,-1.72,.56))
        vec=Vector((side*.085,1,.018))
        s.tube([a+vec*t for t in (0,.25,.34,1.50,2.16)], [.022,.023,.033,.027,.019],TIMBER,10,finish=1)
        s.tube([a+vec*.93,a+vec*1.14],.036,TIMBER,10,finish=6)
        for k,(t,h,wh,wn) in enumerate([(2.10,2.28,.023,.073),(2.28,2.73,.073,.087),(2.73,2.80,.087,.062)]):
            p,q=a+vec*t,a+vec*h
            for sign in (-1,1):
                dx=Vector((sign,0,0))
                s.strip(p+dx*wh,q+dx*wn,q+Vector((0,0,.022)),p+Vector((0,0,.022)),3 if k==2 else 1,t/2,h/2)
            s.strip(p-Vector((wh,0,0)),q-Vector((wn,0,0)),q+Vector((wn,0,0)),p+Vector((wh,0,0)),1,t/2,h/2)
    # Painter coiled inside the bow, not a permanent cable stretched to land.
    s.tube([(.035+( .09+.001*j)*math.cos(j*.40),-1.28+(.075+.001*j)*math.sin(j*.40),.505)
            for j in range(45)],.012,ROPE,6)
    s.emit(make_mesh,"Lancha")


def landing(make_mesh,x,y):
    s=Yard()
    east=x>0
    direction=1 if east else -1
    def at(u,v,z):
        return Vector((x+direction*u,y+direction*v,z))
    def top(u):
        return .905-max(0,-7.1-u)*.105
    def timber(a,b,w,h,finish):
        s.beam(at(*a),at(*b),w,h,finish)
    def tube(points,r,mat,n=8,finish=0):
        s.tube([at(*p) for p in points],r,mat,n,finish=finish)
    # 185 mm decking on continuous stringers; seawards of the ramp the siding
    # sits on pairs of driven piles and cross-braced caps, not floating boards.
    for j in range(108):
        u=-10.16+(j+.5)*.188
        timber((u,-1.12,top(u)-.038),(u,1.12,top(u)-.038),.18,.076,5 if j%9==1 else 0)
    for v in [-.87,0,.87]:
        timber((-10.16,v,top(-10.16)-.19),(-7.1,v,.715),.12,.23,6)
        timber((-7.1,v,.715),(10.15,v,.715),.12,.23,6)
    for j,u in enumerate([-9,-6,-3,0,3,6,9.75]):
        z=top(u)
        timber((u,-1.19,z-.33),(u,1.19,z-.33),.19,.16,6)
        for v in [-1.04,1.04]:
            tube([(u,v,-2.65),(u,v,z+.16)],.119,TIMBER,10,6)
            # Iron collars, bolt heads, splash-zone and weathered upper pile.
            tube([(u,v,.02),(u,v,z+.19)],.122,TIMBER,10,0)
            tube([(u,v,z+.05),(u,v,z+.09)],.127,IRON,10)
            if j<6:
                timber((u,v,z-.35),(u+2.95,v,z-1.24),.09,.12,6)
        if j in (2,4,6):
            for v in (-.88,.88):
                tube([(u,v,z),(u,v,z+.16)],.052,IRON)
                tube([(u-.16,v,z+.21),(u,v,z+.15),(u+.16,v,z+.21)],.037,IRON)
    # Saved cast-off coil and hanging tyre fenders on the berthing face.
    tube([(6+.28*math.cos(i*.40)*(1+i*.012),-.60+.18*math.sin(i*.40)*(1+i*.012),.928)
          for i in range(55)],.016,ROPE,6)
    for u in [2.2,5.2,8.3]:
        tube([(u-.19,-1.02,.93),(u-.12,-1.20,.57),(u+.12,-1.20,.57),(u+.19,-1.02,.93)],.016,ROPE,6)
        s.tube([at(u+.204*math.cos(i*TAU/20),-1.22,.41+.204*math.sin(i*TAU/20)) for i in range(20)],
               .067,IRON,8,True)
    # A rescue ladder and a life ring sit on the opposite face, away from boarding.
    for u in [-.28,.28]:
        tube([(u,.81,.93),(u,.81,1.36),(u,1.02,1.49),(u,1.30,1.36),(u,1.30,-.62)],.026,BRASS)
    for z in [-.48,-.19,.10,.39,.68,.97]:
        tube([(-.28,1.30,z),(.28,1.30,z)],.021,IRON)
    for u in [-8.9,-6,-3]:
        timber((u,.97,top(u)),(u,.97,top(u)+.99),.09,.09,0)
    for z in [.50,.95]:
        timber((-8.9,.97,top(-8.9)+z),(-6,.97,.905+z),.07,.065,0)
        timber((-6,.97,.905+z),(-3,.97,.905+z),.07,.065,0)
    ring=[at(-5.85+.28*math.cos(i*TAU/32),.88,1.50+.28*math.sin(i*TAU/32)) for i in range(33)]
    for i in range(0,32,2):
        s.tube(ring[i:i+3],.077,WHITE if i%8==0 else RED,8)
    # Marker lantern: ochre base, enamel post, caged lens and conical cap.
    tube([(9.70,.92,.91),(9.70,.92,1.03)],.167,IRON,12)
    tube([(9.70,.92,1.03),(9.70,.92,2.64)],.067,IRON,12)
    tube([(9.70,.92,2.64),(9.70,.92,2.72)],.17,BRASS,12)
    tube([(9.70,.92,2.72),(9.70,.92,2.97)],.119,RED,12)
    tube([(9.70,.92,2.97),(9.70,.92,3.07)],[.18,.045],IRON,12)
    for i in range(4):
        dx,dy=.127*math.cos(i*TAU/4),.127*math.sin(i*TAU/4)
        tube([(9.70+dx,.92+dy,2.71),(9.70+dx,.92+dy,2.98)],.009,BRASS,5)
    label="MuelleEste" if east else "MuelleOeste"
    s.emit(make_mesh,label)
    # Independent, uninterrupted walk deck. Fine gaps, rope and fenders
    # must not generate thousands of triangles for a landing query.
    proxy=Yard()
    for a,b in [(-10.16,-7.1),(-7.1,10.15)]:
        proxy.beam(at(a,0,top(a)-.06),at(b,0,top(b)-.06),2.25,.12,0)
    proxy.emit(make_mesh,label+"Base-colonly")
