"""Irregular heightfields and deterministic forest placements for Blender/Godot."""
import json
import math
import random
import re
from pathlib import Path

import bpy
import numpy as np
from mathutils import Matrix, Vector

SITES = [
    ("Faro del Oeste",-235,4,88,70,19,True),
    ("Cayo de Pinos",290,-6,106,76,15,False),
    ("Bajo de Sal",430,155,62,47,9,False),
    ("Isla Norte",250,985,95,70,12,False),
    ("Isla del Faro",990,534,150,105,21,False),
    ("Isla de la Aguja",1530,839,112,86,13,False),
    ("Isla del Brezo",2070,1544,123,96,19,False),
    ("Isla de los Alisos",2340,84,151,107,13,False),
    ("Isla del Vigia",2850,604,113,91,23,False),
    ("Isla del Junco",1940,-2756,131,104,12,False),
    ("Isla del Arco",3860,-2136,154,119,18,False),
    ("Isla del Horizonte",5210,-876,124,96,22,False),
]
_swell = (Path(__file__).resolve().parents[2]/"scripts/SeaSwell.gd").read_text()
_bounds = re.search(r"^const BOUNDS := Rect2\(([^)]+)\)", _swell, re.M)
SEA_X, SEA_Z_MIN, SEA_WIDTH, SEA_LENGTH = map(float, _bounds[1].split(","))
assert SEA_X == 500
SEA_Z_MAX = SEA_Z_MIN + SEA_LENGTH
# Shared with RiverMouth.Z; the water mesh keeps this exact cross-section.
RIVER_MOUTH_Z = -235.0
# Authored relief on top of the shared island profile. Offsets are metres from
# the island centre in Blender axes (x east, y north); bays and capes use the
# profile's normalized radius. Islands without an entry keep the plain profile.
SITE_FEATURES = {
    "Isla del Faro": {
        # A steeper shoreface keeps the first hull-deep water within the
        # boats' landing reach although the island is half again as long.
        "shelf": 1.45,
        "smooth_centre": True,
        # Landing cove facing the mainland, and the lighthouse cape.
        "bays": [(-.74, -.50, .060, .075, .23)],
        "capes": [(.80, .40, .035, .060, .13)],
        "hills": [(101.0, 43.0, 30.0, 26.0, 9.5)],
        # Level terraces: lighthouse on the cape, well and garden by the cove.
        "pads": [
            {"x": 101.0, "y": 43.0, "radius": 10.5, "blend": 12.0, "height": 20.4},
            {"x": -52.0, "y": -22.0, "radius": 7.0, "blend": 9.0, "height": 6.3},
        ],
        # Worn footpath from the cove, past the well, up to the lighthouse door.
        "path": [(-99.0, -48.0), (-78.0, -34.0), (-52.0, -22.0), (-20.0, -6.0),
                 (18.0, 4.0), (52.0, 14.0), (78.0, 28.0), (95.0, 36.5)],
        "clearings": [(101.0, 43.0, 15.5), (-52.0, -22.0, 10.0)],
        "rocks": 84,
    },
    "Isla de la Aguja": {
        "shelf": 1.55,
        "smooth_centre": True,
        # A sheltered SW approach from the lighthouse. The two granite
        # summits belong to the collision field as well as the visible mesh.
        "bays": [(-.72, -.25, .048, .09, .27), (.32, -.78, .08, .10, .16)],
        "capes": [(.62, .60, .050, .070, .11), (-.75, -.61, .060, .025, .09)],
        "hills": [(44, 27, 38, 21, 8), (51, 30, 11, 12, 20),
                  (68, 34, 7, 9, 14), (23, 18, 19, 10, 6), (-33, 25, 16, 23, 5)],
        "ridge": (51, 30),
        "pads": [{"x": -38, "y": -17, "radius": 5, "blend": 10, "height": 5.2}],
        "path": [(-81, -36), (-65, -29), (-56, -19), (-38, -17), (-18, -13),
                 (-4, -4), (11, 0), (27, -2), (43, 4), (62, 3), (77, 12)],
        "clearings": [(-38, -17, 8), (77, 12, 7), (51, 30, 15)],
        "rocks": 110,
    },
    "Isla del Brezo": {
        "shelf": 1.65, "smooth_centre": True,
        "bays": [(-.59, -.46, .062, .048, .25), (.61, .53, .04, .18, .34)],
        "hills": [(36,32,31,24,27), (-36,51,24,15,10)], "ridge": (36,32),
        "pads": [{"x":-42, "y":-16, "radius":16, "blend":19, "height":6}],
        "path": [(-91,-31),(-67,-21),(-42,-16),(-14,-23),(21,-18),(46,-8),(78,-6)],
        "clearings": [(-42,-16,19), (36,32,14)], "rocks": 117,
    },
    "Isla de los Alisos": {
        "shelf": 1.72, "smooth_centre": True,
        "bays": [(-.63,.19,.13,.11,.29), (.23,-.77,.045,.135,.29)],
        "capes": [(-.7,-.58,.04,.09,.21), (.66,.64,.08,.07,.19)],
        "hills": [(69,35,39,32,7), (-22,-64,37,22,5)],
        "pads": [{"x":-42, "y":-16, "radius":16, "blend":18, "height":5}],
        "path": [(-119,-35),(-96,-31),(-68,-16),(-42,-16),(-13,3),(36,8),(75,-7),(108,-16)],
        "clearings": [(-42,-16,19)], "rocks": 74,
    },
    "Isla del Vigia": {
        "shelf": 1.61, "smooth_centre": True,
        "bays": [(.06,.79,.065,.19,.43), (.7,-.38,.06,.045,.21)],
        "capes": [(-.82,.43,.025,.1,.26)],
        "hills": [(46,7,22,39,17), (52,26,12,16,21), (-58,40,21,16,12)],
        "pads": [{"x":-42, "y":-16, "radius":16, "blend":18, "height":6.5}],
        "path": [(-94,-19),(-67,-14),(-42,-16),(-11,-21),(10,-16),(14,6),(3,33)],
        "clearings": [(-42,-16,19)], "rocks": 98,
    },
    "Isla del Junco": {
        "shelf": 1.72, "smooth_centre": True,
        "bays": [(-.65,-.17,.078,.047,.22), (.36,.6,.1,.23,.32)],
        "capes": [(.75,-.36,.06,.11,.16)],
        "hills": [(53,-39,36,22,5), (-16,31,41,24,8)],
        "pads": [{"x":-42, "y":-16, "radius":16, "blend":19, "height":4.5}],
        "path": [(-102,-25),(-68,-21),(-42,-16),(-15,-6),(25,-22),(72,-22)],
        "clearings": [(-42,-16,19)], "rocks": 53,
    },
    "Isla del Arco": {
        "shelf": 1.6, "smooth_centre": True,
        "bays": [(-.7,-.29,.062,.061,.21), (.72,.05,.25,.12,.49)],
        "capes": [(.61,.54,.077,.068,.18), (.54,-.52,.07,.1,.14)],
        "hills": [(39,55,35,18,23), (60,-52,39,19,17)], "ridge": (39,55),
        "pads": [{"x":-42, "y":-16, "radius":16, "blend":18, "height":5.5}],
        "path": [(-111,-29),(-71,-18),(-42,-16),(-14,8),(7,31),(35,34),(87,43)],
        "clearings": [(-42,-16,19), (39,55,12)], "rocks": 116,
    },
    "Isla del Horizonte": {
        "shelf": 1.68, "smooth_centre": True,
        "bays": [(-.76,-.22,.071,.085,.24), (-.32,.72,.075,.14,.27)],
        "hills": [(46,6,38,36,22), (63,20,12,17,26), (-19,45,21,21,13)], "ridge": (63,20),
        "pads": [{"x":-42, "y":-16, "radius":16, "blend":19, "height":6.0}],
        "path": [(-94,-25),(-69,-20),(-42,-16),(-8,0),(-9,17),(6,42),(35,54)],
        "clearings": [(-42,-16,19), (63,20,14)], "rocks": 142,
    },
}
STEP = 3.0
FOREST = []
FIELDS = []
TERRAIN = "Suelo insular"
SITES_MILITARY = [
    {"id":"cay_base","x":290,"z":6,"height":4.2,"half_x":44.0,"half_z":28.0},
    {"id":"salt_camp","x":430,"z":-155,"height":3.2,"half_x":22.0,"half_z":18.0},
]
# Which island flattens its interior for each compound (None = natural terrain).
SITE_MIL_BY_NAME = {"Cayo de Pinos":0, "Bajo de Sal":1}
for site in SITES_MILITARY:
    large=site["id"]=="cay_base"
    site["tents"]=[[x,0,z,180 if large and z>0 else 0]
                   for z in ([-15,15] if large else [-4])
                   for x in ([-27,-5,17] if large else [-10,10])]


