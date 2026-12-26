"""Two-storey + walkable-roof coastal police station, real PBR interior furniture,
imported Poly Haven CC0 harbor piers, and full-map eastern beach/shelf mesh.
Run via create_coast_district.py inside Blender --background --factory-startup."""
import math
import random
import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector

import coast_islands as islands


FH = 3.8  # floor-to-floor height (ground 0.0, floor 2 at 3.8, roof at 7.6)
HX = 7.0  # half-width (14 m wide: x in [-7, +7])
HZ = 5.0  # half-depth (10 m deep: Godot z in [-5, +5])


def _v(p):
    """Godot local (x, y_up, z_south) -> Blender (x, y_north=-z, z_up=y)."""
    return (float(p[0]), -float(p[2]), float(p[1]))

def optimise_meshes(meshes, budget=6000):
    """Reduce scanned props before instancing; retain UVs and material boundaries."""
    triangles = sum(sum(len(p.vertices)-2 for p in me.polygons) for me in meshes)
    if triangles <= budget:
        return
    ratio = budget / triangles
    for me in meshes:
        obj = bpy.data.objects.new("OptimiseSource", me.copy())
        bpy.context.collection.objects.link(obj)
        bpy.context.view_layer.objects.active = obj
        modifier = obj.modifiers.new("Game mesh budget", "DECIMATE")
        modifier.ratio = ratio
        bpy.ops.object.modifier_apply(modifier=modifier.name)
        # Modifier application can replace the object's mesh datablock.
        reduced = obj.data
        bm = bmesh.new()
        bm.from_mesh(reduced)
        bm.to_mesh(me)
        bm.free()
        bpy.data.objects.remove(obj, do_unlink=True)


