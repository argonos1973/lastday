"""Build the north island house, its server collision and the shared hand pump."""
import math
import sys
from pathlib import Path

import bpy
import bmesh
import numpy as np
from mathutils import Matrix, Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
from coast_station_harbor import Builder, make_pbr_tex_mat, make_solid_mat

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "assets/models/environment/east_coast"
HOUSE_SCALE = 1.25


def export(name, objects):
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.select_set(True)
    bpy.ops.export_scene.gltf(filepath=str(OUT / (name + ".glb")), use_selection=True,
                              export_animations=False, export_yup=True)


def open_front_door(solid):
    """Swing the authored door out of the doorway, retaining its atlas UVs."""
    panel = [v for v in solid.data.vertices
             if -2.062 < v.co.x < -1.059 and 3.012 < -v.co.y < 3.088
             and .488 < v.co.z < 2.618]
    if len(panel) < 8:
        raise RuntimeError("North house front door no longer matches the source mesh")
    hinge = Vector((-2.061, -3.05, .489))
    turn = Matrix.Rotation(math.radians(-105), 3, "Z")
    for vertex in panel:
        vertex.co = hinge + turn @ (vertex.co - hinge)
    solid.data.update()
    # The source uses closed display recesses behind both door panels.
    # Keep the jambs and sills at the facades, opening their backs to the room.
    bm = bmesh.new()
    bm.from_mesh(solid.data)
    for left, right, lo, hi, cut, front in [
            (-2.16, -.96, 1.04, 3.31, 2.92, True),
            (.80, 2.00, -3.25, -.98, -2.86, False)]:
        def in_recess(vertex):
            p = vertex.co
            return left <= p.x <= right and .40 <= p.z <= 2.64 and lo <= -p.y <= hi
        faces = [f for f in bm.faces if all(in_recess(v) for v in f.verts)]
        geom = set(faces)
        for face in faces:
            geom.update(face.edges)
            geom.update(face.verts)
        bmesh.ops.bisect_plane(bm, geom=list(geom), dist=.00001,
                              plane_co=(0, -cut, 0), plane_no=(0, 1, 0))
        remove = [f for f in bm.faces if all(in_recess(v) and
                  (-v.co.y <= cut+.0001 if front else -v.co.y >= cut-.0001) for v in f.verts)]
        bmesh.ops.delete(bm, geom=remove, context="FACES")
    bm.to_mesh(solid.data)
    bm.free()
    # The log walls are thin sheets. Their inner faces must remain visible.
    for material in solid.data.materials:
        material.use_backface_culling = False


def entry_walkway():
    """A continuous plank approach bridges the porch lip and the door sill."""
    material = make_pbr_tex_mat(
        "NorthHouseEntryWood",
        ROOT / "assets/external/textures/wood_floor_deck/wood_floor_deck_diff_4k.jpg",
        (.48, .37, .26), .9, size=512)
    objects = []
    for label, front_z, front_y, back_z, back_y, left, right in [
            ("Ramp", 6.4, -.2, 4.7, .40, -2.26, -.86),
            ("Porch", 4.7, .40, 3.5, .40, -2.26, -.86),
            ("Sill", 3.5, .40, 2.7, .49, -2.26, -.86),
            ("Floor", 2.86, .49, -2.85, .49, -2.98, 2.82)]:
        # Godot coordinates are converted to Blender x,-z,y.
        points = [(x, -z, y) for x in [left, right]
                  for z, y0 in [(front_z, front_y), (back_z, back_y)]
                  for y in [y0-.07, y0]]
        mesh = bpy.data.meshes.new("Entry"+label)
        mesh.from_pydata(points, [], [(1, 5, 7, 3), (0, 2, 6, 4), (0, 4, 5, 1),
                                      (2, 3, 7, 6), (0, 1, 3, 2), (4, 6, 7, 5)])
        mesh.materials.append(material)
        uv = mesh.uv_layers.new(name="UVMap")
        for face in mesh.polygons:
            for loop in face.loop_indices:
                vertex = mesh.vertices[mesh.loops[loop].vertex_index].co
                uv.data[loop].uv = (vertex.x*.7, vertex.y*.7)
        obj = bpy.data.objects.new("NorthEntry"+label, mesh)
        bpy.context.scene.collection.objects.link(obj)
        objects.append(obj)
    return objects


