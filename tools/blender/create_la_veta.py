"""Fixed machinery for La Veta. Blender 4.2, --background --factory-startup.

Y up in Godot metres. Export the solid schedule alongside the textured kit.
One metre of rail runs along -Z, with the railhead 64 mm above the bed.
"""
import math
import sys
from pathlib import Path

from mathutils import Matrix, Vector as V

sys.path.insert(0, str(Path(__file__).resolve().parent))
from create_airfields import Site, export
from create_frontier_works import (
    ALU, BLACK, CREAM, DARK, GREY, IRON, OAK, PI, RUST, SAND, SLATE, STEEL,
    TEAL, WOOD, YELLOW, ZINC,
)

OXIDE, BRASS, GREEN, ORANGE = "833c27", "d4a659", "364a42", "db642e"


def ring(o, p, r, gauge, col, axis="Z", count=24):
    radius = V((0, r, 0))
    o.pipe([V(p)+Matrix.Rotation(2*PI*i/count, 3, axis)@radius
            for i in range(count+1)], gauge, col)


def rock(o, at, size, col, turn):
    a, b, c = size
    tilt = Matrix.Rotation(turn, 3, "Y")
    for k, (y, scale) in enumerate([(-.54, .79), (.21, 1), (.54, .58)]):
        points = []
        for i, factor in enumerate((1, 1.19, .83, .94, 1.1, .81, 1.05)):
            h = 2*PI*i/7+k*.22
            points.append(V(at)+tilt@V((a*factor*scale*math.cos(h), b*(y+.11*math.sin(4*h)),
                                       c*scale*math.sin(h))))
        row = o.ids(points)
        if k:
            for i in range(7):
                o.face([last[i-1], row[i-1], row[i], last[i]], col, "Matte")
        last = row
    o.face(row[::-1], col, "Matte")


def sets():
    o = Site("PitSet")
    for s in (-1, 1):
        x = s*2.45
        o.wall((x, 1.83, 0), (.31, 3.74, .32), WOOD, "Timber")
        o.block((x, .24, 0), (.37, .52, .38), IRON, "Alloy", bevel=.023)
        o.block((s*2.1, 3.19, 0), (.23, 1.33, .24), OAK, "Timber", Matrix.Rotation(s*.82, 3, "Z"))
        for y in (.55, 3.62):
            o.block((x, y, 0), (.374, .153, .37), SLATE, "Alloy")
            for u in (-.09, .09):
                o.pipe([(x+u, y, -.206), (x+u, y, .206)], .039, ZINC, 6)
        for y in (1.26, 1.51):
            o.block((x, y, 0), (.314, .125, .328), BRASS, "Enamel")
        o.block((x, 2.04, 0), (.34, .44, .34), YELLOW, "Hazard")
        for side in (-1, 1):
            o.block((x, 2.04, side*.184), (.17, .12, .045), "cbbf91", "Lamp")
        o.beam((x, 3.26, 0), (s*2.02, 3.26, 0), .07, STEEL)
    o.wall((0, 3.83, 0), (5.9, .36, .41), OAK, "Timber")
    for x in (-2.45, -1.7, 0, 1.7, 2.45):
        o.block((x, 3.83, 0), (.1, .38, .438), STEEL, "Alloy")
    o.mesh()
    o = Site("PitBoard")
    o.block((0, 0, 0), (3.47, .73, .07), GREEN, "Enamel", bevel=.028)
    for s in (-1, 1):
        o.block((s*1.583, 0, .046), (.23, .68, .036), YELLOW, "Hazard")
        o.block((0, s*.324, .045), (2.934, .039, .035), BRASS, "Enamel")
        for t in (-1, 1):
            o.pipe([(s*1.547, t*.245, .065), (s*1.547, t*.245, .092)], .027, ZINC, 6)
    o.mesh()
    o = Site("PitLamp")
    o.pipe([(0, .38, 0), (0, .21, 0)], .04, IRON)
    o.pipe([(0, .26, 0), (0, .18, 0), (0, .13, 0)], [.11, .21, .22], ORANGE, 12)
    o.pipe([(0, .156, 0), (0, -.14, 0)], .118, "ffe2a9", 12, "Lamp")
    for i in range(8):
        a = PI*i/4
        x, z = math.cos(a)*.144, math.sin(a)*.144
        o.pipe([(x, .14, z), (x, -.135, z), (x*.58, -.21, z*.58), (0, -.21, 0)], .012, IRON, 5)
    o.pipe([(0, -.14, 0), (0, -.115, 0)], .156, STEEL, 12)
    o.mesh()
    o = Site("PitTrack")
    o.block((0, .005, 0), (1.54, .053, .162), OAK, "Timber", bevel=.01)
    for s in (-1, 1):
        x = s*.49
        o.block((x, .036, 0), (.095, .04, 1.001), OXIDE, "Alloy")
        o.block((x, .057, 0), (.066, .014, 1.002), ZINC, "Alloy")
        for u in (-.067, .067):
            o.pipe([(x+u, .021, 0), (x+u, .052, 0)], .026, IRON, 6)
    o.mesh()
    o = Site("PitLines")
    for i, (x, y, r, col) in enumerate([(2.13, 0, .142, "9d5a36"), (2.13, -.32, .057, TEAL),
                                         (-2.13, .04, .047, BLACK), (-2.13, -.105, .034, BRASS)]):
        pts = [(x, y, -.501), (x, y, .501)]
        if i >= 2:
            pts.insert(1, (x, y-.14, 0))
        else:
            o.pipe([(x, y, -.5), (x, y, -.482)], r+.034, STEEL, 12)
        o.pipe(pts, r, col)
    o.mesh()


