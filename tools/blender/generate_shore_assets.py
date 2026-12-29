#!/usr/bin/env python3
"""Export the scanned river/lake props for Un dia mas.

Without --props-only, also bake the old ShorePreview texture strip.

Run headless:
    Blender --background --factory-startup --python tools/blender/generate_shore_assets.py -- --props-only
"""
import math
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Matrix, Vector

ROOT = Path(__file__).resolve().parent.parent.parent
TEX_OUT = ROOT / "assets" / "textures" / "shore"
PROP_OUT = ROOT / "assets" / "models" / "props" / "shore"
TEX_OUT.mkdir(parents=True, exist_ok=True)
PROP_OUT.mkdir(parents=True, exist_ok=True)

TEX_W = 1024
TEX_H = 256


def export_props():
    """Fit the CC0 scans without baking six more copies of the shared textures."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    for path in ("models/environment/heritage/monte.glb",
                 "external/polyhaven/forest_floor/rock_moss_set_02.glb"):
        bpy.ops.import_scene.gltf(filepath=str(ROOT / "assets" / path))

    def fit(source, width, height=None):
        original = bpy.data.objects[source]
        obj = bpy.data.objects.new(source, original.data.copy())
        bpy.context.collection.objects.link(obj)
        obj.data.transform(original.matrix_world.to_3x3().to_4x4())
        obj.data.update()
        lo, hi = Vector(obj.bound_box[0]), Vector(obj.bound_box[6])
        scale = width / (hi.x - lo.x)
        if height is None:
            # The branch scans already have rooted contact points on Z=0.
            obj.data.transform(Matrix.Scale(scale, 4))
        else:
            centre = (lo + hi) * .5
            centre.z = lo.z + (hi.z - lo.z) * .35
            obj.data.transform(Matrix.Diagonal((scale, scale, height / (hi.z - lo.z), 1)) @
                               Matrix.Translation(-centre))
        return obj

    def export(obj, name, filename):
        bpy.ops.object.select_all(action="DESELECT")
        obj.name = name
        obj.select_set(True)
        bpy.context.view_layer.objects.active = obj
        result = bpy.ops.export_scene.gltf(
            filepath=str(PROP_OUT / ("shore_" + filename + ".glb")), use_selection=True,
            export_format="GLB", export_materials="NONE", export_texcoords=True,
            export_animations=False, export_apply=True)
        assert "FINISHED" in result
        print("SHORE_PROP_EXPORTED", name, obj.dimensions[:], flush=True)

    export(fit("Horquilla", 1.7), "DriftwoodA", "driftwood_a")
    export(fit("RamaSeca", 1.1), "DriftwoodB", "driftwood_b")
    rocks = ["rock_moss_set_02_rock" + n for n in ("08", "09", "12")]
    for i, (width, height) in enumerate(((.42, .11), (.30, .09), (.60, .13))):
        export(fit(rocks[i], width, height), "FlatStone" + "ABC"[i], "flatstone_" + "abc"[i])

    # A fixed group with one exposed stone and a receding tail of chips.
    group = []
    for index, x, y, width, angle in [
            (2, -.19, .11, .33, 17), (0, -.04, -.08, .16, 115),
            (1, -.34, -.09, .12, 54), (2, .14, -.14, .105, 65),
            (1, .30, -.18, .14, 120), (0, .42, -.29, .078, 204),
            (0, .28, -.05, .063, 15), (1, -.04, .29, .11, -30)]:
        stone = fit(rocks[index], width, width * .42)
        stone.data.transform(Matrix.Translation((x, y, 0)) @ Matrix.Rotation(math.radians(angle), 4, "Z"))
        stone.modifiers.new("Pebble LOD", "DECIMATE").ratio = .18
        group.append(stone)
    bpy.ops.object.select_all(action="DESELECT")
    for stone in group:
        stone.select_set(True)
        bpy.context.view_layer.objects.active = stone
        bpy.ops.object.modifier_apply(modifier=stone.modifiers[0].name)
    bpy.context.view_layer.objects.active = group[0]
    bpy.ops.object.join()
    export(group[0], "PebblePatch", "pebbles_a")


if "--props-only" in sys.argv:
    export_props()
    sys.exit(0)

scene = bpy.context.scene
scene.render.engine = "BLENDER_EEVEE_NEXT"
scene.render.resolution_x = TEX_W
scene.render.resolution_y = TEX_H
scene.render.resolution_percentage = 100
scene.render.image_settings.file_format = "PNG"
scene.render.image_settings.color_mode = "RGBA"
scene.render.image_settings.color_depth = "8"
scene.view_settings.view_transform = "Standard"
scene.view_settings.look = "None"
scene.view_settings.exposure = 0
scene.view_settings.gamma = 1

for obj in list(scene.objects):
    bpy.data.objects.remove(obj, do_unlink=True)

bpy.ops.mesh.primitive_plane_add(size=2)
plane = bpy.context.object
plane.name = "ShoreBakeSurface"
# The render is TEX_W x TEX_H; the 2x2 plane must be stretched to fill the
# whole ortho frame or the texture bakes into only the centre columns.
plane.scale = (float(TEX_W) / float(TEX_H), 1.0, 1.0)
camera_data = bpy.data.cameras.new("ShoreTextureCamera")
camera = bpy.data.objects.new("ShoreTextureCamera", camera_data)
scene.collection.objects.link(camera)
camera.location = (0, 0, 3)
camera_data.type = "ORTHO"
# ortho_scale sizes the horizontal frame; with a wide strip the vertical
# extent is ortho_scale/aspect, so scale it by the render aspect to see
# exactly the 8x2 m bake plane.
camera_data.ortho_scale = 2.0 * (float(TEX_W) / float(TEX_H))
scene.camera = camera


# ---------------------------------------------------------------------------
# Shore band texture
# ---------------------------------------------------------------------------
material = bpy.data.materials.new("ShoreBand")
material.use_nodes = True
tree = material.node_tree
plane.data.materials.clear()
plane.data.materials.append(material)
output = tree.nodes.get("Material Output")
emission = tree.nodes.new("ShaderNodeEmission")
tree.links.new(emission.outputs[0], output.inputs["Surface"])


def node(kind, **properties):
    item = tree.nodes.new(kind)
    for key, value in properties.items():
        setattr(item, key, value)
    return item


def put(socket, value):
    if isinstance(value, bpy.types.NodeSocket):
        tree.links.new(value, socket)
    else:
        socket.default_value = value


def calc(operation, a, b=0.0):
    item = node("ShaderNodeMath", operation=operation)
    put(item.inputs[0], a)
    put(item.inputs[1], b)
    return item.outputs[0]


def ramp(value, stops):
    item = node("ShaderNodeValToRGB")
    item.color_ramp.interpolation = "EASE"
    for i, (position, color) in enumerate(stops):
        entry = item.color_ramp.elements[i] if i < 2 else item.color_ramp.elements.new(position)
        entry.position = position
        entry.color = (*color, 1) if len(color) == 3 else color
    put(item.inputs[0], value)
    return item.outputs[0]


def mix(factor, a, b, mode="MIX"):
    item = node("ShaderNodeMixRGB", blend_type=mode)
    put(item.inputs[0], factor)
    put(item.inputs[1], a)
    put(item.inputs[2], b)
    return item.outputs[0]


uv = node("ShaderNodeTexCoord").outputs["UV"]
split = node("ShaderNodeSeparateXYZ")
put(split.inputs[0], uv)
u, v = split.outputs[0], split.outputs[1]

# Periodic coordinates in U only: the strip tiles along the shore but the
# cross-shore gradient (V) must stay anchored, so V stays a plain UV channel.
combine = node("ShaderNodeCombineXYZ")
put(combine.inputs[0], calc("COSINE", calc("MULTIPLY", u, math.tau)))
put(combine.inputs[1], calc("SINE", calc("MULTIPLY", u, math.tau)))
put(combine.inputs[2], calc("MULTIPLY", v, 4.0))
periodic = combine.outputs[0]


def noise(scale, detail=4, offset=0.0, vector=None):
    item = node("ShaderNodeTexNoise", noise_dimensions="4D")
    put(item.inputs["Vector"], periodic if vector is None else vector)
    put(item.inputs["W"], offset)
    item.inputs["Scale"].default_value = scale
    item.inputs["Detail"].default_value = detail
    item.inputs["Roughness"].default_value = 0.72
    return item.outputs["Fac"]


grain = noise(90, 3)
medium = noise(11, 5)
broad = noise(1.6, 4, 0.31)
flecks = noise(60, 2, 7.7)

# Cross-shore position with organic wobble so the wet edge meanders.
wobbled_v = calc("ADD", v, calc("MULTIPLY", calc("SUBTRACT", medium, 0.5), 0.14))

# Base substrate gradient: dark river shore, not beach sand — silt -> wet mud
# -> wet gravel-mud -> damp dirt -> dirt that melts into the terrain.
substrate = ramp(wobbled_v, [
    (0.00, (0.048, 0.046, 0.032)),   # submerged silt, olive-dark
    (0.14, (0.082, 0.072, 0.050)),   # saturated mud at the waterline
    (0.36, (0.128, 0.108, 0.074)),   # wet gravel-mud
    (0.58, (0.175, 0.152, 0.104)),   # damp dirt-gravel
    (0.80, (0.205, 0.182, 0.128)),   # drying dirt
    (1.00, (0.215, 0.192, 0.134)),   # dirt blending toward terrain
])

# Algae / waterline stain: a thin, subtle olive tint just above the silt.
algae_band = ramp(wobbled_v, [(0.05, (0, 0, 0, 0)), (0.11, (0.38, 0.38, 0.38, 1)), (0.20, (0, 0, 0, 0))])
substrate = mix(algae_band, substrate, (0.125, 0.145, 0.062, 1))

# Gravel/pebbles: voronoi cell dots spread over most of the strip — a real
# shore is stony from the waterline up, not just on the dry edge.
vor = node("ShaderNodeTexVoronoi", voronoi_dimensions="4D", distance="EUCLIDEAN", feature="F1")
put(vor.inputs["Vector"], periodic)
put(vor.inputs["W"], 2.9)
vor.inputs["Scale"].default_value = 9.0
pebble_mask = ramp(vor.outputs["Distance"], [(0.024, (1, 1, 1, 1)), (0.048, (0, 0, 0, 0))])
pebble_zone = ramp(wobbled_v, [(0.10, (0, 0, 0, 0)), (0.26, (1, 1, 1, 1)), (0.97, (1, 1, 1, 1))])
pebble_id = noise(140, 1, 4.4)
pebble_color = ramp(pebble_id, [
    (0.15, (0.075, 0.070, 0.062)),
    (0.45, (0.175, 0.158, 0.128)),
    (0.75, (0.31, 0.275, 0.215)),
    (1.00, (0.115, 0.098, 0.082)),
])
pebbles = mix(calc("MULTIPLY", pebble_mask, pebble_zone), substrate, pebble_color)

# Dark organic flecks / debris on the dry side.
debris_mask = ramp(flecks, [(0.50, (0, 0, 0, 0)), (0.58, (0.75, 0.75, 0.75, 1)), (0.68, (0, 0, 0, 0))])
debris_zone = ramp(wobbled_v, [(0.30, (0, 0, 0, 0)), (0.60, (1, 1, 1, 1))])
debris = mix(calc("MULTIPLY", debris_mask, debris_zone), (1, 1, 1, 1), (0.10, 0.085, 0.055, 1))

color = mix(0.25, pebbles, grain, "MULTIPLY")
color = mix(1.0, color, debris, "MULTIPLY")

# Height: pebble bumps + sand ripples running along the shore + fine grain.
ripples = calc("SINE", calc("ADD", calc("MULTIPLY", wobbled_v, 90.0), calc("MULTIPLY", broad, 22.0)))
ripple_zone = ramp(wobbled_v, [(0.02, (0.35, 0.35, 0.35, 1)), (0.30, (1, 1, 1, 1)), (0.70, (0.35, 0.35, 0.35, 1))])
height = calc("ADD", 0.5, calc("MULTIPLY", calc("MULTIPLY", ripples, ripple_zone), 0.10))
height = mix(0.30, height, grain)
height = mix(calc("MULTIPLY", pebble_mask, pebble_zone), height, (0.85, 0.85, 0.85, 1))

# Roughness: the wet band stays dark/glossy, dry sand stays rough.
wetness = ramp(wobbled_v, [(0.00, (0.30, 0.30, 0.30, 1)), (0.30, (0.38, 0.38, 0.38, 1)), (0.60, (0.85, 0.85, 0.85, 1)), (1.00, (0.95, 0.95, 0.95, 1))])
roughness = mix(0.10, wetness, grain)


def render(value, filename, raw=False):
    put(emission.inputs["Color"], value)
    scene.view_settings.view_transform = "Raw" if raw else "Standard"
    scene.render.filepath = str(TEX_OUT / filename)
    bpy.ops.render.render(write_still=True)
    image = bpy.data.images.load(scene.render.filepath, check_existing=False)
    if raw:
        image.colorspace_settings.name = "Non-Color"
    pixels = np.empty(TEX_W * TEX_H * 4, dtype=np.float32)
    image.pixels.foreach_get(pixels)
    return image, pixels.reshape(TEX_H, TEX_W, 4)


def save_pixels(name, pixels, raw=False):
    image = bpy.data.images.new(name, width=TEX_W, height=TEX_H, alpha=True)
    if raw:
        image.colorspace_settings.name = "Non-Color"
    image.pixels.foreach_set(pixels.astype(np.float32).ravel())
    image.filepath_raw = str(TEX_OUT / name)
    image.file_format = "PNG"
    image.save()


albedo_image, albedo = render(color, "shore_band_albedo.png")
height_image, height_pixels = render(height, "shore_band_height.png", raw=True)
render(roughness, "shore_band_roughness.png", raw=True)

surface = height_pixels[:, :, 0]
dx = (np.roll(surface, -1, axis=1) - np.roll(surface, 1, axis=1)) * 2.4
dy = (np.roll(surface, -1, axis=0) - np.roll(surface, 1, axis=0)) * 2.4
# Non-periodic in V: keep edge rows flat so the strip border does not wrap.
dx[0, :] = 0.0
dx[-1, :] = 0.0
dy[0, :] = 0.0
dy[-1, :] = 0.0
normals = np.stack([-dx, -dy, np.ones_like(dx)], axis=2)
normals /= np.linalg.norm(normals, axis=2, keepdims=True)
rgba = np.ones_like(height_pixels)
rgba[:, :, :3] = normals * 0.5 + 0.5
save_pixels("shore_band_normal.png", rgba, raw=True)

# Alpha: opaque through the wet band, feather out over the last ~12% on the
# land side so the strip dissolves into the terrain instead of a hard edge.
rows = np.linspace(0.0, 1.0, TEX_H, dtype=np.float32)[:, None]
alpha = np.clip((1.0 - rows) / 0.14, 0.0, 1.0)
alpha = np.broadcast_to(alpha, (TEX_H, TEX_W)).copy()
# Keep it fully opaque through most of the strip.
alpha[rows.ravel() < 0.86, :] = 1.0
albedo[:, :, 3] = alpha
albedo_image.pixels.foreach_set(albedo.astype(np.float32).ravel())
albedo_image.save()
print("SHORE_TEXTURES_COMPLETE", flush=True)


export_props()
print("SHORE_ASSETS_COMPLETE", flush=True)
