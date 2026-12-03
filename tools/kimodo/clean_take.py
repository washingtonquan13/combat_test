"""Game-ready cleanup of a Kimodo take, done in Blender.

    blender -b --python tools/kimodo/clean_take.py -- <take dir> <out dir> [--blend file.blend]

A take is what kmd-generate writes: root_positions.f32 (frames x 3) and
local_rotations_xyzw.f32 (frames x 30 joints x 4) on NVIDIA's SOMA skeleton,
Y up, metres, 30 fps. The cleaned take is written in the same format, so
tools/kimodo/soma_retarget.gd reads it unchanged.

The passes are the usual mocap cleanup, in order:

1. Filter. A zero-phase Gaussian low-pass over every joint's rotation
   (hemisphere-aligned quaternions, renormalised) and the root, taking out
   frame-to-frame jitter without lagging the motion.
2. Contacts. Toes and wrists are marked planted where they are both low and
   slow, with short gaps closed and blips dropped.
3. Plants. Over each contact the end joint is pinned to one place (the
   median of its path, never below the floor) by Blender IK on the limb,
   blended in and out over a few frames; a planted foot also keeps one
   world turn. This removes foot and hand slide.
4. Floor. Any joint still under the floor lifts the hips by the worst
   penetration on that frame.
5. Bake. The constrained pose is read back frame by frame as SOMA local
   rotations.
6. Lying feet (--lying-feet). While the take starts lying on its back,
   before the legs first move, each foot is re-keyed relaxed: toes pointed
   away along the shin and rolled outward, as a resting foot falls, instead
   of Kimodo's standing right angle (which drives the heel into the bed).
   Faded back to the take's own foot before the leg moves. Baked into the
   clip; nothing corrects it at play time.

Spine, neck and head are never changed beyond the filter. A take whose body
posture is wrong is regenerated, not corrected.
"""
import bpy, sys, os, re, json, math
import numpy as np
from mathutils import Matrix, Quaternion, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
FPS = 30

# Tunables, in metres and frames.
SIGMA = 1.2            # filter width (frames)
FOOT_HEIGHT = 0.05     # toe joint above floor to count as planted
FOOT_SPEED = 0.30      # m/s
HAND_HEIGHT = 0.07     # wrist joint above floor
HAND_SPEED = 0.35
HAND_FLOOR = 0.03      # lowest a wrist may sit (palm thickness)
TOE_FLOOR = 0.015
MIN_CONTACT = 4        # frames; shorter contacts are dropped
GAP = 3                # frames; shorter gaps between contacts are closed
BLEND = 4              # frames of IK fade at each end of a contact
SHIFT = 0.05           # m of drift above which a contact is a weight shift, not a plant
SHIFT_SIGMA = 6.0      # frames; how slow a weight shift's path is made
REST_POINT = 50.0      # degrees between toe line and shin line, relaxed lying foot
REST_ROLL = 18.0       # degrees a relaxed lying foot falls outward
STIR = 0.05            # m a foot moves from its first place before the leg counts as moving
REST_FADE = 12         # frames of fade back to the take's own foot


def soma_skeleton():
    src = open(os.path.join(HERE, "soma_retarget.gd"), encoding="utf-8").read()
    names = re.findall(r'"(\w+)"', re.search(r"NAMES.*?\[(.*?)\]", src, re.S).group(1))
    parents = [int(x) for x in re.search(r"PARENTS.*?\[(.*?)\]", src).group(1).split(",")]
    block = src.split("const OFFSETS")[1].split("const MAP")[0]
    offsets = [tuple(float(v) for v in m) for m in
               re.findall(r"Vector3\(([-\d.e]+), ([-\d.e]+), ([-\d.e]+)\)", block)]
    assert len(names) == len(parents) == len(offsets) == 30
    return names, parents, offsets


