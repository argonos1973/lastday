"""Blender --background --factory-startup --python tools/blender/create_village_joinery.py

Small facade kit for VillageArchitecture. Author in metres facing +Z (Godot).
The origin of each wall fitting is its contact point on the *outside* wall.
"""
import json
import random
import struct
from math import cos, sin, tau, sqrt
from pathlib import Path

import bmesh
import bpy

OUT = Path(__file__).resolve().parents[2] / "assets/models/environment/village/village_joinery.glb"
OUT.parent.mkdir(exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
rng = random.Random(5741)
PAINT = "65766a"
OAK = "886549"
IRON = "393936"
METAL = "726150"
DARK = "211e1a"
STONE = "b9ac92"
verts, faces, colours = [], [], []


def strip(rings, finishes):
    """Stitch profile rings, cap ends, keep the patina per face."""
    start = len(verts)
    n = len(rings[0])
    for ring in rings:
        verts.extend((x, -z, y) for x, y, z in ring)
    for k, colour in enumerate(finishes):
        for i in range(n):
            a, b = start + n * k + i, start + n * k + (i + 1) % n
            faces.append((a, b, b+n, a+n))
            colours.append(colour)
    end = start + (len(rings)-1) * n
    faces.extend([tuple(range(start, start+n)), tuple(range(end, end+n))])
    colours.extend([finishes[0], finishes[-1]])


def profile(points, z, depth, colour):
    strip([[(x,y,h) for x,y in points] for h in (z, z+depth)], [colour])


def board(x, y, z, w, h, depth, colour, lean=0.0):
    profile([(x + i*w/2 + j*lean/2, y + j*h/2) for i,j in
             ((-1,-1),(1,-1),(1,1),(-1,1))], z, depth, colour)


def blade(y, w, h, colour):
    strip([[(x,y+dy*h,z) for dy,z in ((-.5,.084),(-.5,.116),(.5,.058),(.5,.026))]
           for x in (-w/2, w/2)], [colour])


def turned(radii, finishes, sides=12, z=0.0):
    strip([[(r*cos(i*tau/sides), h, z+r*sin(i*tau/sides)) for i in range(sides)]
           for r,h in radii], finishes)


def finish(name, flip=False):
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata([(-x,y,z) for x,y,z in verts] if flip else verts, [], faces)
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    bm.to_mesh(mesh)
    bm.free()
    colors = mesh.color_attributes.new(name="Patina", type="BYTE_COLOR", domain="CORNER")
    for p, colour in zip(mesh.polygons, colours, strict=True):
        scale = rng.uniform(.92,1.05)
        for i in p.loop_indices:
            value = scale * rng.uniform(.96,1.04)
            colors.data[i].color_srgb = (*[b/255 * value for b in bytes.fromhex(colour)], 1)
    bpy.context.collection.objects.link(bpy.data.objects.new(name, mesh))
    verts.clear()
    faces.clear()
    colours.clear()


for louvred in [False, True]:
    for left in [False, True]:
        if louvred:
            board(0,0,.001,.42,1.6,.02,DARK)
            for x in [-.185,.185]:
                board(x,0,.015,.05,1.6,.092,PAINT)
            for i in range(14):
                blade((i-6.5)*.10,.328,.106, rng.choice([PAINT, "6c7d6b", "55665d"]))
            for y in [-.75,.75]:
                board(0,y,.015,.324,.1,.092,PAINT)
        else:
            for i in range(4):
                x = (i-1.5)*.105
                profile([(x-.05,-.8),(x+.028,-.8),(x+.05,-.8+rng.uniform(.008,.066)),
                         (x+.05,.8),(x-.05,.8)],.001,.055, rng.choice([OAK,"916a51","785943"]))
            board(0,0,.056,.073,1.034,.046,OAK,-.30)
            for y in [-.565,.565]:
                board(0,y,.056,.412,.101,.046,OAK)
        for y in [-.565,.565]:
            profile([(-.217,y-.031),(.085,y-.019),(.143,y),(.085,y+.019),(-.217,y+.031)],
                    .115,.013,IRON)
            board(-.212,y,.092,.03,.127,.05,METAL)
            for x in [-.146,.053]:
                board(x,y,.128,.018,.018,.009,METAL)
        finish(("Louvre" if louvred else "Plank") + ("Left" if left else "Right"), left)

# Arch stones have individually set joints, a raised keystone and a recessed grille.
for arched in [True, False]:
    n = 9 if arched else 16
    rad = .295 if arched else .36
    y0 = .064 if arched else 0
    sweep = tau/2 if arched else tau
    contour = [(rad*cos(i*sweep/n),y0+rad*sin(i*sweep/n)) for i in range(n+int(arched))]
    if arched:
        contour.extend([(-rad,-.365),(rad,-.365)])
        for x in [-1,1]:
            for y in [-.26,-.045]:
                board(x*(rad+.065),y,.001,.13,.209,.154,STONE)
        board(0,-.415,.002,.96,.095,.23,STONE)
        board(0,-.473,.002,.86,.036,.176,"958671")
    profile(contour,.001,.018,DARK)
    for i in range(n):
        a,b = (i+.018)*sweep/n, (i+.982)*sweep/n
        key = arched and i==n//2
        outer = rad + (.165 if key else .13)
        profile([(r*cos(t),y0+r*sin(t)) for r,t in ((rad,a),(rad,b),(outer,b),(outer,a))],
                .001,.195 if key else rng.uniform(.142,.158),rng.choice([STONE,"b2a188","a89e91"]))
    for i in range(-3,4):
        y = i*.096
        dy = min(rad,max(0 if arched else -rad, y-y0))
        blade(y, 2*sqrt(rad**2 - dy**2)+.01, .074, "685747")
    board(0,0,.111,.038,.739,.03,"594939")
    finish("Arch" if arched else "Oculus")

# Hollow clay flue, soot-darkened lip and a deep black throat.
turned([(.201,0),(.201,.07),(.166,.094),(.141,.465),(.174,.484),(.174,.543),
        (.151,.562),(.113,.562),(.107,.275)],
       ["86503c","af7154","995a42","704438","7a5141","4d372c","382922","171512"],16)
finish("Pot")
# Unlit, oxidised porch lantern. The panes sit between the six iron mullions.
board(0,.067,0,.112,.29,.052,IRON)
board(0,.198,.049,.043,.039,.249,METAL)
turned([(.037,-.217),(.12,-.17),(.12,-.146),(.137,.091),(.163,.093),
        (.163,.11),(.046,.177),(.046,.192)], [IRON,METAL,"c29f6f",IRON,METAL,IRON,METAL],6,.26)
for i in range(6):
    a = i*tau/6
    board(.129*cos(a),-.025,.25+.129*sin(a),.019,.25,.02,IRON)
finish("Lantern")
bpy.ops.export_scene.gltf(filepath=str(OUT), export_format="GLB", export_animations=False,
                          export_materials="NONE", export_vertex_color="ACTIVE")
raw = OUT.read_bytes()
doc = json.loads(raw[20:20+struct.unpack_from("<I",raw,12)[0]])
for mesh in doc["meshes"]:
    primitive, = mesh["primitives"]
    assert "COLOR_0" in primitive["attributes"]
    print(mesh["name"], doc["accessors"][primitive["indices"]]["count"]//3, "triangles")
