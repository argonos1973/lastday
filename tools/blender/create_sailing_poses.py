"""Build sailing.glb — seated sailing postures for the sloop (Sailboat.gd).

Four clips, each one second long; Godot seeks them by hiking amount
(t = 0 sitting upright on the windward bench, t = 1 leaning out over the
side with the feet under the hiking strap):

  HelmPort / HelmStarboard  skipper on the port/starboard bench, aft hand
                            on the tiller extension, forward hand on the
                            mainsheet, head turned toward the bow and luff
  CrewPort / CrewStarboard  passenger on the windward bench, hands on the
                            thighs/bench, head toward the bow

The rig is the same Mixamo armature as rowing.glb (identical rest pose), so
PlayerController retargets these clips exactly like the rowing stroke. Each
key is posed with Blender IK (feet on the cockpit sole or under the strap,
hands near their grips; Godot's TwoBoneIK3D refines the hands in game),
then the constraint result is baked into plain FK rotation keys.

Character frame in Blender: facing -Y, left = +X, up = +Z; the rig stands
~3.4 units tall, so 1 m of a 1.75 m sailor is ~2.07 units.

Run from the repo root:
  Blender --background --factory-startup --python tools/blender/create_sailing_poses.py
"""
import math
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "assets" / "animations" / "rowing.glb"
TARGET = ROOT / "assets" / "animations" / "sailing.glb"
UNIT = 2.07          # rig units per metre
FPS = 30
KEYS = (1, 8, 16, 23, 31)

FORWARD = Vector((0, -1, 0))
LEFT = Vector((1, 0, 0))
UP = Vector((0, 0, 1))


def bone(arm, name):
    return arm.pose.bones["mixamorig:" + name]


def world_matrix(arm, pb):
    return arm.matrix_world @ pb.matrix


def set_world(arm, pb, m_world):
    pb.matrix = arm.matrix_world.inverted() @ m_world
    bpy.context.view_layer.update()


def rotate_world(arm, pb, axis, degrees):
    m = world_matrix(arm, pb)
    head = m.translation.copy()
    r = Matrix.Rotation(math.radians(degrees), 4, axis.normalized())
    set_world(arm, pb, Matrix.Translation(head) @ r @ Matrix.Translation(-head) @ m)


def reset_pose(arm):
    for pb in arm.pose.bones:
        pb.location = (0, 0, 0)
        pb.rotation_mode = "QUATERNION"
        pb.rotation_quaternion = (1, 0, 0, 0)
        pb.scale = (1, 1, 1)
        for c in list(pb.constraints):
            pb.constraints.remove(c)
    bpy.context.view_layer.update()


def fit_ik_bone_lengths(arm):
    """Fit IK tails to the next joint without changing the imported rest axes.

    The rowing GLB's Blender bone metadata has centimetre-sized tails in a
    metre-sized rig. Joint heads and skin binds are correct, but those tails
    make Blender solve arms and legs a hundred times longer than the sailor.
    Godot retargeting uses the unchanged joint heads and rest rotations.
    """
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="EDIT")
    for side in ("Left", "Right"):
        for start, end in (("UpLeg", "Leg"), ("Leg", "Foot"),
                           ("Arm", "ForeArm"), ("ForeArm", "Hand")):
            parent = arm.data.edit_bones["mixamorig:" + side + start]
            child = arm.data.edit_bones["mixamorig:" + side + end]
            parent.length = (child.head - parent.head).length
    bpy.ops.object.mode_set(mode="OBJECT")


def empty_at(name, position):
    obj = bpy.data.objects.get(name)
    if obj is None:
        obj = bpy.data.objects.new(name, None)
        bpy.context.scene.collection.objects.link(obj)
    obj.location = position
    return obj


def add_ik(arm, end_bone, target):
    """Two-bone IK without a pole: the joint keeps the bend direction it was
    pre-bent into, which is robust to the Mixamo bone rolls."""
    pb = bone(arm, end_bone)
    c = pb.constraints.new("IK")
    c.target = target
    c.chain_count = 2
    c.use_stretch = False
    return c


