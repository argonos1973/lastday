"""Export the fixed Las Tejeras scene. No placement or geometry is generated.

blender -b tools/blender/sources/las_tejeras.blend -P tools/blender/export_tejeras.py
Each lot is an unscaled empty. Wire cubes and sockets in lot space describe
the walkable scene on both peers, including the alternative ruined state.
"""
import json
from pathlib import Path

import bpy
from mathutils import Matrix


DEST = Path(__file__).resolve().parents[2] / "assets/models/environment/village"
Y_UP = Matrix(((1, 0, 0), (0, 0, 1), (0, -1, 0)))


def vector(values):
    return "Vector3(" + ", ".join(str(round(v, 5) or 0) for v in values) + ")"


def record(site):
    assert site.parent is None and all(abs(s - 1) < .0001 for s in site.scale)
    assert abs(site.rotation_euler.x) + abs(site.rotation_euler.y) < .0001
    fields = {
        "at": vector(Y_UP @ site.location),
        "yaw": str(round(site.rotation_euler.z, 7)),
        "strength": str(site["strength"]),
    }
    groups = {"solid": [], "debris": [], "bed": [], "lamp": []}
    for socket in site.children:
        key = socket.get("socket")
        if not key:
            continue
        p = vector(Y_UP @ socket.location)
        if key in ("solid", "debris"):
            size = vector(map(abs, Y_UP @ socket.scale))
            axes = Y_UP @ socket.rotation_euler.to_matrix() @ Y_UP.transposed()
            # Blender lists the first rotation first; Godot multiplies Y * X * Z.
            angles = vector(axes.to_euler("ZXY"))
            groups[key].append(f"[{p}, {size}, {angles}]")
        elif key in groups:
            groups[key].append(p)
        elif key == "room":
            size = list(map(abs, Y_UP @ socket.scale))
            origin = [a - b / 2 for a, b in zip(Y_UP @ socket.location, size)]
            fields[key] = "AABB(" + ", ".join(str(round(v, 4)) for v in origin + size) + ")"
        else:
            assert key not in fields
            fields[key] = p
    if site["strength"]:
        assert groups["debris"] and "room" in fields and "supply" in fields
        for suffix in ("House", "Ruin"):
            assert bpy.data.objects[site.name + suffix].parent == site
    for key, items in groups.items():
        fields[key] = "[\n" + ",\n".join(items) + "\n]" if items else "[]"
    return json.dumps(site.name) + ": {\n" + ",\n".join(
        json.dumps(key) + ": " + data for key, data in fields.items()) + "\n}"


def export():
    sites = sorted((o for o in bpy.context.scene.objects if "strength" in o), key=lambda o: o.name)
    assert len(sites) == 6 and any(o.name == "Plaza" for o in sites)
    records = ",\n".join(map(record, sites))
    bpy.ops.object.select_all(action="DESELECT")
    for site in sites:
        for obj in [site, *site.children_recursive]:
            if "socket" not in obj:
                obj.hide_set(False)
                obj.select_set(True)
    target = DEST / "las_tejeras.glb"
    result = bpy.ops.export_scene.gltf(
        filepath=str(target), export_format="GLB", use_selection=True, export_yup=True,
        export_animations=False, export_extras=True, export_apply=True, export_image_format="JPEG", export_jpeg_quality=89)
    assert "FINISHED" in result
    (DEST / "las_tejeras_layout.tres").write_text(
        '[gd_resource type="Resource" format=3]\n\n[resource]\nmetadata/lots = {\n' + records + '\n}\n')
    print("LAS TEJERAS", target.stat().st_size, "bytes", [s.name for s in sites])


if __name__ == "__main__":
    export()
