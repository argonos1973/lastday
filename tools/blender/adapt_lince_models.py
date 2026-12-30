"""Fit the CC BY 4.0 Sketchfab originals to the vehicle rigs.

Run from create_lince_fleet.py with Blender 4.2. Keep source UVs, split
normals and material maps; only rigid transforms are animated in Godot.
"""
import json
from pathlib import Path

import bmesh
import bpy
import numpy as np
from bpy_extras.mesh_utils import mesh_linked_triangles
from mathutils import Matrix, Vector

ROOT = Path(__file__).resolve().parents[2]
SOURCES = {
    "apache": "ah-64djp_with_agm-114k_hellfire.glb",
    "humvee": "ukrainian_modified_humvee.glb",
    "jeep": "jeep_willy_-_wyend.glb",
}


def import_parts(path):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(path), merge_vertices=True)
    graph = bpy.context.evaluated_depsgraph_get()
    parts = {}
    for obj in list(bpy.context.scene.objects):
        # Bake the displayed bind pose, including the Humvee's FBX armature.
        # The importer also creates a bone gizmo; it is not part of the car.
        if obj.type != "MESH" or not obj.data.materials:
            continue
        mesh = bpy.data.meshes.new_from_object(obj.evaluated_get(graph), depsgraph=graph)
        mesh.transform(obj.matrix_world)
        while len(mesh.uv_layers) > 1:
            mesh.uv_layers.remove(mesh.uv_layers[-1])
        part = bpy.data.objects.new("Fitted_" + obj.name, mesh)
        bpy.context.scene.collection.objects.link(part)
        if obj.name.startswith("Object_"):
            key = int(obj.name.removeprefix("Object_"))
        elif obj.name.startswith("Wyend_"):
            key = obj.name
        else:
            assert obj.name.startswith("hmmwvkfor_wheel.")
            cx, cy, _ = bounds(v.co for v in mesh.vertices)
            key = ("Front" if cy < 0 else "Rear") + ("Left" if cx > 0 else "Right")
        assert key not in parts
        parts[key] = part
    return parts


def bounds(points):
    return Vector((min(axis) + max(axis)) / 2 for axis in zip(*points))


def detach(obj, low, high):
    """Take whole connected pieces, never slice across a panel or its UVs.

    The boxes are in the source's Z-up frame, before unit conversion.
    """
    mesh = obj.data
    mesh.calc_loop_triangles()
    selected = set()
    for group in mesh_linked_triangles(mesh):
        indices = {i for tri in group for i in tri.vertices}
        if all(all(lo <= v <= hi for lo, v, hi in zip(low, mesh.vertices[i].co, high)) for i in indices):
            selected.update(indices)
    assert 0 < len(selected) < len(mesh.vertices), obj.name
    part = bpy.data.objects.new("Control", mesh.copy())
    bpy.context.scene.collection.objects.link(part)
    for dst in (part, obj):
        bm = bmesh.new()
        bm.from_mesh(dst.data)
        discard = [v for v in bm.verts if (v.index in selected) != (dst == part)]
        bmesh.ops.delete(bm, geom=discard, context="VERTS")
        bm.to_mesh(dst.data)
        bm.free()
    return part


def join(name, parts):
    bpy.ops.object.select_all(action="DESELECT")
    for obj in parts:
        obj.select_set(True)
    obj = parts[0]
    bpy.context.view_layer.objects.active = obj
    if len(parts) > 1:
        bpy.ops.object.join()
    obj.name = name
    obj.data.name = name + "Mesh"
    return obj


def local(point):
    """Game coordinates (+Y up, -Z forward) to Blender space."""
    x, y, z = point
    return Vector((x, -z, y))


def marker(name, position, parent=None, tilt=0):
    obj = bpy.data.objects.new(name, None)
    bpy.context.scene.collection.objects.link(obj)
    obj.parent = parent
    obj.location = local(position)
    obj.rotation_euler.x = tilt
    return obj


def hinge(part, name, pivot):
    obj = join(name, [part])
    obj.location = local(pivot)
    obj.data.transform(Matrix.Translation(-obj.location))
    return obj


