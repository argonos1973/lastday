"""Build the isolated tidal district art study. Run in Blender --background --factory-startup."""
import json
import math
import random
import sys
import struct
from pathlib import Path

import bpy
from mathutils import Vector


ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0,str(Path(__file__).resolve().parent))
import coast_boatyard as yard
import coast_islands as islands

ASSETS = ROOT / "tools/prototypes/coast/assets"
OUT = ROOT / "outputs/coast"
RNG = random.Random(1729)
TAU = math.tau
scene = bpy.context.scene
bpy.ops.object.select_all(action="SELECT")
bpy.ops.object.delete()
groups = {}
stats = {}
palette = {}


def finish(name, rgb, metallic=0, texture=None):
    m = bpy.data.materials.new(name)
    m.diffuse_color = (*rgb, 1)
    m.use_nodes = True
    shader = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    shader.inputs["Base Color"].default_value = m.diffuse_color
    shader.inputs["Roughness"].default_value = .48 if metallic else .86
    shader.inputs["Metallic"].default_value = metallic
    if texture:
        image = bpy.data.images.load(str(ROOT / "assets/textures/overgrowth" / texture))
        image.scale(512, 512)
        image.pack()
        tex = m.node_tree.nodes.new("ShaderNodeTexImage")
        tex.image = image
        m.node_tree.links.new(tex.outputs["Color"], shader.inputs["Base Color"])
    palette[name] = m
    return name


lime = finish("Silleria de cal", (.64, .55, .41), texture="village_lime_albedo.png")
wood = finish("Tablon salino", (.28, .18, .09), texture="village_wood_albedo.png")
teal = finish("Esmalte petrol", (.025, .155, .145), .16)
rust = finish("Oxido de hierro", (.50, .115, .046))
cream = finish("Marfil", (.86, .72, .46))
dark = finish("Grafito", (.045, .061, .066), .24)
brass = finish("Laton", (.60, .36, .10), .55)
pane = finish("Vidrio marino opaco", (.065, .16, .19), .38)
rock = finish("Pizarra", (.18, .21, .21))
rock2 = finish("Roca a la sombra", (.105, .14, .15))
grass = finish("Pastos costeros", (.26, .32, .15))
sand = finish("Arena seca", (.67, .52, .31))
wet = finish("Arena de marea", (.36, .30, .20))
pine = finish("Pino insular", (.063, .18, .113))
sea = finish("Mar de maqueta", (.038, .23, .25))
finish(yard.ROPE,(.38,.26,.13))
finish(yard.RED,(.67,.078,.017))
yard.timber_material(ROOT,palette)
islands.ground_material(ROOT,palette)


def group(name):
    global current
    current = bpy.data.collections.new(name)
    scene.collection.children.link(current)
    groups[name] = current


def mesh(label, verts, faces, mats, ids=None):
    data = bpy.data.meshes.new(label)
    data.from_pydata(verts, [], faces)
    data.update()
    obj = bpy.data.objects.new(label, data)
    current.objects.link(obj)
    for mat in mats:
        data.materials.append(palette[mat])
    uv = data.uv_layers.new()
    for i, p in enumerate(data.polygons):
        p.material_index = ids[i] if ids else 0
        axes = [a for a in range(3) if a != max(range(3), key=lambda a: abs(p.normal[a]))]
        for li in p.loop_indices:
            co = data.vertices[data.loops[li].vertex_index].co
            uv.data[li].uv = (co[axes[0]] / 2.8, co[axes[1]] / 2.8)
    return obj


def box(label, p, size, mat, rot=0):
    vs = []
    for z in [-.5, .5]:
        for x, y in [(-.5, -.5), (.5, -.5), (.5, .5), (-.5, .5)]:
            x, y = x * size[0], y * size[1]
            vs.append((p[0] + x*math.cos(rot) - y*math.sin(rot),
                       p[1] + x*math.sin(rot) + y*math.cos(rot), p[2] + z*size[2]))
    return mesh(label, vs, [(3,2,1,0), (4,5,6,7)] +
                [(i,(i+1)%4,(i+1)%4+4,i+4) for i in range(4)], [mat])


