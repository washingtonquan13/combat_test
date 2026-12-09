"""Mixamo clips onto the game's humanoid rig, for tools/locomotion/land_mixamo.gd.

    blender -b --factory-startup --python tools/locomotion/mixamo_retarget.py

Reads the Mixamo FBX takes in CLIPS (downloaded "Without Skin", 30 fps, from
SOURCE) and writes tools/locomotion/takes/mixamo.glb: the humanoid rig's own
skeleton (imported from its baked .glb, so the rest is the game's to the bit)
with one action per clip, and no mesh. The clips keep their travel and turn;
land_mixamo.gd bakes them in place.

The rig (tools/rig/humanoid_rig.glb, the retired MPFB hero's skeleton) is
MPFB's "mixamo_unity" rig,
Mixamo's own bones by name (the extra jaw, eye, breast and buttock bones have
no source and follow their parents), so each bone takes its source bone's
motion by name. How each one takes it depends on why its rest differs from
the source's:

  the limbs           differ a little by POSE: both rest in a T (the hero in
                      MPFB's T-pose), but the
                      hero's arms sit ~4 deg, its forearms ~8 deg and its
                      hands ~12 deg off Mixamo's, and MakeHuman's fingers rest
                      curled (20-40 deg). Each is laid so its head -> child-head
                      line runs along the source's, and takes the source's
                      turn from there.
  BUILD (spine, pelvis, neck, head, clavicles, feet, toes)
                      differ by BUILD (the hero's S-curved spine, sloped
                      clavicles, low ankle): each takes the source's turn away
                      from its rest on the hero's own rest. Laying these along
                      the source would put the Y Bot's body on the hero
                      (shrugged shoulders, a straight back, toes down).

No posture correction: what the mocap did is what plays. The hips' path is
scaled by leg (hip height) and dropped so the lower ankle on the first frame
stands at the rest's height. Each clip prints its worst limb-direction and
bone-turn error against the source (both 0.0 when right), its lowest toe and
its loop seam.
"""
import bpy, math, os
from mathutils import Matrix, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
HERO = os.path.join(HERE, "..", "..", "tools", "rig", "humanoid_rig.glb")
OUT = os.path.join(HERE, "takes", "mixamo.glb")
PACK = "D:/ai_motion/mixamo/locomotion_pack/"
STARTS = "D:/ai_motion/mixamo/starts_stops/"
# game clip name: (Mixamo file, played mirrored). The Locomotion Pack's loops
# and turns; Standing Idle, Start Walking, Stop Walking and Run To Stop, each
# stop also mirrored so there is one off either foot.
CLIPS = {
    "idle": (STARTS + "standing idle", False),
    "walk": (PACK + "walking", False),
    "run": (PACK + "running", False),
    "turn_l90": (PACK + "left turn 90", False),
    "turn_r90": (PACK + "right turn 90", False),
    "turn_l180": (PACK + "left turn", False),
    "turn_r180": (PACK + "right turn", False),
    "walk_start": (STARTS + "start walking", False),
    "walk_stop_a": (STARTS + "stop walking", False),
    "walk_stop_b": (STARTS + "stop walking", True),
    "run_stop_a": (STARTS + "run to stop", False),
    "run_stop_b": (STARTS + "run to stop", True),
}
# LADDER=1: the three ladder takes instead (Mixamo "Start Climbing Ladder",
# "Climbing Ladder", "Climbing To Top"), into their own glb for
# tools/locomotion/land_ladder.gd. Its baking finds the rungs from the hands
# and feet, so the first-frame drop below does not matter to it.
LADDER = os.environ.get("LADDER") == "1"
if LADDER:
    OUT = os.path.join(HERE, "takes", "mixamo_ladder.glb")
    LADDER_DIR = os.environ.get("LADDER_DIR", "D:/BrowserDownloads/")
    CLIPS = {
        "ladder_start": (LADDER_DIR + "Start Climbing Ladder", False),
        "ladder_up": (LADDER_DIR + "Climbing Ladder", False),
        "ladder_top": (LADDER_DIR + "Climbing To Top", False),
    }

