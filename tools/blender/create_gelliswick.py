"""Export the fixed Salinas ship and its matching walkable layout.

blender -b --factory-startup -P tools/blender/create_gelliswick.py
Edit sources/gelliswick.blend. Desk equipment, bedding, machinery, the galley,
sockets and both rod racks are fitted in the file, not generated at export time.
"""
from pathlib import Path

import bpy
from mathutils import Matrix


HERE = Path(__file__).resolve().parent
SOURCE = HERE / "sources/gelliswick.blend"
OUT = HERE.parents[1] / "assets/models/props"
Y_UP = Matrix(((1, 0, 0), (0, 0, 1), (0, -1, 0)))


def values(coords):
    return ", ".join(str(round(v, 4) or 0.0) for v in coords)


def layout(scene):
    boxes = {"floors": [], "solids": []}
    for obj in sorted(scene.collection.children["Physics"].objects, key=lambda o: o.name):
        assert obj.type == "EMPTY" and obj.parent is None
        assert obj.empty_display_type == "CUBE" and not any(obj.rotation_euler)
        size = [abs(v) * 2 * obj.empty_display_size for v in Y_UP @ obj.scale]
        origin = [c - s * .5 for c, s in zip(Y_UP @ obj.location, size)]
        boxes[obj["layout"]].append("AABB(" + values(origin + size) + ")")
    assert len(boxes["floors"]) >= 28 and boxes["solids"]
    data = '[gd_resource type="Resource" format=3]\n\n[resource]\n'
    for key, rows in boxes.items():
        data += "metadata/" + key + " = Array[AABB]([\n" + ",\n".join(rows) + "\n])\n"
    racks = [Y_UP @ scene.objects["RodRack" + side].location for side in ("Port", "Starboard")]
    data += "metadata/rod_racks = PackedVector3Array(" + ", ".join(map(values, racks)) + ")\n"
    return data + "metadata/galley = Vector3(" + values(Y_UP @ scene.objects["GalleyPan"].location) + ")\n"


def batch(collection):
    # Keep the objects individually editable. Join only in this export session,
    # one visibility group per compartment and one per removable rod.
    parts = list(collection.objects)
    bpy.ops.object.select_all(action="DESELECT")
    for obj in parts:
        assert obj.type == "MESH" and obj.parent is None
        obj.hide_set(False)
        obj.select_set(True)
    active = parts[0]
    bpy.context.view_layer.objects.active = active
    if len(parts) > 1:
        bpy.ops.object.join()
    active.data.transform(active.matrix_world)
    active.matrix_world = Matrix.Identity(4)
    active.name = collection["batch"]
    active.data.name = active.name + "Mesh"
    active["attribution"] = collection["attribution"]


def export():
    bpy.ops.wm.open_mainfile(filepath=str(SOURCE), load_ui=False)
    scene = bpy.context.scene
    walk = layout(scene)
    for collection in scene.collection.children:
        if "batch" in collection:
            batch(collection)
    objects = [obj for obj in scene.objects if "layout" not in obj]
    required = {"SvitzerGelliswick", "GelliswickRefit", "EngineRoom", "CrewCabins",
                "Wheelhouse", "SounderFace", "Helm", "Radar", "PanelLights", "HouseLights",
                "RunningLights", "RodPort", "RodStarboard", "BoardingPort", "BoardingStarboard",
                "Galley", "GalleyHeat", "GalleyPan"}
    assert required <= {obj.name for obj in objects}
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.hide_set(False)
        obj.select_set(True)
    target = OUT / "gelliswick.glb"
    result = bpy.ops.export_scene.gltf(
        filepath=str(target), export_format="GLB", use_selection=True, export_yup=True,
        export_apply=True, export_animations=False, export_extras=True,
        export_image_format="JPEG", export_jpeg_quality=93)
    assert "FINISHED" in result
    (OUT / "gelliswick_deck.tres").write_text(walk)
    print("GELLISWICK", target.stat().st_size, "bytes", len(objects), "nodes")


if __name__ == "__main__":
    export()
