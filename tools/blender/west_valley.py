"""Blender 4.2, background only. The solids also author the headless collision GLB."""
from math import cos, pi, sin, tau
from pathlib import Path
from random import Random
import json
import re

import bmesh
import bpy
from mathutils import Matrix, Vector


ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "assets/models/environment"
SOURCE = ROOT / "outputs/Valle-Oeste"
RNG = Random(80313)
UP = Vector((0, 1, 0))
BOX = [(0, 1, 2, 3), (4, 7, 6, 5), (0, 4, 5, 1), (1, 5, 6, 2),
       (2, 6, 7, 3), (3, 7, 4, 0)]
VILLAGE_HOUSES = ((-54, -57), (-26, -48), (24, -45), (46, -36), (62, -14),
                  (-63, -19), (-39, -17), (-25, 1), (28, 1), (52, 9), (-59, 16),
                  (-37, 29), (23, 25), (50, 37), (-63, 47), (-24, 55), (26, 62))
# Pigment in sRGB and substrate index in UV.x. Godot adds the same tiling
# scans already used in the village, rather than embedding them in each prop.
PALETTE = {
    "concrete": ("b2ad9f", 0), "lip": ("d7d3be", 0), "silt": ("716e60", 0),
    "tar": ("474844", 0), "lime": ("e7d9b9", 1), "ochre": ("d2a06e", 1),
    "brick": ("9a573c", 1), "flint": ("918575", 1), "walnut": ("63442e", 2),
    "wood": ("9e774f", 2), "cedar": ("773b2e", 2), "cut": ("dcb27a", 2),
    "iron": ("3b4240", 3), "jade": ("4f837c", 3), "oxide": ("ad4624", 3),
    "rust": ("79462e", 3), "steel": ("808b87", 3), "amber": ("e3a42d", 3),
    "zinc": ("617473", 4), "tiles": ("ad5837", 4), "slate": ("505b63", 4),
    "verdigris": ("47857e", 4), "ink": ("191f20", 5), "ivory": ("fff1ca", 5),
    "gold": ("d9aa51", 5), "red": ("ce3423", 5),
}


def xyz(p):
    return (p[0], -p[2], p[1])


def linear(hex_rgb):
    return tuple((int(hex_rgb[k:k+2], 16) / 255) ** 2.2 for k in (0, 2, 4))


class Batch:
    def __init__(self):
        self.points, self.faces, self.finishes = [], [], []

    def add(self, points, faces, finish):
        start = len(self.points)
        self.points.extend(xyz(v) for v in points)
        self.faces.extend(tuple(i + start for i in face) for face in faces)
        self.finishes.extend([finish] * len(points))

    def bake(self, name, art):
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata(self.points, [], self.faces)
        bm = bmesh.new()
        bm.from_mesh(mesh)
        bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
        bm.to_mesh(mesh)
        bm.free()
        if art:
            uv = mesh.uv_layers.new(name="Substrate")
            paint = mesh.color_attributes.new(name="Paint", type="FLOAT_COLOR", domain="POINT")
            for i, (rgb, _) in enumerate(self.finishes):
                paint.data[i].color = (*rgb, 1)
            for loop in mesh.loops:
                uv.data[loop.index].uv = (self.finishes[loop.vertex_index][1] / 8, 0)
            mesh.materials.append(bpy.data.materials["Paint"])
        obj = bpy.data.objects.new(name, mesh)
        bpy.context.collection.objects.link(obj)
        return obj


class Site:
    """Y is the game vertical, Z points down the valley. Work in local metres."""
    def __init__(self):
        self.shell, self.trim, self.collision = Batch(), Batch(), Batch()
        self.shift = Vector()
        self.rotation = Matrix.Identity(3)

    def pivot(self, at=(0, 0, 0), yaw=0):
        self.shift = Vector(at)
        self.rotation = Matrix.Rotation(yaw, 3, 'Y')

    def part(self, vertices, faces, paint, solid=True, detail=False):
        verts = [self.shift + self.rotation @ Vector(v) for v in vertices]
        rgb, kind = PALETTE[paint]
        tone = RNG.uniform(.82, 1.08)
        finish = (tuple(min(1, c*tone) for c in linear(rgb)), kind)
        (self.trim if detail else self.shell).add(verts, faces, finish)
        if solid:
            self.collision.add(verts, faces, None)

    def box(self, centre, span, paint, solid=True, detail=False, rotation=None):
        x, y, z = (v*.5 for v in span)
        verts = [Vector((u, v, w)) for v in (-y, y) for u, w in ((-x, -z), (x, -z), (x, z), (-x, z))]
        self.part([Vector(centre) + (rotation @ p if rotation else p) for p in verts],
                  BOX, paint, solid, detail)

    def trim_box(self, centre, span, paint):
        self.box(centre, span, paint, False, True)

    def beam(self, a, b, width, paint, solid=False, detail=True, depth=None):
        a, b = Vector(a), Vector(b)
        self.box((a+b)*.5, (width, (b-a).length, depth or width), paint, solid, detail,
                 UP.rotation_difference(b-a).to_matrix())

    def tube(self, a, b, radius, paint, n=12, solid=False, detail=True, tip=None):
        a, b = Vector(a), Vector(b)
        rot = UP.rotation_difference(b-a)
        points = [end + rot @ Vector((r*cos(i*tau/n), 0, r*sin(i*tau/n)))
                  for end, r in ((a, radius), (b, tip if tip is not None else radius)) for i in range(n)]
        faces = [(i, (i+1) % n, (i+1) % n + n, i+n) for i in range(n)]
        self.part(points, faces + [tuple(range(n)), tuple(range(n, n*2))], paint, solid, detail)

    def words(self, text, centre, height, paint="ivory", yaw=0):
        font = bpy.data.curves.new(text, 'FONT')
        font.body, font.align_x, font.align_y = text, 'CENTER', 'CENTER'
        font.size, font.extrude, font.resolution_u = height, .008, 3
        obj = bpy.data.objects.new(text, font)
        bpy.context.collection.objects.link(obj)
        bpy.context.view_layer.update()
        mesh = obj.to_mesh()
        turn = Matrix.Rotation(yaw, 3, 'Y')
        self.part([Vector(centre) + turn @ p.co for p in mesh.vertices],
                  [tuple(p.vertices) for p in mesh.polygons], paint, False, True)
        obj.to_mesh_clear()
        bpy.data.objects.remove(obj, do_unlink=True)


