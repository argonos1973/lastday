"""Irregular heightfields and deterministic forest placements for Blender/Godot."""
import json
import math
import random

import bpy
import numpy as np
from mathutils import Matrix, Vector

SITES = [
    ("Faro del Oeste",-235,4,88,70,19,True),
    ("Cayo de Pinos",290,-6,106,76,15,False),
    ("Bajo de Sal",430,155,62,47,9,False),
    ("Isla Norte",250,985,95,70,12,False),
]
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
    w = 0.7*w + 3.0  # seaward bias: keep the waterline east of the x=500 ground box
    t = min(1.0, max(0.0, (abs(z-690.0)-18.0)/(55.0-18.0)))
    return w * t*t*(3-2*t)


def height(x,y,rx,ry,h,mil=None):
    a=math.atan2(y/ry,x/rx)
    perimeter=1+.10*math.sin(3*a+.38)+.065*math.cos(5*a-.7)+.025*math.sin(11*a)
    d=perimeter-math.hypot(x/rx,y/ry)
    # Two indented bays and a projecting western beach. No concentric tiers.
    d-=.27*math.exp(-((x/rx+.45)**2/.10+(y/ry-.70)**2/.11))
    d-=.19*math.exp(-((x/rx-.73)**2/.07+(y/ry+.40)**2/.17))
    if d<0:
        return max(-6,.265+d*18)
    beach=.265+min(d,.13)*8.5
    interior=max(0,d-.13)
    hills=(.50+.26*math.sin(x/rx*3.3+.6)+.18*math.cos(y/ry*4.1-.9))
    relief=(1-math.exp(-interior*4.2))*h*hills
    detail=(math.sin(x*.14+math.sin(y*.08))*math.cos(y*.11)*.45+
            math.sin(x*.053-y*.061)*.85)*min(1,interior*5)
    natural=beach+relief+detail
    if mil is not None:
        site=SITES_MILITARY[mil]
        outside=max(abs(x)-site["half_x"]-3,abs(y)-site["half_z"]-3,0)
        blend=min(1,outside/14)
        blend=blend*blend*(3-2*blend)
        return site["height"]*(1-blend)+natural*blend
    return natural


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


def build(make_mesh,group,rod,batch,rock,cream,rust,dark,brass,pane,teal):
    for name,cx,cy,rx,ry,h,cliff in SITES:
        group(name)
        mil=SITE_MIL_BY_NAME.get(name)
        nx,ny=math.ceil(rx*2.70/STEP)+1,math.ceil(ry*2.70/STEP)+1
        ox,oy=cx-(nx-1)*STEP/2,cy-(ny-1)*STEP/2
        verts=[(ox+i*STEP,oy+j*STEP,height(ox+i*STEP-cx,oy+j*STEP-cy,rx,ry,h,mil))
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
                steep=max(abs(height(v.x-cx+1,v.y-cy,rx,ry,h,mil)-z),abs(height(v.x-cx,v.y-cy+1,rx,ry,h,mil)-z))
                rocky=max(0,min(1,(steep-.26)*2.4))*min(1,max(0,(z-2)/2))
                wet=max(0,min(1,(.65-z)/.8))
                colors.data[li].color=(forest,rocky,wet,1)
                uv.data[li].uv=(v.x*.45,v.y*.45)
                wear_uv.data[li].uv=(compound_wear(v.x-cx,-(v.y-cy),mil),0)
        # Reorder rows into Godot +Z; match the exact triangle diagonal on sampling.
        FIELDS.append({"name":name,"x":ox,"z":-(oy+(ny-1)*STEP),"nx":nx,"nz":ny,"step":STEP,
                       "heights":[round(verts[j*nx+i][2],4) for j in reversed(range(ny)) for i in range(nx)],
                       "wear":[round(compound_wear(verts[j*nx+i][0]-cx,-(verts[j*nx+i][1]-cy),mil)*255)
                               for j in reversed(range(ny)) for i in range(nx)]})
        rng=random.Random(8300+int(cx))
        trees=[]
        for _ in range(1100):
            x,y=rng.uniform(-rx,rx),rng.uniform(-ry,ry)
            z=height(x,y,rx,ry,h,mil)
            if mil is not None:
                site=SITES_MILITARY[mil]
                if abs(x)<site["half_x"]+9 and abs(y)<site["half_z"]+9:
                    continue
            if z<2.4 or (cliff and math.hypot(x,y)<15):
                continue
            slope=max(abs(height(x+1,y,rx,ry,h,mil)-z),abs(height(x,y+1,rx,ry,h,mil)-z))
            if slope>.42 or any((x-t[0])**2+(y-t[1])**2<6.7**2 for t in trees):
                continue
            trees.append((x,y,z))
            FOREST.append({"island":name,"pos":[round(cx+x,4),round(z,4),round(-cy-y,4)],
                           "scale":rng.uniform(.62,1.18),"yaw":rng.uniform(0,math.tau),
                           "variant":1 if rng.random()<.08 else 0})
            if len(trees)>=int(rx*ry/53):
                break
        for i in range(48):
            a=i*2.399
            r=rng.uniform(.65,.95)
            x,y=rx*r*math.cos(a),ry*r*math.sin(a)
            z=height(x,y,rx,ry,h,mil)
            if z<.28 or z>4:
                continue
            rod("Roca litoral",(cx+x,cy+y,z-.65),(cx+x+.35,cy+y-.12,z+.45),
                rng.uniform(.7,1.7),rock,rng.uniform(.35,.8),8)
        if cliff:
            z=height(0,0,rx,ry,h,mil)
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