def car():
    o = Site("OreTub")
    o.solid((0, .78, 0), (1.55, 1.55, 2.16))
    o.block((0, .532, 0), (1.22, .195, 2.15), DARK, "Alloy", bevel=.037)
    for z in (-.665, .665):
        o.pipe([(-.69, .302, z), (.69, .302, z)], .081, IRON)
        for s in (-1, 1):
            for a, b, r, col in [(.412, .439, .28, IRON), (.436, .547, .239, ZINC),
                                  (.544, .595, .175, SLATE), (.593, .71, .084, RUST)]:
                o.pipe([(a*s, .302, z), (b*s, .302, z)], r, col, 16)
    for s in (-1, 1):
        tilt = Matrix.Rotation(-s*.241, 3, "Z")
        o.block((s*.632, 1.08, 0), (.074, 1.062, 1.929), RUST, "Alloy", tilt)
        o.block((s*.763, 1.566, 0), (.11, .099, 2.026), BRASS, "Enamel")
        o.block((s*.741, 1.29, 0), (.043, .165, 1.82), YELLOW, "Hazard", tilt)
        for z in (-.88, 0, .88):
            o.block((s*.69, 1.08, z), (.084, 1.085, .09), IRON, "Alloy", tilt)
            for y in (.695, 1.485):
                x = .734+(y-1.08)*.25
                o.pipe([(s*(x-.017), y, z), (s*(x+.046), y, z)], .032, ALU, 6)
        o.block((0, 1.08, s*.959), (1.29, 1.024, .05), OXIDE, "Alloy")
        o.block((0, 1.566, s*.97), (1.49, .095, .09), ZINC, "Alloy")
        o.pipe([(0, .49, s*1.04), (0, .49, s*1.197)], .104, IRON)
    o.block((0, 1.38, 0), (1.32, .25, 1.8), DARK)
    for i in range(21):
        rock(o, ((i%3-1)*.426, 1.54+.085*math.cos(i), (i//3-3)*.249), (.26, .29, .186),
             ("424642", "696057", "484040", "37393d", "8b5d40")[i%5], i)
    o.mesh()


def winding_tower():
    o = Site("PitHead")
    for s in (-1, 1):
        for t in (-1, 1):
            o.wall((s*2.61, .39, t*2.45), (1.03, .81, 1.04), GREY)
            o.wall((s*2.61, 6.06, t*2.45), (.32, 11.8, .36), OXIDE, "Alloy")
            o.block((s*2.61, 1.52, t*2.45), (.376, 1.43, .4), YELLOW, "Hazard")
        for i in range(3):
            y = .8+i*3.66
            o.block((0, y, 2.45*s), (5.42, .28, .24), RUST, "Alloy")
            o.block((2.61*s, y, 0), (.24, .28, 5.07), RUST, "Alloy")
            for t in (-1, 1):
                if i:
                    o.beam((-t*2.61, y, 2.45*s), (t*2.61, y+3.66, 2.45*s), .128, OXIDE)
                o.beam((s*2.61, y, t*2.45), (s*2.61, y+3.66, -t*2.45), .128, OXIDE)
        o.pipe([(s*1.83, 12, -1.16), (s*1.83, 12, 1.16)], .27, STEEL)
        o.block((s*1.83, 13.33, 0), (.29, 3.24, 1.05), OXIDE, "Alloy")
        ring(o, (0, 14.39, s*.24), 2.28, .139, RUST)
        for i in range(12):
            a = PI*i/6
            o.beam((0, 14.39, s*.24), (2.28*math.cos(a), 14.39+2.28*math.sin(a), s*.24), .084, GREY)
        o.pipe([(s*2.27, 4.48, 0), (s*2.27, 14.39, 0)], .05, BLACK)
        for i in range(9):
            o.pipe([(s*3.19, 11.76, i*.75-3), (s*3.19, 13, i*.75-3)], .054, BRASS)
            o.pipe([(i*.796-3.19, 11.76, s*3), (i*.796-3.19, 13, s*3)], .054, BRASS)
        for y in (12.43, 13):
            o.pipe([(s*3.19, y, -3), (s*3.19, y, 3)], .058, BRASS)
            o.pipe([(-3.19, y, 3*s), (3.19, y, 3*s)], .058, BRASS)
        o.block((0, 5.17, s*2.61), (5.75, 1.74, .16), GREEN, "Sheet")
    o.pipe([(0, 14.39, -1.14), (0, 14.39, 1.14)], .425, DARK, 20)
    o.solid((0, 14.3, 0), (4.74, 4.75, .74))
    o.wall((0, 11.725, 0), (6.55, .34, 6.22), SLATE, "Alloy")
    o.wall((0, 4.33, 0), (5.55, .26, 5.18), STEEL, "Alloy")
    o.wall((0, 1.92, 0), (3.24, 3.86, 3.69), SLATE, "Sheet")
    for i in range(11):
        o.block((i*.285-1.42, 2.1, 1.86), (.067, 3.6, .076), RUST, "Alloy")
    o.block((0, 3.41, 1.966), (3.46, .44, .18), YELLOW, "Hazard")
    o.strip_light((0, 4.14, 2.51), 3.51)
    o.mesh()


def fan():
    o = Site("VentStation")
    o.wall((0, .34, 0), (3.88, .68, 2.22), GREY)
    o.solid((0, 2.01, 0), (3.44, 3.67, 2.1))
    o.pipe([(0, 2.06, -1.52), (0, 2.06, -.7), (0, 2.06, .66)], [1.05, 1.79, 1.79], TEAL, 32)
    o.pipe([(0, 2.06, .66), (0, 2.06, .69)], 1.6, BLACK, 32)
    for z in (-.68, .7, 1.01):
        ring(o, (0, 2.06, z), 1.755, .109, RUST, count=32)
    for i in range(10):
        a = i*.2*PI
        m = Matrix.Rotation(a, 3, "Z")
        o.block(V((0, 2.06, .82))+m@V((0, .92, 0)), (.44, 1.23, .053), GREY, "Alloy",
                m@Matrix.Rotation(.4, 3, "Y"), bevel=.02)
        o.pipe([(1.756*math.cos(a), 2.06+1.756*math.sin(a), .68),
                (1.756*math.cos(a), 2.06+1.756*math.sin(a), 1.07)], .069, ZINC)
    o.pipe([(0, 2.06, .63), (0, 2.06, 1.067)], .405, ORANGE, 16)
    for i in range(-9, 10):
        d = i*.182
        h = math.sqrt(1.75**2-d*d)
        o.pipe([(d, 2.06-h, 1.09), (d, 2.06+h, 1.09)], .019, STEEL, 5)
        o.pipe([(-h, 2.06+d, 1.07), (h, 2.06+d, 1.07)], .019, STEEL, 5)
    o.block((0, .48, 1.113), (3.85, .32, .035), YELLOW, "Hazard")
    o.mesh()


def winch():
    o = Site("PitWinch")
    o.wall((0, .13, 0), (3.72, .26, 1.865), GREY)
    o.solid((0, .95, 0), (3.5, 1.55, 1.7))
    o.pipe([(-1.8, 1.05, 0), (1.77, 1.05, 0)], .22, IRON, 16)
    for x in (-1.074, 1.074):
        o.block((x, .73, 0), (.23, 1.15, 1.14), OXIDE, "Alloy", bevel=.055)
        o.pipe([(x*.82, 1.05, 0), (x*.74, 1.05, 0)], .843, ORANGE, 24)
    o.pipe([(-.86, 1.05, 0), (.86, 1.05, 0)], .58, DARK, 24)
    for i in range(23):
        ring(o, (-.753+.068*i, 1.05, 0), .605, .036, STEEL, "X", 16)
    o.pipe([(1.12, .86, 0), (1.76, .86, 0)], .53, TEAL, 16)
    for i in range(8):
        ring(o, (1.18+i*.073, .86, 0), .53, .031, GREEN, "X", 16)
    o.block((-1.47, 1.056, 0), (.55, 1.73, .98), BRASS, "Enamel", bevel=.068)
    for i in range(3):
        o.pipe([(-1.47, 1.66-i*.39, .46), (-1.47, 1.66-i*.39, .54)], .122, [CREAM, ORANGE, GREEN][i], 12)
    for s in (-1, 1):
        o.pipe([(1.1*s, .2, .82), (1.1*s, .91, .82), (s*.98, 1.04, .82),
                (0, 1.04, .82)], .055, ORANGE)
    o.mesh()


def charger():
    o = Site("OreChute")
    o.solid((0, 2.61, 0), (3.63, 5.22, 2.84))
    for s in (-1, 1):
        for t in (-1, 1):
            x, z = s*1.57, t*1.19
            o.block((x, 2.44, z), (.25, 4.88, .25), OAK, "Timber")
            o.block((x, .52, z), (.32, 1.05, .32), YELLOW, "Hazard")
            o.beam((x, .24, z), (x, 3.6, -z), .141, STEEL)
        for j in range(3):
            o.block((0, 3.75+.57*j, s*1.31), (3.59, .55, .126), RUST, "Sheet")
            o.block((s*1.76, 3.75+.57*j, 0), (.126, .55, 2.68), RUST, "Sheet")
        o.block((0, 2.97, s*.94), (3.48, 1.34, .12), OXIDE, "Alloy", Matrix.Rotation(s*.666, 3, "X"))
        o.block((s*1.18, 3.01, 0), (.121, 1.64, 2.56), OXIDE, "Alloy", Matrix.Rotation(-s*.835, 3, "Z"))
        for y in (2.25, 3.48, 5.081):
            o.block((0, y, s*1.36), (3.7, .15, .166), IRON if y>3 else BRASS, "Alloy")
        o.block((s*.96, 1.972, 1.045), (.134, .78, 2.37), RUST, "Alloy", Matrix.Rotation(.27, 3, "X"))
    o.wall((0, 1.69, 1.045), (1.83, .15, 2.37), IRON, "Alloy", Matrix.Rotation(.27, 3, "X"))
    o.block((0, 3.112, 1.316), (3.39, .33, .1), YELLOW, "Hazard")
    o.strip_light((0, 3.4, 1.66), 2.51)
    for j in range(13):
        rock(o, (1.44*math.sin(4*j), 4.92+.19*math.sin(j), .98*math.cos(j)), (.51, .7, .44), DARK, j)
    o.mesh()


def working_face():
    # Local +Z faces the miner. The survey plate and lamp bracket stay on
    # the wall when the fractured slab below them has been worked out.
    o = Site("PitSurvey")
    o.block((0, 2.41, 0), (1.62, .43, .09), GREEN, "Enamel", bevel=.025)
    for s in (-1, 1):
        o.block((s*.704, 2.41, .047), (.176, .408, .02), YELLOW, "Hazard")
        o.pipe([(s*.704, 2.41, -.99), (s*.704, 2.41, .078)], .033, ALU, 6)
        o.block((0, 2.41+s*.181, .047), (1.22, .02, .022), BRASS, "Alloy")
    o.pipe([(0, 3.18, -1), (0, 3.18, 1.14)], .053, IRON)
    o.pipe([(0, 3.63, -.83), (0, 3.18, .86)], .026, STEEL)
    o.mesh()

    o = Site("PitVein")
    # Surveyed bedding: two pale seams across the dark, iron-stained face.
    # Irregular section lines run from left to right, including buried edges.
    xs = (-1.27, -.95, -.58, -.23, .16, .52, .88, 1.24)
    rows = [
        ((-.24, -.17, -.2, -.1, -.13, -.16, -.12, -.18), -.35, "443e35"),
        ((.33, .23, .19, .17, .24, .39, .54, .59), .05, "847769"),
        ((.7, .35, .42, .39, .54, .6, .79, .86), .15, "555359"),
        ((.82, .73, .63, .57, .65, .74, .99, 1.09), .10, "b57945"),
        ((.87, .78, .75, .68, .73, .82, 1.02, 1.15), .17, "e5ded2"),
        ((.97, .89, .94, .83, .94, 1.15, 1.22, 1.27), .21, "b7bfc4"),
        ((1.07, 1.02, 1.01, .94, 1.12, 1.2, 1.27, 1.34), .08, "575862"),
        ((1.42, 1.43, 1.29, 1.21, 1.39, 1.43, 1.3, 1.54), .14, "797365"),
        ((1.54, 1.52, 1.4, 1.43, 1.58, 1.66, 1.69, 1.73), .02, "baa489"),
        ((1.66, 1.56, 1.51, 1.5, 1.63, 1.72, 1.81, 1.89), .11, "45454a"),
        ((1.79, 1.85, 1.91, 1.78, 1.86, 1.95, 1.98, 2.0), -.07, "675443"),
        ((1.96, 2.05, 2.16, 1.96, 2.08, 2.21, 2.08, 2.18), -.85, "51473a"),
    ]
    for j, (heights, relief, shade) in enumerate(rows):
        ridge = o.ids([(x+.065*math.sin(5*i+2*j), y,
                        relief+.068*math.sin(5*j+3*i)-.83*max(0, (abs(x)-.76)*2)**2)
                       for i, (x, y) in enumerate(zip(xs, heights))])
        if j:
            for k in range(1, len(xs)):
                o.face([prev[k-1], prev[k], ridge[k]], pigment, "Matte")
                o.face([prev[k-1], ridge[k], ridge[k-1]], pigment, "Matte")
        prev, pigment = ridge, shade
    for x, y, w, tint in [(-.79, .15, .34, "675a4a"), (.54, .086, .21, "57504e"),
                          (.83, .21, .44, "56504b"), (-.47, .08, .19, "bda885")]:
        rock(o, (x, y, .03), (w, w*1.29, w*.68), tint, x)
    o.mesh()


def supplies():
    o = Site("PitChest")
    o.wall((0, .466, 0), (3.36, .932, 1.14), GREEN, "Timber")
    for j in range(8):
        o.block((j*.416-1.457, .96, 0), (.407, .065, 1.18), WOOD if j%2 else OAK, "Timber")
    for s in (-1, 1):
        for i in range(3):
            x = i*1.088-1.088
            o.block((x, .463, s*.588), (1.053, .819, .058), TEAL, "Enamel", bevel=.024)
            o.block((x, .47, s*.632), (.436, .16, .064), IRON, "Alloy")
            o.pipe([(x-.14, .47, s*.69), (x+.14, .47, s*.69)], .023, ALU)
            o.block((x, .802, s*.627), (.587, .109, .04), SAND, "Enamel")
    o.mesh()
    o = Site("PitScree")
    o.solid((0, .46, 0), (3.18, .92, 1.76))
    for j in range(21):
        x, z = j%7-3, j//7-1
        size = .6-.059*abs(x)-.096*abs(z)
        rock(o, (x*.53, size*.52, z*.67), (size, size*(1.9-.26*abs(z)), size*.92),
             ("766555", "4a5051", "544b3c", "605b56")[j%4], j*.7)
    o.mesh()


if __name__ == "__main__":
    sets()
    winding_tower()
    car()
    fan()
    winch()
    charger()
    working_face()
    supplies()
    export("la_veta")
