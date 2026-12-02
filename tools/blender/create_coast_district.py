"""Build the isolated tidal district art study. Run in Blender --background --factory-startup."""
import json
import math
import random
import sys
import struct
from pathlib import Path

import bpy
from mathutils import Matrix, Vector


ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0,str(Path(__file__).resolve().parent))
import coast_boatyard as yard
import coast_islands as islands
import coast_station_harbor as harbor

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
harbor.build_station(ROOT, current, base_y=.85)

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
for lane,(a,b) in enumerate([((0,-6.8),(0,-12.8)), ((0,-12.8),(20,-13)), ((-8,-11),(-15,15)), ((-15,15),(-19,15))]):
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
harbor.build_harbor_pier(ROOT, current, 28, -13, east=True)
harbor.build_harbor_pier(ROOT, current, -28, 15, east=False)


islands.build(mesh,group,rod,batch,rock,cream,rust,dark,brass,pane,teal)
islands.save_specs(ASSETS/"islands.json")

# Supply depot shed inside the big cay's base yard. Open south front so bots
# and players walk straight in; walls/shelves stay a single "Deposito-col"
# node exported inside the island GLB. World origin (786, 4.2, 700) matches
# CoastMilitary.DEPOT -> Blender (276, -16, 4.2).
current = groups["Cayo de Pinos"]
dx, dy, dz = 276.0, -16.0, 4.2
_depot = []
def depot_piece(o):
    _depot.append(o)
    return o
depot_piece(box("DepotBack",(dx,dy-2.55,dz+1.5),(7.4,.18,3.0),wood))
for s in (-1,1):
    depot_piece(box("DepotSide",(dx+3.6*s,dy,dz+1.5),(.18,5.1,3.0),wood))
    depot_piece(box("DepotFront",(dx+2.95*s,dy+2.55,dz+1.5),(1.5,.18,3.0),wood))
depot_piece(box("DepotRoof",(dx,dy,dz+3.09),(7.9,5.8,.16),teal))
depot_piece(box("DepotLip",(dx,dy+2.7,dz+2.75),(7.9,.12,.5),rust))
for s in (-1,1):
    depot_piece(rod("DepotPost",(dx+3.7*s,dy+2.7,dz),(dx+3.7*s,dy+2.7,dz+3.08),.07,dark,n=8))
for shelf,(sx,sy) in enumerate([(dx-1.6,dy-1.9),(dx+2.0,dy-1.9)]):
    for lvl in range(3):
        depot_piece(box("DepotShelf",(sx,sy,dz+.48+lvl*.62),(3.0,.55,.06),dark))
    for px in (-1.45,1.45):
        for py in (-.24,.24):
            depot_piece(rod("DepotUpright",(sx+px,sy+py,dz),(sx+px,sy+py,dz+1.72),.035,dark,n=6))
for c,p in enumerate([(dx-2.8,dy+.9),(dx+2.6,dy+1.3)]):
    depot_piece(rod("DepotCrate",(p[0],p[1],dz),(p[0],p[1],dz+.62),.5,wood,.44,10))
bpy.ops.object.select_all(action="DESELECT")
for o in _depot:
    o.select_set(True)
bpy.context.view_layer.objects.active = _depot[0]
bpy.ops.object.join()
bpy.context.object.name = "Deposito-col"
bpy.context.object["batched"] = True

group("11  Costa principal")
harbor.build_mainland_shore(current, palette[islands.TERRAIN], palette[rock])
harbor.build_seabed_and_water(current, palette[islands.TERRAIN], palette[sea])