# MOTIFECT=1: the Motifect locomotion pack's BVH takes instead (Motifect AI,
# free for commercial use, raw files not to be redistributed), into their own
# glb: the game's idle (idle_neutral) since 2026-11-18. Its skeleton rests in a T like Mixamo's but
# names its bones its own way, so each is renamed to its Mixamo twin on import
# (MOTIFECT_NAMES) and the retarget below runs unchanged. Its hands have a
# metacarpal before each finger (Index1..4), which Mixamo has not: the
# knuckle is its Index2. The jaw, eyes, second neck bone and metacarpals have
# no Mixamo twin and are left out; the bones below them keep their own turn
# in the world, so nothing downstream moves.
MOTIFECT = os.environ.get("MOTIFECT") == "1"
MOTIFECT_NAMES = {"Hips": "Hips", "Spine1": "Spine", "Spine2": "Spine1", "Chest": "Spine2",
                  "Neck1": "Neck", "Head": "Head", "HeadEnd": "HeadTop_End"}
for _s in ("Left", "Right"):
    MOTIFECT_NAMES.update({_s + n: _s + n for n in ("Shoulder", "Arm", "ForeArm", "Hand", "Foot", "ToeBase")})
    MOTIFECT_NAMES.update({_s + "Leg": _s + "UpLeg", _s + "Shin": _s + "Leg", _s + "ToeEnd": _s + "Toe_End"})
    for i in (1, 2, 3):
        MOTIFECT_NAMES[_s + "HandThumb%d" % i] = _s + "HandThumb%d" % i
    MOTIFECT_NAMES[_s + "HandThumbEnd"] = _s + "HandThumb4"
    for fing in ("Index", "Middle", "Ring", "Pinky"):
        for i in (2, 3, 4):
            MOTIFECT_NAMES[_s + "Hand%s%d" % (fing, i)] = _s + "Hand%s%d" % (fing, i - 1)
        MOTIFECT_NAMES[_s + "Hand%sEnd" % fing] = _s + "Hand%s4" % fing
if MOTIFECT:
    OUT = os.path.join(HERE, "takes", "motifect.glb")
    MOTIFECT_DIR = os.environ.get("MOTIFECT_DIR", "D:/ai_motion/motifect/BVH/")
    CLIPS = {"idle": (MOTIFECT_DIR + "idle_neutral", False)}

# MOTIFECT_COMBAT=1: the unarmed punches and kicks (Motifect "combat complete"
# pack, same skeleton and licence as the locomotion pack) into their own glb
# for land_unarmed.gd. Only the clips the game plays are copied into
# assets/motifect_combat/ (see its SOURCE.txt); COMBAT_CLIPS=a,b,c retargets
# any others from MOTIFECT_COMBAT_DIR for review.
MOTIFECT_COMBAT = os.environ.get("MOTIFECT_COMBAT") == "1"
if MOTIFECT_COMBAT:
    MOTIFECT = True
    OUT = os.path.join(HERE, "takes", "motifect_combat.glb")
    _MC = os.environ.get("MOTIFECT_COMBAT_DIR", os.path.join(HERE, "..", "..", "assets", "motifect_combat") + "/")
    _names = os.environ.get("COMBAT_CLIPS", "jab_right,hook_left,front_kick").split(",")
    CLIPS = {n: (_MC + n, False) for n in _names}

