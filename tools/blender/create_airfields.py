"""Lince and La Vega. Run in Blender 4.2, --background --factory-startup.

All drawings in metres, Godot Y up. Export only the finished meshes to the
client. Both peers use the same, much smaller, set of architectural solids.
"""
import json
import math
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector as V

sys.path.insert(0, str(Path(__file__).resolve().parent))
from create_frontier_works import (
    ALU, BLACK, BLUE, CREAM, DARK, GLAZE, GREY, IRON, PI, PLASTER, RED,
    ROOT, RUST, SAND, SLATE, STEEL, TEAL, WHITE, YELLOW, ZINC, Building,
)

DEST = ROOT / "assets/models/environment"
NAVY, SKY, ORANGE, KHAKI = "243d4a", "78d9d8", "e36b2a", "7b805c"
DECK = 15.2
SOLIDS = {}


def vector(v):
    return "Vector3(" + ", ".join(str(round(x, 5) or 0) for x in v) + ")"


class Site(Building):
    def solid(self, at, size, rot=None, kind="wall"):
        angles = rot.to_euler("ZXY") if rot else (0, 0, 0)
        SOLIDS.setdefault(self.name, []).append(f'["{kind}", {vector(at)}, {vector(size)}, {vector(angles)}]')

    def wall(self, at, size, col, finish="Matte", rot=None, kind="wall"):
        self.block(at, size, col, finish, rot)
        self.solid(at, size, rot, kind)

    def rail(self, a, b):
        a, b = V(a), V(b)
        for i in range(5):
            p = a.lerp(b, i / 4)
            self.pipe([p, p + V((0, 1.15, 0))], .038, YELLOW)
        for h in (.52, 1.14):
            self.pipe([p + V((0, h, 0)) for p in (a, b)], .045, YELLOW)
        self.solid((a+b)*.5+V((0, .55, 0)), (abs(a.x-b.x)+.08, 1.17, abs(a.z-b.z)+.08))