def rod(label, a, b, lower, mat, upper=None, n=10):
    a, b = Vector(a), Vector(b)
    rot = (b-a).to_track_quat("Z", "Y")
    vs = []
    for c, r in [(a, lower), (b, upper if upper is not None else lower)]:
        for i in range(n):
            t = i*TAU/n
            vs.append(c + rot @ Vector((r*math.cos(t), r*math.sin(t), 0)))
    return mesh(label, vs, [tuple(reversed(range(n))), tuple(range(n,2*n))] +
                [(i,(i+1)%n,(i+1)%n+n,i+n) for i in range(n)], [mat])


def text(body, x, y, z, size, mat):
    data = bpy.data.curves.new(body, "FONT")
    data.body, data.align_x, data.size = body, "CENTER", size
    data.extrude = .004
    obj = bpy.data.objects.new(body, data)
    current.objects.link(obj)
    obj.location, obj.rotation_euler.x = (x,y,z), math.pi/2
    data.materials.append(palette[mat])
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.convert(target="MESH")


def batch(label):
    # Flatten meshes only within one culling unit; leave boat and interior separate.
    bpy.ops.object.select_all(action="DESELECT")
    items = [o for o in current.objects if o.type == "MESH" and not o.get("batched")]
    for o in items:
        o.select_set(True)
    bpy.context.view_layer.objects.active = items[0]
    bpy.ops.object.join()
    o = bpy.context.object
    o.name = label
    o["batched"] = True
    return o


group("01  Puesto de mareas")
# Walls with real door and window openings; the collidable group excludes fittings.
base = .85
def wall(x,y,z,s,mat=lime):
    box("Fabrica", (x,y,base+z),s,mat)

wall(0,0,.075,(14,9,.15),rock)
wall(0,4.4,1.9,(14,.25,3.8))
for x in [-6.88,6.88]:
    wall(x,0,1.9,(.24,8.8,3.8))
for l,r in [(-7,-5.95),(-2.25,-1.1),(1.1,2.25),(5.95,7)]:
    wall((l+r)/2,-4.4,1.9,(r-l,.28,3.8))
for x in [-4.1,4.1]:
    wall(x,-4.4,.57,(3.7,.28,1.14))
    wall(x,-4.4,3.31,(3.7,.28,.98))
    wall(x,-4.4,1.96,(3.7,.065,1.7),pane)
wall(0,-4.4,3.24,(2.2,.28,1.12))
wall(-3.65,1.25,1.65,(6.7,.2,3.3))
wall(4.15,1.25,1.65,(5.7,.2,3.3))
wall(1.2,2.85,1.6,(.16,3,3.2))
wall(0,.12,3.88,(14.6,9.65,.20),teal)
wall(0,-5.18,3.04,(4.5,1.45,.17),cream)
wall(0,-5.16,.08,(4.8,1.5,.16),rock)
batch("StationShell-col")
for x in [-4.1,4.1]:
    for dx in [-1.85,-.92,0,.92,1.85]:
        box("Montante",(x+dx,-4.57,2.82),(.055,.11,1.77),teal)
    for z in [1.99,3.22,3.66]:
        box("Travesano",(x,-4.57,z),(3.8,.13,.07),cream)
    box("Alfeizar",(x,-4.59,1.96),(4.0,.52,.12),cream)
for x in [-6.65,6.65]:
    rod("Bajante",(x,-4.57,.99),(x,-4.57,4.60),.07,brass)
for side in [-1,1]:
    box("Banda", (side*4.07,-4.553,1.62),(5.86,.025,.13),teal)