def unmark_humvee():
    """Retouch only the export's paint maps. Keep UVs and glass surface IDs."""
    def pixels(index):
        image = bpy.data.images[f"Image_{index}"]
        rgba = np.empty(len(image.pixels), dtype=np.float32)
        image.pixels.foreach_get(rgba)
        return rgba.reshape(image.size[1], image.size[0], 4)[::-1]

    def pack(index, rgba):
        image = bpy.data.images[f"Image_{index}"]
        image.pixels.foreach_set(rgba[::-1].ravel())
        image.pack()

    # The number plates are separate faces. Clone the bare enamel alongside.
    plate = pixels(0)
    plate[266:511, 233:284] = plate[266:511, 181:232]
    pack(0, plate)
    # Continue the panel camouflage over the two flags and both door badges.
    donor = pixels(9)
    for index, left, right, bands in [(4, 122, 160, [(102, 132), (167, 197)]),
                                     (9, 50, 104, [(714, 776), (876, 938)])]:
        paint = pixels(index)
        for (top, bottom), start in zip(bands, (53, 368)):
            h, w = bottom-top, right-left
            y, x = np.mgrid[:h, :w]
            mix = np.clip(np.minimum.reduce((x, w-1-x, y, h-1-y))/5, 0, 1)[..., None]
            area = paint[top:bottom, left:right, :3]
            area += mix*(donor[162:162+h, start:start+w, :3]-area)
        pack(index, paint)
    # Only the roof reflector uses the donor's placard atlas. Keep its lens
    # and gauge detail, replacing the surrounding signs on both PBR maps.
    for index in (6, 7):
        source = pixels(index)
        clean = pixels(8) if index == 6 else np.broadcast_to(source[245, 320], source.shape).copy()
        clean[47:182, 110:355] = source[47:182, 110:355]
        pack(index, clean)


def humvee(parts):
    unmark_humvee()
    steering = detach(parts[18], (.49, -.44, .85), (.79, -.28, 1.10))
    # Positive source X is the driver's side. The four tyres are centred on
    # the suspension probes, not on the off-centre FBX steering knuckles.
    fit = Matrix.Diagonal((-1.296, -1.264, 1.313, 1))
    fit.translation = Vector((.054, .089, .0777))
    rig = [marker("SearchlightMount", Vector((.950, 3.049, -.856)) / 1.4, tilt=-.088)]
    for axle, z in (("Front", -1.622), ("Rear", 1.59)):
        for side, x in (("Left", -.965), ("Right", .965)):
            key = axle + side
            wheel = parts.pop(key)
            center = bounds(v.co for v in wheel.data.vertices)
            scale = .455 / max(abs(v.co.z - center.z) for v in wheel.data.vertices)
            wheel.data.transform(Matrix.Diagonal((-1.296, -scale, scale, 1)) @ Matrix.Translation(-center))
            wheel.location = local((x, .455, z))
            rig.append(join(key, [wheel]))
    for obj in [steering, *parts.values()]:
        obj.data.transform(fit)
    wheel = hinge(steering, "Steering", (-.774, 1.357, -.546))
    # Rotate about the raked steering column, not the vehicle's Z axis.
    wheel.rotation_euler.x = -.465
    wheel.data.transform(Matrix.Rotation(.465, 4, "X"))
    rig += [wheel, marker("DriverSeat", (-.75, 1.015, -.218))]
    # The open hatch, its lid and the pintle turn as one ring around the
    # gunner. Elevate the gun at bore height so local -Z is its line of fire.
    axis, breech = Vector((.0265, 2.21, .615)), Vector((.0265, 2.604, .208))
    ring = hinge(join("TurretRing", [parts.pop(key) for key in (28, 29, 30)]), "TurretRing", axis)
    gun = hinge(join("CannonMount", [parts.pop(25), parts.pop(26)]), "CannonMount", breech)
    gun.parent = ring
    gun.location = local(breech - axis)
    rig += [ring, gun, marker("Muzzle", (0, 0, -1.24), gun),
            marker("GunGrip", (-.0145, -.134, .262), gun), marker("GunStock", (-.0145, -.072, .40), gun)]
    return rig


