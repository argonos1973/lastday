"""Blender --background --factory-startup --python tools/blender/create_field_camp.py

Original modular scenery, in metres. +Z faces the player in Godot. One
surface per module; UV2 selects the finish in field_camp.gdshader.
"""
from math import cos, pi, sin
from pathlib import Path
from random import Random

import bpy
import bmesh
from mathutils import Vector


OUT = Path(__file__).resolve().parents[2] / "assets/models/environment/field_camp"
CONCRETE, FRAME, STUD, REFLECTOR, HAZARD, SIGN, GLASS, WOOD, RUBBER, GRIT, CHART = range(11)
pieces = []
kit = []


def part(finish, vertices, faces, bevel=0, shade=1):
    pieces.append((finish, vertices, faces, bevel, shade))


def box(finish, center, size, bevel=0, shade=1):
    vertices = [tuple(a + .5 * b * d for a, b, d in zip(center, size, (x, y, z)))
                for z in (-1, 1) for x, y in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
    part(finish, vertices, [(0, 1, 2, 3), (4, 5, 6, 7)] +
         [(i, (i+1) % 4, (i+1) % 4 + 4, i+4) for i in range(4)], bevel, shade)


def drum(finish, center, radius, depth, vertical=False, sides=6):
    vertices = []
    for sign in (-1, 1):
        for i in range(sides):
            x, y = radius*cos(i*2*pi/sides), radius*sin(i*2*pi/sides)
            z = sign*depth*.5
            vertices.append(Vector(center) + Vector((x, z, y) if vertical else (x, y, z)))
    part(finish, vertices, [range(sides), range(sides, sides*2)] +
         [(i, (i+1) % sides, (i+1) % sides + sides, i+sides) for i in range(sides)])


def spar(a, b, width):
    # Square tube in the transverse plane, with mitres hidden by the collars.
    axis = (Vector(b) - Vector(a)).normalized()
    cross = Vector((-axis.y, axis.x, 0))
    points = [Vector(p) + (cross*x + Vector((0, 0, z)))*(.5*width)
              for p in (a, b) for x, z in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
    part(FRAME, points, [(i, (i+1) % 4, (i+1) % 4 + 4, i+4) for i in range(4)])


def finish_mesh(name, foliage=False):
    data = bpy.data.meshes.new(name)
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("Metres")
    tag = bm.loops.layers.uv.new("Finish")
    for material, points, faces, bevel, tone in pieces:
        verts = [bm.verts.new((x, -z, y)) for x, y, z in points]
        # Bevel may reuse face slots; don't index by creation order.
        old = set(bm.faces)
        for face in faces:
            bm.faces.new([verts[i] for i in face])
        if bevel:
            edges = {e for v in verts for e in v.link_edges}
            bmesh.ops.bevel(bm, geom=list(edges) + verts, offset=bevel, segments=1, affect="EDGES")
        group = [face for face in bm.faces if face not in old]
        if not foliage:
            bmesh.ops.recalc_face_normals(bm, faces=group)
        bm.normal_update()
        for face in group:
            nx, ny, nz = face.normal
            for loop in face.loops:
                x, y, z = loop.vert.co
                if foliage:
                    u, v = x, z
                elif material == CHART:
                    u, v = .5 + x/3.68, .5 + (z-2.13)/1.84
                elif material == SIGN:
                    # The sign has the same proportions on the two sides of a gate.
                    u = .5 + (x + (.34 if name == "Portal" else 0)) * (1 if ny < 0 else -1) / (2.06 if name == "Portal" else 1.48)
                    v = .5 + (z - (1.118 if name == "Portal" else 3.94)) / (.77 if name == "Portal" else .54)
                elif abs(nz) > .75:
                    u, v = x, y
                else:
                    u, v = (x if abs(ny) > abs(nx) else y), z
                loop[uv].uv = (u, 1-v)
                loop[tag].uv = (material, 1-tone)
    bm.to_mesh(data)
    bm.free()
    pieces.clear()
    data.update()
    data.calc_loop_triangles()
    obj = bpy.data.objects.new(name, data)
    bpy.context.collection.objects.link(obj)
    kit.append(obj)
    print("FIELD", name, len(data.loop_triangles), "triangles")


def wall():
    # The broad battered footing, narrower web and coping all fit inside the
    # original 1.42 x 1.90 collision section. The panel pitch is 3.90 m.
    profile = [(-.13, .696), (.29, .696), (.54, .483), (1.756, .483)]
    section = [(y, z) for y, z in profile] + [(y, -z) for y, z in reversed(profile)]
    n = len(section)
    part(CONCRETE, [(x, y, z) for x in (-1.945, 1.945) for y, z in section],
         [range(n), range(n, n*2)] + [(i, (i+1) % n, (i+1) % n+n, i+n) for i in range(n)], .022)
    box(RUBBER, (0, .86, 0), (3.924, 1.99, .89))
    box(RUBBER, (0, 1.754, 0), (3.87, .036, .95))
    box(CONCRETE, (0, 1.831, 0), (3.89, .138, 1.09), .024, 1.19)
    for side in (-1, 1):
        for x in (-1.82, 1.82):
            box(FRAME, (x, 1.136, side*.49), (.145, 1.247, .081), .009)
            for y in (.647, 1.018, 1.64):
                drum(STUD, (x, y, side*.531), .029, .025)
            box(REFLECTOR, (x, 1.446, side*.532), (.07, .142, .007))
    finish_mesh("Panel")

    # Reversible end pier. The summit has open pedestrian returns, so keep
    # every face finished and the widest edge within 62 cm of the pivot.
    box(CONCRETE, (0, .16, 0), (1.23, .58, 1.23), .039)
    box(CONCRETE, (0, 1.13, 0), (1.14, 1.54, 1.14), .029, 1.12)
    box(FRAME, (0, 1.861, 0), (1.182, .146, 1.182), .016)
    box(STUD, (0, 1.942, 0), (1.23, .046, 1.23), .013)
    for side in (-1, 1):
        for other in (-1, 1):
            box(FRAME, (other*.537, 1.119, side*.537), (.123, 1.524, .123), .009)
        for axis in (0, 2):
            for finish, y, length, h, depth in [(FRAME, 1.06, .42, 1.29, .594),
                                                 (HAZARD, .982, .36, 1.054, .609),
                                                 (REFLECTOR, 1.6, .23, .095, .609)]:
                p, size = [0, y, 0], [length, h, length]
                p[axis], size[axis] = side*depth, .042 if finish == FRAME else .019
                box(finish, p, size, .006)
    finish_mesh("Pier")

    # Both faces are finished: east/west gates and rotated entrances share it.
    x = 1.437
    for side in (-1, 1):
        box(HAZARD, (x, 1.129, side*.496), (.595, 1.225, .065), .014)
        box(SIGN, (-.34, 1.118, side*.498), (2.06, .77, .055), .016)
        for cx in (-1.312, .632, 1.212, 1.66):
            for y in (.797, 1.439):
                drum(STUD, (cx, y, side*.528), .018, .02)
    box(FRAME, (x, 1.909, 0), (.47, .061, .55), .014)
    drum(FRAME, (x, 1.988, 0), .18, .108, True, 12)
    drum(GLASS, (x, 2.162, 0), .13, .248, True, 12)
    drum(FRAME, (x, 2.29, 0), .16, .043, True, 12)
    for i in range(6):
        a = i*pi/3
        drum(FRAME, (x+.147*cos(a), 2.16, .147*sin(a)), .012, .28, True, 4)
    finish_mesh("Portal")


def tent():
    # Cantilever over the rolled flap. Mount in canvas space, not on the ground.
    box(FRAME, (0, 3.915, 4.167), (1.565, .644, .159), .018)
    box(SIGN, (0, 3.94, 4.249), (1.48, .54, .036), .008)
    for x in (-.694, .694):
        for y in (3.72, 4.16):
            drum(STUD, (x, y, 4.268), .016, .025)
    box(FRAME, (0, 3.602, 4.344), (.78, .068, .41), .014)
    box(GLASS, (0, 3.523, 4.399), (.537, .104, .13), .024)
    for x in (-.27, -.137, 0, .137, .27):
        box(FRAME, (x, 3.513, 4.464), (.014, .142, .021))
    box(FRAME, (0, 3.453, 4.407), (.582, .026, .178))
    # Fit between the three pairs of windows. Keep the chart behind the
    # rear collider and the lamp above the ceiling used by gameplay.
    drum(FRAME, (0, 5.48, -1.27), .048, 10.85)
    for z in (-5.98, -2.83, .22, 3.36):
        for side in (-1, 1):
            arch = [(0, 5.48), (2.67, 3.68), (3.10, 2.95), (3.63, 1.41), (4.45, -.05)]
            for (x, y), (x2, y2) in zip(arch, arch[1:]):
                spar((x*side, y, z), (x2*side, y2, z), .062)
                if x > 0:
                    drum(STUD, (x*side, y, z), .062, .095)
        drum(FRAME, (0, 5.48, z), .097, .13)
    for x in (-.43, .43):
        spar((0, 5.47, .22), (x, 3.39, .22), .019)
    box(FRAME, (0, 3.37, .22), (1.24, .115, .282), .026)
    box(GLASS, (0, 3.255, .22), (1.08, .135, .206), .036)
    for i in range(-3, 4):
        box(FRAME, (i*.18, 3.241, .22), (.017, .145, .224))
    for z in (.10, .34):
        box(FRAME, (0, 3.179, z), (1.16, .026, .028))
    box(WOOD, (0, 2.13, -6.50), (3.99, 2.08, .074), .025)
    box(CHART, (0, 2.13, -6.45), (3.68, 1.84, .008))
    for x in (-1.905, 1.905):
        box(FRAME, (x, 2.13, -6.48), (.085, 2.13, .105))
        for y in (1.17, 3.09):
            drum(STUD, (x, y, -6.42), .025, .023)
    for x in (-1.69, -.2, .2, 1.69):
        box(FRAME, (x, 3.025, -6.441), (.093, .135, .024), .009)
        drum(STUD, (x, 3.055, -6.423), .015, .021)
    finish_mesh("Badge")

    rng = Random(53)
    box(RUBBER, (0, -.009, 5.54), (1.72, .041, 2.85))
    for i in range(14):
        box(WOOD, (0, .015, 4.22+i*.203), (rng.uniform(1.78, 1.83), .043, .192), .006, rng.uniform(.72, 1.18))
    for x in (-.737, .737):
        box(FRAME, (x, .035, 5.54), (.061, .011, 2.844))
        for i in range(7):
            drum(STUD, (x, .042, 4.22+i*.406), .014, .009, True)
    finish_mesh("Duckboard")


def cover():
    rng = Random(996)
    for i in range(30):
        a = i*2.4
        t = (i/30)**.65
        d = Vector((cos(a), 0, sin(a)))
        w = Vector((-sin(a), 0, cos(a)))*rng.uniform(.012, .029)
        start = d*(t*.093) + Vector((0, -.082, 0))
        h = rng.uniform(.76, 1.06)*(1-.57*t*t)
        mid = d*(t*.247) + Vector((0, h*.63, 0))
        tip = d*(t*.508) + Vector((0, h, 0)) + w*rng.uniform(-4, 4)
        part(0, [start-w, start+w, mid-w*.68, mid+w*.68, tip],
             [(0, 1, 3, 2), (2, 3, 4)], shade=rng.uniform(.61, 1.33))
        if i < 4:
            part(1, [tip-w*.6, tip+w*.6, tip+(tip-mid)*.43], [(0, 1, 2)])
    finish_mesh("Tussock", True)

    for i, size in enumerate([.41, .232, .135, .085, .068, .05, .037]):
        a = 2.4*i
        centre = Vector((cos(a), 0, sin(a))) * (.0 if not i else rng.uniform(.36, .61))
        points = []
        for y, r in [(-.24, .78), (.15, 1.), (.53, .64)]:
            for j in range(6):
                angle = j*pi/3 + y*.47
                points.append(centre+Vector((cos(angle)*r*rng.uniform(.8, 1.13),
                                            y+rng.uniform(-.13, .13), sin(angle)*r*.78))*size)
        part(GRIT, points, [range(6), range(12, 18)] +
             [(k+j, k+(j+1) % 6, k+(j+1) % 6+6, k+j+6)
              for k in (0, 6) for j in range(6)], shade=rng.uniform(.67, 1.22))
    finish_mesh("Scree")


if __name__ == "__main__":
    bpy.ops.object.select_all(action="DESELECT")
    wall()
    tent()
    cover()
    for module in kit:
        module.select_set(True)
    bpy.ops.export_scene.gltf(filepath=str(OUT / "field_camp.glb"), use_selection=True,
                              export_animations=False, export_materials="NONE", export_texcoords=True)
