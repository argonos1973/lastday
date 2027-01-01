"""Export one packed heritage scene: blender -b sources/heritage/caserio.blend -P export_heritage.py.

The collections are the rendering batches. Empty cubes are solid or aperture
markers; their bounds, not the extent of the eaves, define the playable plan.
Only join in the export session, never in the editable source.
"""
from pathlib import Path

import bpy
from mathutils import Matrix


ROOT = Path(__file__).resolve().parents[2]
DEST = ROOT / "assets/models/environment/heritage"


def vector(v):
    return "Vector3(" + ",".join(f"{c:.6g}" for c in v) + ")"


def layout(groups):
    lots = []
    stock = []
    for group in groups:
        markers = [obj for obj in group.all_objects if obj.type == "EMPTY"]
        if not markers:
            continue
        rows = []
        shelves = []
        for obj in sorted(markers, key=lambda m: m["slot"]):
            at, rot, scale = obj.matrix_world.decompose()
            ramp = obj["slot"].startswith("Ramp")
            assert (abs(rot.w) > .999999 or (ramp and abs(rot.y) + abs(rot.z) < 1e-6)) and min(scale) > 0, obj.name
            if "item" in obj:
                # Walk to the aisle, not the centre of a solid cabinet.
                shelves.append(f'["{obj["slot"]}", "{obj["item"]}", '
                               f'{vector((at.x, at.z, -at.y))}, {vector(obj["aisle"])}]')
                continue
            size = scale * (2 * obj.empty_display_size)
            pitch = f', {rot.to_euler().x:.8g}' if ramp else ""
            rows.append(f'["{obj["slot"]}", {vector((at.x, at.z, -at.y))}, '
                        f'{vector((size.x, size.z, size.y))}{pitch}]')
        assert len({m["slot"] for m in markers}) == len(markers)
        lots.append('"' + group.name + '": [\n' + ",\n".join(rows) + "\n]")
        if shelves:
            stock.append('"' + group.name + '": [\n' + ",\n".join(shelves) + "\n]")
    return lots, stock


def export_batches(groups, output, cutouts=False):
    """One mesh per named collection. Never export survey references or physics."""
    batches = []
    for group in groups:
        parts = [obj for obj in group.all_objects if obj.type == "MESH"]
        assert parts and all(obj.parent is None for obj in parts), group.name
        bpy.ops.object.select_all(action="DESELECT")
        for obj in parts:
            obj.hide_set(False)
            obj.select_set(True)
        active = parts[0]
        bpy.context.view_layer.objects.active = active
        if len(parts) > 1:
            bpy.ops.object.join()
        active.data.transform(active.matrix_world)
        active.matrix_world = Matrix.Identity(4)
        active.name = group.name
        active.data.name = group.name + "Mesh"
        if "attribution" in group:
            active["attribution"] = group["attribution"]
        batches.append(active)
    bpy.ops.object.select_all(action="DESELECT")
    assert {obj.name for obj in batches} == {g.name for g in groups}
    for obj in batches:
        obj.select_set(True)
    result = bpy.ops.export_scene.gltf(
        filepath=str(output), use_selection=True, export_format="GLB", export_yup=True,
        export_extras=True, export_apply=True, export_animations=False,
        # Keep the photographed foliage cutouts in the base colour alpha.
        export_image_format="AUTO" if cutouts else "JPEG", export_jpeg_quality=90)
    assert "FINISHED" in result


def export():
    scene = bpy.context.scene
    key = Path(bpy.data.filepath).stem
    output = DEST / f"{key}.glb"
    groups = [g for g in scene.collection.children if g.all_objects]
    lots, stock = layout(groups)
    if key == "caserio":
        assert len(lots) == 12 and all(lot.count('"Window') == 6 for lot in lots)
    assert not any(obj.type == "MESH" for obj in scene.collection.objects)
    export_batches(groups, output, cutouts=key in ("sotobosque", "prado", "huerta", "construccion"))
    if lots:
        plan = '[gd_resource type="Resource" format=3]\n\n[resource]\n'
        plan += 'metadata/lots = {\n' + ",\n".join(lots) + "\n}\n"
        if stock:
            plan += 'metadata/stock = {\n' + ",\n".join(stock) + "\n}\n"
        (DEST / f"{key}_layout.tres").write_text(plan)
    print("HERITAGE", key, output.stat().st_size, "bytes", len(groups), "meshes", len(lots), "plans")


if __name__ == "__main__":
    export()
