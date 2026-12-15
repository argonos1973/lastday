"""Engraved scales, needles and compass cards for create_sloop_deckhouse.py."""
from math import cos, pi, radians, sin

import bpy

from create_sailboat import C, MeshBuilder


def polar(degrees, radius):
    a = radians(degrees)
    return sin(a)*radius, cos(a)*radius


class Plate(MeshBuilder):
    """Draw in metres, looking forward from the wheel: screen right is -X."""

    def __init__(self, x=0, y=0):
        super().__init__()
        self.x, self.y = x, y

    def pt(self, x, y, depth):
        return self.add_vert((self.x-x, self.y+y, -depth))

    def polygon(self, points, color, depth=0):
        self.face([self.pt(x,y,depth) for x,y in points], color)

    def tick(self, deg, inner, outer, width, color):
        self.polygon([polar(deg+offset,radius) for offset,radius in
                      ((-width,inner),(-width,outer),(width,outer),(width,inner))], color)

    def text(self, text, x, y, height, color, angle=0):
        # Tessellate Blender's built-in lettering into the same batch as the
        # graduations. No font, texture atlas or per-frame viewport in game.
        bpy.ops.object.text_add()
        glyph = bpy.context.object
        glyph.data.body = text
        glyph.data.resolution_u = 4
        bpy.ops.object.convert(target="MESH")
        verts = [v.co for v in glyph.data.vertices]
        lo, hi = min(v.y for v in verts), max(v.y for v in verts)
        cx = (min(v.x for v in verts) + max(v.x for v in verts))*.5
        scale = height/(hi-lo)
        a = radians(angle)
        ids = []
        for v in verts:
            u, w = (v.x-cx)*scale, (v.y-(lo+hi)*.5)*scale
            ids.append(self.pt(x+u*cos(a)+w*sin(a), y-u*sin(a)+w*cos(a), .001))
        for face in glyph.data.polygons:
            self.face([ids[i] for i in face.vertices], color)
        bpy.data.objects.remove(glyph, do_unlink=True)

    def mount(self, name, position):
        obj = self.build(name, smooth=False)
        obj.location = C(position)
        return obj


def build_dials(material, binnacle):
    ivory = material("Lume ivory", (.95,.89,.69))
    green = material("Lume green", (.02,.70,.32))
    red = material("Lume red", (.94,.067,.019))
    gold = material("Lume amber", (.99,.57,.15))

    speed = Plate(-.45,3.01)
    for i in range(29):
        a = -135 + 270*i/28
        speed.tick(a, .154 if i%4 == 0 else (.165 if i%2 == 0 else .175), .187,
                   1.25 if i%4 == 0 else .58, red if i > 24 else ivory)
        if i%4 == 0:
            speed.text(str(i//2), *polar(a,.127), .032, ivory)
    speed.text("LOG", 0, .062, .019, gold)
    speed.text("kn", 0, -.096, .035, ivory)
    fixed = [speed.mount("LogScale", (0,0,.633))]

    wind = Plate(-.95,3.01)
    for a in range(-175,181,5):
        if 0 < abs(a) <= 120:
            wind.tick(a, .171, .188, 2.52, red if a < 0 else green)
        wind.tick(a, .146 if a%30 == 0 else .159, .169, 1.1 if a%30 == 0 else .45, ivory)
        if a%30 == 0:
            wind.text(str(abs(a)), *polar(a,.119), .024, ivory)
    wind.text("AWA", 0, -.056, .020, gold)
    fixed.append(wind.mount("WindScale", (0,0,.633)))

    for x,name in ((-.45,"LogNeedle"),(-.95,"WindNeedle")):
        pointer = Plate()
        pointer.polygon([(-.011,-.042),(-.006,.153),(0,.183),(.006,.153),(.011,-.042)], red)
        pointer.polygon([(-.004,.02),(0,.156),(.004,.02)], ivory, .001)
        pointer.mount(name, (x,3.01,.621))

    rose = Plate()
    for a in range(0,360,5):
        rose.tick(a, .186 if a%30 == 0 else .198, .216, .93 if a%10 == 0 else .39, ivory)
        if a%90 == 0:
            rose.text("NESW"[a//90], *polar(a,.151), .042, red if a == 0 else ivory, a)
        elif a%30 == 0:
            rose.text(str(a), *polar(a,.159), .023, ivory, a)
    for a in range(0,360,45):
        tip = polar(a, .115 if a%90 == 0 else .081)
        rose.polygon([(0,0),polar(a-22.5,.036),tip], red if a == 0 else ivory)
        rose.polygon([(0,0),tip,polar(a+22.5,.036)], gold)
    card = rose.mount("CompassCard", (-.70,2.35,.632))
    x, y, z = binnacle
    helm = card.copy()
    helm.name = "HelmCard"
    helm.location = C((x,y+.004,z))
    helm.rotation_euler.x = pi/2
    helm.scale = (.69,)*3
    bpy.context.scene.collection.objects.link(helm)
    index = Plate()
    index.polygon([(-.032,.232),(.032,.232),(0,.174)], red)
    pointer = index.mount("LubberLine", (-.70,2.35,.619))
    top = pointer.copy()
    top.name = "HelmIndex"
    top.location = C((x,y+.016,z))
    top.rotation_euler.x = pi/2
    top.scale = helm.scale
    bpy.context.scene.collection.objects.link(top)
    fixed.append(pointer)

    plate = Plate(-.70,0)
    plate.text("CAB", -.374,2.483,.034,ivory)
    plate.text("NAV", .374,2.483,.034,ivory)
    plate.text("AUTO", .374,2.277,.026,gold)
    fixed.append(plate.mount("Legend", (0,0,.665)))

    # Gravity pointer over a twin 0-35 degree scale below the NAV pilot.
    heel = Plate()
    for a in range(-35,36,5):
        heel.tick(180+a, .099 if a%10 == 0 else .113, .131,
                  1.15 if a%10 == 0 else .65, red if abs(a) >= 30 else ivory)
    for a in (-30,0,30):
        heel.text(str(abs(a)), *polar(180+a,.153), .023, ivory)
    fixed.append(heel.mount("HeelScale", (-1.074,2.189,.642)))
    pendulum = Plate()
    pendulum.polygon([(-.015,0),(0,-.12),(.015,0)], gold)
    pendulum.polygon([polar(i*30,.017) for i in range(12)], ivory, .001)
    pendulum.mount("HeelNeedle", (-1.074,2.189,.629))
    return fixed