def dam(b):
    # Battered gravity blocks, galleries on the dry face, six radial gates.
    for i in range(-11, 11):
        z = i*16
        profile = [(-5, -52), (32, -52), (5, -.86), (-5, -.86)]
        # One bay is hollow: the original crown carries the road over the
        # upstream entrance. Never export a hidden solid across the lock.
        if i != -5:
            b.part([(x, y, zz) for zz in (z, z+16) for x, y in profile], BOX, "concrete")
        b.beam((29, -45.1, z), (5, -.65, z), .55, "silt", detail=False)
        b.box((0, -.46, z+8), (11.6, .92, 16.0), "tar")
        for side in (-1, 1):
            b.box((side*5.49, .43, z+8), (.54, 1.25, 16), "lip")
            b.trim_box((side*5.49, 1.08, z+8), (.68, .11, 16), "silt")
            b.trim_box((side*4.18, .012, z+8), (.13, .018, 15.9), "ivory")
            b.trim_box((side*5.81, -.82, z+8), (.36, .43, 16), "silt")
        for k in (2, 10):
            b.trim_box((0, .014, z+k), (.14, .02, 3), "ivory")
        if i % 2 == 0:
            b.tube((-5, .9, z), (-5, 6.6, z), .105, "iron", 10, True, False, .055)
            b.beam((-5, 6.5, z), (-3.8, 6.9, z), .095, "steel")
            b.trim_box((-3.7, 6.88, z), (.78, .15, .37), "iron")
            b.trim_box((-3.65, 6.78, z), (.63, .07, .29), "ivory")
        if -3 <= i < 3:
            b.beam((38, -43, z+8), (8, -5, z+8), 1.5, "silt", True, False, 13.5)
            b.box((8, -4.2, z+8), (4, 8, 14.0), "jade")
            for y in range(-7, 0, 2):
                b.box((10.14, y, z+8), (.33, .39, 13.9), "iron", False, False)
            for k in (3, 8, 13):
                b.beam((10.3, -8, z+k), (10.3, -.16, z+k), .36, "oxide", detail=False)
    for i in range(-3, 4):
        z = i*16
        b.part([(x, y, zz) for zz in (z-1.25, z+1.25)
                for x, y in ((4, -49), (49, -49), (10.8, 1.5), (4, 1.5))], BOX, "lip")
        b.box((7.4, 1.7, z), (7.6, .65, 3.05), "concrete")
    for z in (-53, 53):
        b.box((6, 3.65, z), (9, 9.2, 6.5), "concrete")
        b.box((6, 7.3, z), (10, 2.15, 7.3), "ink")
        for k in range(-3, 4):
            b.trim_box((11.1, 7.3, z+k), (.2, 2.3, .13), "lip")
        b.box((6, 8.58, z), (11, .58, 8.2), "oxide")
    for x in (5.3, 10.1):
        b.box((x, 2.2, 0), (.26, .45, 108), "iron", False)
        for z in (-19, -7):
            b.beam((x, 2.2, z), (x, 12, z+1), .61, "amber", True, False)
            b.beam((x, 2.4, z+3), (x, 11.4, z+1), .32, "amber", detail=False)
            b.box((x, 2.58, z+1.3), (.91, .7, 4), "oxide")
            b.tube((x, 11.4, z), (x, 11.4, z+9), .085, "iron")
        b.box((x, 12.25, -12), (.95, 1.35, 16), "amber")
    b.box((7.8, 12.4, -13), (6.4, 1.12, 4.7), "oxide")
    for z in (-18, -6):
        b.beam((5, 12.6, z), (11, 12.6, z), .65, "amber", detail=False)
    b.words("VALDEBRUMA   /   1968", (5.95, -.46, 99), 1.03, yaw=pi/2)
    for z in (76, 88, 100):
        nodes = [(5, -4, z), (16, -14, z), (33, -35.5, z), (40, -36.8, z), (65, -36.8, z)]
        for a, c in zip(nodes, nodes[1:]):
            b.tube(a, c, 2.11, "jade", 20, True, False)
            axis = (Vector(c)-Vector(a)).normalized()
            for j in range(0, int((Vector(c)-Vector(a)).length), 5):
                p = Vector(a)+axis*j
                b.tube(p-axis*.14, p+axis*.14, 2.28, "iron", 20)
        for x in (38, 49, 60):
            b.box((x, -43, z), (2.5, 11, 5.6), "concrete")
    lock(b)


