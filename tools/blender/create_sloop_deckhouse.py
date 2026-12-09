"""Deck furniture only; the animated hull and sails remain the game's sloop."""
import math
from pathlib import Path

import bpy
from mathutils import Vector

OUT = Path(__file__).resolve().parents[2] / "assets/models/props/sloop_deckhouse.glb"
bpy.ops.wm.read_factory_settings(use_empty=True)


def material(name, rgb, metal=0, rough=.42):
    m = bpy.data.materials.new(name)
    m.diffuse_color = (*rgb, 1)
    m.use_nodes = True
    bs = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    for key, val in (("Base Color", (*rgb, 1)), ("Metallic", metal), ("Roughness", rough)):
        bs.inputs[key].default_value = val
    return m


cream = material("Ivory enamel", (.86, .80, .61))
green = material("Petrol enamel", (.023, .115, .112))
wood = material("Varnished iroko", (.32, .115, .038))
brass = material("Weathered brass", (.68, .42, .14), .74)
steel = material("Galvanized steel", (.26, .32, .34), .78)
linen = material("Sailcloth", (.72, .66, .46), rough=.85)


def point(x, y, z):
    return Vector((x, -z, y))


def bevel(o, r):
    mod = o.modifiers.new("Soft edges", "BEVEL")
    mod.width, mod.segments = r, 3
    bpy.ops.object.modifier_apply(modifier=mod.name)
    normals = o.modifiers.new("Normals", "WEIGHTED_NORMAL")
    bpy.ops.object.modifier_apply(modifier=normals.name)


def box(name, p, dims, mat, r=.025):
    bpy.ops.mesh.primitive_cube_add(size=1, location=point(*p))
    o = bpy.context.object
    o.name = name
    o.dimensions = (dims[0], dims[2], dims[1])
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    o.data.materials.append(mat)
    if r:
        bevel(o, r)
    return o


def rod(name, a, b, radius, mat, verts=16):
    a, b = point(*a), point(*b)
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=radius,
                                        depth=(b-a).length, location=(a+b)*.5)
    o = bpy.context.object
    o.name = name
    o.rotation_euler = (b-a).to_track_quat("Z", "Y").to_euler()
    o.data.materials.append(mat)
    return o


def ring(name, p, radius, thickness, mat, axis):
    bpy.ops.mesh.primitive_torus_add(location=point(*p), major_segments=36, minor_segments=8,
                                     major_radius=radius, minor_radius=thickness)
    o = bpy.context.object
    o.name = name
    o.rotation_euler = point(*axis).to_track_quat("Z", "Y").to_euler()
    o.data.materials.append(mat)
    return o


for s in (-1, 1):
    x = s * 1.30
    wall = box("Coachroof side", (x, 1.65, 2.60), (.11, 2.15, 3.65), cream)
    for z in (1.40, 2.65, 3.90):
        cutter = rod("Cut", (x-.24, 2.02, z), (x+.24, 2.02, z), .26, steel, 36)
        mod = wall.modifiers.new("Opening", "BOOLEAN")
        mod.object, mod.operation = cutter, "DIFFERENCE"
        bpy.context.view_layer.objects.active = wall
        bpy.ops.object.modifier_apply(modifier=mod.name)
        bpy.data.objects.remove(cutter, do_unlink=True)
        ring("Portlight", (x+s*.058, 2.02, z), .265, .038, brass, (1, 0, 0))
    box("Sheer trim", (x+s*.055, 1.15, 2.60), (.05, .10, 3.73), wood)
    box("Berth", (s*.84, 1.30, 2.85), (.68, .18, 2.00), green, .075)
    box("Bolster", (s*.84, 1.43, 3.62), (.58, .15, .40), linen, .06)
    for z in (1.05, 2.60, 4.15):
        rod("Stanchion", (s*1.12, 3.00, z), (s*1.12, 3.17, z), .030, brass)
    rod("Handrail", (s*1.12, 3.17, 1.00), (s*1.12, 3.17, 4.22), .050, wood)
box("Coachroof", (0, 2.82, 2.60), (2.72, .18, 3.80), green, .08)
box("Roof cap", (0, 2.93, 2.60), (2.58, .08, 3.66), cream, .04)
ring("Mast collar", (0, 3.00, 2.62), .17, .038, brass, (0, 1, 0))
box("Forward bulkhead", (0, 1.65, 4.45), (2.60, 2.15, .10), cream)
box("Aft bulkhead port", (-.55, 1.65, .78), (1.50, 2.15, .11), wood)
box("Aft bulkhead starboard", (1.21, 1.65, .78), (.18, 2.15, .11), wood)
box("Companionway lintel", (.66, 2.60, .78), (.88, .20, .12), wood)
box("Companionway jamb", (1.09, 1.63, .78), (.08, 2.05, .13), wood)
box("Companionway jamb", (.23, 1.63, .78), (.08, 2.05, .13), wood)
for y in (1.38, 1.52, 1.66, 1.80):
    box("Louvre", (-.55, y, .715), (.76, .055, .045), brass)
box("Cabin sole", (0, .55, 2.60), (2.42, .09, 3.55), wood, .018)
box("Galley cabinet", (-.82, .94, 1.12), (.78, .72, .72), wood, .035)
box("Galley worktop", (-.82, 1.325, 1.12), (.84, .08, .78), cream, .025)
box("Galley stove", (-.95, 1.39, 1.18), (.38, .045, .34), steel, .018)
ring("Galley sink", (-.58, 1.39, 1.02), .15, .028, brass, (0, 1, 0))
box("Galley locker", (-1.15, 1.86, 1.12), (.24, .78, .72), wood, .025)
box("Hatch coaming", (0, .82, -1.0), (1.10, .22, .85), green)
for i in range(7):
    box("Hatch slat", (-.45+i*.15, .96, -1.0), (.14, .065, .78), wood, .008)
rod("Hatch pull", (-.20, 1.02, -1.24), (.20, 1.02, -1.24), .024, brass)
box("Binnacle", (0, 1.15, -4.58), (.30, 1.05, .32), green)
wheel_parts = [ring("Helm", (0, 1.78, -4.70), .42, .042, wood, (0, 0, 1))]
for i in range(8):
    a = i * math.tau / 8
    wheel_parts.append(rod("Spoke", (0, 1.78, -4.70),
                           (.48*math.cos(a), 1.78+.48*math.sin(a), -4.70), .023, brass))
anchor_parts = [rod("Stock", (-.38, 1.50, 6.92), (.38, 1.50, 6.92), .040, steel),
                rod("Shank", (0, 1.50, 6.55), (0, 1.50, 7.62), .055, steel),
                ring("Shackle", (0, 1.50, 6.55), .09, .022, brass, (0, 1, 0))]
for s in (-1, 1):
    anchor_parts.append(rod("Fluke", (0, 1.50, 7.62), (s*.45, 1.65, 7.18), .070, steel))


def combine(parts, name, pivot=None):
    bpy.ops.object.select_all(action="DESELECT")
    for obj in parts:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    bpy.ops.object.join()
    obj = bpy.context.object
    obj.name = name
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    if pivot:
        bpy.context.scene.cursor.location = point(*pivot)
        bpy.ops.object.origin_set(type="ORIGIN_CURSOR")
    return obj


wheel = combine(wheel_parts, "Wheel", (0, 1.78, -4.70))
anchor = combine(anchor_parts, "Anchor", (0, 1.50, 6.85))
combine([o for o in bpy.context.scene.objects if o not in (wheel, anchor)], "Deckhouse")
bpy.ops.export_scene.gltf(filepath=str(OUT), export_format="GLB")