box("Friso", (0,-4.76,4.29),(10.8,.22,.78),teal)
text("COMISAR\u00cdA   /   LITORAL",0,-4.883,4.12,.50,cream)
box("Placa",(-1.73,-4.565,2.6),(.74,.06,.92),rust)
text("07",-1.73,-4.604,2.47,.43,cream)
for x in [-1.53,1.53]:
    rod("Luz",(x,-4.62,3.21),(x,-4.62,3.45),.12,cream)
# Roof seams, raised radio hut and an asymmetrical signal mast.
for x in range(-7,8):
    box("Junta",(x,.12,4.85),(.028,9.6,.05),teal)
box("Caseta",(-4,1.4,5.43),(3.4,2.4,1.28),lime)
box("Visera",(-4,1.4,6.11),(3.65,2.7,.16),teal)
for i in range(8):
    box("Lamas",(-4,.18,4.99+i*.135),(2.56,.08,.05),dark)
for i in range(4):
    rod("Mastil",(5.3,2,4.85+i*.9),(5.3,2,5.75+i*.9),.095,rust if i%2 else cream)
for x,y in [(4,.4),(6.5,2.8),(4.1,3.8)]:
    rod("Tirante",(5.3,2,7.75),(x,y,4.84),.014,dark,n=5)
for z,w in [(7.9,.8),(8.18,1.25),(8.46,.6)]:
    rod("Antena",(5.3-w,2,z),(5.3+w,2,z),.023,dark,n=6)
batch("StationFacing")

group("02  Interior y archivo")
box("Mostrador",(-3.5,-.4,1.56),(4.8,.88,1.08),teal)
box("Cubierta",(-3.5,-.4,2.14),(5.0,1.04,.12),wood)
for x in [-5.6,-4.55,-3.5,-2.45,-1.4]:
    box("Panel",(x,-.852,1.55),(.036,.04,.94),cream)
for x in [3.1,4.3,5.5]:
    box("Banco",(x,-2.8,1.43),(1.02,.50,.15),wood)
    box("Respaldo",(x,-2.99,1.77),(1.02,.09,.58),teal)
    for dx in [-.40,.40]:
        box("Pie",(x+dx,-2.8,1.19),(.06,.42,.36),dark)
for x in [-5.5,-4.5,-3.5,-2.5]:
    box("Archivo",(x,3.78,1.94),(.94,.72,1.88),teal)
    for z in [1.32,1.88,2.44]:
        box("Cajon",(x,3.40,z),(.86,.04,.49),rock)
        box("Tirador",(x,3.36,z),(.23,.06,.035),brass)
box("Mesa de inventario",(4.25,.68,1.54),(3.8,1.05,1.04),wood)
batch("InteriorSolid-col")
box("Tablon",(-3.4,1.11,3.08),(2.55,.08,1.02),wood)
for i in range(7):
    box("Parte",(-4.39+i*.31,1.055,3.04+RNG.uniform(-.14,.14)),(.25,.013,.38),cream)
box("Rotulo archivo",(0,1.13,3.96),(1.31,.03,.32),teal)
text("ARCHIVO",0,1.10,3.89,.20,cream)
for i in range(3):
    box("Caja de cartuchos",(5.3+i*.19,.73,2.12),(.18,.13,.11),rust)
    box("Faja",(5.3+i*.19,.73,2.18),(.065,.13,.013),cream)
for i in range(5):
    x=4.94+i*.055
    rod("Cartucho de muestra",(x,.42,2.064),(x,.42,2.081),.012,brass,n=12)
    rod("Lacre",(x,.42,2.081),(x,.42,2.132),.012,rust,n=12)
batch("InteriorDetail")

group("03  Lancha de servicio")
yard.launch(mesh)