def jeep(parts):
    # The eight FBX chunks split even the tyres across different objects.
    # Weld coincident vertices (UVs remain per corner) before separating.
    source = join("Wyend", list(parts.values()))
    bm = bmesh.new()
    bm.from_mesh(source.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=.000006)
    bm.to_mesh(source.data)
    bm.free()
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.separate(type="LOOSE")
    bpy.ops.object.mode_set(mode="OBJECT")
    groups = {}
    for part in bpy.context.selected_objects:
        lo, hi = Vector(part.bound_box[0]), Vector(part.bound_box[6])
        x, y, z = (lo + hi) * .5
        if abs(x) > .53 and lo.z < .2 and hi.z < .76 and hi.y - lo.y < .76:
            key = ("Front" if y < 0 else "Rear") + ("Left" if x > 0 else "Right")
        elif .12 < lo.x < .13 and .50 < hi.x < .51 and hi.z > 1.25:
            key = "Steering"
        elif hi.z < .71 or (hi.x < .37 and lo.x > -.37 and lo.y > -1.30 and hi.y < -.52):
            key = "Chassis"
        else:
            key = "Body"
        groups.setdefault(key, []).append(part)
    # Retain the silhouette and cabin detail. The source spends hundreds
    # of thousands of triangles on leaf springs and the hidden engine.
    fit = Matrix.Diagonal((-1, -1, 1, 1))
    fit.translation = Vector((-.00029, -.09961, 0))
    parts.clear()
    rig = []
    for name, objects in groups.items():
        obj = join(name, objects)
        obj.data.transform(fit)
        if name in ("Body", "Chassis"):
            parts[name] = obj
            ratio = .24 if name == "Body" else .052
        elif name == "Steering":
            # Shorten the reach into the lap without moving the seat.
            obj.data.transform(Matrix.Translation(Vector((0, .095, .02))))
            hinge(obj, name, (-.31623, 1.12846, -.023))
            obj.rotation_euler.x = -.6664
            obj.data.transform(Matrix.Rotation(.6664, 4, "X"))
            ratio = .31
            rig.append(obj)
        else:
            assert len(objects) == 2, (name, len(objects))  # tyre and rim, never the spare
            pivot = (-.6263 if name.endswith("Left") else .6263, .37525,
                     -1.03321 if name.startswith("Front") else 1.03321)
            hinge(obj, name, pivot)
            ratio = .20
            rig.append(obj)
        modifier = obj.modifiers.new("Road LOD", "DECIMATE")
        modifier.ratio = ratio
        modifier.use_collapse_triangulate = True
        bpy.ops.object.modifier_apply(modifier=modifier.name)
    assert len(rig) == 5
    # The source has an empty windscreen frame. Keep the two panes clear.
    glass = bpy.data.materials.new("WillysGlass")
    glass.use_nodes = True
    shader = next(node for node in glass.node_tree.nodes if node.type == "BSDF_PRINCIPLED")
    shader.inputs["Base Color"].default_value = (.24, .41, .45, 1)
    shader.inputs["Roughness"].default_value = .16
    shader.inputs["Alpha"].default_value = .21
    glass.surface_render_method = "BLENDED"
    mesh = bpy.data.meshes.new("Windscreen")
    mesh.from_pydata([local((x, y, z)) for x in [-.567, .567] for y, z in [(1.263, -.16), (1.597, -.044)]],
                     [], [(0, 1, 3, 2)])
    mesh.materials.append(glass)
    parts["Glass"] = bpy.data.objects.new("Glass", mesh)
    bpy.context.scene.collection.objects.link(parts["Glass"])
    return rig + [marker("DriverSeat", (-.316, .792, .26)), marker("FrontSeat", (.445, .792, .26)),
                  marker("Bench", (0, .965, 1.354))]