# ARM SPACE, degrees per clip (Mixamo's "Character Arm-Space"): each whole arm,
# upper arm to fingertips, swung out from the body about the chest's forward
# axis at the shoulder, every frame. Not a posture correction but a
# proportion: the takes' arms hang at the source actor's width, and the game's
# broadest bodies (the CC female's hips) are wider, so a hand that rests at
# the source's thigh rests inside theirs. Measured (2026-11-22) with an
# untracked probe skinning each body per frame: the female's hands sank 42 mm
# into her thighs at 0, 9 mm at 4, cleared at 5; 6 leaves ~1 cm. A
# MOTIFECT=1 ARM_SPACE=<deg> run overrides it for every clip.
ARM_SPACE = {"idle": 6.0} if MOTIFECT and not MOTIFECT_COMBAT else {}
if os.environ.get("ARM_SPACE"):
    ARM_SPACE = {n: float(os.environ["ARM_SPACE"]) for n in CLIPS}

# DUEL=1: the duel's candidate clips (docs/plans/bg3_cinematics.md, the
# Mixamo rebuild of M1/M2) into their own glb, for review and for the
# exchange bake. From D:/ai_motion/mixamo/duel (see its LICENSE.txt): the
# Sword And Shield Pack's attacks, slashes, deaths, jumps and idles, and
# single clips for the victim, the thrust, the deaths and the leap.
DUEL = os.environ.get("DUEL") == "1"
if DUEL:
    OUT = os.path.join(HERE, "takes", "mixamo_duel.glb")
    D = "D:/ai_motion/mixamo/duel/"
    SS = D + "sword_shield_pack/sword and shield "
    CLIPS = {"victim_terrified": (D + "Terrified", False),
             "thrust_stabbing": (D + "Stabbing", False),
             "death_back": (D + "Standing React Death Backward", False),
             "death_fwd": (D + "Standing React Death Forward", False),
             "death_fall_fwd": (D + "Falling Forward Death", False),
             "gs_downward_slash": (D + "Great Sword Slash", False),
             "gs_jump_attack": (D + "Great Sword Jump Attack", False)}
    for stem, n in (("attack", 4), ("slash", 5), ("death", 2), ("jump", 2), ("idle", 4), ("impact", 3), ("kick", 1)):
        for i in range(1, n + 1):
            CLIPS["ss_%s_%d" % (stem, i)] = (SS + stem + ("" if i == 1 else " (%d)" % i), False)

# CROUCH=1: the crouch takes for sneaking (LocomotionSet.sneak) into their own
# glb, for review and for land_mixamo.gd's crouch landing. From
# D:/ai_motion/mixamo/crouch (FBX Without Skin, 30 fps, In Place OFF: the
# landing takes a walk's speed from how far its hips travel).
CROUCH = os.environ.get("CROUCH") == "1"
if CROUCH:
    OUT = os.path.join(HERE, "takes", "mixamo_crouch.glb")
    C = os.environ.get("CROUCH_DIR", "D:/ai_motion/mixamo/crouch/")
    CLIPS = {"crouch_idle_a": (C + "Crouch Idle", False),
             "crouch_idle_b": (C + "Crouching Idle", False),
             "crouch_walk_a": (C + "Crouched Walking", False),
             "crouch_walk_b": (C + "Crouch Walk Forward", False),
             "crouch_walk_c": (C + "Sneak Walk", False),
             "crouch_down": (C + "Stand To Crouch", False),
             "crouch_up": (C + "Crouch To Standing Idle", False)}

# GETUP=1: the two get-ups a thrown unit stands with (LimpBody), into their
# own glb for land_getup.gd. From D:/ai_motion/mixamo/getup (Mixamo "Getting
# Up": from back, from stomach). They start lying, so the drop is taken from
# the LAST frame, where the take stands.
GETUP = os.environ.get("GETUP") == "1"
if GETUP:
    OUT = os.path.join(HERE, "takes", "mixamo_getup.glb")
    GU = os.environ.get("GETUP_DIR", "D:/ai_motion/mixamo/getup/")
    CLIPS = {"get_up_back": (GU + "getup_back", False),
             "get_up_front": (GU + "getup_front", False)}