group("04  Continente")
# Compressed cross-section ONLY for the pilot; the centre plateau is never reseeded.
vs,fs,ids=[],[],[]
bands=[(-32,-1.5),(-26,.12),(-21,.59),(-16,.85),(16,.85),(21,.61),(27,.12),(34,-1.5)]
for j in range(19):
    y=-54+j*6
    end = min(1, (9-abs(j-9))/3.2)
    taper = .22 + .78*math.sin(end*math.pi/2)
    for k,(x,h) in enumerate(bands):
        sway=(2*math.sin(y*.081+k*.23)+.5*math.sin(y*.21)) if abs(x)>20 else 0
        vs.append(((x+sway)*taper,y,h if end>.6 else h-(.6-end)*3))
for j in range(18):
    for i,mid in enumerate([0,1,1,2,1,1,0]):
        a=j*8+i; fs.append((a,a+1,a+9,a+8));ids.append(mid)
mesh("Istmo-col",vs,fs,[wet,sand,grass],ids)["batched"] = True
# Paths and windswept dune clumps are painted as geometry, not alpha cards.
for lane,(a,b) in enumerate([((0,-5.9),(0,-12.8)), ((0,-12.8),(20,-13)), ((-8,-11),(-15,15)), ((-15,15),(-19,15))]):
    dx,dy=b[0]-a[0],b[1]-a[1]
    box("Camino consolidado",((a[0]+b[0])/2,(a[1]+b[1])/2,.866+lane*.004),
        (math.hypot(dx,dy),1.6,.014),sand,math.atan2(dy,dx))
for i in range(98):
    side=RNG.choice([-1,1])
    y=RNG.uniform(-35,35);x=side*RNG.uniform(12,19)
    if abs(y-(-13 if side>0 else 15))<2.2: continue
    z=.83-max(abs(x)-16,0)*.05
    if i%6==0:
        rod("Piedra",(x,y,z-.25),(x+.18,y+.10,z+.46),.71,rock,.34,7)
    else:
        for j in range(6):
            a=TAU*j/6; dx=.24*math.cos(a);dy=.24*math.sin(a)
            mesh("Barron",[(x+dx,y+dy,z),(x+dx+.09,y+dy,z),(x+dx*2+.12,y+dy*2,z+RNG.uniform(.36,.68))],
                 [(0,1,2)],[grass])
batch("Dunas")
for x,y in [(28,-13),(-28,15)]:
    yard.landing(mesh,x,y)


islands.build(mesh,group,rod,batch,rock,cream,rust,dark,brass,pane,teal)
islands.save_specs(ASSETS/"islands.json")

group("05  Cantil")
for i in range(9):
    x,y=-92+RNG.uniform(-6,5),-27+i*3.6
    h=RNG.uniform(1.6,6.8); r=RNG.uniform(1.1,3.1)
    rod("Estrato",(x,y,-1.8),(x+.4,y,.8*h),r,rock2,r*.81,7)
    rod("Cornisa",(x+.4,y,.8*h),(x+.9,y+.3,h),r*.85,rock,r*.6,7)
batch("Cantil-col")