# Must match CoastLandscape.shore_shift: same sines, same pier pinning.
def shore_shift(z):
    w = 5.2*math.sin(z*0.011+1.3) + 3.1*math.sin(z*0.024+4.2) + 1.8*math.sin(z*0.047+0.6)
    # North of the established beach the coast bends eastwards to make room
    # for the vegetated mountain front. It is exactly zero at the old seam.
    def smooth(a,b,x):
        q = min(1.0, max(0.0, (x-a)/(b-a)))
        return q*q*(3-2*q)
    outer = smooth(1140,1180,z) + smooth(1408,1540,-z)
    w = (0.7-0.3*outer)*w + 3.0
    w += 300.0*smooth(0.0,908.0,-500.0-z)
    t = min(1.0, max(0.0, (abs(z-690.0)-18.0)/(55.0-18.0)))
    return w * t*t*(3-2*t)


def _gauss(x,y,cx,cy,sx,sy):
    return math.exp(-((x-cx)**2/sx+(y-cy)**2/sy))


def height(x,y,rx,ry,h,mil=None,site=None):
    a=math.atan2(y/ry,x/rx)
    lobes=.10*math.sin(3*a+.38)+.065*math.cos(5*a-.7)+.025*math.sin(11*a)
    if site is not None and site.get("smooth_centre"):
        # The lobes depend on bearing alone, which creases the relief where
        # every bearing meets. Fade them out towards the middle of the island.
        t=min(1,math.hypot(x/rx,y/ry)/.30)
        lobes*=t*t*(3-2*t)
    perimeter=1+lobes
    d=perimeter-math.hypot(x/rx,y/ry)
    # Two indented bays and a projecting western beach. No concentric tiers.
    d-=.27*math.exp(-((x/rx+.45)**2/.10+(y/ry-.70)**2/.11))
    d-=.19*math.exp(-((x/rx-.73)**2/.07+(y/ry+.40)**2/.17))
    if site is not None:
        for cx,cy,sx,sy,depth in site.get("bays",[]):
            d-=depth*_gauss(x/rx,y/ry,cx,cy,sx,sy)
        for cx,cy,sx,sy,reach in site.get("capes",[]):
            d+=reach*_gauss(x/rx,y/ry,cx,cy,sx,sy)
    if d<0:
        return max(-6,.265+d*18*(site.get("shelf",1.0) if site is not None else 1.0))
    beach=.265+min(d,.13)*8.5
    interior=max(0,d-.13)
    hills=(.50+.26*math.sin(x/rx*3.3+.6)+.18*math.cos(y/ry*4.1-.9))
    relief=(1-math.exp(-interior*4.2))*h*hills
    detail=(math.sin(x*.14+math.sin(y*.08))*math.cos(y*.11)*.45+
            math.sin(x*.053-y*.061)*.85)*min(1,interior*5)
    natural=beach+relief+detail
    if site is not None:
        # Headlands climb straight from the strand instead of behind a beach.
        ashore=min(1,d*9)
        for cx,cy,sx,sy,rise in site.get("hills",[]):
            natural+=rise*ashore*_gauss(x,y,cx,cy,sx*sx,sy*sy)
        if "ridge" in site:
            # Fracture the summit along NW/SE seams. Fade into the valley
            # above the trail, leaving the western landing and spring intact.
            cx,cy=site["ridge"]
            u,v=x-cx,y-cy
            strength=ashore*_gauss(u,v,0,0,37**2,16**2)
            seam=math.sin(.31*u-.24*v+.55*math.sin(.47*v))
            crags=2.3*seam+1.6*math.cos(.25*v+.46*u)+.85*math.sin(.79*u+.64*v)
            natural+=strength*crags
        for pad in site.get("pads",[]):
            outside=max(0,math.hypot(x-pad["x"],y-pad["y"])-pad["radius"])
            blend=min(1,outside/pad["blend"])
            blend=blend*blend*(3-2*blend)
            natural=pad["height"]*(1-blend)+natural*blend
    if mil is not None:
        camp=SITES_MILITARY[mil]
        outside=max(abs(x)-camp["half_x"]-3,abs(y)-camp["half_z"]-3,0)
        blend=min(1,outside/14)
        blend=blend*blend*(3-2*blend)
        return camp["height"]*(1-blend)+natural*blend
    return natural


