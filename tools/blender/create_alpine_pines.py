"""Prepare CC0 saplings for Godot. See assets/models/environment/pines/SOURCE.md."""
from pathlib import Path
import sys

import bpy
import numpy as np


ROOT = Path(__file__).resolve().parents[2]
SOURCE = Path(sys.argv[sys.argv.index("--") + 1])
OUTPUT = ROOT / "assets/models/environment/pines"


def imported_sapling(path, name):
    with bpy.data.libraries.load(str(path), link=False) as (_, target):
        target.objects = [name]
    tree = target.objects[0]
    bpy.context.scene.collection.objects.link(tree)
    tree.location = (0, 0, 0)
    tree.hide_render = tree.hide_viewport = False
    tree.hide_set(False)
    # The original Geometry Nodes output stores UVMap as a corner vector.
    mesh = tree.data
    attr = mesh.attributes["UVMap"]
    coords = np.empty((len(attr.data), 3), np.float32)
    attr.data.foreach_get("vector", coords.ravel())
    mesh.attributes.remove(attr)
    mesh.uv_layers.new(name="UVMap").data.foreach_set("uv", coords[:, :2].flatten())
    return tree


def imported_juniper():
    for obj in bpy.context.selected_objects:
        obj.select_set(False)
    bpy.ops.import_scene.gltf(filepath=str(SOURCE / "juniper-shrub/lod1.gltf"))
    bpy.ops.object.join()
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    return bpy.context.object


def prepare(obj, name, width, lean, target):
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    mesh = obj.data
    mesh.calc_loop_triangles()
    if len(mesh.loop_triangles) > target:
        reduction = obj.modifiers.new("Reduce twigs", "DECIMATE")
        reduction.ratio = target / len(mesh.loop_triangles)
        reduction.use_collapse_triangulate = True
        bpy.ops.object.modifier_apply(modifier=reduction.name)
        mesh = obj.data

    # UV2 selects a tile, so the bark can still wrap without crossing a
    # needle texture. All branches and the trunk share one draw per cell.
    sections = [mat.name if mat else "" for mat in mesh.materials]
    coords = np.empty((len(mesh.loops), 2), np.float32)
    mesh.uv_layers[0].data.foreach_get("uv", coords.ravel())
    tile = np.empty_like(coords)
    for face in mesh.polygons:
        material = sections[face.material_index]
        segment = slice(face.loop_start, face.loop_start + face.loop_total)
        if "twig" in material:
            tile[segment] = (1, 1) if material.startswith("pine") else (0, 0)
        elif "needles" in material:
            tile[segment] = (1, 0)
        else:
            tile[segment] = (0, 1)
            coords[segment] *= (1.2, .1) if "dead" not in material else (.8, .8)
            face.use_smooth = True
    mesh.uv_layers[0].data.foreach_set("uv", coords.ravel())
    mesh.uv_layers.new(name="Atlas").data.foreach_set("uv", tile.ravel())
    mesh.uv_layers.active_index = 0
    mesh.materials.clear()
    for layer in list(mesh.color_attributes):
        mesh.color_attributes.remove(layer)

    # Ground is z=0 in the sources, not the bottom of the dead branches.
    # Normalize the tip to one metre and give the foot a skirt for slopes.
    v = np.empty((len(mesh.vertices), 3), np.float32)
    mesh.vertices.foreach_get("co", v.ravel())
    v /= v[:, 2].max()
    z = v[:, 2]
    xy = v[:, :2]
    radius = np.linalg.norm(xy, axis=1)
    if name != "Juniper":
        xy *= (width + .72 * np.exp(-radius * 35))[:, None]
        xy[:, 0] += lean * np.maximum(z, 0) ** 1.65
        z -= .065 * np.clip(1 - z / .029, 0, 1) * (radius < .035)
    else:
        xy *= width
        z -= .12 * np.clip(1 - z / .15, 0, 1)
    mesh.vertices.foreach_set("co", v.ravel())
    mesh.update()
    mesh.calc_loop_triangles()
    obj.name = mesh.name = name
    print("ALPINE", name, len(mesh.loop_triangles), "tris", v.min(0), v.max(0))
    return obj


def main():
    for obj in bpy.context.selected_objects:
        obj.select_set(False)
    fir = SOURCE / "fir_sapling_medium/source.blend"
    pine = ROOT / "build/tmp/pine_sapling_source/source.blend"
    trees = [
        prepare(imported_sapling(pine, "pine_sapling_medium_c_LOD2"), "Pine", 1.14, .035, 22000),
        prepare(imported_sapling(pine, "pine_sapling_medium_b_LOD2"), "WindPine", 1.26, .12, 26000),
        prepare(imported_sapling(fir, "fir_sapling_medium_c_LOD2"), "Fir", 1.04, -.022, 9000),
        prepare(imported_juniper(), "Juniper", 1.94, 0, 3000),
    ]
    for obj in trees:
        obj.select_set(True)
    bpy.ops.export_scene.gltf(filepath=str(OUTPUT / "alpine_pines.glb"), use_selection=True,
                              export_animations=False, export_materials="NONE", export_texcoords=True)


if __name__ == "__main__":
    main()