# Preserve each finish's base colour per face corner. Materials differing only
# in colour can share a glTF primitive; textured plaster/wood and metallic
# finishes keep their own PBR response. No faces or silhouette detail removed.
coatings = {}
def consolidate(o):
    if o.get("coast_blend"):
        return
    me=o.data
    colors=me.color_attributes.new(name="Coating",type="BYTE_COLOR",domain="CORNER")
    for poly in me.polygons:
        old=me.materials[poly.material_index]
        if old.name in (lime,wood,yard.TIMBER,"Arena de playa","Sotobosque","Granito insular"):
            for li in poly.loop_indices:
                colors.data[li].color=(1,1,1,1)
            continue
        shader=next(n for n in old.node_tree.nodes if n.type=="BSDF_PRINCIPLED")
        metallic=shader.inputs["Metallic"].default_value
        if metallic not in coatings:
            m=old.copy()
            m.name="Patina %0.2f"%metallic
            col=m.node_tree.nodes.new("ShaderNodeVertexColor")
            col.layer_name=colors.name
            dest=next(n for n in m.node_tree.nodes if n.type=="BSDF_PRINCIPLED")
            dest.inputs["Base Color"].default_value=(1,1,1,1)
            m.node_tree.links.new(col.outputs["Color"],dest.inputs["Base Color"])
            coatings[metallic]=m
        for li in poly.loop_indices:
            colors.data[li].color=old.diffuse_color
    for i,old in enumerate(me.materials):
        if old.name not in (lime,wood,yard.TIMBER,"Arena de playa","Sotobosque","Granito insular"):
            shader=next(n for n in old.node_tree.nodes if n.type=="BSDF_PRINCIPLED")
            me.materials[i]=coatings[shader.inputs["Metallic"].default_value]
    # Deduplicate slots too; the exporter otherwise emits one primitive per slot.
    unique=list(dict.fromkeys(me.materials))
    remap=[unique.index(m) for m in me.materials]
    indices=[remap[p.material_index] for p in me.polygons]
    me.materials.clear()
    for m in unique:
        me.materials.append(m)
    for p,i in zip(me.polygons,indices):
        p.material_index=i


def export(name, cols):
    bpy.ops.object.select_all(action="DESELECT")
    objects=[o for c in cols for o in groups[c].objects]
    for o in objects:
        consolidate(o)
        o.select_set(True)
    bpy.ops.export_scene.gltf(filepath=str(ASSETS/(name+".glb")),use_selection=True,
                              export_format="GLB",export_animations=False,export_cameras=False)
    # Blender's glTF exporter inserts a white COLOR_0 for this mixed shader and
    # puts the actual CoastBlend attribute in COLOR_1. Godot consumes COLOR_0.
    path=ASSETS/(name+".glb")
    raw=path.read_bytes()
    length=struct.unpack_from("<I",raw,12)[0]
    doc=json.loads(raw[20:20+length])
    for data in doc.get("meshes",[]):
        for prim in data["primitives"]:
            if doc["materials"][prim["material"]]["name"]=="Suelo insular" and "COLOR_1" in prim["attributes"]:
                prim["attributes"]["COLOR_0"]=prim["attributes"].pop("COLOR_1")
    txt=json.dumps(doc,separators=(",",":")).encode()
    txt+=b" "*(-len(txt)%4)
    binary=raw[20+length:]
    path.write_bytes(struct.pack("<4sIIII",b"glTF",2,20+len(txt)+len(binary),len(txt),0x4e4f534a)+txt+binary)
    stats[name] = {"meshes":len(objects),"triangles":sum(sum(len(p.vertices)-2 for p in o.data.polygons) for o in objects)}


export("station",["01  Puesto de mareas","02  Interior y archivo"])
export("launch",["03  Lancha de servicio"])
export("littoral",["04  Continente","Faro del Oeste","Cayo de Pinos","Bajo de Sal","05  Cantil"])
group("07  Caja precintada")
box("Carton precintado",(0,0,.055),(.18,.13,.11),rust)
box("Faja de inventario",(0,0,.112),(.065,.13,.006),cream)
batch("Caja")
export("shell_box",["07  Caja precintada"])
for o in current.objects:
    o.location+=Vector((3.1,.65,2.06))
group("08  Puerta litoral")
box("Hoja esmaltada",(1.10,0,1.25),(2.2,.13,2.5),teal)
for side in [-1,1]:
    y=side*.073
    for z in [.13,1.05,2.36]:
        box("Travesano",(1.10,y,z),(2.10,.025,.07),cream)
    box("Mirilla",(1.10,y,1.72),(1.40,.027,.66),dark)
    for x in [.46,.77,1.08,1.39,1.70]:
        box("Montante",(x,side*.095,1.72),(.029,.033,.66),teal)
    box("Placa",(1.93,y,1.16),(.14,.033,.27),brass)
    box("Tirador",(1.87,side*.124,1.18),(.23,.063,.045),brass)
    box("Zocalo",(1.10,y,.30),(1.88,.023,.23),rock)