def control():
    # Eight returns around a central stringer. The tread noses straddle the
    # ramp, with no additional slab across either flight at the top.
    stair = Site("Switchback")
    for i in range(8):
        sign = 1 if i % 2 == 0 else -1
        x, y = -1.65*sign, i*1.9
        pitch = Matrix.Rotation(-sign*math.atan2(1.9, 3.7), 3, "X")
        length = math.hypot(1.9, 3.7)
        mid = V((x, y+.95, 0))
        stair.solid(mid+pitch@V((0, -.09, 0)), (3.15, .18, length), pitch, "step")
        stair.block(mid+pitch@V((0, -.18, 0)), (3.15, .16, length), SLATE, "Alloy", pitch)
        for j in range(10):
            h = y+(j+.5)*.19
            z = sign*(-1.85+(j+.5)*.37)
            stair.block((x, h-.13, z), (3.15, .26, .372), "7e8987", "Tile")
            stair.block((x, h-.019, z-.176*sign), (3.16, .05, .053), YELLOW, "Enamel")
            stair.block((x, h+.002, z-.107*sign), (3.1, .004, .041), BLACK)
        for side in (-1, 1):
            u = x+side*1.45
            for j in range(5):
                p = V((u, y+.475*j, sign*(-1.85+.925*j)))
                stair.pipe([p-V((0, .15, 0)), p+V((0, 1.17, 0))], .039, STEEL)
            for h in (.56, 1.16):
                stair.pipe([(u, y+h, -sign*1.85), (u, y+h+1.9, sign*1.85)], .048, YELLOW)
        if i < 7:
            stair.wall((0, y+1.8, 3.05*sign), (6.72, .2, 2.4), GREY, "Tile", kind="deck")
            stair.block((0, y+1.92, 3.74*sign), (5.94, .012, .078), YELLOW, "Enamel")
            stair.strip_light((0, y+1.61, 2.68*sign), 2.16)
    stair.wall((0, 7.55, 0), (.16, 15.1, 3.7), NAVY, "Sheet")
    stair.wall((0, .85, 3.07), (6.6, 1.7, 2.38), TEAL, "Sheet")
    stair.wall((1.62, .8, 0), (3.15, 1.6, 3.68), SLATE, "Sheet")
    stair.wall((1.62, 2.54, -1.79), (3.09, 1.85, .12), NAVY, "Enamel")
    for x in (.56, 1.59, 2.62):
        stair.block((x, 1.13, -1.87), (.96, 2.12, .08), TEAL, "Enamel")
        for j in range(6):
            stair.block((x, 1.76+j*.043, -1.92), (.55, .024, .045), DARK)
        stair.block((x-.33, 1.1, -1.935), (.071, .28, .051), ZINC, "Alloy")
    stair.mesh()

    cab = Site("ControlHouse")
    # Glazed strips illuminate the landings; the bottom front bay is open.
    for s in (-1, 1):
        cab.wall((3.52*s, 7.47, 0), (.32, 14.94, 8.92), PLASTER)
        for z in (-4.16, 4.16):
            cab.block((3.65*s, 7.2, z), (.34, 14.4, .55), NAVY, "Alloy")
            cab.pipe([(3.94*s, .1, z), (3.94*s, 14.65, z)], .13, ZINC)
            for j in range(6):
                cab.block((3.91*s, 1.2+j*2.44, z), (.42, .115, .42), RED)
        z = 4.41*s
        for side in (-1, 1):
            cab.wall((2.76*side, 7.48, z), (1.57, 14.96, .32), PLASTER)
            cab.block((2.11*side, 7.43, 4.61*s), (.13, 14.86, .17), TEAL, "Enamel")
        start = 3.4 if s < 0 else 0
        for level in range(3):
            y = (4.52 if s < 0 else 2.62)+level*3.8
            cab.wall((0, (y+start)*.5, z), (3.97, y-start, .32), PLASTER)
            cab.pane((0, y+.88, z), 3.98, 1.76, 4, 1, clear=True)
            cab.solid((0, y+.88, z), (3.98, 1.76, .12))
            start = y+1.76
        if start < 14.88:
            cab.wall((0, (14.9+start)*.5, z), (3.97, 14.9-start, .32), PLASTER)
        for y in (1.1, 10.41):
            cab.block((s*3.69, y, 0), (.18, .23, 8.52), TEAL, "Enamel")
        for j in range(9):
            cab.block((3.725*s, 11.31+j*.22, -.88), (.22, .12, 3.8), IRON, "Alloy")
        cab.block((s*2.03, 1.7, -4.6), (.28, 3.4, .28), YELLOW, "Hazard")
    cab.block((0, 3.9, -4.62), (4.38, .92, .24), NAVY, "Enamel")
    cab.block((0, 3.33, -5.19), (4.84, .19, 1.55), TEAL, "Sheet")
    cab.strip_light((0, 3.202, -5.39), 2.7)
    cab.wall((0, DECK-.17, -4.175), (13, .34, 4.65), STEEL, "Tile", kind="deck")
    cab.wall((0, DECK-.17, 5.375), (13, .34, 2.25), STEEL, "Tile", kind="deck")
    for side in (-1, 1):
        cab.wall((4.9*side, DECK-.17, 1.2), (3.2, .34, 6.1), STEEL, "Tile", kind="deck")
        cab.rail((3.31*side, DECK, -1.85), (3.31*side, DECK, 4.25))
    cab.rail((-3.31, DECK, 4.25), (3.31, DECK, 4.25))
    cab.rail((-3.31, DECK, -1.85), (0, DECK, -1.85))
    for i in range(4):
        r = Matrix.Rotation(i*PI/2, 3, "Y")

        def at(x, y, z):
            return r @ V((x, y, z))

        cab.wall(at(0, 15.68, 6.27), (12.64, .96, .34), NAVY, "Sheet", r)
        cab.block(at(0, 14.75, 6.28), (13.06, .47, .49), TEAL, "Enamel", r)
        cab.block(at(0, 14.53, 6.29), (13.03, .083, .58), YELLOW, "Enamel", r)
        for u in (-5.85, -3.01, 0, 3.01, 5.85):
            cab.beam(at(u*.55, 11.91, 3.55 if i%2 else 4.5), at(u, 14.67, 6.2), .32, STEEL)
        # Windshield rakes out beneath the sun visor.
        cab.polygon([at(-6.27, 16.13, 6.27), at(6.27, 16.13, 6.27),
                     at(6.89, 19.07, 6.89), at(-6.89, 19.07, 6.89)], GLAZE, "Acrylic")
        cab.solid(at(0, 17.6, 6.58), (13.63, 3.04, .15), r@Matrix.Rotation(.208, 3, "X"))
        for j in range(-4, 5):
            cab.beam(at(j*1.567, 16.07, 6.27), at(j*1.722, 19.11, 6.89), .104, SLATE)
        cab.block(at(0, 16.14, 6.28), (12.86, .13, .59), ZINC, "Enamel", r)
        cab.block(at(0, 19, 6.75), (13.81, .21, .38), TEAL, "Alloy", r)
        for j in range(12):
            cab.block(at((j-5.5)*1.198, 19.39, 7.16), (1.198, .6, .12),
                      CREAM if j%2 else RED, "Enamel", r)
        cab.strip_light(at(0, 18.95, 3.81), 2.4)
    cab.wall((0, 19.39, 0), (14.31, .63, 14.31), SLATE, "Enamel")
    cab.block((0, 19.76, 0), (14.62, .14, 14.62), ALU, "Alloy")
    cab.wall((0, 20.46, 0), (4, 1.35, 3), TEAL, "Sheet")
    cab.pipe([(0, 20.77, 0), (0, 22.38, 0)], .48, ZINC, 16)
    cab.solid((0, 22.53, 0), (1.19, 2.87, 1.19))
    for s in (-1, 1):
        for j in range(4):
            cab.pipe([(5.6*s, 19.8+j*1.85, 5.42), (5.6*s, 21.65+j*1.85, 5.42)],
                     .125 if j < 3 else .07, RED if j%2 == 0 else ZINC)
        cab.solid((s*5.6, 23.5, 5.42), (.26, 7.4, .26))
        cab.pipe([(s*5.6, 27.2, 5.42), (s*5.6, 27.58, 5.42)], .17, RED, finish="Lamp")
        for j in range(4):
            cab.pipe([(5.6*s-1.17, 22.21+j*.4, 5.42), (5.6*s+1.17, 22.21+j*.4, 5.42)], .04, ALU)
    cab.mesh()

    radar = Site("AirRadar")
    radar.pipe([(0, -.48, 0), (0, 1.31, 0)], .19, STEEL)
    for j in range(-3, 4):
        radar.pipe([(x*.38, .76+j*.335, (x/9)**2*.981+j*j*.048)
                    for x in range(-9, 10)], .053 if abs(j) < 3 else .096, CREAM)
    for j in range(-9, 10):
        radar.pipe([(j*.38, .76+y*.335, (j/9)**2*.981+y*y*.048)
                    for y in range(-3, 4)], .041, RED if j%2 else ZINC)
    for s in (-1, 1):
        radar.pipe([(1.1*s, -.19, .52), (0, .72, 2.35), (1.1*s, 1.61, .52)], .067, ZINC)
    radar.block((0, .72, 2.35), (.56, .44, .4), ORANGE, "Enamel", bevel=.065)
    radar.mesh()