def path_wear(x, y, site):
    """Trodden ground along an authored footpath and across its terraces."""
    if site is None:
        return 0.0
    nearest = 1e9
    points = site.get("path", [])
    for (ax, ay), (bx, by) in zip(points, points[1:]):
        dx, dy = bx-ax, by-ay
        t = max(0.0, min(1.0, ((x-ax)*dx+(y-ay)*dy)/(dx*dx+dy*dy)))
        nearest = min(nearest, math.hypot(x-ax-t*dx, y-ay-t*dy))
    # The track wanders by half its width so it never reads as a ruled line.
    nearest += .55*math.sin(x*.19+math.sin(y*.13))
    t = max(0.0, min(1.0, (nearest-.9)/2.4))
    wear = .96*(1.0-t*t*(3.0-2.0*t))
    for pad in site.get("pads", []):
        t = max(0.0, min(1.0, (math.hypot(x-pad["x"], y-pad["y"])-pad["radius"]*.55)/(pad["radius"]*.45)))
        patches = .62 + .14*math.sin(x*.23+math.sin(y*.29)) + .10*math.cos(y*.19-x*.16)
        wear = max(wear, patches*(1.0-t*t*(3.0-2.0*t)))
    return max(0.0, min(1.0, wear))


def ground_wear(x, y, mil, site):
    """Traffic mask at a Blender-axis offset; compounds are authored in Godot z."""
    return max(compound_wear(x, -y, mil), path_wear(x, y, site))