def lock(b):
    # A deep concrete caisson on the downstream face. The two gates drop
    # into wet wells under the keel, leaving the full navigation width.
    b.pivot((0, 0, -72))
    for side in (-1, 1):
        b.box((18, -25.5, 7*side), (48, 50, 2), "concrete")
        b.box((24, -.48, 7*side), (36, .46, 2.12), "lip")
        for x in (8, 40):
            b.box((x, -24, 7.82*side), (3.4, 52, 3.94), "silt")
            b.box((x, 2.35, 7.82*side), (4, .76, 4.6), "lip")
            b.box((x, 3.6, 7.82*side), (2.65, 1.8, 2.45), "jade")
            b.box((x, 4.68, 7.82*side), (2.89, .38, 2.76), "rust")
            for i in range(5):
                b.trim_box((x, 3.31+i*.14, side*6.58), (1.9, .06, .09), "iron")
            for edge in (-1, 1):
                b.box((x+edge*.61, -23.5, side*5.83), (.28, 50, .25), "iron")
        for x in (13, 19, 25, 31, 36):
            b.box((x, -23, side*5.93), (.46, 45, .31), "walnut")
            b.box((x, .28, side*6.12), (.1, 1.24, .12), "amber")
            for level in range(5, 43, 5):
                b.trim_box((x, -level, side*5.74), (.5, .26, .09), "ivory")
        for h in (.21, .83):
            b.beam((10, h, side*6.12), (38, h, side*6.12), .085, "amber")
        for x in (21.8, 22.7):
            b.tube((x, -45, side*5.71), (x, .74, side*5.71), .065, "steel")
        for i in range(108):
            y = -44+i*.41
            b.tube((21.8, y, side*5.71), (22.7, y, side*5.71), .042, "oxide", 6)
        for x, direction in ((-6.3, -1), (42, 1)):
            b.box((x, -2.5, side*7), (.5, 2.4, 2.2), "oxide")
            for k in range(4):
                b.trim_box((x+direction*.28, -3.4+.59*k, side*7), (.12, .18, 2.18), "ivory")
    for x, y, direction in ((-6.2, 1.5, -1), (42, -39.5, 1)):
        for side in (-1, 1):
            b.box((x, y, side*6.93), (1, 3, 3.25), "ink")
            b.words("ESCLUSA", (x+direction*.52, y+.48, side*6.93), .54, "ivory", direction*pi/2)
            b.words("AUTO", (x+direction*.52, y-.43, side*6.93), .66, "gold", direction*pi/2)
    b.pivot()


def sluice(b):
    # Local origin is the moving top edge, not the centre of the wet well.
    b.box((0, -23, 0), (.74, 46, 11.76), "jade")
    for side in (-1, 1):
        for i in range(19):
            b.box((side*.42, -.5-2.44*i, 0), (.19, .24, 11.55), "iron", False)
        for z in (-5.35, -2.68, 0, 2.68, 5.35):
            b.box((side*.4, -22, z), (.22, 44, .24), "rust", False)
        for y in (-.27, -37.8):
            b.box((side*.55, y, 0), (.14, .54, 11.4), "amber", False)
            for k in range(-5, 6):
                b.box((side*.64, y, k), (.08, .56, .4), "ink", False,
                      rotation=Matrix.Rotation(.46, 3, 'X'))


def quay(b):
    # Narrow fingers leave the thalweg free even with a boat alongside.
    for side in (-1, 1):
        x = side*1.37
        b.box((x, -.25, -7), (.25, .33, 14), "walnut")
        for z in (-2, -7, -12, -15):
            b.tube((x, -6, z), (x, .48, z), .15, "wood", 9, True, False)
            b.tube((x, .33, z), (x, .52, z), .165, "iron")
            b.beam((x, -1.87, z), (x, -.34, z+1.9), .14, "cedar")
    for i in range(54):
        b.box((0, -.085, -.15-i*.30), (RNG.uniform(3, 3.17), .165, .292), "wood", False)
    b.collision.add([(x, y, z) for y in (-.19, 0) for x, z in
                     ((-1.53, -16.2), (1.53, -16.2), (1.53, 0), (-1.53, 0))], BOX, None)
    for z in (-5, -10, -14):
        for side in (-1, 1):
            b.tube((side*1.63, -.38, z), (side*1.92, -.38, z), .42, "tar")
            b.tube((side*1.84, -.38, z), (side*1.94, -.38, z), .18, "walnut")


def pitched(b, x, y, z, w, d, rise, paint, broken=False):
    # Two real roof sheets, tiled ridges and exposed rafters at missing bays.
    for side in (-1, 1):
        length = d*.62 if side == 1 and broken else d
        mid = z-(d-length)*.5
        a, c = (x, y+rise, mid), (x+w*side, y, mid)
        b.beam(a, c, .21, paint, True, False, length*2)
        for dz in (-length, length):
            b.beam((x, y+rise-.12, mid+dz), (x+w*side, y-.12, mid+dz), .25, "walnut")
        for i in range(int(2*d)):
            dz = z-d+i+.4
            if dz <= mid+length:
                b.beam((x, y+rise+.1, dz), (x+w*side, y+.1, dz), .048, paint)
            elif i % 3 == 1:
                b.beam((x, y+rise-.18, dz), (x+w*side, y-.25, dz), .21, "walnut", True)
    b.tube((x, y+rise, z-d), (x, y+rise, z+d), .22, paint, 8, False, False)


