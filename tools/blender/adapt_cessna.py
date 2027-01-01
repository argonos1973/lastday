"""Export the packed La Vega amphibian, based on TonyWony's CC BY 4.0 172Kr.

blender -b --factory-startup -P tools/blender/adapt_cessna.py
Pass -- original.glb to rebuild just the donor rig and piston recording.
"""
import json
import sys
import wave
from array import array
from math import sin, tau
from pathlib import Path
from random import Random

import bpy
from mathutils import Matrix

sys.path.insert(0, str(Path(__file__).resolve().parent))
from adapt_lince_models import ROOT, detach, hinge, join, marker


UNIT = 1.17  # 15.84 world units across the wings, for the 2.7-unit Mixamo rig.
SOURCE = "e104f0a64da5499d9b8b9d60dc896cf8"


def piston_loop():
    """Four cylinders, two firing pulses per turn at 2400 RPM, prop wash."""
    rng = Random(172)
    rate = 24000
    samples = array("h")
    buffeting = 0
    for i in range(rate * 4):
        t = tau * i / rate
        angle = 40 * t + .11 * sin(2.25 * t) + .035 * sin(6 * t)
        exhaust = sum(sin(k * angle + .13 * k) * a for k, a in [
            (1, .15), (2, .58), (3, .12), (4, .32), (6, .18), (8, .1), (12, .06)])
        buffeting = buffeting * .84 + rng.uniform(-.22, .22)
        wash = buffeting * (.44 + .25 * sin(2 * angle))
        samples.append(round(13200 * (exhaust + wash)))
    with wave.open(str(ROOT / "assets/audio/cessna_engine.wav"), "wb") as stream:
        stream.setparams((1, 2, rate, 0, "NONE", "not compressed"))
        stream.writeframes(samples.tobytes())


def adapt(path):
    with path.open("rb") as stream:
        header = stream.read(20)
        extras = json.loads(stream.read(int.from_bytes(header[12:16], "little")))["asset"]["extras"]
    assert extras["source"].endswith(SOURCE) and "CC-BY-4.0" in extras["license"]
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(path), merge_vertices=True)
    bpy.context.view_layer.update()
    fit = Matrix.Translation((0, 0, .02907)) @ Matrix.Diagonal((-1, -1, 1, 1))
    parts = {}
    # Flatten the FBX hierarchy before grouping by physical hinge. The many
    # little panel buttons can then share one draw per material.
    for obj in list(bpy.context.scene.objects):
        if obj.type != "MESH":
            continue
        mesh = obj.data.copy()
        mesh.transform(fit @ obj.matrix_world)
        part = bpy.data.objects.new("Fitted", mesh)
        bpy.context.scene.collection.objects.link(part)
        parts[obj.name] = part

    def take(name, *prefixes):
        group = [parts.pop(key) for key in list(parts) if key.startswith(prefixes)]
        assert group, prefixes
        return join(name, group)

    yokes = take("Yokes", "Cube.085")
    left = detach(yokes, (-1, .8, 1.4), (0, 1.2, 1.8))
    rig = [
        hinge(take("Prop", "prop.", "spinner."), "Propeller", (0, 1.764, -3.35)),
        hinge(take("Elev", "elvtoero."), "Elevator", (0, 1.35, 5.2)),
        hinge(take("Fin", "rudder."), "Rudder", (0, 1.35, 5.25)),
        hinge(take("Flap", "flaps."), "Flaps", (0, 2.22, .54)),
        hinge(take("Port", "aileron.001"), "PortAileron", (-4.9, 2.34, .24)),
        hinge(take("Starboard", "aileron.000"), "StarboardAileron", (4.9, 2.34, .24)),
        hinge(take("Nose", "Torus.002"), "NoseWheel", (0, .238, -2.379)),
        hinge(take("Gear", "Torus.003"), "MainWheels", (0, .23, -.422)),
        hinge(left, "PilotYoke", (-.28, 1.59, -.87)),
        hinge(yokes, "RightYoke", (.28, 1.59, -.87)),
        marker("DisplayMount", (-.05571, 1.76954, -1.1039)),
    ]
    frame = join("Airframe", list(parts.values()))
    for key, value in extras.items():
        frame[key] = value
    frame["changes"] = "Unit and axes, glass and enamel, batching, wheel, propeller, flight surface and yoke pivots"
    for mat in bpy.data.materials:
        if not mat.use_nodes:
            continue
        shader = next((n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
        if not shader:
            continue
        if mat.name == "glass":
            shader.inputs["Roughness"].default_value = .13
            shader.inputs["Base Color"].default_value = (.25, .38, .44, 1)
            shader.inputs["Alpha"].default_value = .19
        elif mat.name == "g1000_display":
            shader.inputs["Base Color"].default_value = (.009, .018, .021, 1)
            shader.inputs["Roughness"].default_value = .24
        elif mat.name in ("fuselarge", "wings", "tail", "controll_surface", "wheel_pants"):
            shader.inputs["Roughness"].default_value = .42
        elif mat.name == "spinner":
            shader.inputs["Metallic"].default_value = .72
            shader.inputs["Roughness"].default_value = .27
    bpy.ops.object.select_all(action="DESELECT")
    for obj in [frame, *rig]:
        obj.select_set(True)
        obj.location *= UNIT
        if obj.type == "MESH":
            obj.data.transform(Matrix.Scale(UNIT, 4))
    bpy.context.view_layer.update()
    target = ROOT / "build/tmp/cessna_donor.glb"
    bpy.ops.export_scene.gltf(filepath=str(target), use_selection=True, export_format="GLB",
                              export_skins=False, export_animations=False, export_extras=True)
    print("CESSNA", target, target.stat().st_size, "bytes", frame.dimensions)


def export_amphibian():
    bpy.ops.wm.open_mainfile(filepath=str(ROOT / "tools/blender/sources/cessna_172.blend"), load_ui=False)
    # The workshop keeps the two floats, deck fittings and cabin trim editable.
    # Batch rigid pieces only. Keep control, wheel and gear axes in game units.
    scene = bpy.context.scene
    for group in scene.collection.children:
        if "batch" in group:
            key = group["batch"]
            pivot = scene.objects[key]
            join(key, [pivot] + [part for part in group.objects if part != pivot])
    frame = scene.objects["Airframe"]
    assert frame["source"].endswith(SOURCE) and "CC-BY-4.0" in frame["license"]
    assert frame.matrix_world == Matrix.Identity(4)
    assert {"NoseWheel", "MainWheels", "BowGear", "MainGear", "WaterRudders", "PilotYoke", "Blades", "Shutter",
            "RightYoke", "Propeller", "DisplayMount", "PortAileron", "StarboardAileron",
            "Elevator", "Rudder", "Flaps"} <= set(scene.objects.keys())
    assert {part.name for part in scene.objects["WaterRudders"].children} == {"PortBlade", "StarboardBlade"}
    target = ROOT / "assets/models/props/cessna_172.glb"
    result = bpy.ops.export_scene.gltf(filepath=str(target), export_format="GLB",
                                       export_skins=False, export_animations=False, export_extras=True)
    assert "FINISHED" in result
    print("AMPHIBIAN", target, target.stat().st_size, "bytes")


if __name__ == "__main__":
    if "--" in sys.argv:
        adapt(Path(sys.argv[sys.argv.index("--") + 1]).resolve())
        piston_loop()
    else:
        export_amphibian()