def console():
    desk = Site("ApproachConsole")
    for x in (-1.7, 0, 1.7):
        desk.block((x, .55, 0), (1.65, 1.1, .99), NAVY, "Sheet", bevel=.06)
        desk.block((x, 1.15, 0), (1.71, .12, 1.18), GREY, "Enamel", bevel=.045)
        desk.block((x, 1.59, -.34), (1.37, .78, .125), DARK, "Enamel", bevel=.039)
        desk.block((x, 1.59, -.269), (1.23, .68, .016), "13383d", "Enamel")
        if x == 0:
            for radius in (.103, .202, .292):
                desk.pipe([(math.cos(j*PI/14)*radius, 1.59+math.sin(j*PI/14)*radius, -.253)
                           for j in range(29)], .006, SKY, 4, "Lamp")
            desk.pipe([(0, 1.59, -.25), (.21, 1.83, -.25)], .011, "74db8d", 5, "Lamp")
            for u, v in [(.18, .06), (-.11, .08), (.05, -.12), (-.2, -.14)]:
                desk.block((u, 1.59+v, -.245), (.032, .032, .01), YELLOW, "Lamp")
        else:
            for j in range(6):
                for offset, width in ((-.45, .21), (-.06, .37), (.35, .18)):
                    desk.block((x+offset, 1.36+j*.092, -.251), (width, .019, .009),
                               SKY if j%3 else YELLOW, "Lamp")
        desk.block((x-.09, 1.221, .28), (.94, .051, .317), DARK, bevel=.019)
        for j in range(4):
            desk.block((x-.09, 1.251, .176+j*.066), (.835, .014, .048), STEEL)
        for j in range(3):
            desk.block((x+.56, 1.23, .13+j*.106), (.095, .048, .068), [RED, TEAL, YELLOW][j], "Lamp")
        desk.pipe([(x-.64, 1.21, .26), (x-.64, 1.44, .29), (x-.54, 1.52, .41)], .022, BLACK)
    desk.solid((0, .97, 0), (5.1, 1.94, 1.07))
    desk.mesh()


