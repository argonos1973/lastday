"""Export one fitted vehicle. Blender 4.2 -b -P create_lince_fleet.py -- vega.

The two civilian vehicles are packed Blender scenes in game units. Edit their
mesh collections in place; only the export session batches the rigid parts.
"""
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
from adapt_lince_models import ROOT, SOURCES, adapt, join

OUT = ROOT / "assets/models/props"
ROAD_UNIT, AIR_UNIT = 1.4, 1.34  # Humvee.UNIT and Apache.UNIT


def export_civilian(model, target):
    source = ROOT / "tools/blender/sources" / (model + ".blend")
    bpy.ops.wm.open_mainfile(filepath=str(source), load_ui=False)
    scene = bpy.context.scene
    for group in scene.collection.children:
        if "batch" not in group:
            continue
        objects = list(group.objects)
        for part in objects:
            assert part.type == "MESH" and part.parent is None
            part.hide_set(False)
        obj = join(group["batch"], objects)
        # Preserve the fitted wheel/steering axes, not the artist's mesh
        # origin. Godot drives each hinge with a rigid, unit-scale basis.
        bind = Matrix.Translation(Vector(group["pivot"])) @ Matrix.Rotation(group["tilt"], 4, "X")
        obj.data.transform(bind.inverted() @ obj.matrix_world)
        obj.matrix_world = bind
        if "attribution" in group:
            for key, value in group["attribution"].items():
                obj[key] = value
    required = {"FrontLeft", "FrontRight", "RearLeft", "RearRight", "DriverSeat", "FrontSeat",
                "Steering", "Speedometer", "Tachometer", "Instruments", "Airframe"}
    required |= ({"SlidingDoor", "Camper", "Mattress", "Pillow", "CamperSeat",
                  "Galley", "GalleyHeat", "GalleyPan", "GalleyMeat"} if model == "senda"
                 else {"RearDriverSeat", "RearFrontSeat"})
    assert required <= {obj.name for obj in scene.objects}
    assert "CC-BY-4.0" in scene.objects["Airframe"]["license"]
    result = bpy.ops.export_scene.gltf(
        filepath=str(target), export_format="GLB", export_animations=False, export_skins=False,
        export_extras=True, export_yup=True, export_image_format="JPEG", export_jpeg_quality=94)
    assert "FINISHED" in result
    print("LINCE", target, target.stat().st_size, "bytes")


if __name__ == "__main__":
    model = sys.argv[-1]
    target = OUT / (model + ".glb")
    if model in SOURCES:
        adapt(model, AIR_UNIT if model == "apache" else ROAD_UNIT, target)
    elif model in ("senda", "vega"):
        export_civilian(model, target)
    else:
        raise ValueError("Expected apache, humvee, jeep, senda or vega")
