"""Export the packed medical and water props. Run with blender -b -P this_file."""
from pathlib import Path

import bpy

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "tools/blender/sources/heritage/suministros.blend"
OUT = ROOT / "assets/models/props"


def export(name, parts):
    bpy.ops.object.select_all(action="DESELECT")
    for part in parts:
        bpy.context.scene.objects[part].select_set(True)
    result = bpy.ops.export_scene.gltf(
        filepath=str(OUT / (name + ".glb")), export_format="GLB", export_yup=True,
        use_selection=True, export_animations=False, export_extras=True)
    assert "FINISHED" in result


if __name__ == "__main__":
    bpy.ops.wm.open_mainfile(filepath=str(SOURCE))
    export("bandage_roll", ["Venda"])
    # Preserve the drinking animation's rim coordinates and removable cap.
    bpy.context.scene.objects["Tapon"].name = "Object_3"
    export("plastic_water_bottle", ["Botella", "Etiqueta", "Object_3"])