def bake_constraints(arm):
    """Apply the evaluated (constraint) pose as plain local transforms."""
    bpy.context.view_layer.update()
    ordered = []

    def walk(b):
        ordered.append(b.name)
        for child in b.children:
            walk(child)

    for b in arm.data.bones:
        if b.parent is None:
            walk(b)
    finals = {name: arm.pose.bones[name].matrix.copy() for name in ordered}
    for pb in arm.pose.bones:
        for c in list(pb.constraints):
            pb.constraints.remove(c)
    bpy.context.view_layer.update()
    for name in ordered:
        arm.pose.bones[name].matrix = finals[name]
        bpy.context.view_layer.update()


def pose_key(arm, role, side, hike):
    """role: 'helm' | 'crew'; side: +1 port bench, -1 starboard bench."""
    reset_pose(arm)
    hips = bone(arm, "Hips")
    # Seated pelvis: lower the root and tilt the pelvis back a little; a
    # hiking sailor sits on the deck edge with the pelvis rolled further.
    m = world_matrix(arm, hips)
    rest_head = m.translation.copy()
    seat = Vector((rest_head.x, rest_head.y, rest_head.z - .44 * UNIT))
    set_world(arm, hips, Matrix.Translation(seat - rest_head) @ m)
    rotate_world(arm, hips, LEFT, -(8 + 14 * hike))
    bpy.context.view_layer.update()
    pelvis = world_matrix(arm, hips).translation.copy()
    # Legs: thighs forward, knees bent, feet on the sole; hiking stretches
    # the legs toward the strap at the centreline.
    reach = lerp(.43, .74, hike)
    drop = lerp(.42, .52, hike)
    for leg_side, name in ((1, "Left"), (-1, "Right")):
        # Pre-bend the knee forward (shin swung back) so IK keeps that plane.
        rotate_world(arm, bone(arm, name + "UpLeg"), LEFT, -40)
        rotate_world(arm, bone(arm, name + "Leg"), LEFT, 65)
        foot = pelvis + FORWARD * reach * UNIT - UP * drop * UNIT + LEFT * leg_side * lerp(.15, .10, hike) * UNIT
        add_ik(arm, name + "Leg", empty_at(name + "FootTarget", foot))
    bpy.context.view_layer.update()
    # Torso: upright with a slight hunch; hiking leans back (outboard) and
    # the neck/head recover to keep the eyes on the sails.
    lean = 4 - 40 * hike
    for name, share in (("Spine", .35), ("Spine1", .35), ("Spine2", .3)):
        rotate_world(arm, bone(arm, name), LEFT, lean * share)
    # Look toward the bow: on the port bench (facing starboard-forward) the
    # bow lies to the sailor's front-left; mirrored on the starboard bench.
    toward_bow = side
    twist = (12 if role == "helm" else 8) * toward_bow
    rotate_world(arm, bone(arm, "Spine2"), UP, twist * .6)
    rotate_world(arm, bone(arm, "Neck"), UP, twist * .6)
    rotate_world(arm, bone(arm, "Neck"), LEFT, -lean * .45)
    rotate_world(arm, bone(arm, "Head"), UP, (30 if role == "helm" else 22) * toward_bow)
    rotate_world(arm, bone(arm, "Head"), LEFT, -(10 if role == "helm" else 4) - lean * .3)
    bpy.context.view_layer.update()
    chest = world_matrix(arm, bone(arm, "Spine2")).translation.copy()
    # Hands: Godot refines them with IK; these are natural fallbacks.
    if role == "helm":
        aft_side = -1 if side > 0 else 1        # port bench: right hand aft
        aft = chest + LEFT * aft_side * .30 * UNIT + FORWARD * .22 * UNIT - UP * .18 * UNIT
        fwd = chest - LEFT * aft_side * .12 * UNIT + FORWARD * .36 * UNIT - UP * .10 * UNIT
        targets = {("Left" if aft_side > 0 else "Right"): aft, ("Right" if aft_side > 0 else "Left"): fwd}
    else:
        targets = {"Left": pelvis + LEFT * .2 * UNIT + FORWARD * .30 * UNIT + UP * .10 * UNIT,
                   "Right": pelvis - LEFT * .2 * UNIT + FORWARD * .30 * UNIT + UP * .10 * UNIT}
    for name, hand in targets.items():
        s = 1 if name == "Left" else -1
        # Arms down from the T-pose, elbows pre-bent toward the front.
        rotate_world(arm, bone(arm, name + "Arm"), FORWARD, -62 * s)
        rotate_world(arm, bone(arm, name + "Arm"), LEFT, -20)
        rotate_world(arm, bone(arm, name + "ForeArm"), LEFT, -65)
        add_ik(arm, name + "ForeArm", empty_at(name + "HandTarget", hand))
    bake_constraints(arm)