def compound_wear(x, z, mil):
    """Foot traffic on the unchanged plateau; also sampled by client groundcover."""
    if mil is None:
        return 0.0
    site = SITES_MILITARY[mil]
    edge = max(abs(x)-site["half_x"], abs(z)-site["half_z"])
    t = max(0.0, min(1.0, (edge+2.0)/6.0))
    yard = 1.0-t*t*(3.0-2.0*t)
    # The main lane connects the gates, with short spurs to the tent doors.
    lane = abs(z) if mil == 0 else abs(x)
    for tx, _, tz, yaw in site["tents"]:
        door_z = tz + (-5.8 if yaw else 5.8)
        nearest_z = max(min(0.0, door_z), min(max(0.0, door_z), z))
        lane = min(lane, math.hypot(x-tx, z-nearest_z))
    if mil == 0:
        lane = min(lane, math.hypot(x+14.0, z-max(0.0, min(7.6, z))))
    t = max(0.0, min(1.0, (lane-1.0)/2.0))
    path = 1.0-t*t*(3.0-2.0*t)
    patches = .52 + .12*math.sin(x*.21+math.sin(z*.31)) + .10*math.cos(z*.17-x*.14)
    return yard * (patches*(1-path) + .98*path)


def ground_material(root,palette):
    """An atlas of existing scans; colour weights blend in geometry at the strand."""
    scans=[
        root/"assets/external/polyhaven/ganges_river_pebbles/textures/ganges_river_pebbles_diff_4k.jpg",
        root/"assets/external/polyhaven/forest_leaves_02/textures/forest_leaves_02_diffuse_2k.jpg",
        root/"assets/external/polyhaven/rock_07/textures/rock_07_diff_4k.jpg"]
    # Keep separate metre-scaled textures rather than a blurry whole-island bake.
    images=[]
    for key,path in zip(("Arena de playa","Sotobosque","Granito insular"),scans):
        img=bpy.data.images.load(str(path))
        img.scale(1024,1024)
        img.pack()
        images.append(img)
        m=bpy.data.materials.new(key)
        m.use_nodes=True
        node=next(n for n in m.node_tree.nodes if n.type=="BSDF_PRINCIPLED")
        tex=m.node_tree.nodes.new("ShaderNodeTexImage")
        tex.image=img
        m.node_tree.links.new(tex.outputs["Color"],node.inputs["Base Color"])
        node.inputs["Roughness"].default_value=.94
        palette[key]=m
    mat=bpy.data.materials.new(TERRAIN)
    mat.use_nodes=True
    nodes,links=mat.node_tree.nodes,mat.node_tree.links
    bsdf=next(n for n in nodes if n.type=="BSDF_PRINCIPLED")
    bsdf.inputs["Roughness"].default_value=.94
    color=nodes.new("ShaderNodeVertexColor")
    color.layer_name="CoastBlend"
    channels=nodes.new("ShaderNodeSeparateXYZ")
    links.new(color.outputs["Color"],channels.inputs[0])
    textures=[]
    coord=nodes.new("ShaderNodeTexCoord")
    separate=nodes.new("ShaderNodeSeparateXYZ")
    links.new(coord.outputs["Generated"],separate.inputs[0])
    # UVs are authored in metres; Blender and Godot show the same scan scale.
    for img in images:
        tex=nodes.new("ShaderNodeTexImage")
        tex.image=img
        textures.append(tex)
    sand=nodes.new("ShaderNodeValToRGB")
    sand.color_ramp.elements[0].position=.04
    sand.color_ramp.elements[0].color=(.20,.16,.105,1)
    sand.color_ramp.elements[1].position=.60
    sand.color_ramp.elements[1].color=(.62,.53,.36,1)
    links.new(textures[0].outputs["Color"],sand.inputs[0])
    mixed=nodes.new("ShaderNodeMixRGB")
    links.new(channels.outputs["X"],mixed.inputs[0])
    links.new(sand.outputs["Color"],mixed.inputs[1])
    links.new(textures[1].outputs["Color"],mixed.inputs[2])
    rocky=nodes.new("ShaderNodeMixRGB")
    links.new(channels.outputs["Y"],rocky.inputs[0])
    links.new(mixed.outputs[0],rocky.inputs[1])
    links.new(textures[2].outputs["Color"],rocky.inputs[2])
    wet=nodes.new("ShaderNodeMixRGB")
    wet.blend_type="MULTIPLY"
    wet.inputs[2].default_value=(.48,.48,.48,1)
    links.new(channels.outputs["Z"],wet.inputs[0])
    links.new(rocky.outputs[0],wet.inputs[1])
    links.new(wet.outputs[0],bsdf.inputs["Base Color"])
    palette[TERRAIN]=mat