def read_take(d):
    roots = np.fromfile(os.path.join(d, "root_positions.f32"), np.float32).reshape(-1, 3).astype(float)
    quats = np.fromfile(os.path.join(d, "local_rotations_xyzw.f32"), np.float32).reshape(len(roots), 30, 4).astype(float)
    return roots, quats


def gaussian(x, sigma):
    """Zero-phase Gaussian along axis 0, edges held."""
    r = int(3 * sigma + 0.5)
    k = np.exp(-0.5 * (np.arange(-r, r + 1) / sigma) ** 2)
    k /= k.sum()
    pad = np.concatenate([np.repeat(x[:1], r, 0), x, np.repeat(x[-1:], r, 0)])
    out = np.zeros_like(x)
    for i, w in enumerate(k):
        out += w * pad[i:i + len(x)]
    return out


def filter_take(roots, quats):
    q = quats.copy()
    for f in range(1, len(q)):  # same hemisphere as the frame before
        flip = (q[f] * q[f - 1]).sum(-1) < 0
        q[f][flip] *= -1
    q = gaussian(q, SIGMA)
    q /= np.linalg.norm(q, axis=-1, keepdims=True)
    return gaussian(roots, SIGMA), q


# A raised surface the take rests on (a bed, a bench): its top's height and
# its x and z extent in take space, set by --surface. The floor is y=0
# everywhere else.
SURFACE = None


def ground(p):
    """Height of what lies under each point (N by 3, or one point)."""
    p = np.asarray(p, dtype=float)
    if SURFACE is None:
        return np.zeros(p.shape[:-1])
    y, x0, x1, z0, z1 = SURFACE
    on = (p[..., 0] >= x0) & (p[..., 0] <= x1) & (p[..., 2] >= z0) & (p[..., 2] <= z1)
    return np.where(on, y, 0.0)


def contacts(pos, height, speed, floor=-1.0):
    """Bool per frame: low and slow, gaps closed, blips dropped."""
    v = np.r_[0, np.linalg.norm(np.diff(pos, axis=0), axis=1) * FPS]
    v = np.maximum(v, np.r_[v[1:], 0])
    up = pos[:, 1] - ground(pos)
    c = ((up < height) & (v < speed)) | (up < floor)
    runs = lambda m: [(s, e) for s, e in zip(np.flatnonzero(np.diff(np.r_[0, m.astype(int)]) == 1),
                                             np.flatnonzero(np.diff(np.r_[m.astype(int), 0]) == -1) + 1)]
    for s, e in runs(~c):
        if s > 0 and e < len(c) and e - s < GAP:
            c[s:e] = True
    for s, e in runs(c):
        if e - s < MIN_CONTACT:
            c[s:e] = False
    return runs(c)


# Each SOMA joint's bone points at this child joint, so Blender's IK sees
# real limb segments. Joints with no child here extend their parent's line.
AIM = {"Hips": "Spine1", "Spine1": "Spine2", "Spine2": "Chest", "Chest": "Neck1",
       "Neck1": "Neck2", "Neck2": "Head", "LeftShoulder": "LeftArm", "LeftArm": "LeftForeArm",
       "LeftForeArm": "LeftHand", "LeftHand": "LeftHandMiddleEnd", "RightShoulder": "RightArm",
       "RightArm": "RightForeArm", "RightForeArm": "RightHand", "RightHand": "RightHandMiddleEnd",
       "LeftLeg": "LeftShin", "LeftShin": "LeftFoot", "LeftFoot": "LeftToeBase",
       "RightLeg": "RightShin", "RightShin": "RightFoot", "RightFoot": "RightToeBase"}