def hall(b):
    b.box((0, -.38, -7), (25, .84, 41), "concrete")
    for side in (-1, 1):
        x = side*12
        # The service road enters through the eastern loading door.
        for z, length in ((-16, 22), (9, 8)):
            b.box((x, 2.1, z), (.53, 4.4, length), "brick")
        b.box((x, 11.3, -7), (.62, 1.65, 40), "brick")
        b.box((x, 4.75, -7), (.86, 1, 40), "concrete")
        for z in range(-27, 14, 5):
            b.box((x, 6, z), (.95, 12.2, 1), "lip")
            if z >= 13:
                continue
            for dz in (1.23, 2.5, 3.77):
                b.trim_box((x, 8, z+dz), (.21, 5.6, .15), "iron")
            for y in (6.5, 8, 9.5):
                b.trim_box((x, y, z+2.5), (.18, .15, 4.6), "iron")
        z = -7+side*20
        b.box((0, 6, z), (24, 12.4, .46), "brick")
        for x in range(-12, 13, 4):
            b.box((x, 6, z), (.76, 12.3, .83), "concrete")
    b.box((0, 12.32, -7), (25.6, .56, 41.6), "zinc")
    for z in (-20, -8, 4):
        b.box((0, 12.95, z), (16, 1.4, 4), "iron")
        b.box((0, 13.8, z), (16.5, .32, 4.4), "zinc")
        for x in range(-7, 8):
            b.trim_box((x, 13, z+2.03), (.14, 1.16, .15), "steel")
        # Vertical Kaplan generator, bolted flange, exciter and governor.
        for y, r, h, colour in ((.06, 3.75, .33, "amber"), (.39, 3.16, 1.83, "jade"),
                                 (2.22, 3.32, .33, "iron"), (2.55, 2.87, .28, "oxide"),
                                 (2.83, 1.5, .88, "steel"), (3.71, .94, .43, "jade")):
            b.tube((0, y, z), (0, y+h, z), r, colour, 32, True, False)
        for k in range(24):
            x, dz = 3.1*cos(k*tau/24), 3.1*sin(k*tau/24)
            b.tube((x, 2.48, z+dz), (x, 2.68, z+dz), .09, "gold", 6)
        for side in (-1, 1):
            b.tube((side*2.6, 1.6, z), (side*5, 1.6, z), .32, "oxide", 12, True)
            b.tube((side*5, .06, z), (side*5, 1.6, z), .32, "oxide", 12, True)
    b.words("CENTRAL  //  V-03", (12.51, 11.38, -.5), 1.12, yaw=pi/2)
    for z in (-7, -5):
        b.box((0, 9.12, z), (23.9, 1.12, .65), "amber")
    for i in range(7):
        z = -22+i*1.4
        b.box((10.8, 1.18, z), (1, 2.26, 1.34), "jade")
        b.trim_box((10.28, 1.7, z), (.06, .5, .9), "ink")
        for k in (-.28, 0, .28):
            b.tube((10.22, 1.2, z+k), (10.34, 1.2, z+k), .07, "red" if k else "amber")


def arch(b, x, z, y, r, turn):
    for j in range(14):
        ring = [(r+add, (j+step)*pi/14) for add, step in ((0, 0), (.5, 0), (.5, 1), (0, 1))]
        b.part([(x+u*cos(a)*turn+v*(1-turn), y+u*sin(a), z+v*turn+u*cos(a)*(1-turn))
                for v in (-.39, .39) for u, a in ring], BOX, "lip")


def chapel(b):
    b.box((0, 7.86, 0), (7.3, 18.8, 7.3), "flint")
    for idx, (height, width) in enumerate(((9.8, 7.65), (16.4, 8.2), (17.1, 7.9), (24.6, 8.5), (25.2, 8.7))):
        b.box((0, height, 0), (width, .55, width), "lime" if idx % 2 else "lip")
    for side in (-1, 1):
        for cross in (-1, 1):
            b.box((side*3.02, 20.8, cross*3.02), (1.36, 7.48, 1.36), "flint")
            b.box((side*3.02, 22, cross*3.02), (1.7, .43, 1.7), "lime")
            b.tube((side*3.7, 25.3, cross*3.7), (side*3.7, 27.7, cross*3.7), .48, "lip", 8, False, False, .04)
        arch(b, 0, side*3.33, 21.78, 2.38, 1)
        arch(b, side*3.33, 0, 21.78, 2.38, 0)
        for x in (-2.96, 2.96):
            b.box((x, 8.2, side*3.64), (.6, 16.5, .6), "lip")
        # Clock dials on the water and village sides.
        b.tube((0, 13.05, side*3.62), (0, 13.05, side*3.94), 2.4, "iron", 40, False, False)
        b.tube((0, 13.05, side*3.9), (0, 13.05, side*3.97), 2.1, "lime", 40, False, False)
        for i in range(12):
            a = i*tau/12
            b.beam((1.58*cos(a), 13.05+1.58*sin(a), side*4),
                   (1.97*cos(a), 13.05+1.97*sin(a), side*4), .126, "ink")
        for x, y in ((1.55*side, -.41), (-.38*side, 1.16)):
            b.beam((0, 13.05, side*4.04), (x, 13.05+y, side*4.04), .16, "ink")
    b.beam((-3.16, 22.64, 0), (3.16, 22.64, 0), .55, "walnut", True, False)
    b.tube((0, 19.5, 0), (0, 22.55, 0), 1.46, "gold", 24, True, False, .48)
    b.tube((0, 19.5, 0), (0, 19.83, 0), 1.58, "rust", 24, False, False)
    b.tube((0, 18.89, 0), (0, 20, 0), .22, "iron")
    for y, r, high, top in ((25.4, 5.63, 27.1, 3.88), (27.1, 3.88, 34.4, .54), (34.4, .65, 35.4, .15)):
        b.tube((0, y, 0), (0, high, 0), r, "verdigris", 8, True, False, top)
    b.box((0, 36.16, 0), (.22, 3.3, .22), "gold", False)
    b.box((0, 36.73, 0), (1.95, .22, .22), "gold", False)
    pitched(b, 0, 8.2, -14.65, 8.1, 11.7, 4.52, "tiles", True)
    for x in (-7.45, 7.45):
        b.box((x, 2.34, -14.6), (.67, 5.7, 22.53), "flint")
        for i in range(6):
            z = -3.47-i*4.5
            b.box((x, 3.5, z), (1.5, 9.2, 1.39), "flint")
            b.box((x, 8.01, z-2.1), (.78, .85, 4.6), "lime")
            if i < 5:
                arch(b, x, z-2.26, 6.1, 1.49, 0)
    b.box((0, 3.2, -25.78), (15, 9.7, .8), "flint")
    for x in (-5.4, 5.4):
        b.box((x, 3.2, -3.45), (4.3, 9.7, .8), "flint")


