import bpy, sys, os, json
from mathutils import Vector

# Adapts the Sketchfab "water_waves" morph-target plane for the coastal
# shoreline: keeps the natural-scale patch and a sparse set of shape keys
# which Godot crossfades to replay the authored swell. Same contract as
# import_ground_pickup.py / import_swimming.py: exported GLB goes to
# res://assets/..., a SOURCES sidecar records provenance.
SRC = "/Volumes/copia/lastday2/assets_src/water_waves.glb"
OUT_GLB = "/Volumes/copia/lastday2/assets/models/environment/east_coast/shore_waves.glb"
OUT_JSON = OUT_GLB + ".SOURCES.json"

KEEP_KEYS = 16          # evenly spaced morph targets kept (crossfaded in Godot)
TARGET_DIM = 5.63       # authored patch footprint in metres
GRID = 25               # lattice nodes per side after resampling

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=SRC)

# The Sketchfab export holds four copies of the plane. Only the first stores
# real displacement targets; in the others every target also subtracts 1x-3x
# the base mesh, so a full-weight key collapses the 5.6 m plane into a 0.4 m
# blob (copy .001) or mirrors it. Use the first copy.
ob = bpy.data.objects.get("Plane__CopyShape")
if ob is None:
    raise RuntimeError("Plane__CopyShape not found in water_waves.glb")

me_src = ob.data
sk_src = me_src.shape_keys
names = sorted((b.name for b in sk_src.key_blocks if b.name != "Basis"),
               key=lambda n: int(n.split("_")[1]))
step = max(1, len(names) // KEEP_KEYS)
picked = [names[i] for i in range(0, len(names), step)][:KEEP_KEYS]
print("shape keys total", len(names), "keeping", len(picked))

# Rebuild a brand-new mesh so no parent/evaluation state can revert the
# normalization: the imported chain displays the patch at ~5.6 m, so the
# measured factor is applied to the basis and every kept morph target.
lo = [1e9] * 3
hi = [-1e9] * 3
for v in me_src.vertices:
    for ax in range(3):
        lo[ax] = min(lo[ax], v.co[ax])
        hi[ax] = max(hi[ax], v.co[ax])
span = max(hi[ax] - lo[ax] for ax in range(3))
f = TARGET_DIM / span
print("span", round(span, 2), "f", round(f, 5))

# Resample onto a regular GRID x GRID lattice: the Sketchfab plane carries
# 6561 irregularly indexed verts (12.8k tris per instance, ~400k tris for the
# visible shoreline). Each lattice node copies the displacement of its
# nearest source vertex in every kept key — 8x fewer triangles, same swell.
from mathutils import kdtree
kd = kdtree.KDTree(len(me_src.vertices))
for i, v in enumerate(me_src.vertices):
    kd.insert(Vector((v.co.x, v.co.y, 0.0)), i)
kd.balance()
cx = (lo[0] + hi[0]) * .5
cy = (lo[1] + hi[1]) * .5
half = span * .5
nodes = []
nearest = []
for j in range(GRID):
    for i in range(GRID):
        x = cx - half + span * i / (GRID - 1)
        y = cy - half + span * j / (GRID - 1)
        nodes.append(Vector((x, y, 0.0)))
        nearest.append(kd.find(Vector((x, y, 0.0)))[1])
faces = []
for j in range(GRID - 1):
    for i in range(GRID - 1):
        a0 = j * GRID + i
        faces.append((a0, a0 + 1, a0 + GRID + 1, a0 + GRID))

def resampled(coords):
    out = []
    for n, src_i in zip(nodes, nearest):
        d = coords[src_i].co - me_src.vertices[src_i].co
        base = me_src.vertices[src_i].co
        out.append(Vector(((n.x - cx + d.x) * f, (n.y - cy + d.y) * f, (base.z + d.z) * f)))
    return out

me = bpy.data.meshes.new("ShoreWaveStrip")
# The rest shape is the first kept frame, so an instance whose weights have
# not been driven yet already shows a valid swell.
me.from_pydata(resampled(sk_src.key_blocks[picked[0]].data), [], faces)
me.update()
# Smooth shading keeps vertex normals shared: the glTF exporter would
# otherwise split every triangle into three unindexed verts (~6x size).
for p in me.polygons:
    p.use_smooth = True
ob2 = bpy.data.objects.new("ShoreWaveStrip", me)
bpy.context.collection.objects.link(ob2)
ob2.shape_key_add(name="Basis")
for i, name in enumerate(picked):
    kb = ob2.shape_key_add(name="wave_%02d" % i)
    for j, co in enumerate(resampled(sk_src.key_blocks[name].data)):
        kb.data[j].co = co

mat = bpy.data.materials.new("ShoreWaveWater")
mat.use_nodes = True
bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
bsdf.inputs["Base Color"].default_value = (0.06, 0.24, 0.34, 1.0)
bsdf.inputs["Roughness"].default_value = 0.18
me.materials.append(mat)

for other in list(bpy.data.objects):
    if other != ob2:
        bpy.data.objects.remove(other, do_unlink=True)
bpy.ops.object.select_all(action='DESELECT')
ob2.select_set(True)
bpy.context.view_layer.objects.active = ob2
os.makedirs(os.path.dirname(OUT_GLB), exist_ok=True)
bpy.ops.export_scene.gltf(
    filepath=OUT_GLB,
    export_format='GLB',
    use_selection=True,
    export_morph=True,
    export_morph_normal=True,
    export_animations=False,
    export_apply=False,
    export_yup=True,
)
sz = os.path.getsize(OUT_GLB)
print("EXPORTED", OUT_GLB, sz, "bytes", "keys", len(picked),
      "verts", len(me.vertices), "polys", len(me.polygons),
      "dims", [round(d, 2) for d in ob2.dimensions])
with open(OUT_JSON, "w") as fh:
    json.dump({
        "source": "assets_src/water_waves.glb",
        "generator": "tools/blender/import_shore_waves.py",
        "source_object": "Plane__CopyShape (Sketchfab water waves, morph targets)",
        "shape_keys": ["wave_%02d" % i for i in range(len(picked))],
        "verts": len(me.vertices),
        "faces": len(me.polygons),
        "bytes": sz,
    }, fh, indent=2)