def relief_plane():
    # A grounded relief transport. The wing and the tapered tail are high
    # enough to walk under; do not turn the entire span into a box.
    o = Site("ReliefTransport")
    stations = [(-11.8, .11, 2.69), (-11.57, .67, 2.73), (-10.9, 1.18, 2.76),
                (-9.77, 1.49, 2.97), (-8.6, 1.67, 3.13), (-7.34, 1.74, 3.17),
                (5.5, 1.74, 3.17), (7.48, 1.54, 3.34), (10.7, .83, 3.89),
                (12.9, .33, 4.18), (13.31, .046, 4.27)]
    angles = [i*PI/16 for i in range(32)]
    for k, (z, r, h) in enumerate(stations):
        ring = o.ids([(math.cos(a)*r, h+math.sin(a)*r, z) for a in angles])
        if k:
            for j in range(32):
                col = (NAVY if 17 <= j <= 30 else ORANGE if j in (16, 31)
                       else CREAM if k > 1 else SLATE)
                if k in (3, 4) and 2 <= j <= 15:
                    col = "213a4a"
                o.face([prev[j-1], prev[j], ring[j], ring[j-1]], col, "Enamel", True)
        prev = ring
    o.solid((0, 3.15, -1.22), (3.34, 3.29, 16.84))
    o.solid((0, 2.71, -10.32), (2.38, 2.3, 1.93))
    o.solid((0, 3.59, 8.15), (2.32, 2.31, 4.79))
    o.solid((0, 4.03, 11.67), (1.05, 1.09, 2.81))
    o.pipe([(0, 1.66, -8.07), (0, .43, -8.07)], .096, STEEL)
    o.solid((0, .94, -8.07), (.64, 1.88, .84))
    for angle in (2, 5, 8, 11, 14):
        a = angle*PI/16
        o.pipe([(r*math.cos(a)*1.01, h+r*math.sin(a)*1.01, z)
                for z, r, h in stations[2:5]], .045, ALU)
    for j in (2, 4):
        z, r, h = stations[j]
        o.pipe([(r*1.012*math.cos(a), h+r*1.012*math.sin(a), z)
                for a in angles[2:15]], .045, NAVY)
    for s in (-1, 1):
        for j in range(12):
            z = -6.85+j*1.027
            o.block((s*1.696, 3.61, z), (.096, .62, .563), ZINC, bevel=.045)
            o.block((s*1.748, 3.61, z), (.048, .513, .469), "203c4e", "Enamel", bevel=.022)
            o.block((s*1.77, 3.783, z), (.009, .086, .395), GLAZE)
        o.pipe([(s*.072, .417, -8.07), (s*.35, .417, -8.07)], .417, BLACK, 18)
        o.pipe([(s*.34, .417, -8.07), (s*.37, .417, -8.07)], .21, ALU, 16)
        for j in (0, 1):
            o.block((s*1.73, 3.54, -7.19+j*.936), (.08, 1.68, .037), GREY)
        # Flap tracks, painted tips, and a swept leading edge.
        for a, b, col in [(0, 5.14, CREAM), (5.14, 13.65, ZINC), (13.65, 14.73, ORANGE)]:
            rise = Matrix.Rotation(s*.042, 3, "Z")
            x = (a+b)*.5
            o.block((x*s, 4.58+x*.042, -.64+x*.065), (b-a, .46, 3.93-.102*x), col, "Enamel",
                    rise, bevel=.149)
            o.solid((x*s, 4.58+x*.042, -.64+x*.065), (b-a, .46, 3.93-.102*x), rise)
        for j in range(6):
            x = 6.45+j*1.32
            o.block((x*s, 4.45+x*.042, 1.24), (.15, .21, 1.14), SLATE, "Alloy", bevel=.059)
        o.block((s*14.67, 5.32, .27), (.21, .63, 2.19), NAVY, "Enamel", bevel=.08)
        o.block((s*14.73, 5.26, -1.02), (.18, .18, .21), RED if s < 0 else TEAL, bevel=.075)
        x = s*4.87
        o.pipe([(x, 3.22, -4.19), (x, 3.29, -3.7), (x, 3.39, -2.72), (x, 3.64, .4),
                (x, 4.27, 2.08)], [.65, .91, 1.01, .84, .24], NAVY, 22, "Enamel")
        o.pipe([(x, 3.23, -4.17), (x, 3.24, -4.08)], .788, ALU, 24)
        o.pipe([(x, 3.23, -4.18), (x, 3.23, -4.19)], .713, DARK, 24)
        o.pipe([(x, 3.3, -4.13), (x, 3.3, -4.71), (x, 3.3, -5.02)], [.44, .297, .035], ORANGE, 14)
        o.solid((x, 3.59, -1.48), (1.85, 1.98, 5.39))
        for i in range(4):
            r = Matrix.Rotation(i*PI/2+.29*s, 3, "Z")
            hub = V((x, 3.3, -4.47))
            o.block(hub+r@V((0, 1.31, 0)), (.24, 2.14, .117), BLACK, "Alloy", r, bevel=.05)
            o.block(hub+r@V((0, 2.3, 0)), (.244, .18, .12), YELLOW, "Enamel", r)
            o.solid(hub+r@V((0, 1.21, 0)), (.27, 2.37, .146), r)
        o.pipe([(x, .635, -.36), (x, 3.1, -.36)], .145, ALU)
        o.pipe([(x, .635, -.36), (x-s*.6, 2.98, -1.56)], .093, STEEL)
        o.solid((x, 1.38, -.36), (1.12, 2.76, 1.2))
        for t in (-1, 1):
            o.pipe([(x+t*.11, .63, -.36), (x+t*.56, .63, -.36)], .63, BLACK, 24)
            o.pipe([(x+t*.54, .63, -.36), (x+t*.634, .63, -.36)], .32, STEEL, 16)
            o.block((x, .11, -.36+t*.72), (1.27, .22, .37), YELLOW, "Hazard", bevel=.04)
        o.block((s*2.92, 4.26, 11.09), (5.9, .236, 2.1), ALU, "Enamel", bevel=.086)
        o.solid((s*2.92, 4.26, 11.09), (5.9, .24, 2.1))
        o.block((s*5.74, 4.27, 11.09), (.43, .25, 2.08), ORANGE, "Enamel")
    for j in range(3):
        pitch = Matrix.Rotation(.36, 3, "X")
        o.block((0, 5.21+1.32*j, 10.28+j*.496), (.26, 1.47, 4.72-j*1.13),
                (NAVY, ORANGE, CREAM)[j], "Enamel", pitch, bevel=.11)
        o.solid((0, 5.21+1.32*j, 10.28+j*.496), (.26, 1.47, 4.72-j*1.13), pitch)
    o.mesh()