P = "mixamorig:"
# the child that sets a bone's direction where it has several (or none, in the target)
AIM = {"Hips": "Spine", "Spine2": "Neck", "LeftHand": "LeftHandMiddle1", "RightHand": "RightHandMiddle1",
       "Head": "HeadTop_End", "LeftToeBase": "LeftToe_End", "RightToeBase": "RightToe_End"}
BUILD = {"Hips", "Spine", "Spine1", "Spine2", "Neck", "Head", "LeftShoulder", "RightShoulder",
         "LeftFoot", "RightFoot", "LeftToeBase", "RightToeBase"}

for o in list(bpy.data.objects):
    bpy.data.objects.remove(o, do_unlink=True)
bpy.ops.import_scene.gltf(filepath=HERO, bone_heuristic="BLENDER")
A = next(o for o in bpy.data.objects if o.type == 'ARMATURE')
for o in [o for o in bpy.data.objects if o is not A]:
    bpy.data.objects.remove(o, do_unlink=True)
for act in list(bpy.data.actions):
    bpy.data.actions.remove(act)
bpy.context.scene.render.fps = 30
BONES = [b.name for b in A.data.bones]           # parents before children
PARENT = {b.name: (b.parent.name if b.parent else None) for b in A.data.bones}
REST = {b.name: A.matrix_world @ b.matrix_local for b in A.data.bones}


def aim_of(name, kids):
    """The source bone (prefixed) that sets source bone `name`'s line."""
    s = name[len(P):]
    if s in AIM:
        return P + AIM[s]
    if s[-1] == "3" and "Hand" in s:            # finger tips: the source's _4 end bone
        return name[:-1] + "4"
    return kids[0] if len(kids) == 1 else None


def laid_rest(s_rest, aim):
    """Each target bone's rest turn, laid along the source's line for a limb."""
    T = {}
    for b in BONES:
        R = REST[b].to_3x3().normalized()
        k = aim.get(P + b)
        if b not in BUILD and P + b in s_rest and k in s_rest:
            want = (s_rest[k].translation - s_rest[P + b].translation).normalized()
            tk = k[len(P):]
            have = (REST[tk].translation - REST[b].translation).normalized() if tk in REST else R.col[1].normalized()
            R = have.rotation_difference(want).to_matrix() @ R
        T[b] = R
    return T


def swap(name):
    """The bone's other-side twin ("LeftHand" <-> "RightHand")."""
    if "Left" in name:
        return name.replace("Left", "Right")
    return name.replace("Right", "Left")


FLIP = Matrix.Diagonal((-1.0, 1.0, 1.0))          # across the source's middle (its x is to the side)
FLIP4 = Matrix.Diagonal((-1.0, 1.0, 1.0, 1.0))


ARM_CHAIN = ("Arm", "ForeArm", "Hand")


def arm_space(G, Mw, deg):
    """Each arm, upper arm down, turned `deg` out from the body about the
    chest's forward axis (in place: G is every source bone's world turn from
    rest, which the target's arm bones take, positions following the chain)."""
    left = (Mw[P + "LeftShoulder"].translation - Mw[P + "RightShoulder"].translation).normalized()
    up = (Mw[P + "Neck"].translation - Mw[P + "Spine"].translation).normalized()
    fwd = left.cross(up).normalized()
    for s, out in (("Left", left), ("Right", -left)):
        arm = (Mw[P + s + "ForeArm"].translation - Mw[P + s + "Arm"].translation).normalized()
        R = Matrix.Rotation(math.radians(deg), 3, fwd)
        if (R @ arm).dot(out) < arm.dot(out):    # the way that takes the arm from the body
            R = Matrix.Rotation(-math.radians(deg), 3, fwd)
        for n in G:
            if n.startswith(s) and (n[len(s):] in ARM_CHAIN or n[len(s):].startswith("Hand")):
                G[n] = R @ G[n]