def strand_rocks(make_mesh, rng, x, y, surface, rock, span):
    """Split, low granite slabs with a common dip and smaller eroded fragments."""
    angle = .42 + rng.uniform(-.38, .38)
    ca, sa = math.cos(angle), math.sin(angle)
    for scale, offset in [(1, 0), (.52, .78), (.28, 1.22), (.16, 1.56)]:
        r = scale*span
        ox = x + offset*span*ca
        oy = y + offset*span*sa + (rng.uniform(-.45, .45)*span if offset else 0)
        z = surface(ox, oy)
        vertices, faces = [], []
        outline = [(math.cos(i*math.tau/8)*rng.uniform(.76, 1.13),
                    math.sin(i*math.tau/8)*rng.uniform(.42, .69)) for i in range(8)]
        for layer, (radius, lift) in enumerate(((.86, -.65), (1, .07), (.71, .31))):
            for i, (u, v) in enumerate(outline):
                a = (radius*u + .09*layer)*r
                b = radius*v*r
                vertices.append((ox+ca*a-sa*b, oy+sa*a+ca*b,
                                 z + r*(lift + .13*u + rng.uniform(-.045, .045))))
                if layer:
                    k = (layer-1)*8
                    j = (i+1)%8
                    faces.append((k+i, k+j, k+j+8, k+i+8))
        faces.append(tuple(range(16, 24)))
        make_mesh("Laja de granito", vertices, faces, [rock])