def depot():
    # Banding, tie-downs and corner pockets around a two-pallet load.
    o = Site("AirFreight")
    for s in (-1, 1):
        h = 1.86 if s == 1 else 1.27
        x = s*1.4
        for u in (-.99, 0, .99):
            o.block((x+u, .107, 0), (.246, .21, 2.12), "84583b", "Timber")
        for j in range(9):
            o.block((x, .236, j*.25-1), (2.5, .079, .204), "9a7548", "Timber")
        o.solid((x, (h+.27)/2, 0), (2.52, h+.27, 2.17))
        if s == 1:
            o.block((x, .27+h/2, 0), (2.47, h, 2.05), "727657", "Ripstop", bevel=.145)
            for side in (-1, 1):
                for i in range(6):
                    u = x+i*.382-.962
                    o.pipe([(u-.12, .22, 1.037*side), (u, 1.89, 1.037*side),
                            (u, 2.151, .78*side), (u, 2.151, 0)], .029, SAND, 5)
                for y in (.65, 1.32, 1.79):
                    o.pipe([(x-1.232, y, .85*side), (x-1.14, y, 1.048*side), (x+1.13, y, 1.048*side),
                            (x+1.23, y, .85*side)], .04, "3d453a", 6)
        else:
            for j in range(3):
                for i in (-1, 1):
                    y, u = .475+j*.42, x+i*.615
                    o.block((u, y, 0), (1.197, .392, 2.036), KHAKI if not j else "555f43", "Enamel", bevel=.052)
                    for side in (-1, 1):
                        o.block((u, y, side*1.021), (.45, .17, .04), SAND, "Hazard")
                        for v in (-.421, .421):
                            o.block((u+v, y, side*1.021), (.06, .37, .04), IRON, "Alloy")
    o.mesh()


