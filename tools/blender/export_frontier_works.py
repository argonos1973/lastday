"""Export the fixed buildings. Run with Blender -b tools/blender/sources/frontier.blend -P this_file.

Each top-level collection is one client mesh in metres. The origin is the
centre of its ground floor; the front of each lodge faces Blender +Y.
Join only in the export session so the individual fitted parts stay editable.
"""
from pathlib import Path

import bpy
from mathutils import Matrix


DEST = Path(__file__).resolve().parents[2] / "assets/models/environment/frontier_works.glb"


def export(path=DEST):
    scene = bpy.context.scene
    groups = [g for g in scene.collection.children if g.all_objects]
    keys = {g.name for g in groups}
    assert {"TimberLodge", "PineHouse", "Gallery", "ControlHouse", "GuardPost", "AircraftBay"} <= keys
    for group in groups:
        parts = list(group.all_objects)
        assert all(o.type == "MESH" and o.parent is None for o in parts), group.name
        group.hide_viewport = False
        bpy.ops.object.select_all(action="DESELECT")
        for obj in parts:
            obj.hide_set(False)
            obj.select_set(True)
        # Keep the kit's named colour attribute and second UV set on painted parts.
        active = max(parts, key=lambda o: len(o.data.color_attributes))
        bpy.context.view_layer.objects.active = active
        if len(parts) > 1:
            bpy.ops.object.join()
        active.data.transform(active.matrix_world)
        active.matrix_world = Matrix.Identity(4)
        active.name = group.name
        active.data.name = group.name + "Mesh"
        if "attribution" in group:
            active["attribution"] = group["attribution"]
    assert {o.name for o in scene.objects} == keys
    result = bpy.ops.export_scene.gltf(
        filepath=str(path), export_format="GLB", export_yup=True, export_apply=True,
        export_animations=False, export_extras=True, export_image_format="JPEG", export_jpeg_quality=91)
    assert "FINISHED" in result
    print("FRONTIER", path.stat().st_size, "bytes", len(groups), "meshes")


if __name__ == "__main__":
    export()