def make_pbr_tex_mat(name, path, tint=(1.0, 1.0, 1.0), rough=0.88, metallic=0.0, size=1024):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    m.diffuse_color = (*tint, 1.0)
    nodes = m.node_tree.nodes
    links = m.node_tree.links
    bsdf = next(n for n in nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metallic
    im = bpy.data.images.load(str(path), check_existing=True).copy()
    im.name = "tex_" + name
    im.scale(size, size)
    px = np.empty(size * size * 4, dtype=np.float32)
    im.pixels.foreach_get(px)
    rgb = px.reshape((size, size, 4))
    rgb[:, :, :3] = np.clip(rgb[:, :, :3] * np.asarray(tint, dtype=np.float32), 0.0, 1.0)
    im.pixels.foreach_set(rgb.ravel())
    im.pack()
    tex = nodes.new("ShaderNodeTexImage")
    tex.image = im
    links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    return m


def make_solid_mat(name, rgb, rough=0.65, metallic=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    m.diffuse_color = (*rgb, 1.0)
    bsdf = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (*rgb, 1.0)
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metallic
    return m


def _apply_box_uv(obj, scale_m=2.6):
    me = obj.data
    uv = me.uv_layers.active or me.uv_layers.new(name="UVMap")
    for poly in me.polygons:
        ax = max(range(3), key=lambda a: abs(poly.normal[a]))
        for li in poly.loop_indices:
            co = me.vertices[me.loops[li].vertex_index].co + obj.location
            if ax == 2:
                u, w = co.x, -co.y
            elif ax == 1:
                u, w = co.x, co.z
            else:
                u, w = -co.y, co.z
            uv.data[li].uv = (u / scale_m, w / scale_m)


class Builder:
    def __init__(self, root, collection, base_y=0.0):
        self.root = root
        self.col = collection
        self.base_y = base_y
        self._prop_cache = {}
        self.mats = {
            "brick": make_pbr_tex_mat("StationBrick", root / "assets/external/textures/red_brick_03/red_brick_03_diff_4k.jpg", (0.86, 0.78, 0.72), 0.90),
            "plaster": make_pbr_tex_mat("StationPlaster", root / "assets/textures/city_interior/facade_lime_0.png", (1.04, 1.00, 0.94), 0.91),
            "concrete": make_pbr_tex_mat("StationConcrete", root / "assets/external/textures/concrete_floor_02/concrete_floor_02_diff_4k.jpg", (0.72, 0.72, 0.70), 0.90),
            "floor": make_pbr_tex_mat("StationFloor", root / "assets/textures/city_interior/floor_ruin.png", (0.92, 0.88, 0.82), 0.84),
            "ceiling": make_pbr_tex_mat("StationCeiling", root / "assets/textures/city_interior/ceiling_ruin.png", (0.94, 0.94, 0.90), 0.92),
            "wall_in_0": make_pbr_tex_mat("StationWallIn0", root / "assets/textures/city_interior/wallpaper_ruin_3.png", (1.20, 0.90, 0.64), 0.90),
            "wall_in_1": make_pbr_tex_mat("StationWallIn1", root / "assets/textures/city_interior/wallpaper_ruin_0.png", (0.92, 0.94, 0.90), 0.90),
            "wood": make_pbr_tex_mat("StationOak", root / "assets/external/textures/wood_floor_deck/wood_floor_deck_diff_4k.jpg", (0.62, 0.46, 0.31), 0.78),
            "rust": make_pbr_tex_mat("StationRust", root / "assets/external/textures/rusty_metal_03/rusty_metal_03_diff_4k.jpg", (0.76, 0.74, 0.72), 0.72, 0.35),
            "steel": make_solid_mat("StationSteel", (0.14, 0.16, 0.18), 0.46, 0.72),
            "enamel": make_solid_mat("StationOxideEnamel", (0.115, 0.047, 0.029), 0.54, 0.18),
            "cream": make_solid_mat("PoliceCream", (0.86, 0.84, 0.76), 0.62, 0.0),
            "brass": make_solid_mat("PoliceBrass", (0.68, 0.52, 0.22), 0.36, 0.82),
            "amber": make_solid_mat("StationAmber", (0.62, 0.31, 0.075), 0.30, 0.10),
        }

    def gpos(self, p):
        return (p[0], p[1] + self.base_y, p[2])

    def box(self, role, name, p, s, mat_key, uv_scale=2.6, bevel=0.0):
        gp = self.gpos(p)
        bpy.ops.mesh.primitive_cube_add(size=1.0, location=_v(gp))
        o = bpy.context.object
        for c in list(o.users_collection):
            c.objects.unlink(o)
        self.col.objects.link(o)
        o.name = f"{role}_{name}"
        o.scale = (s[0], s[2], s[1])
        bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
        if bevel > 0.0:
            bv = o.modifiers.new("Bevel", "BEVEL")
            bv.width = bevel
            bv.segments = 2
            bpy.context.view_layer.objects.active = o
            bpy.ops.object.modifier_apply(modifier=bv.name)
        if mat_key:
            o.data.materials.append(self.mats[mat_key])
            _apply_box_uv(o, uv_scale)
        return o

    def cyl(self, role, name, a, b, radius, mat_key, sides=12):
        va = Vector(_v(self.gpos(a)))
        vb = Vector(_v(self.gpos(b)))
        delta = vb - va
        bpy.ops.mesh.primitive_cylinder_add(vertices=sides, radius=radius, depth=delta.length, location=(va + vb) * 0.5)
        o = bpy.context.object
        for c in list(o.users_collection):
            c.objects.unlink(o)
        self.col.objects.link(o)
        o.name = f"{role}_{name}"
        o.rotation_euler = delta.to_track_quat("Z", "Y").to_euler()
        bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
        if mat_key:
            o.data.materials.append(self.mats[mat_key])
        for poly in o.data.polygons:
            poly.use_smooth = len(poly.vertices) == 4
        return o

    def text3d(self, body, p, size, mat_key, yaw_deg=0.0):
        gp = self.gpos(p)
        cu = bpy.data.curves.new(body, "FONT")
        cu.body = body
        cu.align_x = "CENTER"
        cu.align_y = "CENTER"
        cu.size = size
        cu.extrude = 0.016
        o = bpy.data.objects.new("Detail_Text", cu)
        self.col.objects.link(o)
        o.location = _v(gp)
        # Face Godot +Z (Blender -Y) when yaw_deg == 0
        o.rotation_euler = (math.pi * 0.5, 0.0, math.radians(yaw_deg))
        cu.materials.append(self.mats[mat_key])
        bpy.ops.object.select_all(action="DESELECT")
        o.select_set(True)
        bpy.context.view_layer.objects.active = o
        bpy.ops.object.convert(target="MESH")
        bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
        return o

    def stair_ramp(self, idx, x0, x1, y0, z0, y1, z1):
        """Thin sloped slab (40 cm thick) so lower flight keeps full headroom."""
        t = 0.36
        pts = [
            self.gpos((x0, y0, z0)), self.gpos((x1, y0, z0)),
            self.gpos((x0, y1, z1)), self.gpos((x1, y1, z1)),
            self.gpos((x0, y0 - t, z0)), self.gpos((x1, y0 - t, z0)),
            self.gpos((x0, y1 - t, z1)), self.gpos((x1, y1 - t, z1)),
        ]
        me = bpy.data.meshes.new(f"StairRamp_{idx}")
        me.from_pydata([_v(p) for p in pts], [], [
            (0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1),
            (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)
        ])
        bm = bmesh.new()
        bm.from_mesh(me)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bm.to_mesh(me)
        bm.free()
        me.update()
        o = bpy.data.objects.new(f"StairRamp_{idx}-colonly", me)
        self.col.objects.link(o)
        o["batched"] = True
        return o

    def wall_x(self, name, y0, height, z, x_min, x_max, openings, ext_mat, in_mat=None, thick=0.28):
        """Wall parallel to X at given Z; openings = [(cx, w, sill, head), ...]."""
        spans = sorted((cx - w * 0.5, cx + w * 0.5, sill, head) for cx, w, sill, head in openings)
        cur = x_min
        for l, r, sill, head in spans:
            if l > cur + 0.01:
                self.box("Shell", name + "Pier", ((cur + l) * 0.5, y0 + height * 0.5, z), (l - cur, height, thick), ext_mat)
                if in_mat:
                    iz = z - (thick * 0.5 + 0.012) * (1 if z > 0 else -1)
                    self.box("Detail", name + "In", ((cur + l) * 0.5, y0 + height * 0.5, iz), (l - cur - 0.04, height - 0.22, 0.015), in_mat, 3.0)
            if sill > 0.02:
                self.box("Shell", name + "SillW", ((l + r) * 0.5, y0 + sill * 0.5, z), (r - l, sill, thick), "plaster")
            if head < height - 0.02:
                self.box("Shell", name + "HeadW", ((l + r) * 0.5, y0 + (head + height) * 0.5, z), (r - l, height - head, thick), "plaster")
            # Frame + window trim
            for jx in (l + 0.035, r - 0.035):
                self.box("Detail", name + "Jamb", (jx, y0 + (sill + head) * 0.5, z), (0.08, head - sill, thick + 0.08), "enamel", 1.5)
            self.box("Detail", name + "LintelTrim", ((l + r) * 0.5, y0 + head + 0.05, z), (r - l + 0.22, 0.11, thick + 0.12), "concrete", 2.0)
            if sill > 0.25:
                self.box("Detail", name + "StoneSill", ((l + r) * 0.5, y0 + sill - 0.03, z), (r - l + 0.24, 0.09, thick + 0.18), "concrete", 2.0)
                self.box("Detail", name + "Transom", ((l + r) * 0.5, y0 + head - 0.38, z), (r - l - 0.08, 0.06, 0.09), "enamel")
                self.box("Detail", name + "MullionV", ((l + r) * 0.5, y0 + (sill + head) * 0.5, z), (0.055, head - sill - 0.08, 0.07), "enamel")
            cur = r
        if cur < x_max - 0.01:
            self.box("Shell", name + "PierEnd", ((cur + x_max) * 0.5, y0 + height * 0.5, z), (x_max - cur, height, thick), ext_mat)
            if in_mat:
                iz = z - (thick * 0.5 + 0.012) * (1 if z > 0 else -1)
                self.box("Detail", name + "InEnd", ((cur + x_max) * 0.5, y0 + height * 0.5, iz), (x_max - cur - 0.04, height - 0.22, 0.015), in_mat, 3.0)

    def wall_z(self, name, y0, height, x, z_min, z_max, openings, ext_mat, in_mat=None, thick=0.28):
        """Wall parallel to Z at given X; openings = [(cz, w, sill, head), ...]."""
        spans = sorted((cz - w * 0.5, cz + w * 0.5, sill, head) for cz, w, sill, head in openings)
        cur = z_min
        for l, r, sill, head in spans:
            if l > cur + 0.01:
                self.box("Shell", name + "Pier", (x, y0 + height * 0.5, (cur + l) * 0.5), (thick, height, l - cur), ext_mat)
                if in_mat:
                    ix = x - (thick * 0.5 + 0.012) * (1 if x > 0 else -1)
                    self.box("Detail", name + "In", (ix, y0 + height * 0.5, (cur + l) * 0.5), (0.015, height - 0.22, l - cur - 0.04), in_mat, 3.0)
            if sill > 0.02:
                self.box("Shell", name + "SillW", (x, y0 + sill * 0.5, (l + r) * 0.5), (thick, sill, r - l), "plaster")
            if head < height - 0.02:
                self.box("Shell", name + "HeadW", (x, y0 + (head + height) * 0.5, (l + r) * 0.5), (thick, height - head, r - l), "plaster")
            for jz in (l + 0.035, r - 0.035):
                self.box("Detail", name + "Jamb", (x, y0 + (sill + head) * 0.5, jz), (thick + 0.08, head - sill, 0.08), "enamel", 1.5)
            self.box("Detail", name + "LintelTrim", (x, y0 + head + 0.05, (l + r) * 0.5), (thick + 0.12, 0.11, r - l + 0.22), "concrete", 2.0)
            if sill > 0.25:
                self.box("Detail", name + "StoneSill", (x, y0 + sill - 0.03, (l + r) * 0.5), (thick + 0.18, 0.09, r - l + 0.24), "concrete", 2.0)
                self.box("Detail", name + "MullionV", (x, y0 + (sill + head) * 0.5, (l + r) * 0.5), (0.07, head - sill - 0.08, 0.055), "enamel")
                self.box("Detail", name + "Transom", (x, y0 + head - 0.38, (l + r) * 0.5), (0.09, 0.06, r - l - 0.08), "enamel")
            cur = r
        if cur < z_max - 0.01:
            self.box("Shell", name + "PierEnd", (x, y0 + height * 0.5, (cur + z_max) * 0.5), (thick, height, z_max - cur), ext_mat)
            if in_mat:
                ix = x - (thick * 0.5 + 0.012) * (1 if x > 0 else -1)
                self.box("Detail", name + "InEnd", (ix, y0 + height * 0.5, (cur + z_max) * 0.5), (0.015, height - 0.22, z_max - cur - 0.04), in_mat, 3.0)

    def _load_prop_template(self, rel_path, tex_size=512):
        key = str(rel_path)
        if key in self._prop_cache:
            return self._prop_cache[key]
        before = set(bpy.data.objects)
        before_imgs = set(bpy.data.images)
        bpy.ops.import_scene.gltf(filepath=str(self.root / rel_path))
        imported = [o for o in set(bpy.data.objects) - before]
        new_imgs = set(bpy.data.images) - before_imgs
        for im in new_imgs:
            if im.size[0] > tex_size or im.size[1] > tex_size:
                im.scale(min(im.size[0], tex_size), min(im.size[1], tex_size))
            im.pack()
        meshes = []
        all_pts = []
        for o in imported:
            if o.type == "MESH":
                me = o.data.copy()
                me.transform(o.matrix_world)
                meshes.append(me)
                all_pts.extend(v.co.copy() for v in me.vertices)
        for o in imported:
            bpy.data.objects.remove(o, do_unlink=True)
        optimise_meshes(meshes, 4500)
        mn = Vector((min(p.x for p in all_pts), min(p.y for p in all_pts), min(p.z for p in all_pts)))
        mx = Vector((max(p.x for p in all_pts), max(p.y for p in all_pts), max(p.z for p in all_pts)))
        pivot = Vector(((mn.x + mx.x) * 0.5, (mn.y + mx.y) * 0.5, mn.z))
        for me in meshes:
            me.transform(Matrix.Translation(-pivot))
            me.update()
        size = mx - mn
        self._prop_cache[key] = (meshes, size)
        return meshes, size

    def place_prop(self, rel_path, p, yaw_deg=0.0, scale=1.0, role="Interior", collide=False, col_pad=(0.0, 0.0)):
        meshes, size = self._load_prop_template(rel_path)
        gp = self.gpos(p)
        # yaw_deg in Godot around +Y corresponds to +yaw_deg around Blender Z when front is -Y
        rot = Matrix.Rotation(math.radians(yaw_deg), 4, "Z")
        xform = Matrix.Translation(Vector(_v(gp))) @ rot @ Matrix.Scale(scale, 4)
        for idx, src_me in enumerate(meshes):
            me = src_me.copy()
            me.transform(xform)
            me.update()
            ob = bpy.data.objects.new(f"{role}_Prop_{idx}", me)
            self.col.objects.link(ob)
        if collide:
            sx = size.x * scale + col_pad[0]
            sz = size.y * scale + col_pad[1]
            sy = size.z * scale
            if abs(yaw_deg % 180) > 45:
                sx, sz = sz, sx
            self.box("Solid", "FurnitureCol", (p[0], p[1] + sy * 0.5, p[2]), (sx, sy, sz), None)
        return size * scale


def build_station(root, collection, base_y=0.0):
    b = Builder(root, collection, base_y=base_y)

    # 1. Foundation, entry porch & steps (front faces Godot +Z, door x in [-1.1, +1.1])
    b.box("Shell", "Foundation", (0.0, -0.04, 0.0), (14.5, 0.38, 10.5), "concrete")
    b.box("Shell", "GroundSlab", (0.0, 0.08, 0.0), (13.7, 0.14, 9.7), "floor", 2.4)
    b.box("Shell", "PorchDeck", (0.0, 0.07, 5.75), (4.8, 0.16, 1.55), "concrete")
    b.box("Shell", "PorchStep", (0.0, -0.02, 6.65), (3.8, 0.14, 0.55), "concrete")

    # 2. Floor 2 slab (y_top = 3.94) and Roof slab (y_top = 7.74) with west stairwell cut-out
    # West stairwell spans x in [-6.86, -4.15], z in [-3.15, +3.15].
    # South landing z in [+3.15, +4.86], North landing z in [-4.86, -3.15].
    for level, slab_y, is_roof in [(1, FH + 0.05, False), (2, 2 * FH + 0.05, True)]:
        mat_top = "concrete" if is_roof else "floor"
        # East main floor plate: x in [-4.15, +6.86] (width 11.01), full z [-4.86, +4.86]
        b.box("Shell", f"SlabMain_{level}", (1.355, slab_y, 0.0), (11.01, 0.18, 9.72), mat_top, 2.4)
        # South & North stair landings in west bay: x in [-6.86, -4.15] (width 2.71)
        b.box("Shell", f"LandingS_{level}", (-5.505, slab_y, 4.005), (2.71, 0.18, 1.71), mat_top, 2.4)
        b.box("Shell", f"LandingN_{level}", (-5.505, slab_y, -4.005), (2.71, 0.18, 1.71), mat_top, 2.4)
        if not is_roof:
            b.box("Detail", f"Ceiling_{level}", (1.355, slab_y - 0.10, 0.0), (10.9, 0.02, 9.5), "ceiling", 3.0)
        else:
            # Roof hatch penthouse over west stairwell so rain doesn't pour straight in,
            # open on its east side (x = -4.15, z in [+2.9, +4.7]) with 2.45 m headroom!
            # Wait: flight 1 arrives at north landing (-4.90, z=-3.15) at y=7.74!
            # So penthouse opens onto the roof at the NORTH-EAST & EAST side, or covers
            # only a rain hood while keeping full clearance over both flights!
            pass

    # 3. Exterior walls — Level 0 (y=0.14..3.94) & Level 1 (y=3.94..7.74)
    # Warm limewash and brick stay visible between the deep window reveals.
    b.wall_x("Front0", 0.14, FH, 4.86, -HX, HX,
             [(-4.2, 1.9, 0.95, 2.85), (0.0, 2.2, 0.01, 2.65), (3.8, 2.4, 0.95, 2.85)],
             "brick", "wall_in_0")
    b.wall_x("Rear0", 0.14, FH, -4.86, -HX, HX,
             [(-2.2, 1.8, 1.05, 2.80), (3.6, 1.8, 1.05, 2.80)],
             "brick", "wall_in_0")
    b.wall_z("West0", 0.14, FH, -6.86, -HZ, HZ,
             [(-1.6, 1.4, 1.25, 2.85), (2.0, 1.4, 1.25, 2.85)],
             "plaster", "wall_in_0")
    b.wall_z("East0", 0.14, FH, 6.86, -HZ, HZ,
             [(-2.4, 1.7, 1.05, 2.80), (2.4, 1.7, 1.05, 2.80)],
             "plaster", "wall_in_0")

    # Upper floor (y=3.94..7.74): airy command deck with large coastal windows
    b.wall_x("Front1", 0.14 + FH, FH, 4.86, -HX, HX,
             [(-4.2, 1.9, 0.90, 2.80), (0.0, 2.2, 0.90, 2.80), (3.8, 2.4, 0.90, 2.80)],
             "plaster", "wall_in_1")
    b.wall_x("Rear1", 0.14 + FH, FH, -4.86, -HX, HX,
             [(-2.2, 1.9, 0.95, 2.80), (3.6, 1.9, 0.95, 2.80)],
             "plaster", "wall_in_1")
    b.wall_z("West1", 0.14 + FH, FH, -6.86, -HZ, HZ,
             [(0.0, 1.8, 1.15, 2.85)],
             "plaster", "wall_in_1")
    b.wall_z("East1", 0.14 + FH, FH, 6.86, -HZ, HZ,
             [(-2.4, 1.8, 0.95, 2.80), (2.4, 1.8, 0.95, 2.80)],
             "plaster", "wall_in_1")

    # 4. Walkable staircases (2 flights, switchback in west bay, 1.24 m wide each)
    # Flight 0 (Ground -> Floor 2): west outer lane x in [-6.76, -5.52] (center -6.14),
    # climbs from south z=+3.15 (y=0.15) to north z=-3.15 (y=3.95). Slope = 3.8 / 6.3 = 31 deg.
    # Flight 1 (Floor 2 -> Roof): inner lane x in [-5.46, -4.22] (center -4.84),
    # climbs from south z=+3.15 (y=3.95) to north z=-3.15 (y=7.75).
    # Notice both flights climb in the SAME direction (-Z), separated side-by-side in X!
    # Why is side-by-side in X so great?
    # - Zero headroom conflict! Flight 1 is at x=-4.84 while Flight 0 is at x=-6.14!
    # - From Floor 1 lobby, walk to (-6.14, +3.85), climb straight north to (-6.14, -3.85) on Floor 2!
    # - On Floor 2, walk down the main hall or loop to south landing (-4.84, +3.85), climb straight north to (-4.84, -3.85) on the Roof!
    # - And around the stairwell opening on Floor 2 and Roof, guardrails protect the open edge!
    for fl, (lx0, lx1, y_start, y_end) in enumerate([
        (-6.74, -5.54, 0.15, 0.15 + FH),
        (-5.44, -4.22, 0.15 + FH, 0.15 + 2 * FH),
    ]):
        xc = (lx0 + lx1) * 0.5
        w = lx1 - lx0
        steps = 19
        z0, z1 = 3.15, -3.15
        for s in range(steps):
            t1 = (s + 1) / steps
            yt = y_start + t1 * (y_end - y_start)
            zt = z0 + (s + 0.5) / steps * (z1 - z0)
            b.box("Detail", f"Tread_{fl}_{s}", (xc, yt - 0.04, zt), (w - 0.02, 0.07, 0.36), "wood", 1.6, bevel=0.008)
            b.box("Detail", f"Riser_{fl}_{s}", (xc, yt - 0.14, zt + 0.15), (w - 0.06, 0.16, 0.04), "concrete", 1.8)
        # Stringer beams on both sides of the flight
        for sx in (lx0 + 0.03, lx1 - 0.03):
            b.cyl("Detail", f"Stringer_{fl}", (sx, y_start - 0.08, z0), (sx, y_end - 0.08, z1), 0.055, "steel", 8)
            b.cyl("Detail", f"Handrail_{fl}", (sx, y_start + 0.88, z0), (sx, y_end + 0.88, z1), 0.032, "wood", 10)
            for p_i in range(6):
                pt = p_i / 5.0
                pz = z0 + pt * (z1 - z0)
                py = y_start + pt * (y_end - y_start)
                b.cyl("Detail", f"Post_{fl}_{p_i}", (sx, py, pz), (sx, py + 0.88, pz), 0.022, "steel", 8)
        b.stair_ramp(fl, lx0, lx1, y_start, z0, y_end, z1)

    # Center divider balustrade between Flight 0 and Flight 1 on Floor 2, and east edge guardrails
    # On Floor 2 (y=3.95): Flight 0 well is open at x in [-6.74, -5.54], z in [-3.15, +3.15].
    # Guardrail between x=-5.50 along z in [-3.15, +3.15], and at south end of Flight 0 well (z=+3.15, x in [-6.74, -5.54])?
    # Wait: at Floor 2 south landing, x in [-6.74, -5.54] is ABOVE Flight 0's start (y=0.15 -> 3.95 headroom = 3.8 m!), so south landing is solid at y=3.95. A guardrail across x in [-6.74, -5.54] at z=+3.12 on Floor 2 prevents walking off the south landing into Flight 0's well!
    b.box("Shell", "WellGuardF2_Mid", (-5.50, 3.95 + 0.52, 0.0), (0.08, 1.04, 6.30), "steel")
    b.box("Shell", "WellGuardF2_South", (-6.14, 3.95 + 0.52, 3.12), (1.24, 1.04, 0.08), "steel")
    # On Roof (y=7.75): stairwell opening spans x in [-6.86, -4.15], z in [-3.15, +3.15].
    # Flight 1 arrives at north landing (x=-4.84, z=-3.15).
    # Guardrails around the roof stairwell opening:
    # - East side of well: x = -4.12, z in [-3.15, +3.15]
    # - South side of well: z = +3.15, x in [-6.82, -4.12]
    # - North side of Flight 0 half: z = -3.15, x in [-6.82, -5.48] (leaving Flight 1 exit [-5.48, -4.12] completely open!)
    b.box("Shell", "RoofWellEast", (-4.12, 7.75 + 0.55, 0.0), (0.10, 1.10, 6.36), "steel")
    b.box("Shell", "RoofWellSouth", (-5.47, 7.75 + 0.55, 3.15), (2.74, 1.10, 0.10), "steel")
    b.box("Shell", "RoofWellNorthW", (-6.15, 7.75 + 0.55, -3.15), (1.36, 1.10, 0.10), "steel")

    # 5. Roof parapets, walkable lookout deck, shelter penthouse canopy & radio tower
    for px in (-6.88, 6.88):
        b.box("Shell", "RoofParapetZ", (px, 7.75 + 0.52, 0.0), (0.24, 1.04, 10.0), "plaster")
        b.box("Detail", "ParapetCapZ", (px, 7.75 + 1.07, 0.0), (0.34, 0.09, 10.12), "concrete", 2.0)
    for pz in (-4.88, 4.88):
        b.box("Shell", "RoofParapetX", (0.0, 7.75 + 0.52, pz), (14.0, 1.04, 0.24), "plaster")
        b.box("Detail", "ParapetCapX", (0.0, 7.75 + 1.07, pz), (14.12, 0.09, 0.34), "concrete", 2.0)

    # Stairhead weather hood on the roof (covers stairwell from rain while leaving south-east / east exit 2.5 m tall)
    # Columns + sloped concrete roof at y = 10.35 over x in [-6.9, -3.9], z in [-4.95, +3.35]
    b.box("Shell", "StairHoodRoof", (-5.40, 10.32, -0.80), (3.15, 0.18, 8.45), "concrete")
    b.box("Detail", "StairHoodFascia", (-5.40, 10.42, -0.80), (3.28, 0.10, 8.58), "enamel")
    # Hood west wall & south wall (north/east open onto the roof deck at x=-3.9, z in [-4.8, -1.8])
    b.box("Shell", "StairHoodWest", (-6.86, 9.05, -0.80), (0.22, 2.55, 8.30), "plaster")
    b.box("Shell", "StairHoodNorth", (-5.40, 9.05, -4.86), (3.05, 2.55, 0.22), "plaster")
    b.box("Shell", "StairHoodPostSE", (-3.95, 9.05, 3.25), (0.22, 2.55, 0.22), "concrete")
    b.box("Shell", "StairHoodPostMid", (-3.95, 9.05, -0.80), (0.22, 2.55, 0.22), "concrete")

    # Exterior architectural character: Quoins, stringcourse, portico columns, police signage & beacons
    for level_y in (3.92, 7.72):
        b.box("Detail", "CorniceBandF", (0.0, level_y, 5.05), (14.32, 0.20, 0.18), "concrete", 2.0)
        b.box("Detail", "CorniceBandB", (0.0, level_y, -5.05), (14.32, 0.20, 0.18), "concrete", 2.0)
        b.box("Detail", "CorniceBandW", (-7.05, level_y, 0.0), (0.18, 0.20, 10.28), "concrete", 2.0)
        b.box("Detail", "CorniceBandE", (7.05, level_y, 0.0), (0.18, 0.20, 10.28), "concrete", 2.0)
    # Rusticated corner pilasters
    for side in (-1, 1):
        b.box("Detail", "SidePlinth", (side * 6.99, .46, 0), (.14, .60, 10.02), "brick", 2.0)
        b.box("Detail", "SideCoping", (side * 7.01, .78, 0), (.18, .08, 10.08), "concrete")
        b.box("Detail", "FrontCoping", (side * 4.10, .78, 4.99), (5.78, .08, .18), "concrete")
    for cx in (-6.94, 6.94):
        for cz in (-4.94, 4.94):
            b.box("Detail", "CornerPilaster", (cx, 4.46, cz), (0.34, 8.64, 0.34), "concrete", 2.0)
            b.box("Detail", "CornerCap", (cx, 8.85, cz), (0.42, 0.14, 0.42), "concrete", 2.0)
    # Portico canopy & twin columns framing main entrance (z = +5.0..+6.3)
    b.box("Shell", "PorticoCanopy", (0.0, 3.32, 5.72), (5.0, 0.22, 1.55), "concrete")
    b.box("Detail", "PorticoTrim", (0.0, 3.44, 5.76), (5.16, 0.12, 1.64), "enamel")
    for px in (-2.05, 2.05):
        b.box("Shell", "PorticoCol", (px, 1.72, 6.28), (0.28, 3.10, 0.28), "concrete")
        b.box("Detail", "PorticoBase", (px, 0.26, 6.28), (0.38, 0.24, 0.38), "enamel")
    b.box("Detail", "SignBoardBack", (0.0, 4.42, 5.06), (8.8, 0.72, 0.10), "enamel", bevel=0.015)
    b.box("Detail", "SignBoardBorder", (0.0, 4.42, 5.03), (9.0, 0.82, 0.06), "brass")
    b.text3d("COMISARÍA MARÍTIMA · 07", (0.0, 4.42, 5.12), 0.38, "cream", 0.0)
    b.box("Detail", "BadgePlaque", (-1.58, 2.18, 5.03), (0.46, 0.56, 0.06), "enamel", bevel=0.01)
    b.text3d("07", (-1.58, 2.16, 5.07), 0.24, "brass", 0.0)
    for lx in (-1.45, 1.45):
        b.cyl("Detail", "EntryGlobe", (lx, 2.75, 5.14), (lx, 2.98, 5.14), 0.10, "amber", 12)
        b.cyl("Detail", "GlobeMount", (lx, 2.72, 5.00), (lx, 2.75, 5.14), 0.04, "steel", 8)
    # Downspouts
    for dx in (-6.55, 6.55):
        b.cyl("Detail", "Drainpipe", (dx, 0.1, 5.06), (dx, 7.75, 5.06), 0.055, "rust", 8)

    # Rooftop communications mast + crate/sandbag lookout corner
    mast_x, mast_z = 5.1, -3.2
    b.box("Shell", "MastBase", (mast_x, 7.75 + 0.22, mast_z), (0.95, 0.44, 0.95), "concrete")
    for leg_dx, leg_dz in [(-0.32, -0.32), (0.32, -0.32), (-0.32, 0.32), (0.32, 0.32)]:
        b.cyl("Detail", "MastLeg", (mast_x + leg_dx, 7.95, mast_z + leg_dz), (mast_x + leg_dx * 0.35, 12.6, mast_z + leg_dz * 0.35), 0.035, "rust", 6)
    b.cyl("Detail", "MastWhip", (mast_x, 12.4, mast_z), (mast_x, 14.4, mast_z), 0.022, "steel", 6)
    for gy in (9.2, 10.8, 12.2):
        b.box("Detail", "MastRing", (mast_x, gy, mast_z), (0.58, 0.04, 0.58), "steel")
    for ay, aw in [(12.9, 1.05), (13.5, 0.72)]:
        b.cyl("Detail", "Dipole", (mast_x - aw, ay, mast_z), (mast_x + aw, ay, mast_z), 0.018, "brass", 6)

    # 6. Interior Partitions (leaving wide >1.6 m open doorways for smooth player/bot traversal)
    # Ground floor: Armory / Evidence room on the east-back side:
    # Partition along z = -0.35 from x = +1.4 to x = +6.72 (leaves broad 5.5 m lobby x in [-4.1, +1.4],
    # and an open 1.55 m doorway into the armory at x in [+1.4, +2.95] -> wall from x=+2.95 to +6.72, plus pillar at +0.9..+1.4)
    b.box("Shell", "ArmoryWallE", (4.84, 0.14 + 1.85, -0.35), (3.76, 3.70, 0.20), "plaster")
    b.box("Shell", "ArmoryWallLintel", (2.18, 0.14 + 3.15, -0.35), (1.56, 1.10, 0.20), "plaster")
    b.box("Shell", "ArmoryDivider", (1.28, 0.14 + 1.85, -2.55), (0.20, 3.70, 4.40), "plaster")
    b.box("Detail", "ArmorySign", (2.18, 2.86, -0.22), (1.35, 0.28, 0.04), "enamel")
    b.text3d("ARMERÍA", (2.18, 2.86, -0.19), 0.15, "cream", 0.0)
    # Ground floor Security Grille Bars on Armory upper half (visual character)
    for gx in [3.5, 4.0, 4.5, 5.0, 5.5, 6.0]:
        b.cyl("Detail", "GrilleBar", (gx, 1.45, 1.85), (gx, 2.85, 1.85), 0.016, "steel", 6)
    b.box("Shell", "CounterHalfWall", (4.75, 0.75, 1.85), (3.6, 1.22, 0.24), "brick")
    b.box("Detail", "CounterOakTop", (4.75, 1.39, 1.85), (3.75, 0.08, 0.44), "wood", 1.8, bevel=0.012)

    # Upper floor: Captain's Briefing / Radio Office on east side, open archway at z in [+0.4, +2.1]
    b.box("Shell", "OfficeWallN", (2.15, 3.94 + 1.85, -2.25), (0.20, 3.70, 5.10), "plaster")
    b.box("Shell", "OfficeWallS", (2.15, 3.94 + 1.85, 3.50), (0.20, 3.70, 2.65), "plaster")
    b.box("Shell", "OfficeLintel", (2.15, 3.94 + 3.15, 1.25), (0.20, 1.10, 1.85), "plaster")

    # 7. Real 3D Furniture (imported Poly Haven 1k scans + existing city interior kit)
    PH = "tools/blender/sources/polyhaven_coast/"
    KIT = "assets/models/environment/city/interior_kit/"
    # Ground floor Lobby & Reception (center aisle x in [-2.8, +1.1], z in [-4.0, +4.5] completely clear!)
    b.place_prop(PH + "metal_office_desk/metal_office_desk_1k.gltf", (-2.15, 0.15, 0.55), yaw_deg=0.0, scale=1.02, collide=True)
    b.place_prop(PH + "painted_wooden_chair_01/painted_wooden_chair_01_1k.gltf", (-2.15, 0.15, -0.45), yaw_deg=12.0, scale=1.05, collide=False)
    b.place_prop(PH + "painted_wooden_bench/painted_wooden_bench_1k.gltf", (-2.95, 0.15, 2.50), yaw_deg=180.0, scale=1.18, collide=True)
    b.place_prop(PH + "painted_wooden_bench/painted_wooden_bench_1k.gltf", (4.55, 0.15, 3.85), yaw_deg=180.0, scale=1.18, collide=True)
    b.place_prop(PH + "vintage_wooden_drawer_01/vintage_wooden_drawer_01_1k.gltf", (-1.95, 0.15, -4.15), yaw_deg=0.0, scale=1.05, collide=True)
    b.place_prop(PH + "wall_clock/wall_clock_1k.gltf", (-2.15, 2.55, -4.69), yaw_deg=0.0, scale=1.25, collide=False)
    b.place_prop(PH + "clipboard/clipboard_1k.gltf", (-1.75, 0.95, 0.62), yaw_deg=25.0, scale=1.2, collide=False)
    b.place_prop(PH + "medical_box/medical_box_1k.gltf", (-2.65, 0.95, 0.50), yaw_deg=-15.0, scale=1.0, collide=False)
    b.place_prop(PH + "industrial_wall_lamp/industrial_wall_lamp_1k.gltf", (0.0, 2.95, 4.68), yaw_deg=180.0, scale=1.0, collide=False)

    # Ground floor Armory / Evidence Room (x in [+1.5, +6.6], z in [-4.6, -0.6])
    # Weapon inspection desk at (4.15, 0.15, -2.65): top is at y = 0.15 + 0.80 = 0.95 m
    b.place_prop(PH + "metal_office_desk/metal_office_desk_1k.gltf", (4.15, 0.15, -2.65), yaw_deg=180.0, scale=1.05, collide=True)
    b.place_prop(PH + "steel_frame_shelves_01/steel_frame_shelves_01_1k.gltf", (6.15, 0.15, -2.65), yaw_deg=-90.0, scale=0.095, collide=True)
    b.place_prop(PH + "old_military_crate/old_military_crate_1k.gltf", (2.45, 0.15, -4.10), yaw_deg=8.0, scale=1.05, collide=True)
    b.place_prop(PH + "ammo_box/ammo_box_1k.gltf", (4.88, 0.98, -2.84), yaw_deg=22.0, scale=1.18, collide=False)
    b.place_prop(PH + "ammo_box/ammo_box_1k.gltf", (4.60, 0.98, -2.88), yaw_deg=-10.0, scale=1.18, collide=False)

    # Upper floor (y = 3.95): Briefing room (west-center x in [-3.6, +1.8]) & Captain's office (east x in [+2.4, +6.5])
    b.place_prop(PH + "metal_office_desk/metal_office_desk_1k.gltf", (-1.10, 3.95, 0.25), yaw_deg=0.0, scale=1.05, collide=True)
    b.place_prop(PH + "painted_wooden_chair_01/painted_wooden_chair_01_1k.gltf", (-1.10, 3.95, -0.75), yaw_deg=0.0, scale=1.05, collide=False)
    b.place_prop(PH + "painted_wooden_chair_01/painted_wooden_chair_01_1k.gltf", (-1.65, 3.95, 1.25), yaw_deg=168.0, scale=1.05, collide=False)
    b.place_prop(PH + "painted_wooden_chair_01/painted_wooden_chair_01_1k.gltf", (-0.55, 3.95, 1.25), yaw_deg=-172.0, scale=1.05, collide=False)
    b.place_prop(PH + "vintage_wooden_drawer_01/vintage_wooden_drawer_01_1k.gltf", (-0.85, 3.95, -4.15), yaw_deg=0.0, scale=1.05, collide=True)
    b.place_prop(KIT + "bookshelf.glb", (0.95, 3.95, -4.25), yaw_deg=0.0, scale=1.25, collide=True)
    b.place_prop(KIT + "sofa_old.glb", (-1.45, 3.95, 4.05), yaw_deg=180.0, scale=1.15, collide=True)

    # Captain's Office (east room on Floor 2: x in [+2.4, +6.5], z in [-4.5, +4.5])
    b.place_prop(PH + "metal_office_desk/metal_office_desk_1k.gltf", (4.55, 3.95, -1.85), yaw_deg=0.0, scale=1.05, collide=True)
    b.place_prop(KIT + "armchair.glb", (4.55, 3.95, -3.05), yaw_deg=10.0, scale=1.25, collide=False)
    b.place_prop(PH + "vintage_wooden_drawer_01/vintage_wooden_drawer_01_1k.gltf", (5.95, 3.95, 3.95), yaw_deg=180.0, scale=1.0, collide=True)
    b.place_prop(PH + "old_military_crate/old_military_crate_1k.gltf", (3.35, 3.95, 4.05), yaw_deg=175.0, scale=1.0, collide=True)
    b.place_prop(PH + "clipboard/clipboard_1k.gltf", (4.35, 4.78, -1.80), yaw_deg=-18.0, scale=1.2, collide=False)
    b.place_prop(PH + "stationery_supplies/stationery_supplies_1k.gltf", (4.95, 4.78, -1.92), yaw_deg=35.0, scale=1.15, collide=False)

    # Rooftop lookout supplies (y = 7.75)
    b.place_prop(PH + "old_military_crate/old_military_crate_1k.gltf", (3.25, 7.75, 3.65), yaw_deg=160.0, scale=1.05, collide=True)
    b.place_prop(PH + "ammo_box/ammo_box_1k.gltf", (2.45, 7.75, 3.85), yaw_deg=140.0, scale=1.35, collide=False)

    # Join meshes into clean render + collision batches:
    # - StationShell-col: visible architectural shell + collidable
    # - StationFacing: exterior/interior architectural detail (non-colliding, visible 180 m)
    # - Interior: real furniture visual batch (non-colliding, culled at 48 m)
    # - InteriorSolid-colonly: invisible box colliders for furniture
    # - StairRamp_0-colonly, StairRamp_1-colonly: separate stair surfaces
    def join_prefix(prefixes, out_name, mark_col=False):
        objs = [o for o in collection.objects if o.type == "MESH" and not o.get("batched")
                and any(o.name.startswith(p) for p in prefixes)]
        if not objs:
            return None
        bpy.ops.object.select_all(action="DESELECT")
        for o in objs:
            o.select_set(True)
        bpy.context.view_layer.objects.active = objs[0]
        if len(objs) > 1:
            bpy.ops.object.join()
        out = bpy.context.object
        out.name = out_name
        out["batched"] = True
        if mark_col:
            out["col_only"] = True
        return out

    join_prefix(["Shell_"], "StationShell-col")
    join_prefix(["Detail_"], "StationFacing")
    join_prefix(["Interior_"], "InteriorStation")
    col_only = join_prefix(["Solid_"], "InteriorSolid-colonly", mark_col=True)
    if col_only is not None:
        col_only.hide_render = True


def build_harbor_pier(root, collection, x, y, east=True):
    """Build realistic harbor pier from Poly Haven modular_wooden_pier 1k scanned sections + maritime props.
    Zero procedural timber strips. Preserves exact boarding footprint and deck height."""
    direction = 1.0 if east else -1.0
    label = "MuelleEste" if east else "MuelleOeste"
    ph_dir = root / "tools/blender/sources/polyhaven_coast"

    before = set(bpy.data.objects)
    before_imgs = set(bpy.data.images)
    bpy.ops.import_scene.gltf(filepath=str(ph_dir / "modular_wooden_pier/modular_wooden_pier_1k.gltf"))
    pier_objs = {o.name: o for o in set(bpy.data.objects) - before if o.type == "MESH"}
    optimise_meshes([o.data for o in pier_objs.values()], 12000)
    for im in set(bpy.data.images) - before_imgs:
        if im.size[0] > 1024 or im.size[1] > 1024:
            im.scale(min(im.size[0], 1024), min(im.size[1], 1024))
        im.pack()

    # Extract each scanned section with deck centered at local z=0, y along section
    # Native Poly Haven sections extend along +Y with deck top around z = 2.652.
    # Rotating -90 deg around Z sends native +Y -> +X (eastwards into the sea)!
    rot_to_x = Matrix.Rotation(-math.pi * 0.5 if east else math.pi * 0.5, 4, "Z")

    def section_mesh(src_name, local_u_offset, z_shift=-2.652, scale_xyz=(1.0, 1.0, 1.0)):
        src = pier_objs[src_name]
        me = src.data.copy()
        me.transform(src.matrix_world)
        me.transform(Matrix.Translation((0.0, 0.0, z_shift)))
        me.transform(Matrix.Diagonal((*scale_xyz, 1.0)))
        me.transform(rot_to_x)
        me.transform(Matrix.Translation((x + direction * local_u_offset, y, 0.905)))
        me.update()
        ob = bpy.data.objects.new("PierPart", me)
        collection.objects.link(ob)
        return ob

    created = []
    # Shore ramp: section_04 has a real sloped end from y=8.8..12.0 (3.16 m long).
    # Reversing its heading puts the low ramp on the beach (u=-10.2..-7.1) rising smoothly to u=-7.1!
    s4 = pier_objs["modular_wooden_pier_section_04"]
    me_ramp = s4.data.copy()
    me_ramp.transform(s4.matrix_world)
    # In native space, y=8.85 has z=2.65 and y=11.97 has z=1.36. Shift so y=8.85 is at origin, flip Y so ramp goes -u:
    me_ramp.transform(Matrix.Translation((0.0, -8.85, -2.652)))
    # Scale Z of the drop slightly so over 3.1 m it drops ~0.33 m into the sand at u=-10.2
    for v in me_ramp.vertices:
        if v.co.y > 0.0 and v.co.z > -0.6:
            v.co.z *= 0.32
    me_ramp.transform(Matrix.Rotation(math.pi * 0.5 if east else -math.pi * 0.5, 4, "Z"))
    me_ramp.transform(Matrix.Translation((x + direction * (-7.05), y, 0.905)))
    me_ramp.update()
    ob_ramp = bpy.data.objects.new("PierRamp", me_ramp)
    collection.objects.link(ob_ramp)
    created.append(ob_ramp)

    # 6 scanned pier bays spanning u = -7.1 to +10.15 m (~17.25 m total seaward deck):
    # section_01 (y=-0.43..3.08, len 3.5), section_02 (y=2.62..6.01), section_03 (y=5.53..8.93)
    # Place two full triplets end-to-end with deep pilings reaching seabed z=-2.8:
    for u_base, sec_name, native_y0 in [
        (-7.05, "modular_wooden_pier_section_01", -0.20),
        (-4.05, "modular_wooden_pier_section_02", 2.80),
        (-1.15, "modular_wooden_pier_section_03", 5.70),
        (1.75, "modular_wooden_pier_section_02", 2.80),
        (4.65, "modular_wooden_pier_section_03", 5.70),
        (7.35, "modular_wooden_pier_section_01", 0.30),
    ]:
        src = pier_objs[sec_name]
        me = src.data.copy()
        me.transform(src.matrix_world)
        me.transform(Matrix.Translation((0.0, -native_y0, -2.652)))
        # Extend bottom of wooden piles down into the seabed so piles never float in deep water
        for v in me.vertices:
            if v.co.z < -2.2:
                v.co.z -= 2.2
        me.transform(rot_to_x)
        me.transform(Matrix.Translation((x + direction * u_base, y, 0.905)))
        me.update()
        ob = bpy.data.objects.new("PierBay", me)
        collection.objects.link(ob)
        created.append(ob)

    # Portal arch (section_05) at shore entrance u = -6.8 for unmistakable harbour silhouette
    s5 = pier_objs["modular_wooden_pier_section_05"]
    me_arch = s5.data.copy()
    me_arch.transform(s5.matrix_world)
    me_arch.transform(Matrix.Translation((0.0, -5.76, -2.652)))
    for v in me_arch.vertices:
        if v.co.z < -2.0:
            v.co.z -= 1.5
    me_arch.transform(rot_to_x)
    me_arch.transform(Matrix.Translation((x + direction * (-6.75), y, 0.905)))
    me_arch.update()
    ob_arch = bpy.data.objects.new("PierArch", me_arch)
    collection.objects.link(ob_arch)
    created.append(ob_arch)

    for o in pier_objs.values():
        bpy.data.objects.remove(o, do_unlink=True)

    # Harbour props on the pier (Poly Haven crates, rope coil, life jacket, marker beacon)
    def add_pier_prop(rel_path, u_off, v_off, z_off, yaw_deg=0.0, scale=1.0, tilt_x=0.0):
        b_set = set(bpy.data.objects)
        b_im = set(bpy.data.images)
        bpy.ops.import_scene.gltf(filepath=str(root / rel_path))
        imp = [o for o in set(bpy.data.objects) - b_set]
        for im in set(bpy.data.images) - b_im:
            if im.size[0] > 512 or im.size[1] > 512:
                im.scale(min(im.size[0], 512), min(im.size[1], 512))
            im.pack()
        pts = []
        ms = []
        for o in imp:
            if o.type == "MESH":
                m2 = o.data.copy()
                m2.transform(o.matrix_world)
                ms.append(m2)
                pts.extend(v.co.copy() for v in m2.vertices)
        for o in imp:
            bpy.data.objects.remove(o, do_unlink=True)
        optimise_meshes(ms, 2500)
        mn = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
        mx = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
        piv = Vector(((mn.x + mx.x) * 0.5, (mn.y + mx.y) * 0.5, mn.z))
        xf = (Matrix.Translation((x + direction * u_off, y + direction * v_off, z_off))
              @ Matrix.Rotation(math.radians(yaw_deg), 4, "Z")
              @ Matrix.Rotation(math.radians(tilt_x), 4, "X")
              @ Matrix.Scale(scale, 4)
              @ Matrix.Translation(-piv))
        for m2 in ms:
            m2.transform(xf)
            m2.update()
            ob2 = bpy.data.objects.new("PierProp", m2)
            collection.objects.link(ob2)
            created.append(ob2)

    add_pier_prop("assets/models/props/rope_coil.glb", 6.2, -0.78, 0.91, 25.0, 1.35)
    add_pier_prop("assets/models/props/rope_coil.glb", 9.1, 0.78, 0.91, -40.0, 1.25)
    add_pier_prop("tools/blender/sources/polyhaven_coast/old_military_crate/old_military_crate_1k.gltf", -5.2, 0.76, 0.91, 88.0, 0.85)
    add_pier_prop("tools/blender/sources/polyhaven_coast/life_jacket/life_jacket_1k.gltf", -4.45, 0.78, 0.92, 18.0, 0.72, tilt_x=88.0)
    add_pier_prop("tools/blender/sources/polyhaven_coast/industrial_wall_lamp/industrial_wall_lamp_1k.gltf", -6.68, -1.32, 3.15, -90.0 if east else 90.0, 1.15)
    add_pier_prop("tools/blender/sources/polyhaven_coast/ocean_buoy/ocean_buoy_1k.gltf", 16.5, 5.2, -0.02, 24.0, 0.78)
    add_pier_prop("tools/blender/sources/polyhaven_coast/lateral_sea_marker/lateral_sea_marker_1k.gltf", 22.0, -7.8, -0.35, -18.0, 0.42)

    bpy.ops.object.select_all(action="DESELECT")
    for o in created:
        o.select_set(True)
    bpy.context.view_layer.objects.active = created[0]
    bpy.ops.object.join()
    pier_mesh = bpy.context.object
    pier_mesh.name = label
    pier_mesh["batched"] = True
    pier_mesh["keep_materials"] = True

    # Clean uninterrupted walk-deck collision proxy (exact match for boat landing & bots)
    bm = bmesh.new()
    for a_u, b_u, z_a, z_b in [(-10.35, -7.05, 0.56, 0.905), (-7.05, 10.25, 0.905, 0.905)]:
        pts = [
            (x + direction * a_u, y - 1.18, z_a),
            (x + direction * b_u, y - 1.18, z_b),
            (x + direction * b_u, y + 1.18, z_b),
            (x + direction * a_u, y + 1.18, z_a),
            (x + direction * a_u, y - 1.18, z_a - 0.14),
            (x + direction * b_u, y - 1.18, z_b - 0.14),
            (x + direction * b_u, y + 1.18, z_b - 0.14),
            (x + direction * a_u, y + 1.18, z_a - 0.14),
        ]
        vs = [bm.verts.new(p) for p in pts]
        for f in [(0, 1, 2, 3), (7, 6, 5, 4), (0, 4, 5, 1), (1, 5, 6, 2), (2, 6, 7, 3), (3, 7, 4, 0)]:
            bm.faces.new([vs[i] for i in f])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    col_me = bpy.data.meshes.new(label + "Base")
    bm.to_mesh(col_me)
    bm.free()
    col_ob = bpy.data.objects.new(label + "Base-colonly", col_me)
    collection.objects.link(col_ob)
    col_ob["batched"] = True
    col_ob["col_only"] = True
    col_ob.hide_render = True


# Cross-shore design profile, x relative to profile coordinate u=500 (the berm
# crest). EastCoastDepth.ground_height and _world_sea_depth interpolate the
# same control points; the waterline (h=0.265) sits at xl=1.3.
SHORE_XS = [-12.0, -8.0, -3.0, 0.0, 4.0, 12.0, 26.0]
SHORE_HS = [-0.04, 0.11, 0.44, 0.56, -0.35, -2.0, -6.0]
# Mesh columns: dense over the berm, the beach face and the swash zone where
# the silhouette is read, sparse over the deep shelf.
SHORE_COLUMNS = [-12.0, -11.0, -10.0, -9.0, -8.0, -7.0, -6.0, -5.0, -4.0, -3.0, -2.2, -1.5, -0.9, -0.4,
                 0.0, 0.35, 0.7, 1.0, 1.3, 1.6, 2.0, 2.5, 3.2, 4.0, 5.5, 8.0, 12.0, 19.0, 26.0]
SHORE_ROW_STEP = 2.0
DRESS_CHUNK = 100.0
NORTH_APRON_Z = -640.0  # GameConst.MOUNTAIN_NORTH


def _smooth(t):
    t = max(0.0, min(1.0, t))
    return t * t * (3.0 - 2.0 * t)


def shore_pin(gz):
    """1 on open beach, 0 where the pier keeps the historic straight berm."""
    return _smooth((abs(gz - 690.0) - 18.0) / 37.0)


def shore_base_height(xl):
    if xl <= SHORE_XS[0]:
        return SHORE_HS[0]
    for i in range(len(SHORE_XS) - 1):
        if xl <= SHORE_XS[i + 1]:
            t = (xl - SHORE_XS[i]) / (SHORE_XS[i + 1] - SHORE_XS[i])
            return SHORE_HS[i] + (SHORE_HS[i + 1] - SHORE_HS[i]) * t
    return SHORE_HS[-1]


def beach_height(xl, gz):
    """Design profile plus dry-sand relief: a low foredune swell, wind ridges
    and beach cusps on the face. All of it fades out before the waterline and
    near the pier, so depth, moorings and the wash ribbon keep the profile."""
    dry = _smooth((xl + 11.0) / 3.0) * (1.0 - _smooth((xl + 0.2) / 1.2))
    ridge = 0.05 * math.sin(gz * 0.21 + 1.7) * math.sin(gz * 0.057 + 0.4) + 0.025 * math.sin(gz * 0.83 + xl * 0.9)
    hump = 0.07 * math.exp(-((xl + 4.5) / 2.2) ** 2) * (0.6 + 0.4 * math.sin(gz * 0.113 + 2.1))
    cusp = 0.045 * math.cos(gz * math.tau / 6.5 + 1.3 * math.sin(gz * 0.05)) * math.exp(-((xl - 0.35) / 0.55) ** 2)
    return shore_base_height(xl) + ((ridge + hump) * dry + cusp) * shore_pin(gz)


def build_mainland_shore(collection, terrain_mat, rock_mat):
    """Full-map eastern beach, berm & underwater shelf authored in Blender (no GDScript SurfaceTool).
    Origin placed at world (500, 0, 0) in Godot. Extend south from fixed northern rows.
    Godot X = 500 + x_local, Godot Z = -y_bl."""
    nz = math.ceil(islands.SEA_LENGTH / SHORE_ROW_STEP) + 1
    nx = len(SHORE_COLUMNS)
    verts = []
    blend = []
    for j in range(nz):
        gz = min(islands.SEA_Z_MAX, islands.SEA_Z_MIN + SHORE_ROW_STEP * j)
        shift = islands.shore_shift(gz)
        for xl in SHORE_COLUMNS:
            # The waterline meanders: each column follows the shared sines so
            # the berm, foreshore and shelf all stay on the shifted profile.
            h = beach_height(xl, gz)
            verts.append((xl + shift, -gz, h))
            # r: forest floor on the inland edge. g: shingle patches at the
            # foot of the beach face. b: wet sand, with a ragged upper limit
            # like the mark the last wave left.
            fringe = .8*math.sin(gz*.095) + .45*math.sin(gz*.23+1.4)
            forest = _smooth((-2.2-xl+fringe)/9.8)
            patch = 0.5 + 0.5 * math.sin(gz * 0.19 + 2.0 * math.sin(gz * 0.031))
            shingle = 0.55 * _smooth((patch - 0.62) / 0.3) * math.exp(-((xl - 1.5) / 0.9) ** 2)
            limit = 0.55 + 0.03 * math.sin(gz * 0.9) + 0.025 * math.sin(gz * 0.23 + 1.0)
            wet = max(0.0, min(1.0, (limit - h) / 0.24))
            # The low inland apron is behind the berm, not below the tide.
            wet *= _smooth((xl + 1.8) / 1.4)
            blend.append((forest, shingle, wet, 1.0))
    faces = []
    for j in range(nz - 1):
        for i in range(nx - 1):
            a = j * nx + i
            # Winding reversed like MarCostero: upward normals or the berm is
            # invisible to rays and backface-culled in renders.
            faces.append((a, a + nx, a + nx + 1, a + 1))
    # Between the last surveyed mountain row and the old beach the shifted
    # inland column curves east of x=500. Carry both sheets back to the dry
    # mainland slab, rather than exposing the six-metre containment floor.
    apron = {}
    for j in range(nz):
        x, y, _ = verts[j * nx]
        if -y >= NORTH_APRON_Z and x > 0:
            apron[j] = len(verts)
            verts.append((0.0, y, 0.10))
            blend.append((1.0, 0.0, 0.0, 1.0))

    def apron_faces(start, end, base):
        result = []
        for j in range(start, end):
            if j not in apron:
                continue
            k = base[j]
            a = (j - start) * nx
            if j + 1 in apron:
                result.append((k, base[j + 1], a + nx, a))
            else:
                result.append((k, a + nx, a))
        return result

    faces.extend(apron_faces(0, nz - 1, apron))
    me = bpy.data.meshes.new("PlayaContinental")
    # Uniform upward winding already; recalc_face_normals would flip the
    # whole open sheet to match Blender's "outside" heuristic.
    me.from_pydata(verts, [], faces)
    me.update()
    me.materials.append(terrain_mat)
    me.uv_layers.new(name="UVMap")
    me.color_attributes.new(name="CoastBlend", type="FLOAT_COLOR", domain="CORNER")
    # Adding a layer reallocates the mesh's attribute storage: a reference
    # taken before the second layer existed writes its UVs over the first
    # half of the colour layer (the southern 700 m of beach rendered as rock).
    uv = me.uv_layers["UVMap"]
    colors = me.color_attributes["CoastBlend"]
    for poly in me.polygons:
        poly.use_smooth = True
        for li in poly.loop_indices:
            vi = me.loops[li].vertex_index
            v = me.vertices[vi].co
            colors.data[li].color = blend[vi]
            uv.data[li].uv = ((500.0 + v.x) * 0.45, (-v.y) * 0.45)
    ob = bpy.data.objects.new("PlayaContinental-col", me)
    collection.objects.link(ob)
    ob["batched"] = True
    ob["coast_blend"] = True

    # The single sheet above is the collision surface. Rendering it as one
    # long mesh defeats frustum culling and LOD (all triangles every
    # frame, again in each shadow cascade), so the visible beach is the same
    # lattice cut into 100 m pieces that keep the sheet's normals at the seams.
    normals = [tuple(v.normal) for v in me.vertices]
    rows_per_chunk = int(round(DRESS_CHUNK / SHORE_ROW_STEP))
    for chunk in range(dressing_chunks()):
        r0 = chunk * rows_per_chunk
        r1 = min(nz - 1, r0 + rows_per_chunk)
        if r0 >= r1:
            break
        ids = [j * nx + i for j in range(r0, r1 + 1) for i in range(nx)]
        cfaces = []
        for j in range(r1 - r0):
            for i in range(nx - 1):
                a = j * nx + i
                cfaces.append((a, a + nx, a + nx + 1, a + 1))
        local_apron = {}
        for j in range(r0, r1 + 1):
            if j in apron:
                local_apron[j] = len(ids)
                ids.append(apron[j])
        cfaces.extend(apron_faces(r0, r1, local_apron))
        cme = bpy.data.meshes.new("PlayaTramo_%02d" % chunk)
        cme.from_pydata([verts[k] for k in ids], [], cfaces)
        cme.update()
        cme.materials.append(terrain_mat)
        cme.uv_layers.new(name="UVMap")
        cme.color_attributes.new(name="CoastBlend", type="FLOAT_COLOR", domain="CORNER")
        cuv = cme.uv_layers["UVMap"]
        ccol = cme.color_attributes["CoastBlend"]
        for poly in cme.polygons:
            poly.use_smooth = True
            for li in poly.loop_indices:
                vi = cme.loops[li].vertex_index
                v = cme.vertices[vi].co
                ccol.data[li].color = blend[ids[vi]]
                cuv.data[li].uv = ((500.0 + v.x) * 0.45, (-v.y) * 0.45)
        cme.normals_split_custom_set_from_vertices([normals[k] for k in ids])
        cob = bpy.data.objects.new("PlayaTramo_%02d" % chunk, cme)
        collection.objects.link(cob)
        cob["batched"] = True
        cob["coast_blend"] = True

    build_beach_dressing(collection)

    # Fixed spacing from the north preserves the original rocks when extending south.
    rng = random.Random(5109)
    rock_objs = []
    for k in range(math.ceil((islands.SEA_LENGTH - 25.0) / 41.0)):
        gz = islands.SEA_Z_MIN + 25.0 + k * 41.0 + rng.uniform(-9.0, 9.0)
        if gz > islands.SEA_Z_MAX - 2.0 or any(abs(gz - keep_clear) < 22.0 for keep_clear in DRESS_KEEP_CLEAR):
            continue
        xl = rng.uniform(-6.2, -1.2) + islands.shore_shift(gz)
        yb = -gz
        r = rng.uniform(0.65, 1.45)
        bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=2, radius=r, location=(xl, yb, 0.28))
        ro = bpy.context.object
        for c in list(ro.users_collection):
            c.objects.unlink(ro)
        collection.objects.link(ro)
        ro.scale = (rng.uniform(1.1, 1.6), rng.uniform(0.9, 1.4), rng.uniform(0.42, 0.68))
        ro.rotation_euler = (rng.uniform(-0.15, 0.15), rng.uniform(-0.15, 0.15), rng.uniform(0, math.tau))
        bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
        ro.data.materials.append(rock_mat)
        rock_objs.append(ro)
    if rock_objs:
        bpy.ops.object.select_all(action="DESELECT")
        for ro in rock_objs:
            ro.select_set(True)
        bpy.context.view_layer.objects.active = rock_objs[0]
        if len(rock_objs) > 1:
            bpy.ops.object.join()
        det = bpy.context.object
        det.name = "PlayaContinentalDetails"
        det["batched"] = True
        det["keep_materials"] = True


DRESS_KEEP_CLEAR = [690.0, -190.0, -395.0, -195.0, 15.0, 215.0, 412.0, 562.0, 782.0, 852.0]


def dressing_chunks():
    return math.ceil(islands.SEA_LENGTH / DRESS_CHUNK)


def build_beach_dressing(collection):
    """Beach clutter that makes the strip read as a shore: a wrack line of
    seaweed at the last high tide, pebbles and shells, bleached driftwood and
    marram tufts on the foredune. One vertex-coloured mesh per 100 m so Godot
    can range-cull it; nothing here has collision."""
    mat = bpy.data.materials.new("Atrezo de playa")
    mat.use_nodes = True
    bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Roughness"].default_value = 0.92
    col = mat.node_tree.nodes.new("ShaderNodeVertexColor")
    col.layer_name = "Dress"
    mat.node_tree.links.new(col.outputs["Color"], bsdf.inputs["Base Color"])

    def on_sand(xl, gz, lift=0.0):
        return (xl + islands.shore_shift(gz), -gz, beach_height(xl, gz) + lift)

    for chunk in range(dressing_chunks()):
        z0 = islands.SEA_Z_MIN + chunk * DRESS_CHUNK
        z1 = min(islands.SEA_Z_MAX, z0 + DRESS_CHUNK)
        rng = random.Random(7300 + chunk)
        verts, faces, cols, up = [], [], [], []

        def add(points, tris, colours, upward=False):
            base = len(verts)
            verts.extend(points)
            cols.extend(colours)
            up.extend([upward] * len(points))
            faces.extend(tuple(base + i for i in t) for t in tris)

        def open_beach(gz):
            return shore_pin(gz) > 0.999

        # Wrack line: ragged seaweed clumps along the top of the beach face.
        gz = z0 + rng.uniform(0.0, 1.0)
        while gz < z1:
            if open_beach(gz) and rng.random() < 0.72:
                xl0 = -0.85 + 0.2 * math.sin(gz * 0.37) + rng.uniform(-0.2, 0.2)
                radius = rng.uniform(0.10, 0.30)
                tone = rng.choice([(0.20, 0.21, 0.09), (0.26, 0.20, 0.11), (0.15, 0.18, 0.10), (0.31, 0.25, 0.15)])
                n = 7
                pts = [on_sand(xl0, gz, 0.045)]
                shade = [tone]
                for k in range(n):
                    ang = math.tau * k / n + rng.uniform(-0.25, 0.25)
                    r = radius * rng.uniform(0.6, 1.3)
                    pts.append(on_sand(xl0 + math.cos(ang) * r * 0.7, gz + math.sin(ang) * r * 1.5, 0.014))
                    shade.append(tuple(c * rng.uniform(0.7, 1.0) for c in tone))
                # The rim runs counter-clockwise in (x, Godot z); Blender's y is
                # -z, so the fan is listed reversed to face up after export.
                add(pts, [(0, 1 + (k + 1) % n, 1 + k) for k in range(n)], shade, True)
            gz += rng.uniform(0.5, 1.5)

        # Pebbles and shells: squashed octahedra from the berm to the swash.
        for _ in range(int((z1 - z0) * 2.6)):
            gz = rng.uniform(z0, z1)
            if not open_beach(gz):
                continue
            xl0 = rng.choice([rng.uniform(-6.0, 0.0), rng.uniform(-0.6, 2.1), rng.uniform(0.6, 2.4)])
            big = rng.random() < 0.035
            r = rng.uniform(0.13, 0.26) if big else rng.uniform(0.025, 0.075)
            rx, ry, rz = r * rng.uniform(0.8, 1.3), r * rng.uniform(0.8, 1.3), r * rng.uniform(0.35, 0.6)
            cx, cy, cz = on_sand(xl0, gz, rz * 0.45)
            yaw = rng.uniform(0.0, math.tau)
            ca, sa = math.cos(yaw), math.sin(yaw)
            ring = [(rx, 0.0), (0.0, ry), (-rx, 0.0), (0.0, -ry)]
            pts = [(cx, cy, cz + rz)] + [(cx + x * ca - y * sa, cy + x * sa + y * ca, cz) for x, y in ring] + [(cx, cy, cz - rz)]
            tone = rng.choice([(0.42, 0.40, 0.37), (0.30, 0.29, 0.28), (0.55, 0.50, 0.42), (0.78, 0.74, 0.66),
                               (0.36, 0.25, 0.18), (0.20, 0.21, 0.22)])
            if xl0 > 0.9:
                tone = tuple(c * 0.6 for c in tone)  # wet stones darken
            tris = [(0, 1 + k, 1 + (k + 1) % 4) for k in range(4)] + [(5, 1 + (k + 1) % 4, 1 + k) for k in range(4)]
            add(pts, tris, [tuple(c * 1.08 for c in tone)] + [tone] * 4 + [tuple(c * 0.6 for c in tone)])

        # Driftwood: bleached trunks stranded above the wrack line.
        for _ in range(int((z1 - z0) / 26.0)):
            gz = rng.uniform(z0 + 3.0, z1 - 3.0)
            if not open_beach(gz) or any(abs(gz - keep) < 10.0 for keep in DRESS_KEEP_CLEAR):
                continue
            xl0 = rng.uniform(-4.8, -0.9)
            length = rng.uniform(1.4, 4.2)
            yaw = rng.uniform(-0.55, 0.55) + (math.pi / 2 if rng.random() < 0.8 else 0.0)
            r0, r1 = rng.uniform(0.07, 0.13), rng.uniform(0.035, 0.07)
            tone = rng.choice([(0.66, 0.62, 0.55), (0.57, 0.52, 0.45), (0.72, 0.69, 0.63)])
            n = 6
            pts, shade = [], []
            for end, (t, r) in enumerate([(-0.5, r0), (0.0, (r0 + r1) * 0.55), (0.5, r1)]):
                xl = xl0 + math.cos(yaw) * length * t
                zz = gz + math.sin(yaw) * length * t
                centre = on_sand(xl, zz, r * 0.72)
                # Ring around the trunk axis (direction (cos yaw, -sin yaw) in Blender x/y).
                for k in range(n):
                    ang = math.tau * k / n
                    side = math.cos(ang) * r
                    pts.append((centre[0] + math.sin(yaw) * side, centre[1] + math.cos(yaw) * side, centre[2] + math.sin(ang) * r))
                    shade.append(tuple(c * (0.72 + 0.28 * max(0.0, math.sin(ang))) * rng.uniform(0.92, 1.05) for c in tone))
            tris = []
            for seg in range(2):
                for k in range(n):
                    a0, a1 = seg * n + k, seg * n + (k + 1) % n
                    tris += [(a0, a1, a1 + n), (a0, a1 + n, a0 + n)]
            for k in range(1, n - 1):
                tris += [(0, k + 1, k), (2 * n, 2 * n + k, 2 * n + k + 1)]
            add(pts, tris, shade)

        # Marram tufts on the foredune, in drifts rather than an even lawn.
        for _ in range(int((z1 - z0) * 1.7)):
            gz = rng.uniform(z0, z1)
            xl0 = rng.triangular(-10.8, -3.6, -7.4)
            drift = 0.5 + 0.5 * math.sin(gz * 0.085 + 1.1 * math.sin(gz * 0.023) + xl0 * 0.35)
            if not open_beach(gz) or rng.random() > 0.25 + 0.75 * drift:
                continue
            if any(abs(gz - keep) < 6.0 for keep in DRESS_KEEP_CLEAR):
                continue
            height = rng.uniform(0.28, 0.62)
            for _blade in range(rng.randint(10, 15)):
                ang = rng.uniform(0.0, math.tau)
                lean = height * rng.uniform(0.12, 0.5)
                h = height * rng.uniform(0.6, 1.0)
                w = rng.uniform(0.010, 0.018)
                ox, oz = rng.uniform(-0.07, 0.07), rng.uniform(-0.07, 0.07)
                bx, by, bz = on_sand(xl0 + ox, gz + oz, -0.02)
                dx, dy = math.cos(ang), math.sin(ang)
                px, py = -dy * w, dx * w
                pts = [(bx - px, by - py, bz), (bx + px, by + py, bz),
                       (bx + dx * lean * 0.35 - px * 0.7, by + dy * lean * 0.35 - py * 0.7, bz + h * 0.58),
                       (bx + dx * lean * 0.35 + px * 0.7, by + dy * lean * 0.35 + py * 0.7, bz + h * 0.58),
                       (bx + dx * lean, by + dy * lean, bz + h)]
                g = rng.uniform(0.85, 1.15)
                add(pts, [(0, 1, 3), (0, 3, 2), (2, 3, 4)],
                    [(0.20 * g, 0.22 * g, 0.10)] * 2 + [(0.40 * g, 0.42 * g, 0.20)] * 2 + [(0.68 * g, 0.63 * g, 0.38)], True)

        if not faces:
            continue
        me = bpy.data.meshes.new("PlayaDressing_%02d" % chunk)
        me.from_pydata(verts, [], faces)
        me.update()
        me.materials.append(mat)
        layer = me.color_attributes.new(name="Dress", type="FLOAT_COLOR", domain="CORNER")
        for poly in me.polygons:
            poly.use_smooth = True
            for li in poly.loop_indices:
                layer.data[li].color = (*cols[me.loops[li].vertex_index], 1.0)
        # Blades and seaweed are lit like the sand they stand on: two-sided
        # slivers with their own normals flicker between lit and black.
        me.normals_split_custom_set_from_vertices(
            [(0.0, 0.0, 1.0) if up[v.index] else tuple(v.normal) for v in me.vertices])
        ob = bpy.data.objects.new("PlayaDressing_%02d" % chunk, me)
        collection.objects.link(ob)
        ob["batched"] = True
        ob["keep_materials"] = True


def build_seabed_and_water(collection, sand_mat, sea_mat):
    """Blender-authored seabed & horizon skirt meshes so GDScript never builds procedural PlaneMesh/SurfaceTool."""
    # The horizon has water but no depth buffer behind it. Carry the sand
    # shelf past all three boundaries and taper into deep water out of play.
    # This is only FondoMarino, never the collision sheet or the hull grid.
    width = islands.SEA_WIDTH
    pitch = 175.0
    rows = math.ceil(islands.SEA_LENGTH / pitch)
    cols = round(width / 137.5)
    centre_z = (islands.SEA_Z_MIN + islands.SEA_Z_MAX) * 0.5
    bpy.ops.mesh.primitive_grid_add(x_subdivisions=cols+2, y_subdivisions=rows+4, size=1.0,
                                    location=(width * 0.5, -centre_z, -6.0))
    bed = bpy.context.object
    for c in list(bed.users_collection):
        c.objects.unlink(bed)
    collection.objects.link(bed)
    bed.name = "FondoMarino"
    for vertex in bed.data.vertices:
        row = round((0.5 - vertex.co.y) * (rows+4)) - 2
        col = round((0.5 + vertex.co.x) * (cols+2))
        vertex.co.x = (min(col,cols)/cols-.5)*width + max(0,col-cols)*pitch
        vertex.co.y = centre_z - min(islands.SEA_Z_MAX, islands.SEA_Z_MIN + pitch * row) - max(0,row-rows)*pitch
        vertex.co.z -= 42.0 * max(0, col-cols-1, -row-1, row-rows-1)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    bed.data.materials.append(sand_mat)
    if not bed.data.uv_layers:
        bed.data.uv_layers.new(name="UVMap")
    # Same wet-sand blend as the deep end of the beach shelf it continues;
    # without weights the terrain shader paints the whole seabed as rock and
    # the shelf ends in a hard line. Layers are fetched after both exist.
    bed.data.color_attributes.new(name="CoastBlend", type="FLOAT_COLOR", domain="CORNER")
    uv = bed.data.uv_layers.active
    blend = bed.data.color_attributes["CoastBlend"]
    for poly in bed.data.polygons:
        for li in poly.loop_indices:
            co = bed.data.vertices[bed.data.loops[li].vertex_index].co + bed.location
            uv.data[li].uv = (co.x / 3.0, -co.y / 3.0)
            blend.data[li].color = (0.0, 0.0, 1.0, 1.0)
    bed["batched"] = True
    bed["coast_blend"] = True


def build_water_meshes(collection, depth_fn, sea_mat):
    """Authored near-water grid (with lake-shader UV shore encoding) + 16 km horizon skirt,
    relative to world (500, WATER_Y, 0)."""
    # Near sea: world X shoreline..500+SEA_WIDTH, Z matches the collision sheet.
    # The first 26 m follow the meandering waterline with dense columns, so
    # the depth encoded in the UVs fades the water from clear shallows to
    # deep sea over the real beach slope instead of across one 8 m cell.
    strip = [-1.5, -0.6, 0.0, 0.4, 0.9, 1.5, 2.3, 3.3, 4.6, 6.2, 8.2, 11.0, 15.0, 20.0, 26.0]
    width = islands.SEA_WIDTH
    grid_x = [36.0 + 8.0 * i for i in range(int((width - 36.0) / 8.0) + 1)]
    if grid_x[-1] < width:
        grid_x.append(width)
    nx = len(strip) + len(grid_x)
    nz = math.ceil(islands.SEA_LENGTH / 8.0) + 1
    zrows = sorted({min(islands.SEA_Z_MAX, islands.SEA_Z_MIN + 8.0 * j) for j in range(nz)}
                   | {islands.RIVER_MOUTH_Z})
    nz = len(zrows)
    verts, faces, uvs = [], [], []
    for gz in zrows:
        yb = -gz
        shore = 1.3 + islands.shore_shift(gz)
        # At the northern headland the beach is 300 m east of the datum.
        # Ease its offset out across open water instead of folding the first
        # offshore cell back through the entire beach. Leave the mouth fixed.
        shift = max(0.0, shore - 2.0) if gz < -500 else 0.0
        rows = [xl + shift * max(0.0, (748.0-xl)/712.0) for xl in grid_x]
        for xl in [shore + s for s in strip] + rows:
            d = float(depth_fn(500.0 + xl, gz))
            wet = max(0.0, min(1.0, d / 2.6))
            verts.append((xl, yb, 0.0))
            uvs.append((1.0 - wet * 0.5, 0.5))
    for j in range(nz - 1):
        for i in range(nx - 1):
            a = j * nx + i
            faces.append((a, a + 1, a + nx + 1, a + nx))
    me = bpy.data.meshes.new("MarCostero")
    me.from_pydata(verts, [], [tuple(reversed(face)) for face in faces])
    me.update()
    me.materials.append(sea_mat)
    uv_layer = me.uv_layers.new(name="UVMap")
    for poly in me.polygons:
        for li in poly.loop_indices:
            vi = me.loops[li].vertex_index
            uv_layer.data[li].uv = uvs[vi]
    ob = bpy.data.objects.new("MarCostero", me)
    collection.objects.link(ob)
    ob["batched"] = True
    ob["keep_materials"] = True

    # The horizon begins at the exact outer edge of the displaced water mesh.
    inner = [(0.0, -islands.SEA_Z_MIN), (width, -islands.SEA_Z_MIN),
             (width, -islands.SEA_Z_MAX), (0.0, -islands.SEA_Z_MAX)]
    outer = [(0.0, 8000.0), (8000.0, 8000.0), (8000.0, -8000.0), (0.0, -8000.0)]
    hv = [(*p, 0.0) for p in inner] + [(*p, 0.0) for p in outer]
    hf = [(0, 4, 5, 1), (1, 5, 6, 2), (2, 6, 7, 3)]  # north, east, south skirts (west is land!)
    hme = bpy.data.meshes.new("HorizonteMarino")
    hme.from_pydata(hv, [], hf)
    bm = bmesh.new()
    bm.from_mesh(hme)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(hme)
    bm.free()
    hme.update()
    hme.materials.append(sea_mat)
    huv = hme.uv_layers.new(name="UVMap")
    for li in range(len(hme.loops)):
        huv.data[li].uv = (0.5, 0.5)
    hob = bpy.data.objects.new("HorizonteMarino", hme)
    collection.objects.link(hob)
    hob["batched"] = True
    hob["keep_materials"] = True


def build_helipad_mesh(collection, mat):
    """Painted H landing mark authored in Blender (no GDScript SurfaceTool)."""
    objs = []
    for rx, ry, rw, rh in [(-3.0, -4.0, 1.0, 8.0), (2.0, -4.0, 1.0, 8.0), (-2.0, -0.5, 4.0, 1.0)]:
        cx = rx + rw * 0.5
        cz = ry + rh * 0.5
        bpy.ops.mesh.primitive_plane_add(size=1.0, location=(cx, -cz, 0.0))
        o = bpy.context.object
        for c in list(o.users_collection):
            c.objects.unlink(o)
        collection.objects.link(o)
        o.scale = (rw, rh, 1.0)
        bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
        o.data.materials.append(mat)
        objs.append(o)
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    out = bpy.context.object
    out.name = "Helipuerto"
    out["batched"] = True
    out["keep_materials"] = True