def equipment():
    tower = Site("ApronFlood")
    tower.wall((0, .6, 0), (1.64, 1.22, 1.63), PLASTER)
    for s in (-1, 1):
        for z in (-.46, .46):
            tower.pipe([(s*.53, 1.12, z), (s*.53, 13.24, z)], .089, RED)
            for j in range(6):
                y = 1.15+j*2
                tower.pipe([(s*.53, y, z), (-s*.53, y+2, z)], .045, CREAM, 6)
                tower.pipe([(s*.53, y, z), (s*.53, y+2, -z)], .042, ALU, 6)
    tower.solid((0, 7.33, 0), (1.15, 12.26, 1.01))
    tower.wall((0, 13.13, 0), (3.14, .22, 1.4), IRON, "Alloy")
    tower.solid((0, 13.96, 0), (3.1, 1.59, .73))
    for j in range(4):
        for h in (13.65, 14.35):
            x = -1.155+j*.77
            r = Matrix.Rotation(-.52, 3, "X")
            tower.block((x, h, 0), (.72, .6, .34), SLATE, "Enamel", r, .051)
            tower.block((x, h-.084, -.173), (.61, .45, .082), CREAM, "Lamp", r)
    tower.mesh()
    sock = Site("WindCone")
    sock.pipe([(0, 0, 0), (0, 8.1, 0)], .084, WHITE)
    sock.solid((0, 4, 0), (.23, 8, .23))
    for i in range(4):
        sock.pipe([(0, i*1.78, 0), (0, i*1.78+.89, 0)], .097, ORANGE)
    sock.pipe([(0, 7.9, 0), (.66, 8.55, 0), (.66, 7.26, 0), (0, 7.9, 0)], .037, IRON)
    for i in range(7):
        sock.pipe([(.62+j*.66, 7.92-.044*j*j, 0) for j in (i, i+1)],
                  [.647-.057*i, .59-.057*i], ORANGE if not i%2 else WHITE, 18, "Matte")
    sock.mesh()
    cart = Site("BaggageTrain")
    for z in (-3.4, 0, 3.4):
        cart.block((0, .62, z), (1.94, .26, 2.98), YELLOW, "Enamel", bevel=.067)
        cart.block((0, 2.02, z), (1.94, .123, 2.98), ZINC, "Enamel", bevel=.053)
        cart.solid((0, 1.1, z), (1.98, 2.05, 3))
        cart.block((0, .41, z), (.17, .15, 3.46), IRON, "Alloy")
        for s in (-1, 1):
            cart.block((0, 1.36, z+s*1.42), (1.79, 1.27, .11), TEAL, "Sheet")
            for t in (-1, 1):
                cart.pipe([(s*.9, .65, z+t*1.41), (s*.9, 2.02, z+t*1.41)], .052, SLATE)
                cart.pipe([(s*.68, .318, z+t), (s*.98, .318, z+t)], .318, BLACK, 14)
                cart.pipe([(s*.97, .318, z+t), (s, .318, z+t)], .156, STEEL, 12)
            for j in range(3):
                col = [RUST, "37484b", KHAKI, "866046", "b89d77"][j+int(z/3.4)+1]
                cart.block((s*.425, 1.013, z-.85+j*.85), (.79, .525, .747), col, bevel=.053)
                cart.block((s*.425, 1.026, z-.85+j*.85), (.796, .042, .753), SAND, "Enamel")
    cart.mesh()