def village(b):
    chapel(b)
    for i, (x, z) in enumerate(VILLAGE_HOUSES):
        h = z*.066
        b.pivot((x, h, z), RNG.uniform(-.32, .32) + (pi/2 if i % 3 else pi))
        w, d = RNG.uniform(3.65, 5.75), RNG.uniform(4.65, 7.5)
        top = RNG.uniform(5.3, 8.8) if i % 5 else 4.6
        paint = RNG.choice(["lime", "flint", "ochre", "brick"])
        for side in (-1, 1):
            b.box((side*w, top*.5-1.7, 0), (.35, top+3.5, d*2), paint)
            b.box((0, top*.5-2.96, d*side), (w*2, top+1.0, .36), paint)
            for k in (-1, 0, 1):
                b.box((w*k*.83, top-1.1, d*side), (w*.36, 2.68, .38), paint)
            b.box((0, top-.18, d*side), (w*2, .69, .38), paint)
            b.part([(a, y, d*side+v) for v in (-.18, .18)
                    for a, y in ((-w, top), (w, top), (0, top+1.92))],
                   [(0, 1, 2), (3, 4, 5), (0, 1, 4, 3), (1, 2, 5, 4), (2, 0, 3, 5)], paint)
            for k in (-1, 1):
                b.trim_box((k*w*.42, top-2.43, (d+.07)*side), (w*.52, .16, .58), "lip")
                b.trim_box((k*w*.42, top-1.41, d*side), (.1, 1.88, .24), "walnut")
                b.trim_box((k*w*.49, top-1.57, d*side), (w*.32, .09, .22), "walnut")
        pitched(b, 0, top+.03, 0, w+.48, d+.55, 2.14, "slate" if i in (2, 6, 7, 12) else "tiles", i % 4 == 0)
        b.box((w*.57, top+.44, d*.52), (.91, 4.6, .81), "brick")
        b.box((w*.57, top+2.74, d*.52), (1.2, .25, 1.03), "lip")
    b.pivot()
    for k in range(6):
        z = -49 + k*26
        b.tube((5, -5, z), (5, 7.8+k*1.28, z), .23, "walnut", 10, True, False, .13)
        b.box((5, 7.52+k*1.28, z), (3.52, .2, .16), "wood")
        for x in (3.49, 4.34, 5.66, 6.51):
            b.tube((x, 7.6+k*1.28, z), (x, 7.94+k*1.28, z), .102, "jade", 8)


def bench(b, x, z, y=0):
    b.box((x, y+.84, z), (2.8, .12, .93), "wood")
    for u in (-1.21, 1.21):
        for v in (-.35, .35):
            b.box((x+u, y+.41, z+v), (.12, .88, .12), "iron")


def pier(b):
    for side in (-1, 1):
        b.box((side*1.29, -.29, -15), (.28, .36, 30), "walnut")
        for z in range(-4, -31, -5):
            x = side*1.53
            b.tube((x, -5.5, z), (x, .54, z), .17, "walnut", 12, True, False)
            b.tube((x, .34, z), (x, .48, z), .18, "steel")
            b.beam((x, -1.6, z), (x, -.33, z+2.6), .17, "wood")
    for i in range(100):
        b.box((0, -.076, -.15-i*.3), (RNG.uniform(3.12, 3.24), .15, .292), "wood", False)
    b.collision.add([(x, y, z) for y in (-.22, 0) for x, z in
                     ((-1.6, -30), (1.6, -30), (1.6, 0), (-1.6, 0))], BOX, None)
    b.box((0, -.11, -32), (12, .22, 4), "wood")
    for x in (-5.77, 5.77):
        for z in (-30.24, -33.76):
            b.tube((x, -6, z), (x, .79, z), .21, "walnut", 12, True, False)
            b.tube((x, .48, z), (x, .72, z), .23, "oxide")
        for j in range(3):
            b.tube((x*.7, .04, -32), (x*.7, .04, -31.36), .28+j*.02, "rust", 16)
    for z in (-30.2, -33.75):
        b.box((0, -.34, z), (12.1, .37, .38), "walnut")