def build(make_mesh,group,rod,batch,rock,cream,rust,dark,brass,pane,teal):
    for name,cx,cy,rx,ry,h,cliff in SITES:
        group(name)
        mil=SITE_MIL_BY_NAME.get(name)
        site=SITE_FEATURES.get(name)
        nx,ny=math.ceil(rx*2.70/STEP)+1,math.ceil(ry*2.70/STEP)+1
        ox,oy=cx-(nx-1)*STEP/2,cy-(ny-1)*STEP/2
        verts=[(ox+i*STEP,oy+j*STEP,height(ox+i*STEP-cx,oy+j*STEP-cy,rx,ry,h,mil,site))
               for j in range(ny) for i in range(nx)]
        faces,ids=[],[]
        for j in range(ny-1):
            for i in range(nx-1):
                a=j*nx+i
                for f in [(a,a+1,a+nx),(a+1,a+nx+1,a+nx)]:
                    faces.append(f)
                    z=sum(verts[k][2] for k in f)/3
                    steep=max(verts[k][2] for k in f)-min(verts[k][2] for k in f)>1.7
                    ids.append(2 if steep and z>2 else (0 if z<1.8 else 1))
        obj=make_mesh(name+"-col",verts,faces,[TERRAIN])
        obj["batched"]=True
        obj["coast_blend"]=True
        obj.data.color_attributes.new(name="CoastBlend",type="FLOAT_COLOR",domain="CORNER")
        # Opaque glTF materials discard vertex alpha. A second UV channel
        # preserves the traffic mask without making the ground transparent.
        obj.data.uv_layers.new(name="GroundWear")
        obj.data.uv_layers.active_index=0
        obj.data.uv_layers[0].active_render=True
        colors=obj.data.color_attributes["CoastBlend"]
        uv=obj.data.uv_layers[0]
        wear_uv=obj.data.uv_layers["GroundWear"]
        for p in obj.data.polygons:
            p.use_smooth=True
            for li in p.loop_indices:
                v=obj.data.vertices[obj.data.loops[li].vertex_index].co
                z=v.z
                patch=.35*math.sin(v.x*.13+math.sin(v.y*.09))+.18*math.cos(v.y*.23)
                t=max(0,min(1,(z-.65+patch)/3.2))
                forest=t*t*(3-2*t)
                steep=max(abs(height(v.x-cx+1,v.y-cy,rx,ry,h,mil,site)-z),abs(height(v.x-cx,v.y-cy+1,rx,ry,h,mil,site)-z))
                rocky=max(0,min(1,(steep-.26)*2.4))*min(1,max(0,(z-2)/2))
                wet=max(0,min(1,(.65-z)/.8))
                colors.data[li].color=(forest,rocky,wet,1)
                uv.data[li].uv=(v.x*.45,v.y*.45)
                wear_uv.data[li].uv=(ground_wear(v.x-cx,v.y-cy,mil,site),0)
        # Reorder rows into Godot +Z; match the exact triangle diagonal on sampling.
        FIELDS.append({"name":name,"x":ox,"z":-(oy+(ny-1)*STEP),"nx":nx,"nz":ny,"step":STEP,
                       "heights":[round(verts[j*nx+i][2],4) for j in reversed(range(ny)) for i in range(nx)],
                       "wear":[round(ground_wear(verts[j*nx+i][0]-cx,verts[j*nx+i][1]-cy,mil,site)*255)
                               for j in reversed(range(ny)) for i in range(nx)]})
        rng=random.Random(8300+int(cx))
        trees=[]
        for _ in range(1100):
            x,y=rng.uniform(-rx,rx),rng.uniform(-ry,ry)
            z=height(x,y,rx,ry,h,mil,site)
            if mil is not None:
                camp=SITES_MILITARY[mil]
                if abs(x)<camp["half_x"]+9 and abs(y)<camp["half_z"]+9:
                    continue
            if z<2.4 or (cliff and math.hypot(x,y)<15):
                continue
            if site is not None and (path_wear(x,y,site)>.08 or any(
                    math.hypot(x-px,y-py)<pr for px,py,pr in site.get("clearings",[]))):
                continue
            slope=max(abs(height(x+1,y,rx,ry,h,mil,site)-z),abs(height(x,y+1,rx,ry,h,mil,site)-z))
            if slope>.42 or any((x-t[0])**2+(y-t[1])**2<6.7**2 for t in trees):
                continue
            trees.append((x,y,z))
            FOREST.append({"island":name,"pos":[round(cx+x,4),round(z,4),round(-cy-y,4)],
                           "scale":rng.uniform(.62,1.18),"yaw":rng.uniform(0,math.tau),
                           "variant":1 if rng.random()<.08 else 0})
            if len(trees)>=int(rx*ry/53):
                break
        def surface(px, py):
            # Seat each splinter on the actual triangulated mesh.
            u, v = (px-ox)/STEP, (py-oy)/STEP
            k = int(v)*nx+int(u)
            u, v = u-int(u), v-int(v)
            if u+v <= 1:
                return (1-u-v)*verts[k][2] + u*verts[k+1][2] + v*verts[k+nx][2]
            return (u+v-1)*verts[k+nx+1][2] + (1-v)*verts[k+1][2] + (1-u)*verts[k+nx][2]

        for i in range(site.get("rocks",48) if site is not None else 48):
            a=i*2.399
            r=rng.uniform(.65,.95)
            x,y=rx*r*math.cos(a),ry*r*math.sin(a)
            z=height(x,y,rx,ry,h,mil,site)
            if site is not None and path_wear(x,y,site)>.08:
                continue
            if z<.28 or z>4:
                continue
            if site is not None:
                # Project the smaller fragments only on gently sloping beaches.
                slope = max(abs(height(x+dx,y+dy,rx,ry,h,mil,site)-z)
                            for dx,dy in [(1,0),(-1,0),(0,1),(0,-1)])
                if slope < .22:
                    strand_rocks(make_mesh, rng, cx+x, cy+y, surface, rock, rng.uniform(.44, 1.18))
                continue
            rod("Roca litoral",(cx+x,cy+y,z-.65),(cx+x+.35,cy+y-.12,z+.45),
                rng.uniform(.7,1.7),rock,rng.uniform(.35,.8),8)
        if cliff:
            z=height(0,0,rx,ry,h,mil,site)
            for j in range(4):
                rod("Faro",(cx,cy,z+2*j),(cx,cy,z+2*j+2),1.65-j*.15,
                    cream if j%2==0 else rust,1.5-j*.15,24)
            rod("Balcon",(cx,cy,z+7.9),(cx,cy,z+8.1),1.69,dark,n=24)
            rod("Linterna",(cx,cy,z+8.1),(cx,cy,z+9.58),1.12,pane,n=12)
            for j in range(12):
                a=j*math.tau/12
                px,py=cx+1.12*math.cos(a),cy+1.12*math.sin(a)
                rod("Montante",(px,py,z+8.1),(px,py,z+9.58),.047,brass,n=6)
            rod("Caperuza",(cx,cy,z+9.57),(cx,cy,z+10.63),1.55,teal,.14,24)
        batch(name+"Details")


