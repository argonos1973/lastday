"""Bake the Mixamo Pushing take as a mesh-free shared locomotion clip.

/Applications/Blender.app/Contents/MacOS/Blender --background --factory-startup \
    --python tools/blender/import_pushing.py
"""
import hashlib
import json
from pathlib import Path
import bpy

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "assets_src" / "Pushing.fbx"
OUTPUT = ROOT / "assets/animations"
FPS = 30

assert SOURCE.exists(), "assets_src/Pushing.fbx must exist"
sha256 = hashlib.sha256(SOURCE.read_bytes()).hexdigest()
bpy.ops.object.select_all(action="SELECT")
bpy.ops.object.delete(use_global=False)
bpy.context.scene.render.fps = FPS
bpy.ops.import_scene.fbx(filepath=str(SOURCE))
rigs = [obj for obj in bpy.context.scene.objects if obj.type == "ARMATURE"]
assert len(rigs) == 1
rig = rigs[0]
# The download ships the dressed Remy meshes and texture set. The shared
# motion library retargets rotations only, so strip all of that payload.
for obj in [o for o in bpy.context.scene.objects if o.type == "MESH"]:
    bpy.data.objects.remove(obj, do_unlink=True)
for images in list(bpy.data.images):
    if images.name not in {"Render Result", "Viewer Node"}:
        bpy.data.images.remove(images)
source_action = rig.animation_data.action
first, last = source_action.frame_range
poses = []
for frame in range(int(first), int(last) + 1):
    bpy.context.scene.frame_set(frame)
    poses.append({bone.name: bone.matrix_basis.to_quaternion().copy()
                  for bone in rig.pose.bones})
# Keep the take in place: player capsule input supplies the forward pressure
# and the hull supplies the opposing contact. Rotation-only keys also make the
# clip safe to share with every compatible character skeleton.
action = bpy.data.actions.new("push")
rig.animation_data.action = action
for frame, pose in enumerate(poses, 1):
    for bone in rig.pose.bones:
        bone.rotation_mode = "QUATERNION"
        bone.rotation_quaternion = pose[bone.name]
        bone.keyframe_insert("rotation_quaternion", frame=frame, group=bone.name)
for curve in action.fcurves:
    for key in curve.keyframe_points:
        key.interpolation = "LINEAR"
for other in list(bpy.data.actions):
    if other != action:
        bpy.data.actions.remove(other)
bpy.context.scene.frame_start = 1
bpy.context.scene.frame_end = len(poses)
bpy.context.scene.frame_set(1)
rig.name = "Armature"
bpy.ops.export_scene.gltf(
    filepath=str(OUTPUT / "pushing.glb"), export_format="GLB",
    export_animations=True, export_animation_mode="ACTIONS",
    export_frame_range=True, export_materials="NONE",
)
(OUTPUT / "pushing.SOURCES.json").write_text(json.dumps({
    "source": "https://www.mixamo.com/",
    "name": "Pushing",
    "source_file": "assets_src/Pushing.fbx",
    "source_sha256": sha256,
    "source_frames": [first, last],
    "fps": FPS,
    "bones": len(rig.data.bones), "meshes": 0,
    "adaptation": "Mesh/textures removed; rotation-only rebake keeps the push in place.",
    "regenerate": "tools/blender/import_pushing.py",
}, ensure_ascii=False, indent=2) + "\n")
print("PUSHING_BAKED", len(poses) / FPS, "seconds", len(rig.data.bones), "bones")
