"""Build Salinas' trestle pier and the dedicated-server walk/obstruction meshes."""
import math
import sys
from pathlib import Path
from random import Random

from mathutils import Matrix

sys.path.insert(0, str(Path(__file__).resolve().parent))
from create_rescue_helicopter import Part
from salinas_yard import (
    ALU, BLACK, COAST, GOLD, INK, NAVY, RED, ROPE, STEEL, V, WHITE, X, Y, YELLOW, Z,
    body, box, cleat, export, finish, letter, lifering, light_mount, ring, tube,
)

WALK, SOLID = Part("SalinasWalk-colonly"), Part("SalinasFittings-colonly")
TOP = 1.38
FOOT = .28  # Clears the sand; low enough to walk onto without a step.
OAK = ["b58e67", "bc9a76", "b79876", "aa896a", "a88b6b", "af9276"]


def boards(a, b, start, end, width):
    length = math.hypot(b-a, end-start)
    rotation = Matrix.Rotation(math.atan2(end-start, b-a), 3, "Z")
    centre = V(((a+b)*.5, (start+end)*.5, 0))
    rng = Random(a)
    count = round(length/.29)
    step = length/count
    box(centre-rotation @ (Y*.14), (length, .28, width), BLACK, rot=rotation, part=WALK)
    box(centre-rotation @ (Y*.16), (length, .19, width-.045), INK, rot=rotation)
    for s in (-1, 1):
        box(centre-rotation @ (Y*.32)+Z*s*(width/2-.24), (length, .39, .21), NAVY, rot=rotation)
    for i in range(count):
        p = centre+rotation @ (X*((i+.5)*step-length*.5))
        box(p-rotation @ (Y*.067), (step-.009, .134, width), rng.choice(OAK), "Woodland",
            rot=rotation, bevel=.008)
        for s in [-1, 1]:
            spot = p+Z*s*(width/2-.27)
            tube([spot-Y*.012, spot+Y*.005], .025, STEEL, n=6)
            if a == 20 and i % 2 == 0:
                box(spot-Z*s*.22+Y*.003, (step-.021, .005, .125), YELLOW)


def build():
    finish(wood=True)
    body.name = "SalinasTrestle"
    boards(-4, 10, FOOT, TOP, 4)
    boards(10, 20, TOP, TOP, 4)
    boards(20, 60, TOP, TOP, 6)
    for s in [-1, 1]:
        for x in range(-2, 61, 4):
            z = (1.79 if x < 20 else 2.78)*s
            y = min(TOP, FOOT+(x+4)*(TOP-FOOT)/14)
            p = V((x, y, z))
            tube([p-Y*8.1, p+Y*.11], .20, "684834", "Woodland", 10)
            for level in [.085, -.52, -.79]:
                tube([p+Y*level, p+Y*(level+.085)], .212, INK, n=10)
            if x > 20:
                if x % 8 == 6:
                    c = p+Z*s*.29-Y*.67
                    ring(c, X, Y, .385, .136, BLACK)
                    for d in [-1, 1]:
                        tube([c+X*d*.31, p+X*d*.25+Y*.13], .031, ROPE)
                if x in (22, 30, 38, 46, 54):
                    cleat(p-Z*s*.16+Y*.08)
                    box(p-Z*s*.16+Y*.29, (1.06, .58, .52), INK, part=SOLID)
            else:
                tube([p, p+Y*1.26], .075, NAVY)
                if x < 18:
                    step = X*4+Y*(min(TOP, FOOT+(x+8)*(TOP-FOOT)/14)-y)
                    for h in [.56, 1.22]:
                        tube([p+Y*h, p+Y*h+step], .055, YELLOW if h > 1 else ALU)
                    box(p+Y*.61+step*.5, (step.length, 1.22, .16), INK, part=SOLID,
                        rot=Matrix.Rotation(math.atan2(step.y, 4), 3, "Z"))
    mounts = []
    for x, z in [(21, -2.4), (42, -2.4), (59, 2.4), (59, -2.4)]:
        p = V((x, TOP, z))
        box(p+Y*2.33, (.48, 4.66, .48), INK, part=SOLID)
        tube([p, p+Y*.25, p+Y*.32, p+Y*4.8], [.24, .24, .125, .09], NAVY, n=12)
        for i in range(4):
            tube([p+Y*(.45+i*.48), p+Y*(.67+i*.48)], .128, WHITE if i%2 else RED)
        tube([p+Y*4.48, p+Y*4.88, p+Y*4.92], [.225, .225, .09], RED if z > 0 else "24ac84", n=12)
        mounts.append(light_mount(f"PierBeacon{len(mounts)}", p+Y*4.67))
        for h in [4.43, 4.86]:
            tube([p+Y*h, p+Y*(h+.06)], .28, INK, n=12)
        if x < 50:
            lifering(p+Y*1.49+Z*.26, X)
    for x in [25, 49]:
        for k in range(2):
            p = V((x+1.35*k, TOP, -2.05))
            box(p+Y*.5, (1.28, 1, 1.28), INK, part=SOLID)
            box(p+Y*.5, (1.25, 1, 1.25), "86694d", "Woodland", bevel=.02)
            for h in [.11, .9]:
                box(p+Y*h, (1.28, .14, 1.28), "c39b6b", "Woodland", bevel=.01)
            for d in [-1, 1]:
                box(p+X*d*.39+Y*.52, (.095, 1.05, 1.30), STEEL, "Alloy")
            if k:
                for h in range(4):
                    ring(p+Y*(1.08+h*.086), X, Z, .39, .045, ROPE)
    for s in [-1, 1]:
        p = V((.5, .49, s*1.79))
        tube([p, p+Y*4.35], .107, INK)
        box(p+Y*2.17, (.23, 4.34, .23), INK, part=SOLID)
    box((.5, 4.47, 0), (.20, 1.14, 4.52), GOLD, bevel=.06)
    for side in [-1, 1]:
        box((.5+side*.11, 4.47, 0), (.045, 1, 4.37), NAVY)
        letter("S A L I N A S", (.5+side*.14, 4.61, 0), .62, -Z*side)
        letter("MUELLE   /   02", (.5+side*.14, 4.19, 0), .32, -Z*side, YELLOW)
    box((.5, 4.47, 0), (.27, 1.14, 4.5), INK, part=SOLID)
    box((.5, 3.89, 0), (.29, .08, 1.75), WHITE)
    mounts.append(light_mount("PierEntrance", (.5, 3.84, 0)))
    art = body.mesh()
    uv = art.data.uv_layers.active.data
    for face in art.data.polygons:
        for i in face.loop_indices:
            v = body.verts[art.data.loops[i].vertex_index]
            uv[i].uv = (v.z*.31+v.y*.38, v.x*.65+v.y*.09)
    export(COAST / "salinas_pier.glb", [art, *mounts])
    export(COAST / "salinas_pier_physics.glb", [WALK.mesh(), SOLID.mesh()])


if __name__ == "__main__":
    build()