def save_specs(path):
    path.write_text(json.dumps({"fields":FIELDS,"trees":FOREST,"military":SITES_MILITARY},separators=(",",":")))


def blender_forest(root,collection):
    """Reuse source meshes/UVs at actual game scale; never model substitute cones."""
    before=set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=str(root/"assets/models/environment/low_poly_forest_tree_pack.glb"))
    imported=set(bpy.data.objects)-before
    chosen=[]
    for prefix in ["Tree_Trunk_01","Tree_Branches_01","Tree_Trunk_02"]:
        obj=min((o for o in imported if o.type=="MESH" and o.name.startswith(prefix)),
                key=lambda o:(not o.name.startswith(prefix+"_"),o.name))
        # The source has its vertical axis along -Y in Blender, as in the game's
        # -90 degree correction after glTF's Y-up conversion.
        data=obj.data.copy()
        data.transform(Matrix.Rotation(-math.pi/2,4,"X"))
        chosen.append(data)
        print("ISLAND_TREE_SOURCE",obj.name,"size",tuple(round(max(v.co[i] for v in data.vertices)-min(v.co[i] for v in data.vertices),3) for i in range(3)))
    for obj in imported:
        bpy.data.objects.remove(obj,do_unlink=True)
    for spec in FOREST:
        for data in ([chosen[2]] if spec["variant"]==1 else chosen[:2]):
            obj=bpy.data.objects.new("Pino del mundo" if spec["variant"]==0 else "Abedul del mundo",data)
            collection.objects.link(obj)
            x,z,y=spec["pos"]
            obj.location=(x,-y,z)
            obj.rotation_euler.z=-spec["yaw"]
            obj.scale=(spec["scale"],)*3