def build(names, parents, offsets):
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o)
    arm = bpy.data.armatures.new("SOMA")
    rig = bpy.data.objects.new("SOMA", arm)
    bpy.context.scene.collection.objects.link(rig)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode="EDIT")
    heads = []
    for j, p in enumerate(parents):
        heads.append(Vector(offsets[j]) + (heads[p] if p >= 0 else Vector()))
    for j, p in enumerate(parents):
        n = names[j]
        b = arm.edit_bones.new(n)
        b.head = heads[j]
        if n in AIM:
            b.tail = heads[names.index(AIM[n])]
        else:
            d = Vector(offsets[j]) if Vector(offsets[j]).length > 1e-4 else Vector((0, 1, 0))
            b.tail = heads[j] + d.normalized() * 0.05
        b.roll = 0
        if p >= 0:
            b.parent = arm.edit_bones[names[p]]
    bpy.ops.object.mode_set(mode="POSE")
    # View only: SOMA is Y up, Blender is Z up.
    rig.rotation_euler = (np.pi / 2, 0, 0)
    for pb in rig.pose.bones:
        pb.rotation_mode = "QUATERNION"
    return rig


def rests(rig, names):
    return [rig.data.bones[n].matrix_local.to_quaternion() for n in names]


def soma_world(names, parents, quats_f):
    w = []
    for j, p in enumerate(parents):
        x, y, z, s = quats_f[j]
        q = Quaternion((s, x, y, z))
        w.append(w[p] @ q if p >= 0 else q)
    return w


def key_take(rig, names, parents, roots, quats):
    scene = bpy.context.scene
    scene.render.fps = FPS
    scene.frame_start, scene.frame_end = 0, len(roots) - 1
    R = rests(rig, names)
    hips_rest = rig.data.bones[names[0]].head_local
    for f in range(len(roots)):
        W = soma_world(names, parents, quats[f])
        pose = [W[j] @ R[j] for j in range(len(names))]
        for j, n in enumerate(names):
            p = parents[j]
            basis = (R[p].inverted() @ R[j]).inverted() @ pose[p].inverted() @ pose[j] if p >= 0                 else R[j].inverted() @ pose[j]
            pb = rig.pose.bones[n]
            pb.rotation_quaternion = basis
            pb.keyframe_insert("rotation_quaternion", frame=f)
        hb = rig.pose.bones[names[0]]
        hb.location = R[0].inverted() @ (Vector(roots[f]) - hips_rest)
        hb.keyframe_insert("location", frame=f)
    for fc in _fcurves(rig.animation_data.action):
        for k in fc.keyframe_points:
            k.interpolation = "LINEAR"


def _fcurves(action):
    if hasattr(action, "fcurves"):
        return action.fcurves
    out = []  # Blender 5 layered actions
    for layer in action.layers:
        for strip in layer.strips:
            for bag in strip.channelbags:
                out.extend(bag.fcurves)
    return out


def world_positions(rig, names, frames):
    scene = bpy.context.scene
    out = np.zeros((frames, len(names), 3))
    mats = [[None] * len(names) for _ in range(frames)]
    for f in range(frames):
        scene.frame_set(f)
        for j, n in enumerate(names):
            m = rig.pose.bones[n].matrix
            out[f, j] = m.translation
            mats[f][j] = m.copy()
    return out, mats