def retarget(fbx, action, mirror=False):
    spread = ARM_SPACE.get(action, 0.0)
    before, acts = set(bpy.data.objects), set(bpy.data.actions)
    if MOTIFECT:
        bpy.ops.import_anim.bvh(filepath=fbx, global_scale=0.01, use_fps_scale=False, update_scene_fps=False)
    else:
        bpy.ops.import_scene.fbx(filepath=fbx, automatic_bone_orientation=False, ignore_leaf_bones=False)
    new = [o for o in bpy.data.objects if o not in before]
    src = next(o for o in new if o.type == 'ARMATURE')
    if MOTIFECT:                                 # Mixamo's names; the bones with no twin set apart
        for b in list(src.data.bones):
            b.name = P + MOTIFECT_NAMES.get(b.name, "unused_" + b.name)
    s_rest = {b.name: src.matrix_world @ b.matrix_local for b in src.data.bones}
    aim = {b.name: aim_of(b.name, [c.name for c in b.children]) for b in src.data.bones}
    T = laid_rest(s_rest, aim)
    s_inv = {n: m.to_3x3().normalized().inverted() for n, m in s_rest.items()}
    # A BVH rests its hips at the origin and its feet below it: its leg is
    # measured down to the toe tip, which a Mixamo T stands on the ground.
    floor = s_rest[P + "LeftToe_End"].translation.z if MOTIFECT else 0.0
    scale = REST["Hips"].translation.z / (s_rest[P + "Hips"].translation.z - floor)
    side = s_rest[P + "LeftUpLeg"].translation - s_rest[P + "RightUpLeg"].translation
    assert not mirror or abs(side.x) > 10 * max(abs(side.y), abs(side.z)), "the source's side is not along x"

    a, z = map(int, src.animation_data.action.frame_range)
    sc = bpy.context.scene
    frames, src_dirs = [], []
    for f in range(a, z + 1):
        sc.frame_set(f)
        bpy.context.view_layer.update()
        Mw = {n: src.matrix_world @ src.pose.bones[n].matrix for n in s_rest}
        G = {n[len(P):]: Mw[n].to_3x3().normalized() @ s_inv[n] for n in s_rest}
        if mirror:                               # across the body's middle: the other side's turn, x flipped
            G = {n: FLIP @ G[swap(n)] @ FLIP for n in G}
            Mw = {n: FLIP4 @ Mw[swap(n)] for n in Mw}
        if spread:
            arm_space(G, Mw, spread)
        frames.append((G, Mw[P + "Hips"].translation.copy()))
        src_dirs.append({b: (Mw[aim[P + b]].translation - Mw[P + b].translation).normalized()
                         for b in BONES if b not in BUILD and aim.get(P + b) in Mw and aim[P + b][len(P):] in REST})
    for o in new:
        bpy.data.objects.remove(o, do_unlink=True)
    for x in [x for x in bpy.data.actions if x not in acts]:
        bpy.data.actions.remove(x)

    # world matrices of every target bone, every frame; travel kept, hips scaled by leg
    h0 = frames[0][1]
    out = []
    for G, hip in frames:
        h = hip - Vector((h0.x, h0.y, 0.0))
        hip_w = Vector((h.x * scale + REST["Hips"].translation.x, h.y * scale + REST["Hips"].translation.y, h.z * scale))
        W = {}
        for b in BONES:
            p = PARENT[b]
            if p is None:                        # the game's root bone: stays at rest
                W[b] = REST[b].copy()
                continue
            rel = REST[p].inverted() @ REST[b]
            M = (G[b] @ T[b]).to_4x4() if b in G else (W[p].to_3x3() @ rel.to_3x3()).to_4x4()
            M.translation = hip_w if b == "Hips" else (W[p] @ rel).translation
            W[b] = M
        out.append(W)
    stood = out[-1] if GETUP else out[0]
    drop = min(stood["LeftFoot"].translation.z, stood["RightFoot"].translation.z) - REST["LeftFoot"].translation.z
    for W in out:
        for b in W:
            if PARENT[b] is not None:
                W[b].translation.z -= drop

    act = bpy.data.actions.new(action)
    act.use_fake_user = True
    if A.animation_data is None:
        A.animation_data_create()
    A.animation_data.action = act
    last = {}
    for f, W in enumerate(out):
        for b in BONES:
            p = PARENT[b]
            rest_rel = (A.matrix_world.inverted() @ REST[b]) if p is None else (REST[p].inverted() @ REST[b])
            pose_rel = (A.matrix_world.inverted() @ W[b]) if p is None else (W[p].inverted() @ W[b])
            loc, rot, _ = (rest_rel.inverted() @ pose_rel).decompose()
            if b in last and last[b].dot(rot) < 0.0:
                rot.negate()
            last[b] = rot.copy()
            pb = A.pose.bones[b]
            pb.rotation_mode = 'QUATERNION'
            pb.rotation_quaternion = rot
            pb.keyframe_insert("rotation_quaternion", frame=f)
            if b == "Hips":
                pb.location = loc
                pb.keyframe_insert("location", frame=f)
    return measure(out, src_dirs, aim, frames, T)


