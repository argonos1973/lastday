"""Shared fittings and finishes for Salinas. Coordinates are Godot metres, +Y up."""
from math import cos, pi, sin

import bpy
import numpy as np
from mathutils import Vector as V

from create_rescue_helicopter import (
    ALU, BLACK, DARK, ROOT, STEEL, WHITE, X, Y, Z, blender, body, box, label, mats, packed_image, tube,
)

COAST = ROOT / "assets/models/environment/east_coast"
NAVY, INK, RED, YELLOW, GOLD = "183748", "172631", "c0301d", "f7b632", "e2ab55"
ROPE, GREEN = "bfa37a", "087669"


def light_mount(name, at):
    """Keep the Godot light source on its fitting when the model changes."""
    marker = bpy.data.objects.new(name, None)
    marker.location = blender(V(at))
    bpy.context.scene.collection.objects.link(marker)
    return marker


def finish(wood=False):
    """Seamless sawn grain or salt-streaked enamel, multiplied by the vertex paint."""
    rng = np.random.default_rng(186)
    y, x = np.indices((512, 512), dtype=np.float32)

    def grain(w, h):
        a = rng.normal(size=(h, w))
        u, v = x*w/512, y*h/512
        i, j = u.astype(int), v.astype(int)
        k, l = (i+1) % w, (j+1) % h
        u, v = u-i, v-j
        return ((1-u)*a[j, i]+u*a[j, k])*(1-v) + ((1-u)*a[l, i]+u*a[l, k])*v

    flecks = grain(512, 512)
    field = grain(12, 15)
    if wood:
        stain = .88 + .055*field + .064*grain(9, 235) + .065*flecks
        stain -= .074*np.sin(y*pi/4+1.7*grain(7, 9)) + .21*(grain(17, 360) > 1.35)
        tint = [1, .97, .95]
    else:
        runs = grain(147, 8)
        stain = .964 + .026*field + .023*runs + .036*flecks + .025*grain(57, 59)
        stain -= .25*(flecks+field*.52+runs*.45 > 2.45)
        tint = [1, 1, 1]
    rgba = np.ones((512, 512, 4), dtype=np.float32)
    rgba[:, :, :3] = np.clip(stain[:, :, None]*tint, .07, 1)
    tex = next(n for n in mats["Woodland"].node_tree.nodes if n.type == "TEX_IMAGE")
    tex.image = packed_image("SalinasOak" if wood else "MarinePrimer", rgba)
    mats["Woodland"].name = tex.image.name
    mats["Acrylic"].use_backface_culling = False


def letter(text, at, height, direction=-X, pigment=WHITE):
    label(text, lambda u, v: V(at)+(direction*u+Y*v)*height, pigment)


def ring(c, u, v, radius, thickness, rgb, part=body, n=28, finish="Matte"):
    tube([V(c)+radius*(u*cos(i*2*pi/n)+v*sin(i*2*pi/n)) for i in range(n+1)],
         thickness, rgb, finish, n=8, part=part, caps=False)


def lifering(at, direction=-X):
    c = V(at)
    ring(c, direction, Y, .47, .095, "ea5025")
    ring(c, direction, Y, .605, .021, ROPE)
    for d in (direction, -direction, Y, -Y):
        e = direction if d.y else Y
        tube([c+d*.466+e*a for a in [-.074, .074]], .102, WHITE, "Matte", 10)
        tube([c+d*.55, c+d*.612], .021, WHITE)


def cleat(at):
    c = V(at)
    box(c, (.83, .09, .47), STEEL, "Alloy", bevel=.035)
    for side in [-1, 1]:
        p = c+X*(side*.225)
        tube([p, p+Y*.34, p+Y*.43], [.13, .12, .17], INK, n=12)
    tube([c+Y*.31-X*.5, c+Y*.31+X*.5], .078, INK)


def export(path, objects):
    for obj in bpy.context.scene.objects:
        obj.select_set(obj in objects)
    bpy.context.view_layer.update()
    bpy.ops.export_scene.gltf(filepath=str(path), export_format="GLB", use_selection=True,
                              export_yup=True, export_animations=False, export_apply=True, export_extras=True)
    triangles = sum(len(f.vertices)-2 for o in objects if o.type == "MESH" for f in o.data.polygons)
    print(path.name, triangles, "triangles,", path.stat().st_size, "bytes")
