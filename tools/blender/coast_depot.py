"""Weathered island supply depot; unchanged footprint and open north entrance."""
import random

import bpy
from mathutils import Vector

from coast_station_harbor import Builder, make_pbr_tex_mat, make_solid_mat, optimise_meshes


class DepotBuilder(Builder):
    def _load_prop_template(self, rel_path, tex_size=512):
        cached = str(rel_path) in self._prop_cache
        meshes, size = super()._load_prop_template(rel_path, tex_size)
        if not cached:
            optimise_meshes(meshes, 1800)
        return meshes, size

    def __init__(self, root, collection):
        self.root, self.col, self.base_y = root, collection, 0.0
        self._prop_cache = {}
        concrete = root / "assets/external/textures/concrete_floor_02/concrete_floor_02_diff_4k.jpg"
        self.mats = {
            "concrete": make_pbr_tex_mat("DepotConcrete", concrete, (.85, .84, .78), .91),
            "plaster": make_pbr_tex_mat("DepotLimewash", root / "assets/textures/city_interior/facade_lime_0.png", (.82, .84, .76), .92),
            "olive": make_pbr_tex_mat("DepotOlivePaint", concrete, (.36, .44, .31), .87, size=512),
            "wood": make_pbr_tex_mat("DepotTimber", root / "assets/external/textures/wood_floor_deck/wood_floor_deck_diff_4k.jpg", (.65, .58, .43), .84, size=512),
            "rust": make_pbr_tex_mat("DepotRust", root / "assets/external/textures/rusty_metal_03/rusty_metal_03_diff_4k.jpg", (.65, .61, .49), .78, .35, size=512),
            "steel": make_solid_mat("DepotSteel", (.075, .095, .083), .58, .65),
            "roof": make_solid_mat("DepotRoofEnamel", (.19, .235, .205), .72, .35),
            "cream": make_solid_mat("DepotStencil", (.79, .76, .62), .88, 0),
            "amber": make_solid_mat("DepotLampGlass", (.65, .48, .22), .4, .1),
        }


