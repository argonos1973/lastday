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
    x = s * 0.80
    wall = box("Coachroof side", (x, 1.65, 1.92), (.095, 1.00, 2.10), cream)
    for z in (1.25, 1.92, 2.59):
        cutter = rod("Cut", (x-.2, 1.82, z), (x+.2, 1.82, z), .22, steel, 36)
        mod = wall.modifiers.new("Opening", "BOOLEAN")
        mod.object, mod.operation = cutter, "DIFFERENCE"
        bpy.context.view_layer.objects.active = wall
        bpy.ops.object.modifier_apply(modifier=mod.name)
        bpy.data.objects.remove(cutter, do_unlink=True)
        ring("Portlight", (x+s*.052, 1.82, z), .225, .034, brass, (1, 0, 0))
    box("Sheer trim", (x+s*.051, 1.24, 1.92), (.045, .09, 2.14), wood)
    box("Berth", (s*.52, 1.30, 2.10), (.50, .18, 1.72), green, .075)
    box("Bolster", (s*.52, 1.42, 2.72), (.44, .14, .34), linen, .06)
    for z in (1.05, 1.92, 2.79):
        rod("Stanchion", (s*.64, 2.21, z), (s*.64, 2.33, z), .026, brass)
    rod("Handrail", (s*.64, 2.33, 1.00), (s*.64, 2.33, 2.84), .046, wood)
box("Coachroof", (0, 2.13, 1.92), (1.72, .14, 2.24), green, .07)
box("Roof cap", (0, 2.20, 1.92), (1.63, .06, 2.18), cream, .035)
box("Forward bulkhead", (0, 1.65, 2.96), (1.62, 1.00, .08), cream)
box("Aft bulkhead", (-.34, 1.65, .90), (0.96, 1.00, .11), wood)
box("Companionway jamb", (0.78, 1.65, .90), (.12, 1.00, .13), wood)
for y in (1.38, 1.50, 1.62, 1.74):
    box("Louvre", (-.34, y, .836), (.56, .052, .045), brass)
box("Hatch coaming", (0, .70, -.55), (.95, .2, .75), green)
for i in range(6):
    box("Hatch slat", (-.385+i*.154, .82, -.55), (.144, .06, .70), wood, .008)
rod("Hatch pull", (-.17, .87, -.76), (.17, .87, -.76), .022, brass)
box("Binnacle", (0, .98, -3.58), (.24, .90, .27), green)
wheel_parts = [ring("Helm", (0, 1.52, -3.69), .34, .038, wood, (0, 0, 1))]
for i in range(8):
    a = i * math.tau / 8
    wheel_parts.append(rod("Spoke", (0, 1.52, -3.69),
                           (.40*math.cos(a), 1.52+.40*math.sin(a), -3.69), .021, brass))
anchor_parts = [rod("Stock", (-.30, 1.26, 5.24), (.30, 1.26, 5.24), .035, steel),
                rod("Shank", (0, 1.26, 4.95), (0, 1.26, 5.84), .048, steel),
                ring("Shackle", (0, 1.26, 4.95), .078, .02, brass, (0, 1, 0))]
for s in (-1, 1):
    anchor_parts.append(rod("Fluke", (0, 1.26, 5.84), (s*.36, 1.38, 5.48), .062, steel))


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


wheel = combine(wheel_parts, "Wheel", (0, 1.52, -3.69))
anchor = combine(anchor_parts, "Anchor", (0, 1.26, 5.2))
combine([o for o in bpy.context.scene.objects if o not in (wheel, anchor)], "Deckhouse")
bpy.ops.export_scene.gltf(filepath=str(OUT), export_format="GLB")