def terminal():
    o = Site("VegaGates")
    for side in (-1, 1):
        rot = Matrix.Rotation(PI if side < 0 else 0, 3, "Y")
        for s in (-1, 1):
            o.block((s*16.89, 7.27, side*12.28), (23.8, 1.31, .14), NAVY, "Enamel")
            o.block((s*16.89, 6.64, side*12.37), (23.8, .091, .09), ORANGE, "Enamel")
            o.block((s*28.5, 5.05, side*12.57), (1.03, 10, .88), ORANGE, "Sheet")
            for i in range(7):
                # Leave a gap opposite the hand pump on the arrivals side.
                if side < 0 and s < 0 and i == 2:
                    continue
                x = s*(6.5+3*i)
                o.block((x, .63, side*16.42), (.32, 1.26, .32), NAVY, "Alloy", bevel=.05)
                o.block((x, 1.04, side*16.42), (.326, .146, .326), YELLOW, "Enamel")
                o.solid((x, .63, side*16.42), (.32, 1.26, .32))
        # An enamel wing crest above each entrance.
        o.wall((0, 10.98, 15.43*side), (21.2, 2.92, .39), NAVY, "Sheet")
        o.block((0, 12.47, 15.43*side), (21.31, .108, .49), CREAM, "Enamel")
        o.block((0, 9.51, 15.43*side), (21.31, .136, .49), ORANGE, "Enamel")
        for dx in (-7.65, 7.65):
            for i in range(3):
                u = math.copysign(1, dx)
                o.block(rot@V((dx+i*.34*u, 10.44+.47*i, 15.68)), (1.65+i*.66, .292, .09),
                        ORANGE if not i else WHITE, "Enamel", Matrix.Rotation(u*.12, 3, "Z"))
        for x in (-8.26, -3, 3, 8.26):
            o.beam((x, 8.29, 15.23*side), (x, 12.17, 15.23*side), .19, IRON)
            o.beam((x, 8.82, 11.86*side), (x, 12.17, 15.23*side), .19, IRON)
    o.mesh()


