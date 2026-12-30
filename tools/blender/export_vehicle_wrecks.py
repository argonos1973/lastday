"""Export the seven static salvage assemblies and their fitted fire sockets.

Blender 4.2 -b --factory-startup -P tools/blender/export_vehicle_wrecks.py
The display-only spacing in the workshop must not reach the game. The client
binds one shared steel texture rather than embedding seven copies.
"""
from pathlib import Path

import bpy

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "tools/blender/sources/vehicle_wrecks.blend"
DEST = ROOT / "assets/models/props"


def export(kind):
    frame = bpy.data.objects["Wreck_" + kind]
    shell = bpy.data.objects["Shell_" + kind]
    assert not shell.data.validate(), shell.name
    assert all(face.area > 0 for face in shell.data.polygons), shell.name
    assert shell.parent == frame and shell.data.color_attributes.active_color and shell.data.uv_layers.active
    assert kind == "rescue" or "CC-BY-4.0" in shell["license"]
    assert sum(child.name.startswith("Fire_") for child in frame.children) >= 2
    bpy.ops.object.select_all(action="DESELECT")
    for part in [frame, *frame.children]:
        part.select_set(True)
    frame.location = (0, 0, 0)
    bpy.context.view_layer.update()
    target = DEST / f"wreck_{kind}.glb"
    result = bpy.ops.export_scene.gltf(
        filepath=str(target), export_format="GLB", use_selection=True, export_animations=False,
        export_skins=False, export_extras=True, export_materials="NONE", export_vertex_color="ACTIVE",
        export_active_vertex_color_when_no_material=True, export_yup=True)
    assert "FINISHED" in result
    print("SALVAGE", target.name, len(shell.data.polygons), target.stat().st_size)


if __name__ == "__main__":
    bpy.ops.wm.open_mainfile(filepath=str(SOURCE), load_ui=False)
    for vehicle in ("jeep", "humvee", "pickup", "van", "apache", "rescue", "cessna"):
        export(vehicle)