def lerp(a, b, t):
    return a + (b - a) * t


def key_pose(arm, frame):
    for pb in arm.pose.bones:
        pb.keyframe_insert("rotation_quaternion", frame=frame)
        if pb.name == "mixamorig:Hips":
            pb.keyframe_insert("location", frame=frame)


def main() -> int:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(SOURCE))
    for obj in list(bpy.data.objects):
        if obj.type == "MESH":
            bpy.data.objects.remove(obj, do_unlink=True)
    arm = next(o for o in bpy.data.objects if o.type == "ARMATURE")
    arm.animation_data_clear()
    fit_ik_bone_lengths(arm)
    for action in list(bpy.data.actions):
        bpy.data.actions.remove(action)
    if arm.animation_data is None:
        arm.animation_data_create()
    scene = bpy.context.scene
    scene.render.fps = FPS
    scene.frame_start = KEYS[0]
    scene.frame_end = KEYS[-1]
    clips = []
    for role in ("helm", "crew"):
        for side, label in ((1, "Port"), (-1, "Starboard")):
            name = ("Helm" if role == "helm" else "Crew") + label
            action = bpy.data.actions.new(name)
            action.use_fake_user = True
            for frame in KEYS:
                arm.animation_data.action = None
                scene.frame_set(frame)
                hike = (frame - KEYS[0]) / (KEYS[-1] - KEYS[0])
                pose_key(arm, role, side, hike)
                arm.animation_data.action = action
                key_pose(arm, frame)
            for fcurve in action.fcurves:
                for point in fcurve.keyframe_points:
                    point.interpolation = "LINEAR"
            # Keep every clip as an NLA strip so the exporter writes them all.
            track = arm.animation_data.nla_tracks.new()
            track.name = name
            track.strips.new(name, KEYS[0], action)
            track.mute = True
            clips.append(name)
            arm.animation_data.action = None
    reset_pose(arm)
    for track in arm.animation_data.nla_tracks:
        track.mute = False
    for obj in list(bpy.data.objects):
        if obj.type == "EMPTY":
            bpy.data.objects.remove(obj)
    bpy.ops.object.select_all(action="DESELECT")
    for obj in bpy.context.scene.objects:
        obj.select_set(True)
    bpy.ops.export_scene.gltf(filepath=str(TARGET), use_selection=True, export_animations=True,
                              export_animation_mode="NLA_TRACKS", export_yup=True,
                              export_force_sampling=True, export_frame_range=False)
    print("SAILING_POSES", TARGET, clips)
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    for arg in argv:
        if arg.startswith("--render="):
            render_previews(arm, clips, Path(arg.split("=", 1)[1]))
    return 0


# ---- Preview: proxy limbs on the rig, seated on the real sloop bench -------
SEATS = {"Helm": (.82, .80, -1.95, .86, .5), "Crew": (.82, .80, -1.12, .97, .24)}
LIMBS = [("Hips", "Spine", .11), ("Spine", "Spine2", .12), ("Spine2", "Neck", .13), ("Neck", "Head", .05),
         ("Head", "HeadTop_End", .10), ("LeftUpLeg", "LeftLeg", .075), ("LeftLeg", "LeftFoot", .06),
         ("LeftFoot", "LeftToeBase", .045), ("RightUpLeg", "RightLeg", .075), ("RightLeg", "RightFoot", .06),
         ("RightFoot", "RightToeBase", .045), ("LeftArm", "LeftForeArm", .05), ("LeftForeArm", "LeftHand", .042),
         ("LeftHand", "LeftHandMiddle2", .04), ("RightArm", "RightForeArm", .05), ("RightForeArm", "RightHand", .042),
         ("RightHand", "RightHandMiddle2", .04), ("LeftShoulder", "LeftArm", .06), ("RightShoulder", "RightArm", .06)]
SCALE = .01 / UNIT


def godot_to_blender(p):
    return Vector((p[0], -p[2], p[1]))