def quartermaster():
    o = Site("FieldSupply")
    # Stitched bays on six hoops with turned-in seams and two rolled flaps.
    shape = [(-4.67, 0), (-4.59, 2.71), (-3.43, 4), (-1.7, 4.6), (0, 4.81),
             (1.7, 4.6), (3.43, 4), (4.59, 2.71), (4.67, 0)]
    for j in range(61):
        z = -6+j*.2
        sag = math.sin(PI*j/12)**2
        edge = [(x*(1-sag*.021), y*(1-sag*.041)+math.sin(2.1*j)*.016, z) for x, y in shape]
        row = o.ids(edge)
        # Separate fabric lining: the importer merges reversed faces that
        # share all their indices and the inside disappears under culling.
        lining = o.ids([(x*.986, y*.986, z) for x, y, z in edge])
        if j:
            for i in range(8):
                panel = [prev[i], row[i], row[i+1], prev[i+1]]
                o.face(panel, KHAKI if i not in (1, 6) else "535d41", "Ripstop", True)
                o.face([inner[i], inner[i+1], lining[i+1], lining[i]], "97926d", "Ripstop", True)
        if j % 12 == 0:
            for d, col in ((.965, IRON), (1.007, "3d4733")):
                o.pipe([(x*d, y*d, z) for x, y in shape], .066, col)
        prev, inner = row, lining
    o.wall((0, 1.36, -6), (9.13, 2.72, .135), "777b59", "Ripstop")
    for s in (-1, 1):
        o.solid((0, 4.19 if s>0 else 3.65, s*6), (6.7, 1.16 if s>0 else 2, .2))
        for flip in (True, False):
            z = (6.053 if not flip else 5.94)*s
            end = [(-1.92, 2.7), (-1.92, 3.65), (1.92, 3.65), (1.92, 2.7)] if s>0 else []
            outline = [(-4.59, 2.7)] + end + [(4.59, 2.7)] + shape[6:1:-1]
            o.polygon([(x, y, z) for x, y in outline], "717959", "Ripstop", flip=(s<0) != flip)
        o.wall((s*3.21, 1.36, 6), (2.58, 2.72, .134), "777d55", "Ripstop")
        o.solid((s*2.71, 3.17, 6), (1.58, .96, .16))
        o.solid((s*4.53, 1.43, 0), (.21, 2.86, 12))
        o.solid((s*3.96, 3.36, 0), (1.77, .2, 12.1), Matrix.Rotation(-s*.844, 3, "Z"))
        o.solid((s*1.76, 4.39, 0), (3.64, .24, 12.1), Matrix.Rotation(-s*.235, 3, "Z"))
        o.block((s*4.57, .32, 0), (.33, .64, 12.16), "504e36", "Ripstop")
        o.pipe([(s*2.24, 0, 6.21), (s*2.21, 1.49, 6.21), (s*1.99, 3.75, 6.21)],
               [.32, .188, .36], KHAKI, 15, "Ripstop")
        for y in (1.45, 1.59):
            o.pipe([(s*2.2, y, 6.21), (s*2.2, y+.075, 6.21)], .251, SAND)
        for j in range(5):
            z = -4.8+j*2.4
            o.block((s*4.556, 1.79, z), (.23, .845, 1.41), "2c332d", "Enamel")
            for k in range(6):
                for x in (4.431, 4.674):
                    o.pipe([(s*x, 1.38, z-.65+k*.26), (s*x, 2.2, z-.65+k*.26)], .022, GREY)
            o.pipe([(s*4.57, 2.27, z-.85), (s*4.57, 2.27, z+.85)], .113, KHAKI, 10, "Ripstop")
        # Closed trunks form the display surface; the items themselves are
        # individual WorldActions, never baked into this mesh.
        for z in (-3.32, -.84, 1.64):
            x = s*2.74
            o.block((x, .4, z), (1.54, .8, 2.38), "424f40", "Alloy", bevel=.064)
            o.block((x, .831, z), (1.56, .141, 2.4), "71765a", "Enamel", bevel=.034)
            o.solid((x, .45, z), (1.56, .9, 2.4))
            for d in (-1, 1):
                o.block((x-s*.79, .723, z+d*.81), (.072, .233, .143), ALU, "Alloy")
                for a in (-1, 1):
                    o.block((x+a*.765, .39, z+d*1.11), (.08, .77, .144), BLACK, "Alloy")
            o.block((x-s*.794, .39, z), (.044, .24, .77), SAND, "Hazard")
        o.block((s*2.8, 1.11, -5.35), (2.1, 2.21, 1.14), IRON, "Sheet")
        o.solid((s*2.8, 1.11, -5.35), (2.1, 2.21, 1.14))
        for j in range(4):
            o.block((s*2.8, .316+j*.516, -4.76), (1.92, .47, .044), GREY, "Enamel")
            o.block((s*2.8, .37+j*.516, -4.71), (.41, .086, .065), BLACK)
        o.block((s*3.34, 2.13, 6.11), (1.48, 1.05, .05), "323f31", "Ripstop")
        o.pipe([(s*1.8, 3.69, -5.88), (s*1.8, 3.69, 5.93)], .051, STEEL)
    o.block((0, -.04, 0), (9.01, .13, 12), "454639", "Ripstop")
    o.block((0, 4.024, 6.19), (4.49, .74, .12), "333e35", "Enamel")
    for z in (-3.6, 0, 3.6):
        o.pipe([(0, 4.64, z), (0, 3.93, z)], .026, BLACK)
        o.strip_light((0, 3.91, z), 2.51)
    o.mesh()


def export(stem="airfields"):
    bpy.context.view_layer.update()
    path = DEST / f"{stem}.glb"
    bpy.ops.export_scene.gltf(filepath=str(path), export_format="GLB", export_yup=True,
                              export_animations=False, export_apply=True)
    records = ",\n".join(json.dumps(name)+": [\n"+",\n".join(items)+"\n]" for name, items in SOLIDS.items())
    (DEST / f"{stem}_layout.tres").write_text(
        '[gd_resource type="Resource" format=3]\n\n[resource]\nmetadata/solids = {\n'+records+'\n}\n')
    print(stem.upper(), path.stat().st_size, "bytes", len(bpy.data.objects), "meshes")


if __name__ == "__main__":
    control()
    console()
    relief_plane()
    depot()
    terminal()
    equipment()
    quartermaster()
    export()