def _world_sea_depth(gx, gz):
    # Match EastCoastDepth.depth across the full eastern sea (X 500..1050, Z -500..900)
    floor_y = -6.0
    for f in islands.FIELDS:
        if f["name"] == "Faro del Oeste":
            continue
        fx = (gx - 510.0 - f["x"]) / f["step"]
        fz = (gz - 684.0 - f["z"]) / f["step"]
        nx, nz = f["nx"], f["nz"]
        if 0 <= fx < nx - 1 and 0 <= fz < nz - 1:
            ix, iz = int(math.floor(fx)), int(math.floor(fz))
            tx, tz = fx - ix, fz - iz
            hs = f["heights"]
            i0 = iz * nx + ix
            if tx >= tz:
                h = hs[i0] * (1 - tx) + hs[i0 + 1] * (tx - tz) + hs[i0 + nx + 1] * tz
            else:
                h = hs[i0] * (1 - tz) + hs[i0 + nx] * (tz - tx) + hs[i0 + nx + 1] * tx
            floor_y = max(floor_y, h)
    # The berm/foreshore profile runs along the shifted, wavy waterline.
    u = gx - islands.shore_shift(gz)
    if u < 488.0:
        floor_y = max(floor_y, 0.0)
    elif u < 492.0:
        floor_y = max(floor_y, -0.04 + (0.11 + 0.04) * (u - 488.0) / 4.0)
    elif u <= 497.0:
        floor_y = max(floor_y, 0.11 + (0.44 - 0.11) * (u - 492.0) / 5.0)
    elif u <= 500.0:
        floor_y = max(floor_y, 0.44 + (0.56 - 0.44) * (u - 497.0) / 3.0)
    elif u < 504.0:
        floor_y = max(floor_y, 0.56 + (-0.35 - 0.56) * (u - 500.0) / 4.0)
    elif u < 526.0:
        if u < 512.0:
            floor_y = max(floor_y, -0.35 + (-2.0 + 0.35) * (u - 504.0) / 8.0)
        else:
            floor_y = max(floor_y, -2.0 + (-6.0 + 2.0) * (u - 512.0) / 14.0)
    return max(0.0, 0.265 - floor_y)

harbor.build_water_meshes(current, _world_sea_depth, palette[sea])
harbor.build_helipad_mesh(current, palette[cream])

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
    if o.get("coast_blend") or o.get("keep_materials") or o.get("col_only"):
        return
    me=o.data
    if not me.materials:
        return
    colors=me.color_attributes.new(name="Coating",type="BYTE_COLOR",domain="CORNER")
    for poly in me.polygons:
        old=me.materials[poly.material_index]
        if old is None:
            for li in poly.loop_indices:
                colors.data[li].color=(1,1,1,1)
            continue
        has_tex=old.use_nodes and any(n.type=="TEX_IMAGE" for n in old.node_tree.nodes)
        if has_tex or old.name in (lime,wood,yard.TIMBER,"Arena de playa","Sotobosque","Granito insular"):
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
        if old is None:
            continue
        has_tex=old.use_nodes and any(n.type=="TEX_IMAGE" for n in old.node_tree.nodes)
        if not has_tex and old.name not in (lime,wood,yard.TIMBER,"Arena de playa","Sotobosque","Granito insular"):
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
            if "material" in prim and doc["materials"][prim["material"]]["name"]=="Suelo insular" and "COLOR_1" in prim["attributes"]:
                prim["attributes"]["COLOR_0"]=prim["attributes"].pop("COLOR_1")
    txt=json.dumps(doc,separators=(",",":")).encode()
    txt+=b" "*(-len(txt)%4)
    binary=raw[20+length:]
    path.write_bytes(struct.pack("<4sIIII",b"glTF",2,20+len(txt)+len(binary),len(txt),0x4e4f534a)+txt+binary)
    stats[name] = {"meshes":len(objects),"triangles":sum(sum(len(p.vertices)-2 for p in o.data.polygons) for o in objects)}


export("station",["01  Puesto de mareas"])
export("launch",["03  Lancha de servicio"])
export("littoral",["04  Continente","Faro del Oeste","Cayo de Pinos","Bajo de Sal","Isla Norte","05  Cantil"])
export("coast_mainland",["11  Costa principal"])
group("07  Caja precintada")
bpy.ops.import_scene.gltf(filepath=str(ASSETS/"exhibit.glb"))
imp_sh=[o for o in bpy.context.selected_objects]
shell_mesh_src=next(o for o in imp_sh if o.name.startswith("shell_geo0_lod1"))
shell_data=shell_mesh_src.data.copy()
shell_data.transform(shell_mesh_src.matrix_world)
sh_pts=[v.co.copy() for v in shell_data.vertices]
sh_center=sum(sh_pts,Vector())/len(sh_pts)
shell_data.transform(Matrix.Translation(-sh_center))
shell_data.update()
for o in imp_sh:
    bpy.data.objects.remove(o,do_unlink=True)