def build(root, collection):
    before = set(collection.objects)
    b = DepotBuilder(root, collection)
    # Thin slab and broad open entrance keep the original ground approach.
    b.box("Shell", "Slab", (0, -.10, 0), (7.6, .24, 5.4), "concrete", 2.0, .025)
    b.box("Shell", "Apron", (0, -.04, -3.12), (6.6, .12, 1.0), "concrete", 2.0, .015)
    b.box("Shell", "Back", (0, 1.5, 2.55), (7.4, 3, .18), "plaster", 2.4)
    for side in (-1, 1):
        b.box("Shell", "Side", (side*3.6, 1.5, 0), (.18, 3, 5.1), "plaster", 2.4)
        b.box("Shell", "FrontPier", (side*2.95, 1.5, -2.55), (1.5, 3, .18), "plaster", 2.4)
        b.box("Detail", "LowerWall", (side*3.495, .53, 0), (.022, 1, 5.0), "olive", 1.2)
        b.box("Detail", "OuterLowerWall", (side*3.705, .53, 0), (.022, 1, 5.05), "olive", 1.2)
        b.box("Detail", "FrontPaint", (side*2.95, .53, -2.66), (1.48, 1, .02), "olive", 1.2)
        # Fixed opened sliding leaves, with visible rails and sheet ribs.
        b.box("Detail", "OpenDoor", (side*3.02, 1.37, -2.76), (1.28, 2.64, .06), "olive", 1.0, .015)
        for x in (-.48, -.24, 0, .24, .48):
            b.box("Detail", "DoorRib", (side*3.02+x, 1.37, -2.805), (.035, 2.52, .025), "steel")
        b.box("Detail", "DoorHandle", (side*2.54, 1.35, -2.88), (.035, .30, .075), "rust", .45)
        for z in (-2.5, 2.5):
            b.box("Detail", "CornerAngle", (side*3.72, 1.55, z), (.09, 3.12, .12), "rust", .8)
    b.box("Detail", "BackPaint", (0, .53, 2.445), (7.15, 1.0, .02), "olive", 1.2)
    b.box("Detail", "DoorRail", (0, 2.85, -2.88), (7.5, .08, .08), "steel")

    # A shallow pitched roof: simple collision, corrugation only in the render mesh.
    b.box("Shell", "Roof", (0, 3.02, 0), (7.9, .10, 5.8), "roof")
    for side in (-1, 1):
        for i in range(25):
            x = side*(.08+i*.158)
            y = 3.34-abs(x)*.055
            b.box("Detail", "CorrugatedRoof", (x, y, 0), (.17, .035, 6.1), "roof")
            b.box("Detail", "RoofSeam", (x, y+.027, 0), (.027, .045, 6.1), "roof")
        b.box("Detail", "Gutter", (side*4.03, 3.10, 0), (.10, .11, 6.2), "rust", 1.1)
        b.cyl("Detail", "Downpipe", (side*3.83, .15, 2.7), (side*3.83, 3.14, 2.7), .045, "rust", 10)
    b.box("Detail", "Ridge", (0, 3.37, 0), (.18, .07, 6.2), "roof")
    for x in (-2.8, 0, 2.8):
        b.box("Detail", "CeilingBeam", (x, 2.96, 0), (.10, .14, 5.5), "wood", .6)
    b.box("Detail", "EntryCanopy", (0, 2.83, -3.14), (4.75, .08, 1.1), "roof")
    for x in (-2.22, 2.22):
        b.cyl("Detail", "CanopyBrace", (x, 2.32, -2.63), (x, 2.80, -3.65), .026, "steel")
    b.box("Detail", "Sign", (0, 2.55, -2.70), (3.65, .44, .06), "olive", 1.0, .018)
    b.text3d("ALMACÉN 03", (0, 2.55, -2.745), .29, "cream", 180)
    b.text3d("SUMINISTROS", (0, 2.29, -2.69), .13, "cream", 180)

    # Reuse the project's CC0 scanned props; templates are reduced and grounded
    # by Builder. Keep the central aisle clear and the actual pickups separate.
    ph = "tools/blender/sources/polyhaven_coast/"
    shelves = ph+"steel_frame_shelves_01/steel_frame_shelves_01_1k.gltf"
    meshes, size = b._load_prop_template(shelves)
    shelf_scale = min(2.65 / size.x, 2.15 / size.z)
    print("DEPOT_SHELF", tuple(size), "scale", shelf_scale)
    for x in (-2.7, -.9, .9, 2.7):
        b.place_prop(shelves, (x, .025, 1.92), scale=shelf_scale, role="Interior")
        for y in (.14,.65,1.16,1.66,2.15):
            b.box("Solid","ShelfBoard",(x,y-.015,1.92),(1.08,.03,.49),None)
        for sx in (-.54,.54):
            for z in (1.68,2.16):
                b.box("Solid","ShelfUpright",(x+sx,1.08,z),(.025,2.15,.025),None)
    crate = ph+"old_military_crate/old_military_crate_1k.gltf"
    _, crate_size = b._load_prop_template(crate)
    crate_scale = min(1.0/crate_size.x,.65/crate_size.y,.5/crate_size.z)
    for p, yaw, scale in [((-2.92,.025,-.8),12,crate_scale), ((2.94,.025,.15),-8,crate_scale),
                          ((2.94,.025+crate_size.z*crate_scale,.15),4,crate_scale*.85)]:
        b.place_prop(crate,p,yaw_deg=yaw,scale=scale,role="Interior")
    ammo = ph+"ammo_box/ammo_box_1k.gltf"
    _, ammo_size = b._load_prop_template(ammo)
    ammo_scale = min(.45/ammo_size.x,.35/ammo_size.y,.25/ammo_size.z)
    b.place_prop(ammo,(-2.94,.025+crate_size.z*crate_scale,-.8),yaw_deg=10,scale=ammo_scale,role="Interior")
    b.place_prop(ph+"industrial_wall_lamp/industrial_wall_lamp_1k.gltf",
                 (0,2.77,2.33),yaw_deg=180,scale=.8,role="Interior")
    # A work surface and wall hooks make the tool corner legible.
    b.box("Detail", "BenchTop", (2.95, .78, -1.48), (.85, .07, 1.42), "wood", .65, .018)
    b.box("Solid", "BenchTop", (2.95, .78, -1.48), (.85, .07, 1.42), None)
    for z in (-2.05, -.92):
        b.box("Detail", "BenchLeg", (3.05, .40, z), (.06, .76, .06), "steel")
    for z in (-1.95, -1.55, -1.15):
        b.cyl("Detail", "ToolHook", (3.48,1.6,z), (3.34,1.6,z), .018,"steel",8)
    # Small worn patches / floor joints, kept clear of loot positions.
    rng = random.Random(603)
    for i in range(14):
        x, z = rng.uniform(-3.3,3.3), rng.uniform(-2.3,2.3)
        b.box("Detail","FloorWear",(x,.025,z),(rng.uniform(.08,.22),.002,rng.uniform(.15,.4)),"olive")
    for x in (-1.2,1.2):
        b.box("Detail","SlabJoint",(x,.024,0),(.008,.002,5.1),"steel")
    for z in (-2.3,.0,2.3):
        b.box("Detail","SlabJoint",(0,.024,z),(7.1,.002,.008),"steel")

    for prefixes, name in [(("Shell_",),"Deposito-col"), (("Detail_","Interior_"),"DepositoAcabados"),
                            (("Solid_",),"DepositoMuebles-colonly")]:
        objects = [o for o in collection.objects if o not in before and o.type=="MESH" and o.name.startswith(prefixes)]
        bpy.ops.object.select_all(action="DESELECT")
        for o in objects: o.select_set(True)
        bpy.context.view_layer.objects.active = objects[0]
        bpy.ops.object.join()
        result = bpy.context.object
        result.name = name
        result.location += Vector((276,-16,4.2))
        result["batched"] = True
        result["keep_materials"] = True
        if name.endswith("-colonly"):
            result["col_only"] = True
            result.hide_render = True