def sawmill(b):
    b.box((0, -.38, -20), (28.5, .84, 21), "concrete")
    for x in (-13, 13):
        for z in (-10, -15, -20, -25, -30):
            b.box((x, 3.46, z), (.58, 7, .58), "walnut")
            b.beam((x, 4.8, z), (x*.74, 6.88, z), .32, "wood")
            b.box((x, .52, z), (.94, 1.2, .94), "silt")
        b.box((x, 1.37, -20), (.28, 2.8, 20), "cedar")
        for i in range(72):
            if RNG.random() > .18:
                b.trim_box((x, 5.8, -10-i*.278), (.24, RNG.uniform(1.5, 3.4), .256), "cedar")
    b.box((0, 3.22, -30), (26, 6.52, .35), "cedar")
    pitched(b, 0, 6.96, -20, 14, 10.78, 3.84, "zinc")
    for z in (-10, -15, -20, -25, -30):
        b.box((0, 6.76, z), (26.8, .32, .32), "wood")
        for i in range(-4, 4):
            x = i*3
            b.beam((x, 6.76, z), (x+1.5, 10.36-abs(x+1.5)*.267, z), .22, "walnut")
            b.beam((x+3, 6.76, z), (x+1.5, 10.36-abs(x+1.5)*.267, z), .22, "walnut")
    b.box((0, 5.86, -9.9), (16, 1.75, .33), "cedar")
    b.words("MADERAS   ROBLEDO", (0, 5.93, -9.71), 1.14)
    bench(b, -2, -12)
    for x in (4, 6.1):
        b.box((x, .87, -21), (.21, .34, 13), "oxide")
        for z in range(-27, -14, 3):
            b.box((x, .39, z), (.18, .79, .21), "iron")
    for z in range(-27, -14):
        b.tube((4, .94, z), (6.1, .94, z), .14, "steel")
    b.box((7, 1.5, -24), (1.44, 3.18, 1.98), "jade")
    b.tube((5.7, 1.4, -24), (5.8, 1.4, -24), 1.35, "steel", 40, True, False)
    for row in range(4):
        for i in range(7-row):
            x = -8+i*.76+row*.38
            z = RNG.uniform(-18.7, -17.65)
            b.tube((x, .43+row*.68, z-10), (x, .43+row*.68, z), .39, "walnut", 10, True, False)
            b.tube((x, .43+row*.68, z), (x, .43+row*.68, z+.02), .34, "cut", 10)
    # Cyclone sawdust separator, vents and discharge chute.
    for x in (-19, -25):
        b.tube((x, 0, -23), (x, 9, -23), 2.79, "silt", 24, True, False)
        b.tube((x, 9, -23), (x, 14, -23), 1.05, "rust", 24, True, False, 2.58)
        b.tube((x, 14, -23), (x, 18, -23), 2.58, "oxide", 24, True, False)
        b.tube((x, 18, -23), (x, 19.2, -23), 2.78, "zinc", 24, True, False, .61)
        b.tube((x, 19, -23), (x, 21, -23), .61, "iron", 12, True, False)
        b.tube((x, 7, -23), (x, 7.45, -23), 2.83, "oxide", 24)
    b.tube((-18, 16, -23), (-9, 8, -22), .49, "rust", 12, True, False)
    b.tube((-25, 16, -23), (-18, 16, -23), .49, "rust", 12, True, False)


def lodge(b, power):
    b.pivot((0 if power else -15, 0, -18))
    b.box((0, -.3, 0), (14.4, .69, 13), "concrete")
    wall = "lime" if power else "wood"
    for side in (-1, 1):
        b.box((6.7*side, 2.05, -.5), (.36, 4.24, 11.24), wall)
        for x in (1.8, 6.1):
            b.box((side*x, 2.06, 5), (1.48, 4.22, .34), wall)
        b.box((side*3.9, .5, 5), (3.08, 1.08, .32), wall)
        b.box((side*3.9, 3.5, 5), (3.08, 1.32, .32), wall)
        for i in (-1, 0, 1):
            b.trim_box((side*3.9+i*.78, 1.9, 5.04), (.097, 2, .24), "jade")
        b.trim_box((side*3.9, 1.96, 5.04), (3.06, .11, .24), "jade")
        b.trim_box((side*3.9, .97, 5.09), (3.56, .16, .66), "lip")
        b.box((side*6.12, 1.6, 6.6), (.21, 3.4, .21), "jade")
    b.box((0, 2.08, -6), (13.4, 4.24, .41), wall)
    b.box((0, 3.48, 5), (2.2, 1.32, .36), wall)
    b.box((0, 3.41, 6.5), (14, .24, 3.3), "jade")
    b.trim_box((0, 3.41, 8.08), (8, .81, .24), "jade")
    b.words("VALDEBRUMA   /   CONTROL" if power else "SAN MIGUEL   /   EMBARCADERO",
            (0, 3.45, 8.217), .41)
    if power:
        b.box((0, 4.19, -.5), (14, .37, 11.8), "concrete")
        b.box((0, 4.44, -.5), (14.4, .25, 12.17), "jade")
        for i in range(6):
            x = -4+i*1.5
            b.box((x, 1.21, -5), (1.47, 2.41, 1.2), "jade")
            b.trim_box((x, 1.6, -4.38), (1.3, 1.41, .09), "silt")
            for j in (-.36, 0, .36):
                b.tube((x+j, 1.8, -4.33), (x+j, 1.8, -4.28), .14, "ivory")
                b.tube((x+j, 1.2, -4.33), (x+j, 1.2, -4.21), .061, "red")
        for side in (-1, 1):
            b.tube((5+side, 4.54, -3), (5+side, 5.36, -3), .32, "iron")
        b.tube((-5, 4.5, -4), (-5, 16, -4), .11, "red", 8, True, False)
        for h in (12, 14, 15):
            b.beam((-6.2, h, -4), (-3.8, h, -4), .11, "steel", detail=False)
    else:
        pitched(b, 0, 4.06, -.5, 7.35, 6.1, 2.14, "tiles")
        for z in (-6, 5):
            b.part([(x, y, z+v) for v in (-.18, .18)
                    for x, y in ((-6.69, 4), (6.69, 4), (0, 6.18))],
                   [(0, 1, 2), (3, 4, 5), (0, 1, 4, 3), (1, 2, 5, 4), (2, 0, 3, 5)], wall)
        b.box((-4.6, 4.35, -4), (1.1, 5.9, 1.08), "brick")
        b.box((-4.6, 7.4, -4), (1.4, .29, 1.35), "lip")
    bench(b, -2, 2.5)
    for i in range(3):
        b.box((5.7, .41, -1+1.12*i), (1.38, .8, 1.04), "wood")
        for x in (5.3, 6.1):
            b.trim_box((x, .42, -1+1.12*i), (.063, .84, 1.068), "iron")