def plant(rig, names, end, chain, runs, pos, mats, floor, lock_turn):
    """Pins `end` over each run with IK on its limb, faded in and out."""
    scene = bpy.context.scene
    report = []
    for i, (s, e) in enumerate(runs):
        at = np.median(pos[s:e], axis=0)
        at[1] = max(at[1], floor + float(ground(at)))
        slide = float(np.linalg.norm(pos[s:e] - at, axis=1).max())
        tgt = bpy.data.objects.new(f"pin_{end}_{i}", None)
        scene.collection.objects.link(tgt)
        tgt.parent = rig
        turn = mats[(s + e) // 2][names.index(end)].to_quaternion()
        tgt.matrix_parent_inverse = Matrix.Identity(4)
        tgt.matrix_basis = Matrix.LocRotScale(Vector(at), turn, None)
        if slide > SHIFT:
            # Too far to be one plant: the limb is shifting its weight. It
            # follows a slow version of its own path, kept on the floor.
            lo, hi = max(0, s - BLEND), min(len(pos), e + BLEND)
            path = gaussian(pos[lo:hi], SHIFT_SIGMA)
            for f in range(lo, hi):
                p = path[f - lo].copy()
                p[1] = max(p[1], floor + float(ground(p))) if s <= f < e else max(p[1], pos[f, 1])
                tgt.location = Vector(p)
                tgt.keyframe_insert("location", frame=f)
        ik = rig.pose.bones[chain].constraints.new("IK")
        ik.target = tgt
        ik.chain_count = 2
        ik.use_tail = True
        ik.use_stretch = False
        cons = [ik]
        if lock_turn:
            cr = rig.pose.bones[end].constraints.new("COPY_ROTATION")
            cr.target = tgt
            cons.append(cr)
        # Fades never overlap a neighbouring contact's.
        fade_in = max(1, min(BLEND, (s - runs[i - 1][1]) // 2)) if i > 0 else BLEND
        fade_out = max(1, min(BLEND, (runs[i + 1][0] - e) // 2)) if i + 1 < len(runs) else BLEND
        for c in cons:
            for f, w in ((s - fade_in, 0.0), (s, 1.0), (e - 1, 1.0), (e - 1 + fade_out, 0.0)):
                c.influence = w
                c.keyframe_insert("influence", frame=f)
        report.append({"from": int(s), "to": int(e), "at": [round(float(v), 3) for v in at],
                       "slide_removed_m": round(slide, 3), "pinned": slide <= SHIFT})
    return report


def relax_foot(world, foot, weight):
    """World turn that lays a lying foot relaxed: toes pointed away down
    the shin line to REST_POINT degrees, then rolled outward REST_ROLL."""
    shin = world[foot.replace("Foot", "Shin")].translation
    ankle = world[foot].translation
    toe = world[foot.replace("Foot", "ToeBase")].translation
    along = (ankle - shin).normalized()
    t = (toe - ankle).normalized()
    point = Quaternion()
    angle = t.angle(along)
    if angle > math.radians(REST_POINT):
        point = Quaternion(t.cross(along).normalized(), angle - math.radians(REST_POINT))
    # Outward: away from the other leg.
    other = world[("Right" if foot.startswith("Left") else "Left") + "Foot"].translation
    out = (ankle - other)
    out = (out - along * out.dot(along)).normalized()
    t2 = point @ t
    roll = Quaternion(along, math.radians(REST_ROLL))
    if (roll @ t2).dot(out) < (roll.inverted() @ t2).dot(out):
        roll = roll.inverted()
    return Quaternion().slerp(roll @ point, weight)


def main():
    argv = sys.argv[sys.argv.index("--") + 1:]
    take, out = argv[0], argv[1]
    blend = argv[argv.index("--blend") + 1] if "--blend" in argv else None
    lying_feet = "--lying-feet" in argv
    if "--surface" in argv:
        global SURFACE
        i = argv.index("--surface")
        SURFACE = tuple(float(v) for v in argv[i + 1:i + 6])
    names, parents, offsets = soma_skeleton()
    roots, quats = read_take(take)
    frames = len(roots)
    roots, quats = filter_take(roots, quats)

    rig = build(names, parents, offsets)
    key_take(rig, names, parents, roots, quats)
    pos, mats = world_positions(rig, names, frames)

    J = names.index
    plan = [("LeftToeBase", "LeftFoot", "LeftShin", FOOT_HEIGHT, FOOT_SPEED, True),
            ("RightToeBase", "RightFoot", "RightShin", FOOT_HEIGHT, FOOT_SPEED, True),
            ("LeftHand", "LeftHand", "LeftForeArm", HAND_HEIGHT, HAND_SPEED, False),
            ("RightHand", "RightHand", "RightForeArm", HAND_HEIGHT, HAND_SPEED, False)]
    report = {"frames": frames, "contacts": {}}
    for probe, end, chain, h, v, lock in plan:
        floor = HAND_FLOOR if "Hand" in end else float(pos[:, J(end), 1].min() - pos[:, J(probe), 1].min() + TOE_FLOOR)
        runs = contacts(pos[:, J(probe)], h, v, HAND_FLOOR if "Hand" in end else TOE_FLOOR)
        report["contacts"][end] = plant(rig, names, end, chain, runs, pos[:, J(end)], mats, max(floor, 0.0), lock)

    # Lying feet: full weight until the foot first stirs, faded out before.
    rest_weights = {}
    if lying_feet:
        report["lying_feet"] = {}
        for foot in ("LeftFoot", "RightFoot"):
            path = pos[:, J(foot)]
            moved = np.nonzero(np.linalg.norm(path - path[0], axis=1) > STIR)[0]
            stir = int(moved[0]) if len(moved) else frames
            w = np.clip((stir - np.arange(frames)) / REST_FADE, 0.0, 1.0)
            rest_weights[foot] = w * w * (3 - 2 * w)
            report["lying_feet"][foot] = {"stirs": stir}

    # Bake the constrained pose back into SOMA local rotations.
    scene = bpy.context.scene
    out_q = np.zeros_like(quats)
    R = rests(rig, names)
    out_r = np.zeros_like(roots)
    probes = [J(n) for n in ("LeftToeBase", "RightToeBase", "LeftHand", "RightHand", "Head")]
    lows = [HAND_FLOOR if "Hand" in names[j] else TOE_FLOOR for j in probes]
    for f in range(frames):
        scene.frame_set(f)
        world = {n: rig.pose.bones[n].matrix.copy() for n in names}
        turn = [world[n].to_quaternion() @ R[j].inverted() for j, n in enumerate(names)]
        for j, n in enumerate(names):
            m = turn[j]
            if parents[j] >= 0:
                m = turn[parents[j]].inverted() @ m
            out_q[f, j] = (m.x, m.y, m.z, m.w)
        if lying_feet:
            for foot, w in rest_weights.items():
                if w[f] > 0.0:
                    q = relax_foot(world, foot, w[f])
                    for n in (foot, foot.replace("Foot", "ToeBase")):
                        turn[J(n)] = q @ turn[J(n)]
            for j, n in enumerate(names):
                m = turn[j]
                if parents[j] >= 0:
                    m = turn[parents[j]].inverted() @ m
                out_q[f, j] = (m.x, m.y, m.z, m.w)
        out_r[f] = world[names[0]].translation
        under = max(0.0, max(lo + float(ground(world[names[j]].translation)) - world[names[j]].translation.y
                                 for j, lo in zip(probes, lows)))
        out_r[f, 1] += under
    # Lift is smoothed so it never pops.
    lift = gaussian(out_r[:, 1:2] - roots[:, 1:2], SIGMA)[:, 0]
    out_r[:, 1] = roots[:, 1] + np.maximum(lift, out_r[:, 1] - roots[:, 1])
    lifted = out_r[:, 1] - roots[:, 1]
    report["max_lift_m"] = round(float(lifted.max()), 3)
    report["max_lift_frame"] = int(lifted.argmax())

    os.makedirs(out, exist_ok=True)
    out_r.astype(np.float32).tofile(os.path.join(out, "root_positions.f32"))
    out_q.astype(np.float32).tofile(os.path.join(out, "local_rotations_xyzw.f32"))
    src_prompt = os.path.join(take, "prompt.txt")
    if os.path.exists(src_prompt):
        open(os.path.join(out, "prompt.txt"), "w").write(open(src_prompt).read())
    report["surface"] = SURFACE
    json.dump(report, open(os.path.join(out, "cleanup.json"), "w"), indent=1)
    if blend:
        bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(blend))
    print(json.dumps(report))


main()