def measure(out, src_dirs, aim, frames, T):
    """Played back from the keyed action: the worst angle between any limb's line
    and the source's, the worst full turn of any bone against the source's turn
    from rest, the lowest toe, and how far the last frame's pose is from the first."""
    sc = bpy.context.scene
    worst = tw = 0.0
    toes = []
    for f, sd in enumerate(src_dirs):
        sc.frame_set(f)
        bpy.context.view_layer.update()
        G = frames[f][0]
        for b in BONES:
            if b in G:
                have = ((A.matrix_world @ A.pose.bones[b].matrix).to_3x3().normalized() @ T[b].inverted()).to_quaternion()
                e = math.degrees(have.rotation_difference(G[b].to_quaternion()).angle)
                tw = max(tw, min(e, 360.0 - e))
        for b, d in sd.items():
            t = (A.matrix_world @ A.pose.bones[aim[P + b][len(P):]].head) - (A.matrix_world @ A.pose.bones[b].head)
            if t.length > 0:
                worst = max(worst, math.degrees(t.normalized().angle(d)))
        toes.append(min((A.matrix_world @ A.pose.bones[s + "ToeBase"].head).z for s in ("Left", "Right")))
    first, end = out[0], out[-1]
    hips = end["Hips"].translation - first["Hips"].translation
    seam = max(((first[k].translation - first["Hips"].translation) - (end[k].translation - end["Hips"].translation)).length
               for k in ("Head", "LeftHand", "RightHand", "LeftFoot", "RightFoot"))
    return "%3d frames  limb dir %.3f deg  bone turn %.3f deg  toe %+d mm  travel %.2f m  seam %d mm" % (
        len(out), worst, tw, round((min(toes) - REST["LeftToeBase"].translation.z) * 1000),
        Vector((hips.x, hips.y)).length, round(seam * 1000))


for name, (fbx, mirror) in CLIPS.items():
    print("CLIP %-11s arm space %.1f deg  %s" % (name, ARM_SPACE.get(name, 0.0), retarget(fbx + (".bvh" if MOTIFECT else ".fbx"), name, mirror)))
A.animation_data.action = None
for b in A.pose.bones:
    b.rotation_quaternion = (1, 0, 0, 0)
    b.location = (0, 0, 0)
bpy.ops.object.select_all(action='DESELECT')
A.select_set(True)
bpy.context.view_layer.objects.active = A
os.makedirs(os.path.dirname(OUT), exist_ok=True)
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", use_selection=True, export_animations=True,
                          export_animation_mode="ACTIONS", export_force_sampling=True, export_skins=True,
                          export_def_bones=False, export_reset_pose_bones=True)
print("WROTE", OUT)