def sign(b, label):
    for x in (-1.31, 1.31):
        b.box((x, .98, 0), (.14, 2.84, .14), "walnut")
    b.box((0, 2.14, .12), (3.22, .72, .093), "jade")
    b.trim_box((0, 2.44, .173), (3.06, .034, .015), "ivory")
    b.words(label, (0, 2.1, .185), .275)
    b.box((0, 1.49, .12), (3.22, .43, .083), "wood")
    b.words("P I S T A   O E S T E", (0, 1.49, .177), .18, "ink")


def switchback(b):
    b.box((0, -9.19, 24), (3.6, .38, 3.6), "wood")
    b.pivot((0, 0, 0))
    for i, length in enumerate((22.2, 24.2)):
        if i:
            b.pivot((1.8, -9, 24), pi/2)
        # A smooth collision ramp sits at the tread nosings. The capsule
        # must be able to ascend without jumping on every timber joint.
        profile = [(0, 0), (length, -9), (length, -9.3), (0, -.30)]
        b.collision.add([b.shift + b.rotation @ Vector((x, y, z))
                         for x in (-1.5, 1.5) for z, y in profile], BOX, None)
        for j in range(54):
            b.box((0, -j/6-.12, length*(j+.5)/54), (3, .19, length/54-.01), "wood", False)
        for side in (-1, 1):
            x = 1.43*side
            for j in range(10):
                z = length*j/9
                b.box((x, -j+.52, z), (.15, 1.36, .15), "walnut")
                if j in (2, 4, 6, 8):
                    b.box((x, -j-6.4, z), (.27, 13, .27), "walnut")
            for offset, paint in ((-.24, "walnut"), (.57, "rust"), (1.16, "wood")):
                b.beam((x, offset, 0), (x, -9+offset, length), .15, paint, offset > 0, False)
    b.pivot()
    for a, c in (((-1.46, -7.89, 22.1), (-1.46, -7.89, 25.46)),
                 ((-1.46, -7.89, 25.46), (1.8, -7.89, 25.46))):
        b.beam(a, c, .16, "wood", True, False)
        b.beam(a, (a[0], -18.5, a[2]), .19, "walnut", True, False)


def cascade(b, cliff):
    """Broken ledges keyed into the north wall, in metres from the plunge pool."""
    rng = Random(int(cliff["origin"][0]*31 + cliff["origin"][2]))
    rand = rng.uniform
    grid = cliff["grid"]
    width, drop = cliff["half_width"], cliff["drop"]

    def bed(x, z):
        u, v = 8+x/4, 3+z/4
        i, j = int(u), int(v)
        u, v = u-i, v-j
        if u+v <= 1:
            return grid[j][i]*(1-u-v) + grid[j][i+1]*u + grid[j+1][i]*v
        return grid[j+1][i+1]*(u+v-1) + grid[j+1][i]*(1-u) + grid[j][i+1]*(1-v)

    def buttress(side, left, right, z, depth, toe, crown, retreat, pitch, core=1.32):
        # Offset fracture planes with a flared toe and a sloping, eroded cap.
        # No part crosses the centre of the chute or seals the spring above it.
        ring = [(0, .36), (.18, .09), (.72, 0), (.94, .16), (1, .69),
                (.88, .92), (.6, 1), (.27, .92), (.07, .8)]
        ring = [(u+rand(-.08, .08), v+rand(-.09, .09)) for u, v in ring]
        lean = rand(-.16, .16)
        span, height = right-left, crown-toe
        verts, faces = [], []
        n = len(ring)
        for layer, (t, scale) in enumerate([(0, .94), (.24, 1.02), (.79, .94), (1, .69)]):
            for k, (u, v) in enumerate(ring):
                x = left + span*(.5 + (u-.5)*scale + t*lean + rand(-.054, .054))
                f = t + rand(-.09, .09) * min(1, 10/height)
                pz = z + depth*((v-.79)*scale + rand(-.072, .072)) - retreat*f
                x = max(x, core + max(0, pz)*1.03 + max(0, -pz-4)*1.3)
                y = toe + height*f + pitch*(x-left)
                verts.append((side*x, y, pz))
                if layer:
                    a, c = n*layer+k, n*layer+(k+1) % n
                    faces.extend([(a-n, c-n, c), (a-n, c, a)])
        faces.extend([tuple(range(n)), tuple(range(3*n, 4*n))])
        b.part(verts, faces, rng.choice(["silt", "flint", "slate"]))

    dip = rand(-.23, .22)
    for side in (-1, 1):
        offset = width*rand(.56, .94)
        # Separate spurs follow the surveyed crest rather than a level parapet.
        while offset < 22:
            length = rand(4.2, 9.8)
            x = (offset + length*.47)*side
            crest = bed(x, -4) + rand(-1.8, 2.4)
            toe = min(bed(x, 2), crest-6) - 3.5
            front = rand(.2, 3.1)
            buttress(side, offset, offset+length, front, 8, toe, crest, rand(2.4, 4.6), dip*side)
            for _ in range(3):
                shelf = rand(.08, .92)
                cap = toe + (crest-toe)*shelf
                start = offset+rand(-2.7, 1.4)
                buttress(side, start, start+rand(3.3, 9.7), front+rand(.08, 1.5)-shelf*3,
                         6.9, max(toe-1, cap-rand(3.5, 10)), cap, rand(.35, 2.1), dip*side)
            offset += length*rand(.64, .92)
        for _ in range(32):
            x, z = rand(width-.6, 21), rand(.5, 7.3)
            r = rand(.41, 2.7)
            h = bed(side*x, z)
            buttress(side, x-r, x+r, z, r*1.8, h-r*1.25, h+r*rand(.33, 1.1), r*.34, dip*side)
    # Each shelf crosses the inclined sheet and ties back into the flank.
    # Leave the thalweg and the downstream swimming lane clear.
    side = rng.choice((-1, 1))
    for i, top in enumerate([1, rand(.60, .86), rand(.29, .54), rand(.08, .21)]):
        cap = top*drop + (rand(.34, 1.1) if i == 0 else 0)
        toe = cap - min(rand(.12, .26)*drop, 5.3)
        left = rand(.88, 1.86)
        outer = width + rand(2.1, 4.4)
        pitch = rand(-.18, .28)
        front = -4*toe/drop + rand(.92, 1.46)
        buttress(side, left, outer, front, 4.1, toe, cap, 4*(cap-toe)/drop, pitch, .64)
        for _ in range(4):
            x = left + rand(.56, 2.3)
            ledge = rand(toe, cap) + pitch*(x-left)
            buttress(side, x, outer, -4*ledge/drop+rand(1.1, 2.1),
                     3.5, ledge-rand(.8, 3.2), ledge+rand(.25, 1.4), .67, pitch, .84)
        side = -side


