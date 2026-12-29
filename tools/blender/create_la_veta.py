"""Export the fixed machinery and its matching collision schedule.

Edit sources/la_veta.blend. Run blender -b --factory-startup -P create_la_veta.py.
All origins are sockets in the NorthPass survey. The empty cubes in Physics
are in the corresponding mesh's local frame, not the mine's world frame.
"""
import sys
from pathlib import Path

import bpy
from mathutils import Matrix

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from export_heritage import export_batches


OUT = HERE.parents[1] / "assets/models/environment"
Y_UP = Matrix(((1, 0, 0), (0, 0, 1), (0, -1, 0)))
SOLIDS = ("PitSet", "PitHead", "OreTub", "VentStation", "PitWinch", "OreChute", "PitChest", "PitScree")
DETAILS = ("PitTrack", "PitLines", "PitLamp", "PitChain", "PitBoard", "PitSurvey", "PitVein")


def vector(values):
    return "Vector3(" + ", ".join(str(round(v, 5) or 0) for v in values) + ")"


def layout(physics):
    rows = {name: [] for name in SOLIDS}
    for obj in sorted(physics.objects, key=lambda o: o.name):
        assert obj.type == "EMPTY" and obj.empty_display_type == "CUBE" and not obj.parent
        position, rotation, scale = obj.matrix_world.decompose()
        assert min(scale) > 0, obj.name
        size = [abs(v) * 2 * obj.empty_display_size for v in Y_UP @ scale]
        angles = (Y_UP @ rotation.to_matrix() @ Y_UP.transposed()).to_euler("ZXY")
        rows[obj["model"]].append(
            f'["wall", {vector(Y_UP @ position)}, {vector(size)}, {vector(angles)}]')
    assert all(rows.values()), "Missing mine collision"
    records = ",\n".join(f'"{key}": [\n' + ",\n".join(items) + "\n]" for key, items in rows.items())
    return '[gd_resource type="Resource" format=3]\n\n[resource]\nmetadata/solids = {\n' + records + '\n}\n'


def export():
    bpy.ops.wm.open_mainfile(filepath=str(HERE / "sources/la_veta.blend"), load_ui=False)
    groups = bpy.context.scene.collection.children
    plan = layout(groups["Physics"])
    batches = [groups[name] for name in SOLIDS + DETAILS]
    assert all("attribution" in group for group in batches)
    target = OUT / "la_veta.glb"
    export_batches(batches, target)
    (OUT / "la_veta_layout.tres").write_text(plan)
    print("LA VETA", target.stat().st_size, "bytes", len(batches), "meshes")


if __name__ == "__main__":
    export()