ammo_src=ROOT/"tools/blender/sources/polyhaven_coast/ammo_box/ammo_box_1k.gltf"
b_sh=set(bpy.data.objects); b_im=set(bpy.data.images)
bpy.ops.import_scene.gltf(filepath=str(ammo_src))
imp_am=[o for o in set(bpy.data.objects)-b_sh]
for im in set(bpy.data.images)-b_im:
    if im.size[0]>512 or im.size[1]>512:
        im.scale(min(im.size[0],512),min(im.size[1],512))
    im.pack()
am_meshes=[]
for o in imp_am:
    if o.type=="MESH":
        md=o.data.copy(); md.transform(o.matrix_world); md.transform(Matrix.Scale(.85,4)); md.update()
        ao=bpy.data.objects.new("CajaMunicion12g",md); current.objects.link(ao); ao["keep_materials"]=True; am_meshes.append(ao)
for o in imp_am:
    bpy.data.objects.remove(o,do_unlink=True)
bpy.ops.object.select_all(action="DESELECT")
for ao in am_meshes: ao.select_set(True)
bpy.context.view_layer.objects.active=am_meshes[0]
if len(am_meshes)>1: bpy.ops.object.join()
bpy.context.object["keep_materials"]=True
for sx,sy,ya in [(-.09,-.03,.18),(-.065,.02,-.12),(-.115,.035,.55),(0.08,-.04,-.35),(0.095,.03,.28)]:
    so=bpy.data.objects.new("Cartucho12g",shell_data.copy())
    current.objects.link(so)
    so.location=(sx,sy,.012)
    so.rotation_euler=(0,0,ya)
    so["keep_materials"]=True
export("shell_box",["07  Caja precintada"])
for o in current.objects:
    o.location+=Vector((3.52,2.48,1.81))
group("08  Puerta litoral")
station_enamel = finish("Esmalte al oxido", (.115,.047,.029), .18)
box("Panel inferior",(1.10,0,.695),(2.2,.13,1.39),station_enamel)
box("Dintel",(1.10,0,2.275),(2.2,.13,.45),station_enamel)
for x in [.20,2.00]:
    box("Larguero",(x,0,1.72),(.40,.13,.66),station_enamel)
for x in [.46,.77,1.08,1.39,1.70]:
    box("Montante",(x,0,1.72),(.031,.045,.66),station_enamel)
for side in [-1,1]:
    y=side*.073
    for z in [.13,1.05,2.36]:
        box("Travesano",(1.10,y,z),(2.10,.025,.07),cream)
    box("Placa",(1.93,y,1.16),(.14,.033,.27),brass)
    box("Tirador",(1.87,side*.124,1.18),(.23,.063,.045),brass)
    box("Zocalo",(1.10,y,.30),(1.88,.023,.23),rock)
batch("Hoja litoral")["keep_materials"] = True
export("door",["08  Puerta litoral"])
for o in current.objects:
    o.location+=Vector((-1.10,-4.86,1.0))
print("ART_BUDGET",json.dumps(stats))
for gname in ["01  Puesto de mareas","04  Continente","11  Costa principal"]:
    for o in groups[gname].objects:
        if o.name.endswith("-colonly"):
            o.hide_render=True
            o.hide_set(True)
# Hide the production full-map beach/water duplicate in the compact pilot postcard renders
for o in groups["11  Costa principal"].objects:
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
        o.location += Vector((4.15,2.45,1.83))
data = bpy.data.lights.new("Sol costero","SUN")
data.energy=3.3
sun=bpy.data.objects.new("Sol costero",data); current.objects.link(sun)
sun.rotation_euler=(.65,-.62,-.62)
data=bpy.data.lights.new("Luz del inventario","AREA")
data.energy=115
data.shape="DISK"
data.size=1.15
desk_light=bpy.data.objects.new("Luz del inventario",data); current.objects.link(desk_light)
desk_light.location=(4.15,1.8,3.65)
desk_light.rotation_euler=(Vector((4.15,2.5,1.82))-desk_light.location).to_track_quat("-Z","Y").to_euler()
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
photograph("puerto",(43,-26,6.2),(31,-13.5,1.5),16.5)
photograph("inventario",(3.85,1.05,2.85),(4.05,2.52,1.82),2.2)
photograph("station",(14,-24,13),(0,-.4,4.8),23.5)
for area in bpy.context.screen.areas:
    if area.type=="VIEW_3D":
        area.spaces.active.region_3d.view_perspective="CAMERA"
bpy.ops.wm.save_as_mainfile(filepath=str(OUT/"Distrito_de_Mareas.blend"))