def export(path, objects):
    bpy.ops.object.select_all(action='DESELECT')
    for obj in objects:
        obj.select_set(True)
    bpy.ops.export_scene.gltf(filepath=str(OUT / path), use_selection=True, export_animations=False,
                              export_materials="NONE", export_active_vertex_color_when_no_material=True,
                              export_vertex_color="ACTIVE")


def main():
    if not bpy.app.background:
        raise RuntimeError("Use a separate background Blender process")
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.preferences.filepaths.save_version = 0
    mat = bpy.data.materials.new("Paint")
    mat.use_nodes = True
    nodes = mat.node_tree.nodes
    colours = nodes.new("ShaderNodeVertexColor")
    colours.layer_name = "Paint"
    bsdf = next(n for n in nodes if n.type == "BSDF_PRINCIPLED")
    mat.node_tree.links.new(colours.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = .84
    models = {"Dam": dam, "Hall": hall, "Belfry": village, "Mill": sawmill, "Steps": switchback, "Pier": pier,
              "Power": lambda b: lodge(b, True), "Landing": lambda b: lodge(b, False),
              "ValleySign": lambda b: sign(b, "VALDEBRUMA"), "MillSign": lambda b: sign(b, "ASERRADERO"),
              "LaunchSign": lambda b: sign(b, "SAN MIGUEL"), "TurbineSign": lambda b: sign(b, "CENTRAL"),
              "Quay": quay, "Sluice": sluice}
    cliffs = json.loads((SOURCE / "escarpes.json").read_text())
    for i, cliff in enumerate(cliffs):
        models[f"Cascade{i}"] = lambda b, spec=cliff: cascade(b, spec)
    art, physics = [], []
    for name, build in models.items():
        site = Site()
        build(site)
        art.append(site.shell.bake(name, True))
        if site.trim.faces:
            art.append(site.trim.bake(name+"Trim", True))
        physics.append(site.collision.bake(name+"-colonly", False))
    export("west_landmarks.glb", art)
    export("west_landmarks_physics.glb", physics)
    for obj in physics:
        bpy.data.objects.remove(obj, do_unlink=True)
    survey = (ROOT / "scripts/WestTerrain.gd").read_text()
    for i, obj in enumerate(art):
        name = obj.name.removesuffix("Trim")
        key = "MILL_QUAY" if name == "Quay" else name.upper()
        match = re.search(rf"const {key} := Vector3\(([^)]+)\)", survey)
        pos = tuple(map(float, match[1].split(","))) if match else (-3100+(i//2)*6, 20, 120)
        if name.startswith("Cascade"):
            pos = cliffs[int(name[7:])]["origin"]
        if name == "Sluice":
            pos = (-3672, 50.5, 112)
        if name in ("Sluice", "Quay"):
            other = obj.copy()
            bpy.context.collection.objects.link(other)
            other.location = xyz((-3640, 5, 112) if name == "Sluice" else (-3568, 11.2, 240))
        obj.location = xyz(pos)
    bpy.context.scene.world = bpy.data.worlds.new("Valdebruma")
    bpy.context.scene.world.color = (.46, .54, .63)
    bpy.ops.object.light_add(type="SUN", rotation=(.57, -.32, .17))
    bpy.context.object.data.energy = 2.35
    for area in bpy.context.screen.areas:
        if area.type == 'VIEW_3D':
            view = area.spaces.active
            view.region_3d.view_location = xyz((-3680, 36, 184))
            view.region_3d.view_distance = 345
            view.clip_end = 16000
            view.shading.color_type = 'VERTEX'
            view.overlay.show_overlays = False
    SOURCE.mkdir(exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(SOURCE / "Valdebruma.blend"), compress=True)


if __name__ == "__main__":
    main()