def build_house():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(ROOT / "assets_src/western_town_house_1.glb"))
    house = []
    for obj in list(bpy.context.scene.objects):
        if obj.type != "MESH" or "Ground" in obj.name:
            continue
        transform = obj.matrix_world.copy()
        obj.parent = None
        obj.matrix_world = Matrix.Identity(4)
        obj.data.transform(transform)
        house.append(obj)
    for i, image in enumerate(list(bpy.data.images)):
        if not image.packed_file:
            continue
        image.name = f"atlas_{i}"
        w, h = image.size
        if max(w, h) > 1024:
            factor = 1024 / max(w, h)
            image.scale(round(w * factor), round(h * factor))
            image.pack()
    solid = next(o for o in house if "Alpha" not in o.name)
    open_front_door(solid)
    walkway = entry_walkway()
    house.extend(walkway)
    growth = Matrix.Scale(HOUSE_SCALE, 4)
    for obj in house:
        obj.data.transform(growth)
    export("north_house", house)
    # Exclude the diorama ground and alpha cards (grass), not the porch.
    solid.name = "WesternHouse-colonly"
    solid.data.materials.clear()
    for obj in walkway:
        obj.name += "-colonly"
        obj.data.materials.clear()
    export("north_house_physics", [solid, *walkway])


def build_pump():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    b = Builder.__new__(Builder)
    b.col = bpy.context.scene.collection
    b.base_y = 0
    concrete = ROOT / "assets/external/textures/concrete_floor_02/concrete_floor_02_diff_4k.jpg"
    rust = ROOT / "assets/external/textures/rusty_metal_03/rusty_metal_03_diff_4k.jpg"
    b.mats = {
        "concrete": make_pbr_tex_mat("WellCastConcrete", concrete, (.58, .63, .62), .94, size=512),
        "lid": make_solid_mat("WellGalvanizedLid", (.19, .25, .25), .55, .64),
        "iron": make_solid_mat("WellExposedIron", (.055, .067, .066), .56, .75),
        "paint": make_pbr_tex_mat("WellBlueEnamel", rust, (1, 1, 1), .57, .48, size=512),
    }
    # Keep the scanned pitting in the paint; expose iron on its darkest flecks.
    image = next(n.image for n in b.mats["paint"].node_tree.nodes if n.type == "TEX_IMAGE")
    pixels = np.empty(len(image.pixels), dtype=np.float32)
    image.pixels.foreach_get(pixels)
    rgb = pixels.reshape((-1, 4))[:, :3]
    grain = rgb.mean(axis=1, keepdims=True)
    chips = np.clip((grain - np.quantile(grain, .09)) * 60, 0, 1)
    rgb[:] = rgb * (1 - chips) + np.array([.035, .17, .235]) * (.55 + grain * 2) * chips
    image.pixels.foreach_set(pixels)
    image.pack()

    def column(label, bottom, top, radius, material, sides=32):
        return b.cyl("Pump", label, (0, bottom, 0), (0, top, 0), radius, material, sides)

    column("Footing", -.28, .065, 1.03, "concrete", 48)
    column("WellRing", .055, .69, .68, "concrete", 48)
    column("Rim", .665, .715, .695, "iron", 48)
    column("Lid", .715, .738, .68, "lid", 48)
    for x in [-.32, .32]:
        b.box("Pump", "LidFold", (x, .746, 0), (.015, .014, 1.17), "iron")
    column("FootFlange", .738, .78, .138, "iron")
    column("CastFoot", .78, .87, .103, "paint")
    column("Riser", .86, 1.48, .073, "paint")
    column("BarrelBand", 1.34, 1.38, .09, "iron")
    column("Barrel", 1.38, 1.69, .092, "paint")
    column("Bonnet", 1.68, 1.735, .105, "paint")
    column("Piston", 1.73, 1.85, .026, "iron")
    for i in range(4):
        x, z = .105 * math.sin(i*math.pi/2), .105 * math.cos(i*math.pi/2)
        b.cyl("Pump", "AnchorNut", (x, .779, z), (x, .799, z), .018, "iron", 6)
    for label, points, radius, mat in [
        ("Spout", [(0, 1.48, 0), (0, 1.50, .16), (0, 1.47, .23), (0, 1.405, .25)], .042, "paint"),
        ("Rocker", [(0, 1.83, 0), (.095, 1.88, 0), (.16, 1.76, 0), (.21, 1.56, 0),
                    (.32, 1.28, 0), (.39, 1.17, 0)], .024, "paint"),
        ("Bracket", [(0, 1.65, 0), (.14, 1.76, 0)], .028, "iron"),
        ("Grip", [(.32, 1.28, 0), (.40, 1.155, 0)], .032, "iron"),
        ("Pivot", [(.14, 1.76, -.043), (.14, 1.76, .043)], .042, "iron"),
    ]:
        for a, end in zip(points, points[1:]):
            b.cyl("Pump", label, a, end, radius, mat, 16)
    objects = list(bpy.context.scene.objects)
    for obj in objects:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    bpy.ops.object.join()
    pump = bpy.context.object
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    pump.name = "IslandHandPump"
    export("hand_pump", [pump])


if __name__ == "__main__":
    build_house()
    if "--house-only" not in sys.argv:
        build_pump()
