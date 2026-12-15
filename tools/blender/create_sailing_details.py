"""Generate both fitted marine hardware kits in boat-local metres.

Blender --background --factory-startup --python tools/blender/create_sailing_details.py
The cruiser scales only the rig. Its smooth hull sections match LargeSailboat.gd.
"""
from math import cos, sin, tau
from pathlib import Path
import sys

import bpy
from mathutils import Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import aurora_hull as aurora
import create_sailboat as boat


def lifering(mesh, center, radius, brass, ivory, orange):
    """Four straps, through-line, standoffs and an actual rounded ring."""
    hoop = []
    previous = None
    for i in range(41):
        a = i * tau / 40
        radial = Vector((cos(a), sin(a), 0))
        mid = center + radial * radius
        strap = i % 10 in (4, 5, 6)
        hoop.append([mesh.add_vert(mid + (radial * cos(b * tau / 8) +
                     Vector((0, 0, sin(b * tau / 8)))) * (.069 if strap else .066)) for b in range(8)])
        if i:
            for j in range(8):
                k = (j + 1) % 8
                mesh.face((hoop[i-1][j], hoop[i][j], hoop[i][k], hoop[i-1][k]),
                          ivory if i % 10 in (5, 6) else orange)
        p = mid + radial * (.066 + .047 * cos(2 * a) ** 2)
        if previous is not None:
            mesh.tube(previous, p, .008, .008, ivory, 5, False)
        previous = p
    for side in (-1, 1):
        p = center + Vector((side * radius * .7, .7 * radius, 0))
        mesh.box(p + Vector((0, 0, .068)), (.035, .12, .18), brass)
        mesh.box(p + Vector((0, .06, 0)), (.035, .025, .17), brass)


def build(cruiser):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    boat.MATERIALS.clear()
    mesh = boat.MeshBuilder()
    brass = boat.material("Salt brass", (.54, .33, .136), .34, .70)
    ivory = boat.material("Sail rope", (.85, .79, .64), .72)
    orange = boat.material("Lifering vermilion", (.86, .067, .015), .44)
    dark = boat.material("Marine enamel", (.009, .032, .055), .23, .23)
    stern, bow = (aurora.STERN, aurora.BOW) if cruiser else (boat.Z_STERN, boat.Z_BOW)

    def sheer(t):
        return aurora.hull_sheer(boat.lerp(stern, bow, t)) if cruiser else boat.smooth_table(boat.SHEER, t)

    def half_beam(t, y):
        if cruiser:
            return aurora.hull_x(y, boat.lerp(stern, bow, t))
        pts = boat.section(t)
        for a, b in zip(pts, pts[1:]):
            if a.y <= y <= b.y:
                return boat.lerp(a.x, b.x, (y - a.y) / (b.y - a.y))
        return pts[-1].x

    # Double moulding just below the rail, following the hull sections.
    sections = aurora.SECTIONS if cruiser else boat.STATIONS
    for side in (-1, 1):
        rows = []
        for i in range(sections+1):
            t = i / sections
            z = boat.lerp(stern, bow, t)
            y = sheer(t) - (.058 if cruiser else .084)
            rows.append([mesh.add_vert((side * (half_beam(t, y - dy) + dx), y - dy,
                                        aurora.shell_point(side, y-dy, z)[2] if cruiser else boat.shell_z(t, y-dy)))
                         for dy, dx in ((0, -.006), (.008, .024), (.026, .029), (.060, .022), (.068, -.009))])
            if i:
                for j in range(4):
                    quad = [rows[-2][j], rows[-1][j], rows[-1][j+1], rows[-2][j+1]]
                    mesh.face(quad if side > 0 else quad[::-1], brass if j == 1 else dark)
        if cruiser:
            # Rounded, recessed opening lights. Conform each rim to the planking.
            for station in (1.15, 2.45, 3.75, 4.85):
                rings = []
                for radius, offset in ((.167, -.014), (.155, .025), (.136, .036), (.12, .018)):
                    points = []
                    for i in range(18):
                        a = tau * i / 18
                        z = station + side * radius * cos(a)
                        t = (z - stern) / (bow - stern)
                        y = sheer(t) - .43 + radius * sin(a)
                        points.append(mesh.add_vert((side * (half_beam(t, y) + offset), y, z)))
                    rings.append(points)
                    if len(rings) > 1:
                        for i in range(18):
                            j = (i + 1) % 18
                            mesh.face([rings[-2][i], points[i], points[j], rings[-2][j]], brass)
                mesh.face(points[::-1], dark)
        else:
            # Low bronze-framed foredeck hatch just ahead of the cockpit.
            mesh.box((side * .26, 1.006, .76), (.037, .058, .52), brass)
            mesh.box((side * .16, 1.046, .52), (.085, .024, .058), brass)
    if cruiser:
        # The gudgeons reach the stock on the animated rudder behind the transom.
        stock = boat.RUDDER_PIVOT.z * 2.1
        for y in (.68, 1.23):
            mesh.box((0, y, stern), (.26, .11, .04), dark)
            mesh.box((0, y, (stern+stock)*.5), (.09, .06, stern-stock), brass)
            mesh.tube((0, y-.063, stock), (0, y+.063, stock), .088, .088, brass, 12)
    else:
        for z in (.52, 1.):
            mesh.box((0, 1.006, z), (.496, .058, .04), brass)
        mesh.box((0, .989, .76), (.50, .064, .45), dark)
    lifering(mesh, Vector((1.06 if cruiser else .53, 1.38 if cruiser else .84, stern - .107)),
             .29 if cruiser else .214, brass, ivory, orange)
    mesh.build("FittedMarineHardware", sharp_angle=54)
    name = "cruiser_details" if cruiser else "sloop_details"
    bpy.ops.export_scene.gltf(filepath=str(boat.OUT.with_name(name + ".glb")),
                              export_animations=False, export_yup=True, export_apply=True)


if __name__ == "__main__":
    if "--cruiser-only" not in sys.argv:
        build(False)
    build(True)