def render_previews(arm, clips, out_dir):
    out_dir.mkdir(parents=True, exist_ok=True)
    bpy.ops.import_scene.gltf(filepath=str(ROOT / "assets" / "models" / "props" / "sailboat.glb"))
    skin = bpy.data.materials.new("ProxySkin")
    skin.use_nodes = True
    next(n for n in skin.node_tree.nodes if n.type == "BSDF_PRINCIPLED").inputs["Base Color"].default_value = (.75, .55, .42, 1)
    cloth = bpy.data.materials.new("ProxyCloth")
    cloth.use_nodes = True
    next(n for n in cloth.node_tree.nodes if n.type == "BSDF_PRINCIPLED").inputs["Base Color"].default_value = (.15, .25, .35, 1)
    # The imported armature carries Mixamo's Y-up correction in its object
    # rotation: compose the preview placement on top of it.
    base = Matrix.Scale(1.0 / UNIT, 4) @ arm.matrix_world.copy()
    proxies = []
    for a, b, radius in LIMBS:
        mesh = bpy.data.meshes.new("Limb" + a)
        bpy.ops.mesh.primitive_cylinder_add(vertices=10, radius=1, depth=1)
        cyl = bpy.context.active_object
        cyl.name = "Limb_" + a
        cyl.data.materials.append(skin if a in ("Head", "Neck", "LeftHand", "RightHand") else cloth)
        proxies.append((cyl, a, b, radius))
    scene = bpy.context.scene
    world = bpy.data.worlds.new("Sky")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs["Color"].default_value = (.6, .7, .82, 1)
    scene.world = world
    sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
    sun.data.energy = 3.0
    sun.rotation_euler = (math.radians(45), 0, math.radians(30))
    scene.collection.objects.link(sun)
    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
    cam.data.lens = 40
    scene.collection.objects.link(cam)
    scene.camera = cam
    scene.render.engine = "BLENDER_EEVEE_NEXT"
    scene.render.resolution_x = 960
    scene.render.resolution_y = 720
    for track in arm.animation_data.nla_tracks:
        track.mute = True
    for clip in clips:
        role = "Helm" if clip.startswith("Helm") else "Crew"
        side = 1.0 if clip.endswith("Port") else -1.0
        sx, sy, sz, fx, fz = SEATS[role]
        arm.animation_data.action = bpy.data.actions[clip]
        for t, frame in ((0, KEYS[0]), (1, KEYS[-1])):
            scene.frame_set(frame)
            facing = godot_to_blender(Vector((-side * fx, 0, fz))).normalized()
            turn = Matrix.Rotation(math.atan2(facing.x, -facing.y), 4, "Z")
            arm.matrix_world = turn @ base
            bpy.context.view_layer.update()
            seat = godot_to_blender(Vector((side * lerp(sx, 1.0, t), sy + .14 * t, sz)))
            hips = arm.matrix_world @ arm.pose.bones["mixamorig:Hips"].head
            arm.matrix_world = Matrix.Translation(seat + Vector((0, 0, .1)) - hips) @ turn @ base
            bpy.context.view_layer.update()
            for cyl, a, b, radius in proxies:
                pa = arm.matrix_world @ arm.pose.bones["mixamorig:" + a].head
                pb = arm.pose.bones.get("mixamorig:" + b)
                pb = arm.matrix_world @ (pb.head if pb is not None else arm.pose.bones["mixamorig:" + a].tail)
                axis = pb - pa
                cyl.location = (pa + pb) * .5
                cyl.rotation_mode = "QUATERNION"
                cyl.rotation_quaternion = Vector((0, 0, 1)).rotation_difference(axis.normalized())
                cyl.scale = (radius, radius, axis.length)
            bpy.context.view_layer.update()
            sz_target = sz
            for view, (eye, target) in enumerate(((Vector((-side * 2.6, 2.3, sz_target + .6)), Vector((side * .6, 1.0, sz_target))),
                                                  (Vector((side * .4, 2.6, sz_target - 4.2)), Vector((side * .5, 1.0, sz_target + .2))))):
                cam.location = godot_to_blender(eye)
                direction = godot_to_blender(target) - cam.location
                cam.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
                scene.render.filepath = str(out_dir / f"{clip}_t{t}_v{view}.png")
                bpy.ops.render.render(write_still=True)
                print("RENDERED", scene.render.filepath)


if __name__ == "__main__":
    raise SystemExit(main())
