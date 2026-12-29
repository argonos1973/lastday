"""Export the six fitted layers from sources/cave_growth.blend, without the cliff.

The packed foliage atlas is shared by both mouths. Keep it external in Godot
for mipmaps and alpha-edge dilation, never as a second copy inside the GLB.
"""
import sys
from pathlib import Path

import bpy

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from export_heritage import export_batches


def export():
    bpy.ops.wm.open_mainfile(filepath=str(HERE / "sources/cave_growth.blend"), load_ui=False)
    groups = bpy.context.scene.collection.children
    plants = [groups[mouth + layer] for mouth in ("North", "South") for layer in ("Ivy", "Thicket", "Understory")]
    assert all("attribution" in group for group in plants)
    target = HERE.parents[1] / "assets/models/environment/cave_growth.glb"
    tree = bpy.data.materials["CaveLeaves"].node_tree
    image, = [node for node in tree.nodes if node.type == "TEX_IMAGE"]
    shade, = [node for node in tree.nodes if node.type == "VERTEX_COLOR"]
    bsdf, = [node for node in tree.nodes if node.type == "BSDF_PRINCIPLED"]
    for group in plants:
        if not group.name.endswith("Thicket"):
            assert all(obj.data.color_attributes.active_color.name == shade.layer_name for obj in group.all_objects)
    assert image.image.file_format == "PNG" and image.image.packed_file
    atlas = image.image.packed_file.data
    # Keep the surveyed canopy shade in COLOR_0; Godot multiplies it by the atlas.
    tree.nodes.remove(image)
    tree.links.new(shade.outputs["Color"], bsdf.inputs["Base Color"])
    export_batches(plants, target)
    target.with_name("cave_leaves.png").write_bytes(atlas)
    print("CAVE GROWTH", target.stat().st_size, "bytes", len(plants), "meshes")


if __name__ == "__main__":
    export()