def blender_military(root,collection):
    models={}
    def place(file,pos,scale,yaw=0):
        if file not in models:
            before=set(bpy.data.objects)
            bpy.ops.import_scene.gltf(filepath=str(root/"assets/models/props"/file))
            imported=set(bpy.data.objects)-before
            models[file]=[(o.data,o.matrix_world.copy()) for o in imported if o.type=="MESH"]
            for o in imported:
                bpy.data.objects.remove(o,do_unlink=True)
        transform=Matrix.Translation(Vector((pos[0],-pos[2],pos[1]))) @ Matrix.Rotation(-math.radians(yaw),4,"Z") @ Matrix.Scale(scale,4)
        for data,basis in models[file]:
            obj=bpy.data.objects.new(file,data)
            collection.objects.link(obj)
            obj.matrix_world=transform @ basis
    for site in SITES_MILITARY:
        x,z,y=site["x"],site["z"],site["height"]
        large=site["id"]=="cay_base"
        for tx,ty,tz,yaw in site["tents"]:
            place("tent/tent_military.glb",(x+tx,y,z+tz),1.5,yaw)
        for i in range(2):
            tx=-site["half_x"]+7 if i==0 else site["half_x"]-7
            tz=site["half_z"]-7 if i==0 or not large else -site["half_z"]+7
            for file in ["military_watch_tower.glb","watchtower_camo_net.glb"]:
                place(file,(x+tx,y-1.145*.85,z+tz),.85)
        for axis in range(2):
            length=site["half_x"] if axis==0 else site["half_z"]
            cross=site["half_z"] if axis==0 else site["half_x"]
            n=math.ceil(length*2/3.9)
            for side in (-1,1):
                for i in range(n):
                    a=-length+(i+.5)*length*2/n
                    gate=axis==1 if large else axis==0 and side>0
                    if gate and abs(a)<5:continue
                    place("concrete_barricade.glb",
                          (x+a,y,z+side*cross) if axis==0 else (x+side*cross,y,z+a),
                          2.2,0 if axis==0 else 90)