def apache(parts):
    main = join("RotorAssembly", [parts.pop(9), parts.pop(10)])
    tail = parts.pop(11)
    stick = parts.pop(14)
    front = detach(parts[13], (-.07, -3.26, -.48), (.07, -3.05, .02))
    lift = detach(parts[13], (.275, -1.69, -.10), (.41, -1.0, .21))
    pedals = [detach(parts[13], (a, -2.22, -.17), (b, -1.88, .14))
              for a, b in ((.09, .34), (-.34, -.09))]
    gun = detach(parts[20], (-.30, -3.8, -1.52), (.30, -1.98, -1.0))
    # The source has a compressed tail strut and a free-hanging rear wheel.
    # Extend the fork only; pitching the whole model also tilts the rotor.
    drop = 2.09676 - 1.93738
    for vertex in parts[17].data.vertices:
        if vertex.co.y > 9.35 and vertex.co.z < -1.59:
            vertex.co.z -= drop
    for vertex in parts[21].data.vertices:
        if vertex.co.y > 8.9 and vertex.co.z < -1.26:
            vertex.co.z -= drop * min(1, (-1.26 - vertex.co.z) / .4)
    fit = Matrix.Diagonal((-1, -1, 1, 1))
    fit.translation = Vector((-.002, .02528, 2.09676))
    for obj in [main, tail, stick, front, lift, *pedals, gun, *parts.values()]:
        obj.data.transform(fit)
    rig = [
        hinge(main, "MainRotor", (0, 4.02254, 0)),
        hinge(tail, "TailRotor", (-.694, 3.11778, 9.19804)),
        marker("PilotSeat", (0, 2.28, -1.26)),
        marker("FrontSeat", (0, 1.88, -2.83)),
        marker("DisplayMount", (0, 2.655, -1.755), tilt=-.29),
        hinge(pedals[0], "PedalLeft", (-.19, 2.074, -2.09)),
        hinge(pedals[1], "PedalRight", (.19, 2.074, -2.09)),
    ]
    # Unlike the transport, the front cyclic is shorter than the pilot's.
    for obj, name, pivot, grip, contact in [
        (stick, "Cyclic", (0, 1.975, -1.693), "StickGrip", (0, 2.558, -1.45)),
        (front, "CopilotCyclic", (0, 1.64, -3.262), "CopilotGrip", (0, 1.98, -3.15)),
        (lift, "Collective", (-.342, 2.02, -1.135), "LiftGrip", (-.342, 2.235, -1.631)),
    ]:
        rig.append(hinge(obj, name, pivot))
        rig.append(marker(grip, Vector(contact) - Vector(pivot), obj))
    # Remove the baked elevation so local -Z is the actual bore line.
    rig.append(hinge(gun, "CannonMount", (0, .811, -2.365)))
    gun.data.transform(Matrix.Rotation(-.0735, 4, "X"))
    rig.append(marker("Muzzle", (0, 0, -1.404), gun))
    return rig


def adapt(name, unit, target):
    path = ROOT / SOURCES[name]
    parts = import_parts(path)
    rig = {"apache": apache, "humvee": humvee, "jeep": jeep}[name](parts)
    frame = join("Airframe", list(parts.values()))
    if name == "jeep":
        frame.data.validate()
        frame.data.update()
    with path.open("rb") as stream:
        header = stream.read(20)
        source = json.loads(stream.read(int.from_bytes(header[12:16], "little")))
    for key, value in source["asset"]["extras"].items():
        frame[key] = value
    frame["changes"] = "Game scale, static bind pose, animated parts, seats and cockpit rig"
    if name == "jeep":
        frame["changes"] += ", mesh simplification and windscreen glazing"
    elif name == "humvee":
        frame["changes"] += ", unmarked paint and roof searchlight mount"
    for obj in [frame, *rig]:
        obj.select_set(True)
        obj.location *= unit
        if obj.type == "MESH":
            obj.data.transform(Matrix.Scale(unit, 4))
    bpy.context.view_layer.update()
    bpy.ops.export_scene.gltf(filepath=str(target), use_selection=True, export_format="GLB",
                              export_skins=False, export_animations=False, export_extras=True)
    print("LINCE", target, target.stat().st_size, "bytes",
          sum(len(o.data.polygons) for o in [frame, *rig] if o.type == "MESH"), "triangles")
