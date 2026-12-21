"""Fit ivy, bracken and scrub to BakeSouthCaves.gd --blender, in metres."""
from math import ceil, cos, pi, sin, tau
from pathlib import Path
from random import Random

import bpy
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree


ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "assets/models/environment"
SCANS = ROOT / "assets/external/polyhaven"
UP = Vector((0, 0, 1))
INWARD = Vector((0, 1, 0))
RNG = Random(71492)
U = RNG.uniform


def radial(angle):
    return Vector((cos(angle), sin(angle), 0))


def material(name, photo, foliage=False):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    tree = mat.node_tree
    bsdf = next(n for n in tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Roughness"].default_value = .88
    tex = tree.nodes.new("ShaderNodeTexImage")
    tex.image = bpy.data.images.load(str(photo))
    tex.location = (-720, 300)
    if foliage:
        tint = tree.nodes.new("ShaderNodeVertexColor")
        tint.layer_name = "Tint"
        tint.location = (-700, -100)
        mix = tree.nodes.new("ShaderNodeMixRGB")
        mix.location = (-340, 300)
        mix.blend_type = "MULTIPLY"
        mix.inputs[0].default_value = 1
        tree.links.new(tex.outputs["Color"], mix.inputs[1])
        tree.links.new(tint.outputs["Color"], mix.inputs[2])
        tree.links.new(mix.outputs[0], bsdf.inputs["Base Color"])
        tree.links.new(tex.outputs["Alpha"], bsdf.inputs["Alpha"])
    else:
        tex.projection = "BOX"
        tex.projection_blend = .32
        coords = tree.nodes.new("ShaderNodeTexCoord")
        coords.location = (-1200, 300)
        mapping = tree.nodes.new("ShaderNodeMapping")
        mapping.location = (-1000, 300)
        mapping.inputs["Scale"].default_value = (.20, .20, .20)
        tree.links.new(coords.outputs["Object"], mapping.inputs["Vector"])
        tree.links.new(mapping.outputs[0], tex.inputs["Vector"])
        tree.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    return mat


class Growth:
    """One atlas surface per visibility range, no per-plant scene nodes."""
    def __init__(self):
        self.vertices, self.faces, self.uv, self.colours = [], [], [], []

    def strip(self, points, span, tile, light, fold=0.0):
        # Row zero is the petiole. The midrib stands proud of both blade edges.
        first = len(self.vertices)
        across = 3 if fold else 2
        ridge = span.cross(points[-1] - points[0]).normalized() * fold
        warm = U(.78, 1.08)
        for j, p in enumerate(points):
            v = j / (len(points) - 1)
            # The glTF exporter packs normalised shorts: red above 1 wraps to cyan.
            shade = min(1 / max(1, warm), light * (.62 + .38 * v))
            spread = .48 + .52 * v if tile in (8, 9) else 1
            for i in range(across):
                u = i / (across - 1)
                self.vertices.append(p + span * (u - .5) * spread + (ridge if i == 1 else Vector()))
                self.uv.append(((tile % 4 + .015 + .97 * u) / 4, (3 - tile // 4 + .015 + .97 * v) / 4))
                self.colours.append((shade * warm, shade, shade * (1.50 - warm * .84), 1))
                if i and j:
                    k = first + j * across + i
                    self.faces.append((k - across - 1, k - across, k, k - 1))

    def shoot(self, p, direction, width, tile, light, twist):
        axis = direction.normalized()
        span = axis.cross(Vector((sin(twist), -cos(twist), .15))).normalized()
        self.strip([p, p + direction], span * width, tile, light, width * U(-.19, .16))

    def wood(self, path, radius):
        # The branching canes are round even when seen from inside the passage.
        for j, p in enumerate(path):
            tangent = (path[min(j + 1, len(path) - 1)] - path[max(j - 1, 0)]).normalized()
            a = tangent.cross(INWARD).normalized()
            b = tangent.cross(a)
            t = j / (len(path) - 1)
            width = radius * (1 - .91 * t)
            for i in range(5):
                angle = i * tau / 4
                k = len(self.vertices)
                self.vertices.append(p + width * (cos(angle) * a + sin(angle) * b))
                self.colours.append((.52, .57, .48, 1))
                self.uv.append((.76 + .23 * i / 4, .012 + .225 * t))
                if i and j:
                    self.faces.append((k - 6, k - 5, k, k - 1))

    def build(self, name, mat):
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata(self.vertices, [], self.faces, shade_flat=False)
        mesh.uv_layers.new(name="Leaves")
        mesh.color_attributes.new(name="Tint", type="FLOAT_COLOR", domain="POINT")
        corners = np.empty(len(mesh.loops), np.int32)
        mesh.loops.foreach_get("vertex_index", corners)
        mesh.uv_layers[0].data.foreach_set("uv", np.asarray(self.uv, np.float32)[corners].ravel())
        mesh.color_attributes["Tint"].data.foreach_set("color", np.asarray(self.colours, np.float32).ravel())
        mesh.materials.append(mat)
        mesh.update()
        print(name, len(self.faces) * 2, "triangles")
        return mesh


class Face:
    def __init__(self, name, lip, triangles, stone):
        self.name = name
        self.collection = bpy.data.collections.new(name)
        bpy.context.scene.collection.children.link(self.collection)
        self.origin = Vector((lip[0], -lip[1], 0))
        side = np.sign(lip[1])
        self.angle = pi if side < 0 else 0
        # +Y is into the hill at either lip. Convert Godot's clockwise triangles.
        patch = triangles[np.abs(triangles[:, 0, 0] - lip[0]) < 19]
        patch = patch[np.abs(patch[:, 0, 2] - lip[1]) < 16]
        xyz = patch[:, ::-1, :].reshape(-1, 3)[:, [0, 2, 1]]
        xyz[:, 0] = (xyz[:, 0] - lip[0]) * side
        xyz[:, 1] = (lip[1] - xyz[:, 1]) * side
        vertices, indices = np.unique(xyz, axis=0, return_inverse=True)
        mesh = bpy.data.meshes.new(name + "Cliff")
        mesh.from_pydata(vertices.tolist(), [], indices.reshape(-1, 3).tolist())
        mesh.materials.append(stone)
        mesh.update()
        self.rock = BVHTree.FromPolygons(vertices, indices.reshape(-1, 3), all_triangles=True)
        self.link(mesh)

    def link(self, mesh):
        obj = bpy.data.objects.new(mesh.name, mesh)
        obj.location = self.origin
        obj.rotation_euler.z = self.angle
        self.collection.objects.link(obj)
        return obj

    def cliff(self, x, h):
        return self.rock.ray_cast((x, -5.2, h), INWARD, 10)[0]

    def vine(self, growth, x, top, bottom, lean, size, shadow=False):
        # Follow convex lips, then hang free instead of snapping into the recess.
        phase = U(0, tau)
        points = []
        if shadow:
            root = self.rock.ray_cast((x, U(.26, 2.8), 1.55), UP, 4)[0]
            if root is None:
                return
            top = root.z + .09
        n = max(4, ceil((top - bottom) / .17))
        tone = U(.31, .53) if shadow else U(.61, 1.03)
        for i in range(n + 1):
            t = i / n
            h = top - (top - bottom) * t
            dx = lean * t + .13 * sin(t * 6 + phase) + .033 * sin(5 * h)
            y = root.y if shadow else 10
            if not shadow:
                hit = self.cliff(x + dx, h)
                if hit:
                    y = hit.y - .09
                if not points:
                    if not hit:
                        continue
                    y += .18
                else:
                    # An abrupt depth jump is the other wall of the cleft.
                    # A tendril can turn over a ledge, never bridge that gap.
                    y = max(points[-1].y - .31, min(y, points[-1].y + .08))
            points.append(Vector((x + dx, y + .055 * sin(4.2 * h + phase), h)))
        if len(points) < 3:
            return
        growth.strip(points, Vector((.014, .004, 0)), 15, .64)
        for i, p in enumerate(points):
            side = 1 if i % 2 else -1
            length = size * U(.73, 1.21) * min(1, .55 + (len(points) - i) * .12)
            branch = Vector((side * U(.14, .68), U(-.52, .23), -1)) * length
            tile = 14 if shadow else RNG.choice((12, 13, 14))
            growth.shoot(p, branch, length * U(.81, 1.26), tile, tone * U(.74, 1.14), U(-.85, .85))
            if not shadow:
                leaf = Vector((-side * U(.035, .10), U(-.12, -.04), U(-.12, .025)))
                growth.shoot(p, leaf, leaf.length * U(.76, 1.12), RNG.randrange(6), tone, U(-1, 1))

    def mantle(self, growth, x, h, radius):
        # Rosettes wrap around exposed crags rather than stopping at the lip.
        for _ in range(round(74 * radius)):
            angle, r = U(0, tau), radius * RNG.random() ** .6
            hit = self.cliff(x + r * cos(angle), h + r * sin(angle) * .78)
            if not hit:
                continue
            size = U(.26, .54)
            branch = Vector((U(-.4, .4), U(-.25, -.04), U(-.39, .18)))
            growth.shoot(hit, branch, size, RNG.choice([12, 13, 14]), U(.54, 1.06), U(-1, 1))

    def thicket(self):
        growth = Growth()
        # Overlapping shoots anchored under the vault keep the cover continuous
        # even where a low branch in front leaves a pocket of open air.
        for _ in range(72):
            self.vine(growth, U(-2.45, 2.45), 0, U(-.1, .44), U(-.42, .42), .58, True)
        return growth

    def climbers(self):
        growth = Growth()
        # Separate fans spread out from fissures; don't mirror the two approaches.
        fans = [(-8, 6, 3), (-5, 8, 7), (-2.1, 6, 8), (-.3, 8, 9),
                (1.6, 5.3, 5), (4, 7, 11), (8, 5, 7), (11, 8, 5)] if self.angle else [
            (-10, 8, 7), (-6, 9, 8), (-3, 5, 11), (-1, 6.5, 8),
            (1.1, 8.5, 9), (3.2, 7, 5), (6, 5, 10), (9, 7, 6)]
        for centre, height, count in fans:
            for _ in range(count):
                x = centre + U(-1.05, 1.05)
                top = height + U(-.9, 1.2)
                end = U(.28, 2.65) if abs(x) < 2.3 else U(.1, top - .8)
                self.vine(growth, x, top, end, U(-1.67, 1.67), U(.31, .56))
        patches = [(-7, 3, 1.8), (-3.3, 5.4, 2), (.5, 4, 1.7), (3.8, 3, 2.4),
                   (5.3, 5.5, 1.6), (9, 2, 2)] if self.angle else [
            (-8, 5, 2.1), (-3.1, 2, 1.7), (-2.6, 4, 2.5), (-.9, 5, 1.6),
            (1.9, 4, 1.7), (4.2, 1.7, 1.4), (6, 5, 1.5)]
        for patch in patches:
            self.mantle(growth, *patch)
        return growth

    def root(self, x, y):
        p = Vector((x, y, -.11))
        ground, normal, _, _ = self.rock.ray_cast(p + UP * 2.44, -UP, 2.44)
        if ground:
            if normal.z < .57:
                return None
            p.z = ground.z - .08
        return p

    def bracken(self, growth, root, size):
        for i in range(RNG.randint(6, 11)):
            a = i * 2.4 + U(-.2, .2)
            length = size * U(.61, 1.14)
            reach = U(.48, .95)
            points = []
            for t in (0, .2, .4, .6, .8, 1):
                blade = radial(a) * reach * t ** 1.45 + UP * (1.45 * t - reach * 1.34 * t * t)
                points.append(root + length * blade)
            span = radial(a + pi / 2) * length * U(.22, .34)
            growth.strip(points, span, RNG.choice([6, 7]), U(.84, 1.31))

    def shrub(self, growth, p, scale):
        for j in range(11):
            a = j * 2.4 + U(-.3, .3)
            branch = radial(a) * U(.22, .68) + UP * U(.42, .94)
            tip = p + scale * branch
            growth.strip([p, tip], radial(a + pi / 2) * .014, 15, .58)
            for t in (.32, .57, .76, 1.0):
                spray = (radial(a + U(-1.5, 1.5)) * .31 + UP * U(.16, .41)) * scale
                growth.shoot(p.lerp(tip, t), spray, .51 * scale, RNG.choice([10, 11]), U(.65, 1.1), a)

    def briar(self, growth, p, reach, height):
        # Old brambles lean out of the shaded bank. A fork arches back down
        # under its own weight; only the youngest shoots point up.
        for _ in range(4):
            bend = radial(U(0, tau)) * U(.22, .55)
            arm = Vector((reach * U(.56, 1.13), U(-.91, .5), 0))
            lift = height * U(.78, 1.09)
            path = []
            for j in range(10):
                t = j / 9
                arch = lift * (1.68 * t - .79 * t * t)
                path.append(p + UP * arch + arm * t ** 1.48 + bend * sin(6 * t) * .4)
            growth.wood(path, .027)
            for j in range(3, 10):
                shoot = radial(U(0, tau)) * U(.28, .72) + arm * .14
                apex = path[j] + UP * U(.25, .65)
                elbow = apex + shoot * .38
                tip = apex + shoot + UP * U(-.4, .18)
                twig = [path[j].lerp(elbow, t).lerp(elbow.lerp(tip, t), t) for t in (0, .25, .5, .75, 1)]
                growth.wood(twig, .009)
                for tip in twig[2:]:
                    for angle in range(3):
                        spray = radial(angle * 2.09 + j) * U(.14, .39) + UP * U(-.23, .42)
                        growth.shoot(tip, spray, U(.25, .51), RNG.choice([10, 11]), U(.73, 1.18), U(-1.3, 1.3))

    def ground(self):
        growth = Growth()
        # Colonies of different ages, with satellites spilling into the litter.
        # Woody skeletons are offset to either side of the walkable centre.
        clumps = [(-4.3, -3.8, 1.3), (-1.62, -1.9, 1.49), (-.65, -.7, .92), (1.95, -2, 1.45),
                  (3.6, -3.6, .81), (6.5, -4.1, 1.7)] if self.angle else [
            (-6.3, -5.6, 1.44), (-2.7, -4.5, 1.19), (-1.1, -2, 1.12),
            (1.6, -1.27, 1.52), (2.6, -3.4, 1.2), (5.3, -5.6, 1.85)]
        for x, y, size in clumps:
            for _ in range(3):
                p = self.root(x + U(-.41, .41), y + U(-.45, .45))
                if p:
                    self.shrub(growth, p, size * U(.76, 1.09))
        for i in range(165):
            x = U(-12, 12) if i > 44 else U(-4, 4)
            y = U(-5, .65) if i < 45 else U(-11.5, -.7)
            scale = U(.29, .92) * (1.37 if i < 45 else 1)
            for j in range(RNG.randint(5, 9)):
                p = self.root(x + U(-1.28, 1.28), y + U(-1.1, 1.1))
                if not p:
                    continue
                if j == 0:
                    self.bracken(growth, p, scale * U(1.13, 1.86))
                elif j == 1 and RNG.random() < .16:
                    self.shrub(growth, p, scale * U(.81, 1.19))
                else:
                    height = scale * U(.39, 1.17) * (.63 if p.z > .3 else 1)
                    for k in range(3):
                        a = k * pi / 3 + U(-.32, .32)
                        bend = radial(a + pi / 2) * height * U(-.60, .60)
                        tip = UP * height * U(.73, 1.17)
                        growth.strip([p, p + tip * .52 + bend * .23, p + tip + bend],
                                     radial(a) * height * U(1.17, 1.83), RNG.choice([8, 8, 9]), U(.62, 1.0))
        banks = [(-3.45, -3.45, 2.85, 3.55), (2.18, -2.68, -1.76, 2.21),
                 (6.5, -4.6, -1.5, 2.84)] if self.angle else [
            (-2.46, -4.1, 1.68, 2.44), (2.2, -2.8, -2.95, 3.15), (5.1, -5.1, 2.05, 2.43)]
        for x, y, reach, height in banks:
            root = self.root(x, y)
            if root is not None:
                self.briar(growth, root, reach, height)
        return growth


def main():
    if not bpy.app.background:
        raise RuntimeError("Run in a separate background Blender process")
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.preferences.filepaths.save_version = 0
    mesh = np.fromfile(ROOT / "build/tmp/south_caves.f32", dtype="<f4")
    surface = mesh[4:].reshape(-1, 3, 3)
    foliage = material("Forest", OUT / "cave_leaves.png", True)
    rock = material("Karst", SCANS / "rock_face_03/textures/rock_face_03_diff_2k.jpg")
    floor = material("Humus", SCANS / "forest_leaves_02/textures/forest_leaves_02_diffuse_2k.jpg")
    for name, lip in zip(("North", "South"), mesh[:4].reshape(2, 2)):
        face = Face(name, lip, surface, rock)
        for role, plants in [("Thicket", face.thicket()), ("Ivy", face.climbers()), ("Understory", face.ground())]:
            face.link(plants.build(name + role, foliage)).select_set(True)
        soil = bpy.data.meshes.new(name + "Ground")
        soil.from_pydata([(-18, -16, 0), (18, -16, 0), (18, 16, 0), (-18, 16, 0)], [], [(0, 1, 2, 3)])
        soil.materials.append(floor)
        face.link(soil)
        camera = face.link(bpy.data.cameras.new(name + "Approach"))
        camera.location += Vector((0, 10 if face.angle else -10, 1.68))
        camera.data.lens = 26
        camera.rotation_euler = (pi / 2 + .12, 0, face.angle)
    bpy.ops.export_scene.gltf(filepath=str(OUT / "cave_growth.glb"), use_selection=True,
                              export_materials="NONE", export_animations=False, export_vertex_color="ACTIVE",
                              export_active_vertex_color_when_no_material=True)
    scene = bpy.context.scene
    scene.camera = camera
    scene.world = bpy.data.worlds.new("Skylight")
    scene.world.color = (.38, .45, .55)
    sun = bpy.data.lights.new("Afternoon", "SUN")
    sun.energy = 2.1
    sun.angle = .14
    key = bpy.data.objects.new("Afternoon", sun)
    scene.collection.objects.link(key)
    key.rotation_euler = (.52, -.69, .32)
    for obj in bpy.context.selected_objects:
        obj.select_set(False)
    for area in bpy.context.screen.areas:
        if area.type == "VIEW_3D":
            area.spaces.active.region_3d.view_perspective = "CAMERA"
            area.spaces.active.overlay.show_overlays = False
            area.spaces.active.shading.type = "MATERIAL"
    bpy.ops.file.pack_all()
    source = ROOT / "outputs/Cuevas.blend"
    source.parent.mkdir(exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(source), compress=True)


if __name__ == "__main__":
    main()