batch("Hoja litoral")
export("door",["08  Puerta litoral"])
for o in current.objects:
    o.location+=Vector((-1.10,-4.4,1.0))
print("ART_BUDGET",json.dumps(stats))
for o in groups["04  Continente"].objects:
    if o.name.endswith("-colonly"):
        o.hide_render=True
        o.hide_set(True)
group("09  Bosque original")
islands.blender_forest(ROOT,current)
group("10  Bases militares")
islands.blender_military(ROOT,current)

# Assemble the editable Blender catalogue after exporting pivot-local assets.
for o in list(groups["03  Lancha de servicio"].objects):
    o.location += Vector((36,-16,.12))
    o.rotation_euler.z=math.pi/2
    copy=o.copy(); groups["03  Lancha de servicio"].objects.link(copy)
    copy.location=Vector((-36,18,.12))
    copy.rotation_euler.z=-math.pi/2
group("06  Mar y exposicion")
box("Agua",(60,0,-.08),(1600,1200,.18),sea)
bpy.ops.import_scene.gltf(filepath=str(ASSETS/"exhibit.glb"))
for o in bpy.context.selected_objects:
    if o.parent is None:
        o.rotation_mode="XYZ"
        o.rotation_euler=(0,math.pi/2,math.pi/2)
        o.location += Vector((4.25,.65,2.089))
data = bpy.data.lights.new("Sol costero","SUN")
data.energy=3.3
sun=bpy.data.objects.new("Sol costero",data); current.objects.link(sun)
sun.rotation_euler=(.65,-.62,-.62)
data=bpy.data.lights.new("Luz del inventario","AREA")
data.energy=115
data.shape="DISK"
data.size=1.15
desk_light=bpy.data.objects.new("Luz del inventario",data); current.objects.link(desk_light)
desk_light.location=(4.3,-.1,4.15)
desk_light.rotation_euler=(Vector((4.3,.7,2.13))-desk_light.location).to_track_quat("-Z","Y").to_euler()
scene.world.use_nodes=True
background=next(n for n in scene.world.node_tree.nodes if n.type=="BACKGROUND")
background.inputs["Color"].default_value=(.63,.77,.82,1)
background.inputs["Strength"].default_value=.55
camera=bpy.data.objects.new("Postal",bpy.data.cameras.new("Postal"))
current.objects.link(camera)
scene.camera=camera
scene.render.engine="CYCLES"
scene.cycles.samples=6
scene.cycles.use_denoising=True
scene.render.resolution_x,scene.render.resolution_y=1200,680
scene.render.resolution_percentage=100
bpy.context.preferences.filepaths.save_version=0
OUT.mkdir(parents=True,exist_ok=True)
def photograph(name, pos, target, width):
    camera.location=pos
    camera.rotation_euler=(Vector(target)-Vector(pos)).to_track_quat("-Z","Y").to_euler()
    camera.data.type="ORTHO";camera.data.ortho_scale=width
    scene.render.filepath=str(OUT/(name+".png"))
    bpy.ops.render.render(write_still=True)

photograph("district",(455,-700,499),(75,35,1),930)
photograph("isla",(125,-177,74),(290,-6,3),265)
photograph("launch",(41,-22,4.2),(36,-16,.57),6.5)
photograph("puerto",(43,-26,5.5),(32,-13.8,.88),14.8)
photograph("inventario",(4.22,-.90,3.16),(4.42,.62,2.14),2.0)
photograph("station",(12,-22,11),(0,-.6,2.9),20.8)
for area in bpy.context.screen.areas:
    if area.type=="VIEW_3D":
        area.spaces.active.region_3d.view_perspective="CAMERA"
bpy.ops.wm.save_as_mainfile(filepath=str(OUT/"Distrito_de_Mareas.blend"))
