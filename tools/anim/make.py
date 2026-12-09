"""Key a clip on the hero from a pose sheet, in headless Blender.

    blender -b --factory-startup --python tools/anim/make.py -- \
        --clip tools/anim/clips/slash_step.py [--mode stepped|spline] \
        [--out recordings/anim_work/slash_step.blend]

Then look at it:  tools/anim/look.py --src <that .blend> --track ...,SwordTip

A clip file is plain Python holding POSES, a list of dicts, one per key. All
positions are metres in the world, the character facing -Y with its left on
+X. Angles are degrees: yaw + turns to the character's left, pitch + leans
forward, roll + leans to the character's left.

    frame    the key's frame (24 fps)
    hips     (x, y, z) of the pelvis joint
    hips_rot (yaw, pitch, roll) of the pelvis
    chest    (yaw, pitch, roll) of the ribcage relative to the pelvis, spread
             up the three spine bones
    head     (yaw, pitch, roll) relative to the ribcage, half of it in the neck
    foot_l / foot_r   dict: ball=(x, y) of the ball of the foot on the floor,
             yaw, heel (degrees the heel is raised, pivoting on the ball),
             lift (metres the ball is off the floor), knee=(x, y) optional
             direction the knee points (default: where the toes point)
    grip     (x, y, z) of the sword hand's hold on the handle
    blade    direction from guard to tip
    edge     direction the cutting edge faces (made square to the blade)
    elbow_r / elbow_l   optional direction the elbow leans toward; a preference
             only, the joints decide (see below)
    hand_l   (x, y, z) of the left wrist
    wrist_l  optional (roll, flex, side bend) of the left hand on its forearm
    curl_l   optional (fingers, thumb[, close]) curl of the left hand in degrees, 0 = flat;
             close pulls the fingers together at the first knuckle (SPREAD_AXIS); carries forward
    palm_l   optional (fx, fy, fz, px, py, pz): the left hand held with fingers toward f, palm facing p,
             instead of wrist_l; the wrist bends only as far as it can ("PALM GAVE")
    A key may leave out anything but frame; it then keeps the previous key's.

Legs solve by IK to foot controls, so planted feet stay planted between keys.
Spine, head and arms are keyed as plain bone rotations (arms solved here at
each key), so they swing in arcs between keys rather than in straight lines.

Arms are solved as a body would hold them, not as three free parts. The elbow
bends only on its hinge; the elbow's place on its circle, the upper arm's roll,
the forearm's roll and the wrist's bend are chosen together to stay inside the
joint ranges in LIM and clear of the trunk and head; the shoulder girdle lifts
and reaches with the hand. The grip point is always met. The blade is met if
the wrist can make it from there; if not, the blade gives and the line says
"BLADE GAVE n deg": move the body, not the joint. Before giving, the grip is
moved up to GRIP_SLACK (0.2 m) to where the wrist can make the blade, and the
line says "grip moved": copy that grip into the sheet.

After keying, every limb joint is measured against LIM and each breach printed
as "MAKE JOINT f<frame> ...". Feet are placed in the world, so a leg breach
means the pelvis and the feet disagree: fix the pose sheet. An ankle asked to
fold past its range is spared the way a body does it, by raising the heel and
rolling the foot onto its edge ("MAKE NOTE ... foot"). Chest and head angles
past a spine's range are noted too.
"""
import bpy, sys, os, math, runpy
from mathutils import Vector, Matrix, Quaternion

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def arg(name, default=None):
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    return argv[argv.index(name) + 1] if name in argv else default


CLIP = arg("--clip")
MODE = arg("--mode", "stepped")
NAME = os.path.splitext(os.path.basename(CLIP))[0]
OUT = arg("--out", os.path.join(ROOT, "recordings", "anim_work", NAME + ".blend"))
HERO = os.path.join(ROOT, "tools/rig/humanoid_rig.glb")
SWORD = os.path.join(ROOT, "assets/weapons/longsword.glb")
spec = runpy.run_path(CLIP)
POSES = spec["POSES"]

# ------------------------------------------------------------------ scene
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=HERO, bone_heuristic="BLENDER")
scene = bpy.context.scene
scene.render.fps = 24
arm = max((o for o in scene.objects if o.type == "ARMATURE"), key=lambda o: len(o.data.bones))
for o in list(scene.objects):
    if o.type == "MESH" and o.parent is None:
        bpy.data.objects.remove(o, do_unlink=True)
assert (arm.matrix_world - Matrix.Identity(4)).to_3x3().col[0].length < 1e-4, "armature is not at the origin"

# control bones: a foot target and a knee pole per leg
bpy.context.view_layer.objects.active = arm
bpy.ops.object.mode_set(mode="EDIT")
eb = arm.data.edit_bones
for s, n in (("Left", "l"), ("Right", "r")):
    foot = eb[s + "Foot"]
    c = eb.new("ctl_foot_" + n)
    c.head, c.tail, c.roll = foot.head, foot.tail, foot.roll
    c.matrix = foot.matrix.copy()
    c.length = foot.length
    k = eb.new("ctl_knee_" + n)
    k.head = eb[s + "Leg"].head + Vector((0, -0.6, 0))
    k.tail = k.head + Vector((0, 0, 0.1))
bpy.ops.object.mode_set(mode="POSE")
PB = arm.pose.bones
REST = {b.name: b.bone.matrix_local.copy() for b in PB}
for b in PB:
    b.rotation_mode = "QUATERNION"
for s, n in (("Left", "l"), ("Right", "r")):
    ik = PB[s + "Leg"].constraints.new("IK")
    ik.target, ik.subtarget = arm, "ctl_foot_" + n
    ik.pole_target, ik.pole_subtarget = arm, "ctl_knee_" + n
    ik.chain_count, ik.use_stretch = 2, False
    cr = PB[s + "Foot"].constraints.new("COPY_ROTATION")
    cr.target, cr.subtarget = arm, "ctl_foot_" + n
    cr.owner_space = cr.target_space = "WORLD"
    # pole angle: squat a little and keep whichever angle sends the knee forward
    PB["Hips"].location = REST["Hips"].inverted().to_3x3() @ Vector((0, 0, -0.15))
    best = None
    for deg in (-180, -90, 0, 90):
        ik.pole_angle = math.radians(deg)
        bpy.context.view_layer.update()
        y = PB[s + "Leg"].head.y
        if best is None or y < best[0]:
            best = (y, deg)
    ik.pole_angle = math.radians(best[1])
    PB["Hips"].location = (0, 0, 0)
bpy.ops.object.mode_set(mode="OBJECT")

# the sword in the right hand: blade out of the thumb side, edge with the knuckles
S0 = Matrix(((0, 1, 0), (0, 0, -1), (-1, 0, 0)))  # columns: sword X, Y, Z at rest
hand = REST["RightHand"]
hand_dir = (arm.data.bones["RightHand"].tail_local - arm.data.bones["RightHand"].head_local).normalized()
GRIP_REST = hand.translation + hand_dir * spec.get("GRIP_ALONG", 0.075) + Vector((0, 0, -spec.get("GRIP_PALM", 0.03)))
before = set(bpy.data.objects)
bpy.ops.import_scene.gltf(filepath=SWORD)
sword = next(o for o in set(bpy.data.objects) - before if o.type == "MESH")
sword.name = "Sword"
sword.parent, sword.parent_type, sword.parent_bone = arm, "BONE", "RightHand"
bpy.context.view_layer.update()
sword.matrix_world = Matrix.Translation(GRIP_REST) @ S0.to_4x4() @ Matrix.Translation((0, 0, -spec.get("GRIP_ON_HANDLE", 0.0)))
tip = bpy.data.objects.new("SwordTip", None)
scene.collection.objects.link(tip)
tip.parent = sword
tip.location = (0, 0, max(v[2] for v in sword.bound_box))
tip.empty_display_size = 0.01


# ------------------------------------------------------------------ posing
def rot(yaw=0.0, pitch=0.0, roll=0.0):
    return (Matrix.Rotation(math.radians(yaw), 3, "Z") @ Matrix.Rotation(math.radians(pitch), 3, "X")
            @ Matrix.Rotation(math.radians(roll), 3, "Y"))


def part(r, t):
    return Quaternion().slerp(r.to_quaternion(), t).to_matrix()


def parent_of(name):
    p = arm.data.bones[name].parent
    return p.name if p else None


class Pose:
    """World matrices of the bones posed so far; anything unposed sits at rest
    on its parent."""

    def __init__(self):
        self.basis = {}

    def world(self, name):
        p = parent_of(name)
        pre = (self.world(p) @ REST[p].inverted() @ REST[name]) if p else REST[name]
        return pre @ self.basis.get(name, Matrix.Identity(4))

    def pre(self, name):
        p = parent_of(name)
        return (self.world(p) @ REST[p].inverted() @ REST[name]) if p else REST[name]

    def aim(self, name, world_rot, world_pos=None):
        pre = self.pre(name)
        m = world_rot.to_4x4()
        m.translation = pre.translation if world_pos is None else Vector(world_pos)
        self.basis[name] = pre.inverted() @ m

    def swing(self, name, direction):
        """Point the bone along a direction with no added twist."""
        c = self.pre(name).to_3x3()
        q = c.col[1].normalized().rotation_difference(Vector(direction).normalized())
        self.aim(name, q.to_matrix() @ c)


def perp(v, n):
    v = Vector(v) - n * Vector(v).dot(n)
    return v.normalized() if v.length > 1e-6 else n.orthogonal().normalized()


def frame(a, b):
    """Rotation whose columns are a, b made square to a, and a x b."""
    a = a.normalized()
    b = perp(b, a)
    return Matrix((a, b, a.cross(b))).transposed()


def about(axis, ang):
    return Matrix.Rotation(ang, 3, axis)


def swing_twist(m, axis):
    """Split rotation m into swing @ twist, twist being about axis. Returns (swing, twist angle)."""
    q = m.to_quaternion()
    if q.w < 0:
        q.negate()
    ang = 2 * math.atan2(Vector((q.x, q.y, q.z)).dot(axis), q.w)
    ang = (ang + math.pi) % (2 * math.pi) - math.pi
    return m @ about(axis, ang).inverted(), ang


def axis_angle(m):
    q = m.to_quaternion()
    if q.w < 0:
        q.negate()
    v = Vector((q.x, q.y, q.z))
    return (v.normalized() if v.length > 1e-9 else Vector((1, 0, 0))), 2 * math.atan2(v.length, q.w)


def angle(a, b):
    return math.degrees(a.angle(b)) if a.length > 1e-9 and b.length > 1e-9 else 0.0


R3 = {n: m.to_3x3() for n, m in REST.items()}

# Joint ranges, degrees. A hinge bends one way only; the rest are measured from the rest pose
# (T-pose, palms down), which is the neutral of the shoulder, forearm and wrist.
LIM = dict(
    wrist_flex=60.0, wrist_dev=32.0,   # palm/back bend; thumb-side/little-finger-side bend
    sword_fwd=55.0, sword_back=25.0,   # sword hand's side bend, tip tilting away from / back toward the forearm
                                       # (the handle also pivots in the palm, so more than a bare wrist)
    pronation=85.0,                    # forearm roll, split between the forearm and hand bones
    shoulder_twist=90.0,               # upper arm roll about its own length, arm level or lower
    shoulder_twist_up=40.0,            # the same with the arm straight up: the roll range closes as the arm rises
    shoulder_up=60.0,                  # upper arm above level, measured on the ribcage (the girdle's lift is on top)
    elbow=150.0, knee=150.0, hinge_off=20.0,
    hip_turn=45.0, hip_across=35.0, hip_out=60.0, hip_back=25.0,   # thigh in the pelvis: roll, across the midline, out, behind
    toe_out=38.0, ankle_plantar=55.0, ankle_dorsi=32.0, ankle_roll=28.0,
    chest=(40.0, -30.0, 60.0, 30.0), head=(80.0, -50.0, 50.0, 35.0),  # yaw, pitch back, pitch forward, roll;
                                       # the three share one range: all of one leaves none for the others
)
FOREARM_SHARE = 0.5   # share of the forearm roll given to the forearm bone (no twist bones in the skin)


class Limb:
    """Rest geometry of a three-joint limb: the hinge axis and the end joint's own axes."""

    def __init__(self, side, upper, lower, end, bend_toward, palm=None):
        self.side, self.upper, self.lower, self.end = side, upper, lower, end
        self.sg = 1.0 if side == "Left" else -1.0
        p0, p1, p2 = (REST[n].translation for n in (upper, lower, end))
        self.u0, self.f0 = (p1 - p0).normalized(), (p2 - p1).normalized()
        self.l1, self.l2 = (p1 - p0).length, (p2 - p1).length
        # turning about the hinge carries the lower bone toward bend_toward
        self.h0 = perp(self.u0.cross(Vector(bend_toward)), self.u0)
        self.mu0, self.mf0 = frame(self.u0, self.h0), frame(self.f0, self.h0)
        if palm:   # hand: axis across the knuckles (flexion turns about it) and the palm normal
            across = perp(palm[0] - palm[1], self.f0)
        else:      # foot: the knee's hinge (ankle bend turns about it)
            across = perp(self.h0, self.f0)
        self.flex_loc = R3[end].inverted() @ across
        self.dev_loc = R3[end].inverted() @ self.f0.cross(across)
        self.dev_lim = (LIM["wrist_dev"], LIM["wrist_dev"])   # (negative side, positive side)

    def strain(self, flex, dev):
        """Wrist bend as a fraction of its range; over 1 is out of range. Radians in."""
        return math.hypot(flex / math.radians(LIM["wrist_flex"]),
                          dev / math.radians(self.dev_lim[1] if dev > 0 else self.dev_lim[0]))

    def end_angles(self, carried, end_rot, f):
        """Roll about the lower bone, then bend about the two end-joint axes, of end_rot away from
        the end bone carried at rest on the lower bone. Radians."""
        swing, roll = swing_twist(end_rot @ carried.inverted(), f)
        ax, ang = axis_angle(swing)
        base = about(f, roll) @ carried
        return roll, ang * ax.dot(base @ self.flex_loc), ang * ax.dot(base @ self.dev_loc)


def knuckle(side, finger):
    return arm.data.bones[side + "Hand" + finger + "1"].head_local.copy()


ARMS = {n: Limb(s, s + "Arm", s + "ForeArm", s + "Hand", (0, -1, 0), (knuckle(s, "Index"), knuckle(s, "Pinky")))
        for s, n in (("Left", "l"), ("Right", "r"))}
LEGS = {n: Limb(s, s + "UpLeg", s + "Leg", s + "Foot", (0, 1, 0)) for s, n in (("Left", "l"), ("Right", "r"))}
prev_elbow = {}
PALM0_L = perp(Vector((0, 0, -1)), ARMS["l"].f0)   # the left palm's normal at rest (T-pose, palms down)
# Knees: the shin turns only on its hinge, and the pole angle is tuned so the knee sits exactly
# toward the pole (a quarter-turn guess leaves it some degrees off, which shows up as a rolled ankle).
for _n, _L in LEGS.items():
    _loc = R3[_L.lower].inverted() @ _L.h0
    _ax = max(range(3), key=lambda i: abs(_loc[i]))
    print("MAKE knee hinge %s local %s" % (_L.side, tuple(round(v, 2) for v in _loc)))
    if abs(_loc[_ax]) > 0.95:
        for i, nm in enumerate(("lock_ik_x", "lock_ik_y", "lock_ik_z")):
            setattr(PB[_L.lower], nm, i != _ax)
    _ik = PB[_L.lower].constraints["IK"]
    PB["Hips"].location = R3["Hips"].inverted() @ Vector((0, 0, -0.2))
    _base, _best = math.degrees(_ik.pole_angle), None
    for _d in range(-60, 61, 2):
        _ik.pole_angle = math.radians(_base + _d)
        bpy.context.view_layer.update()
        _hip, _knee, _ank = (PB[b].matrix.translation.copy() for b in (_L.upper, _L.lower, _L.end))
        _nn = (_ank - _hip).normalized()
        _off = angle(perp(_knee - _hip, _nn), perp(PB["ctl_knee_" + _n].matrix.translation - _hip, _nn))
        if _best is None or _off < _best[0]:
            _best = (_off, _d)
    _ik.pole_angle = math.radians(_base + _best[1])
    print("MAKE knee pole %s tuned by %d deg, %.1f off" % (_L.side, _best[1], _best[0]))
    PB["Hips"].location = (0, 0, 0)
# which way the sword hand's side bend tilts the tip away from the forearm
_R = ARMS["r"]
_fwd = (about(R3["RightHand"] @ _R.dev_loc, 0.1) @ S0.col[2]).dot(_R.f0) > S0.col[2].dot(_R.f0)
_R.dev_lim = (LIM["sword_back"], LIM["sword_fwd"]) if _fwd else (LIM["sword_fwd"], LIM["sword_back"])


def over(x, lim):
    """Cost of a joint angle: gentle inside its range, steep outside."""
    e = abs(x) / math.radians(lim)
    return e * e + 60.0 * max(0.0, e - 1.0) ** 2


def shoulder_range(uc_z):
    """(roll range, degrees above level) of an upper arm whose direction on the ribcage has height uc_z."""
    up = max(0.0, min(1.0, uc_z))
    return (LIM["shoulder_twist"] + (LIM["shoulder_twist_up"] - LIM["shoulder_twist"]) * up,
            math.degrees(math.asin(max(-1.0, min(1.0, uc_z)))))


def spine_within(name, v, f):
    """Yaw, pitch and roll of the chest or head scaled back into the spine's combined range."""
    lim = LIM[name]
    e = math.sqrt((v[0] / lim[0]) ** 2 + (v[1] / (lim[2] if v[1] > 0 else lim[1])) ** 2 + (v[2] / lim[3]) ** 2)
    if e <= 1.0:
        return v
    got = tuple(x / e for x in v)
    foot_notes.append("f%-3d %s asked (%g, %g, %g) is %.2f of the spine's range: gave (%.0f, %.0f, %.0f)" % (
        (f, name) + tuple(v) + (e,) + got))
    return got


def body_hit(pose, pts):
    """How far points sink into the trunk or the head, metres."""
    lo, hi = pose.world("Hips").translation, pose.world("Neck").translation
    head = pose.world("Head").translation + pose.world("Head").to_3x3().col[1].normalized() * 0.09
    axis = hi - lo
    deep = 0.0
    for p in pts:
        t = max(0.0, min(1.0, (p - lo).dot(axis) / axis.length_squared))
        deep = max(deep, 0.15 - (p - (lo + axis * t)).length, 0.12 - (p - head).length)
    return deep


def solve_arm(pose, key, wrist, hand_rot=None, hint=None):
    """Place shoulder girdle, upper arm and forearm so the wrist joint sits at `wrist`.

    The elbow can sit anywhere on a circle round the shoulder-wrist line; it is put where the
    joints are least strained: the elbow bends only on its hinge, the upper arm's roll, the
    forearm's roll and the wrist's bend stay in range, and the arm stays out of the body.
    Returns the chosen candidate; apply_arm() poses it."""
    L = ARMS[key]
    chest = pose.world("Spine2").to_3x3() @ R3["Spine2"].inverted()
    # shoulder girdle: lifts when the hand is above the shoulder, comes forward or back with a reach
    clav = L.side + "Shoulder"
    pose.basis.pop(clav, None)
    d = chest.inverted() @ (Vector(wrist) - pose.pre(L.upper).translation).normalized()
    c0 = chest.inverted() @ pose.pre(clav).to_3x3().col[1].normalized()
    lift, fwd = math.radians(28) * max(0.0, d.z), math.radians(18) * max(-0.7, min(1.0, -d.y))
    pose.swing(clav, chest @ (c0 + Vector((0, 0, 1)) * math.tan(lift) + Vector((0, -1, 0)) * math.tan(fwd)))
    s = pose.pre(L.upper).translation
    pre_up = pose.pre(L.upper).to_3x3()
    to = Vector(wrist) - s
    dist = min(to.length, (L.l1 + L.l2) * 0.999)
    n = to.normalized()
    a = (L.l1 * L.l1 - L.l2 * L.l2 + dist * dist) / (2 * dist)
    rad = math.sqrt(max(L.l1 * L.l1 - a * a, 0.0))
    e1 = perp(Vector((0, 0, -1)), n)
    e2 = n.cross(e1)
    easy = perp(chest @ Vector((L.sg * 0.35, 0.25, -1.0)), n)   # an elbow hangs down, a little out and back
    want = perp(Vector(hint), n) if hint else None
    def cand(deg):
        ph = math.radians(deg)
        r = e1 * math.cos(ph) + e2 * math.sin(ph)
        elbow = s + n * a + r * rad
        u, f = (elbow - s).normalized(), (s + n * dist - elbow).normalized()
        h = r.cross(n).normalized()
        du, df = frame(u, h) @ L.mu0.transposed(), frame(f, h) @ L.mf0.transposed()
        _, tw = swing_twist(pre_up.inverted() @ du @ R3[L.upper], Vector((0, 1, 0)))
        uc = chest.inverted() @ u
        tw_lim, up_deg = shoulder_range(uc.z)
        sh = max(abs(tw) / math.radians(tw_lim), up_deg / LIM["shoulder_up"])
        cost = over(tw, tw_lim) + 150.0 * max(0.0, up_deg / LIM["shoulder_up"] - 1.0) ** 2 + 0.25 * (1 - r.dot(easy))
        cost += 300.0 * max(0.0, to.length / (L.l1 + L.l2) - 0.94) ** 2   # a locked-straight arm
        cost += 60.0 * max(0.0, uc.y - 0.55) ** 2 + 60.0 * max(0.0, -L.sg * uc.x - 0.55) ** 2   # behind the back, across the chest
        cost += 4000.0 * max(0.0, body_hit(pose, (elbow, elbow + f * L.l2 * 0.5, s + u * L.l1 * 0.6))) ** 2
        if want is not None:
            cost += 0.8 * (1 - r.dot(want))
        if key in prev_elbow:
            cost += 0.3 * (1 - r.dot(perp(prev_elbow[key], n)))
        carried = df @ R3[L.end]
        roll = flex = dev = 0.0
        if hand_rot is not None:
            roll, flex, dev = L.end_angles(carried, hand_rot, f)
            bend = L.strain(flex, dev)
            cost += 2.0 * bend * bend + 60.0 * max(0.0, bend - 1.0) ** 2 + over(roll, LIM["pronation"])
        return dict(cost=cost, deg=deg, strain=max(bend if hand_rot is not None else 0.0, abs(roll) / math.radians(LIM["pronation"]), sh), r=r, f=f, du=du, df=df, carried=carried, roll=roll, flex=flex, dev=dev,
                    tw=tw, reach=to.length / (L.l1 + L.l2))

    best = min((cand(i * 5.0) for i in range(72)), key=lambda c: c["cost"])
    for step in (2.5, 1.25, 0.6, 0.3):   # then exactly, so neighbouring frames do not land on different 5-degree steps
        best = min((best, cand(best["deg"] - step), cand(best["deg"] + step)), key=lambda c: c["cost"])
    return best


def hand_from(L, c, roll, flex, dev):
    """Hand rotation from forearm roll and the two wrist bends, radians."""
    base = about(c["f"], roll) @ c["carried"]
    ax = (base @ L.flex_loc) * flex + (base @ L.dev_loc) * dev
    return (about(ax.normalized(), ax.length) @ base) if ax.length > 1e-9 else base


def wrist_within(L, c):
    """The hand rotation nearest the asked one that the wrist and forearm can reach."""
    roll = max(-math.radians(LIM["pronation"]), min(math.radians(LIM["pronation"]), c["roll"]))
    bend = L.strain(c["flex"], c["dev"])
    k = 1.0 if bend <= 1.0 else 1.0 / bend
    return hand_from(L, c, roll, c["flex"] * k, c["dev"] * k)


def apply_arm(pose, key, c, hand_rot):
    L = ARMS[key]
    roll = L.end_angles(c["carried"], hand_rot, c["f"])[0]
    pose.aim(L.upper, c["du"] @ R3[L.upper])
    pose.aim(L.lower, about(c["f"], roll * FOREARM_SHARE) @ c["df"] @ R3[L.lower])
    pose.aim(L.end, hand_rot)
    prev_elbow[key] = c["r"]


BALL = {s: arm.data.bones[s + "ToeBase"].head_local.copy() for s in ("Left", "Right")}
LEG_LEN = sum((arm.data.bones[b].tail_local - arm.data.bones[b].head_local).length for b in ("LeftUpLeg", "LeftLeg"))
state, last_q, notes, foot_notes, carry = {}, {}, [], [], {}
DENSE = MODE != "stepped"   # every frame is solved; nothing is left to curve interpolation


def build(p):
    state.update(p)
    g = state.get
    pose = Pose()
    rh = rot(*g("hips_rot", (0, 0, 0)))
    pose.aim("Hips", rh @ REST["Hips"].to_3x3(), g("hips"))
    rc = rot(*spine_within("chest", g("chest", (0, 0, 0)), state["frame"]))
    for name, t in (("Spine", 0.25), ("Spine1", 0.6), ("Spine2", 1.0)):
        pose.aim(name, rh @ part(rc, t) @ REST[name].to_3x3())
    rhd = rot(*spine_within("head", g("head", (0, 0, 0)), state["frame"]))
    pose.aim("Neck", rh @ rc @ part(rhd, 0.5) @ REST["Neck"].to_3x3())
    pose.aim("Head", rh @ rc @ rhd @ REST["Head"].to_3x3())
    reach = {}
    for s, n in (("Left", "l"), ("Right", "r")):
        f = g("foot_" + n)
        L = LEGS[n]
        hip = pose.pre(s + "UpLeg").translation
        fwd = rot(f.get("yaw", 0.0)) @ Vector((0, -1, 0))
        knee_dir = Vector((f["knee"][0], f["knee"][1], 0)).normalized() if "knee" in f else fwd
        ball = Vector((f["ball"][0], f["ball"][1], BALL[s].z + f.get("lift", 0.0)))

        def stand(heel_add, bank):
            """Foot with extra heel raise and a roll onto its edge. The knee is swung round the
            hip-ankle line to where the ankle, the shin's twist and the hip socket are all easiest.
            Returns (cost, degrees past range, foot rotation, ankle, knee direction)."""
            rf = about(fwd, math.radians(bank)) @ rot(f.get("yaw", 0.0), f.get("heel", 0.0) + heel_add)
            ankle = ball + rf @ (REST[s + "Foot"].translation - BALL[s])
            to = ankle - hip
            dist = min(to.length, (L.l1 + L.l2) * 0.999)
            nn = to.normalized()
            aa = (L.l1 * L.l1 - L.l2 * L.l2 + dist * dist) / (2 * dist)
            rad = math.sqrt(max(L.l1 * L.l1 - aa * aa, 0.0))
            r0 = perp((hip + ankle) * 0.5 + knee_dir * 0.8 - hip, nn)
            e2 = nn.cross(r0)
            def knee_at(deg):
                r = r0 * math.cos(math.radians(deg)) + e2 * math.sin(math.radians(deg))
                knee = hip + nn * aa + r * rad
                u, shin = (knee - hip).normalized(), (ankle - knee).normalized()
                hinge = r.cross(nn)
                carried = frame(shin, hinge) @ L.mf0.transposed() @ R3[L.end]
                roll, flex, dev = L.end_angles(carried, rf @ R3[L.end], shin)
                turn = perp(hinge, u).angle(perp(rh @ Vector((1, 0, 0)), u))
                turn = min(turn, math.pi - turn)
                dorsi = max(0.0, -math.degrees(flex) - LIM["ankle_dorsi"] + 3)
                past = (dorsi + max(0.0, abs(math.degrees(dev)) - LIM["ankle_roll"] + 3)
                        + max(0.0, abs(math.degrees(roll)) - LIM["toe_out"] + 3)
                        + max(0.0, math.degrees(turn) - LIM["hip_turn"] + 3))
                cost = (over(dev, LIM["ankle_roll"]) + over(roll, LIM["toe_out"]) + over(turn, LIM["hip_turn"] - 5)
                        + 60.0 * (dorsi / LIM["ankle_dorsi"]) ** 2 + 0.3 * (deg / 70.0) ** 2
                        + 0.02 * heel_add + 0.03 * abs(bank))
                if ("leg_" + n) in carry:
                    pk, ph_, pb = carry["leg_" + n]
                    cost += 0.6 * (1 - r.dot(perp(pk, nn))) + 0.004 * abs(heel_add - ph_) + 0.006 * abs(bank - pb)
                return (cost, past, rf, ankle, r, deg)

            best = min((knee_at(float(d)) for d in range(-70, 71, 5)), key=lambda t: t[0])
            for step in (2.5, 1.25, 0.6):
                best = min((best, knee_at(best[5] - step), knee_at(best[5] + step)), key=lambda t: t[0])
            return best

        # a body does not fold its ankle past its range: the knee swings, the heel comes up, the foot
        # rolls onto its edge
        pick = None
        for heel_add in range(0, 45, 5):
            for bank in (0, -8, 8, -16, 16, -24, 24):
                c = stand(heel_add, bank)
                if pick is None or c[0] < pick[0][0]:
                    pick = (c, heel_add, bank)
            if pick[0][1] < 0.5:
                break
        if DENSE:   # exact amounts, so the heel and the roll do not move in 5 and 8 degree jumps
            for hs, bs in ((2.5, 4.0), (1.25, 2.0), (0.6, 1.0), (0.3, 0.5)):
                for dh, db in ((hs, 0), (-hs, 0), (0, bs), (0, -bs)):
                    h2, b2 = max(0.0, pick[1] + dh), max(-24.0, min(24.0, pick[2] + db))
                    c = stand(h2, b2)
                    if c[0] < pick[0][0]:
                        pick = (c, h2, b2)
        (_, past, rf, ankle, kr, kdeg), heel_add, bank = pick
        if DENSE:
            carry["leg_" + n] = (kr, heel_add, bank)
        if heel_add or bank or abs(kdeg) > 20:
            foot_notes.append("f%-3d %s leg: knee swung %d, heel raised %d more, foot rolled %d onto its edge%s" % (
                state["frame"], s[0], kdeg, heel_add, bank, "" if past < 0.5 else "   <-- STILL %d PAST RANGE" % past))
        pose.aim("ctl_foot_" + n, rf @ REST[s + "Foot"].to_3x3(), ankle)
        pose.aim("ctl_knee_" + n, REST["ctl_knee_" + n].to_3x3(), (hip + ankle) * 0.5 + kr * 0.8)
        # toes stay flat on the floor while the heel lifts
        foot_w = rf @ REST[s + "Foot"].to_3x3()
        toe_pre = foot_w @ REST[s + "Foot"].to_3x3().inverted() @ REST[s + "ToeBase"].to_3x3()
        want = rot(f.get("yaw", 0.0), f.get("toe", 0.0)) @ REST[s + "ToeBase"].to_3x3()
        pose.basis[s + "ToeBase"] = (toe_pre.inverted() @ want).to_4x4()
        reach[n] = (ankle - hip).length / LEG_LEN
    # sword hand: the grip point is kept; the blade is kept if the wrist can make it. The edge may
    # roll round the blade a little to spare the wrist, and past the wrist's range the blade gives.
    blade = Vector(g("blade")).normalized()
    edge = Vector(g("edge"))
    edge = (edge - blade * edge.dot(blade)).normalized()
    y = -edge
    asked = Matrix((y.cross(blade), y, blade)).transposed() @ S0.inverted() @ R3["RightHand"]
    off = R3["RightHand"].inverted() @ (GRIP_REST - REST["RightHand"].translation)
    R = ARMS["r"]

    def hold(grip):
        def at(roll_edge):
            h = about(blade, math.radians(roll_edge)) @ asked
            c = solve_arm(pose, "r", grip - h @ off, h, g("elbow_r"))
            c["cost"] += (roll_edge / 30.0) ** 2
            if "edge" in carry:
                c["cost"] += ((roll_edge - carry["edge"]) / 20.0) ** 2
            return (c, h, roll_edge)
        best = min((at(float(v)) for v in range(-40, 41, 10)), key=lambda t: t[0]["cost"])
        for step in (5.0, 2.5, 1.25):
            best = min((best, at(best[2] - step), at(best[2] + step)), key=lambda t: t[0]["cost"])
        return best

    # the blade matters more than the exact hand position: if the wrist cannot make the blade
    # from the asked grip, the grip moves (up to GRIP_SLACK) to where it can
    grip = Vector(g("grip"))
    slack = spec.get("GRIP_SLACK", 0.2)
    c, h, edge_roll = hold(grip)
    asked_grip = Vector(g("grip"))
    if DENSE:
        # The hand is always where the arm is easiest near the asked point, weighed against how far
        # that is from it: a steady trade, so the give grows and fades instead of switching on and off.
        def give(t):
            c2, h2, e2 = hold(t)
            return (c2["cost"] + 1.5 * ((t - asked_grip).length / slack) ** 2
                    + 40.0 * max(0.0, c2["reach"] - 0.92) ** 2, c2, h2, e2, t)
        cur = give(grip)
        if "grip_off" in carry:
            cur = min(cur, give(grip + carry["grip_off"]), key=lambda t: t[0])
        step = 0.06
        while step > 0.003:
            nxt = cur
            for d in (Vector(v) for v in ((1, 0, 0), (-1, 0, 0), (0, 1, 0), (0, -1, 0), (0, 0, 1), (0, 0, -1))):
                t = cur[4] + d * step
                if (t - asked_grip).length <= slack:
                    nxt = min(nxt, give(t), key=lambda t: t[0])
            if nxt is cur:
                step *= 0.5
            cur = nxt
        _, c, h, edge_roll, grip = cur
    step = 0.08
    while not DENSE and c["strain"] > 1.0 and step > 0.015:
        better = None
        for d in (Vector(v) for v in ((1, 0, 0), (-1, 0, 0), (0, 1, 0), (0, -1, 0), (0, 0, 1), (0, 0, -1))):
            t = grip + d * step
            if (t - asked_grip).length > slack:
                continue
            c2, h2, e2 = hold(t)
            if c2["reach"] > max(0.92, c["reach"]):   # never buy a wrist with a locked-straight arm
                continue
            if c2["cost"] < (better or (c,))[0]["cost"] - 1e-6:
                better = (c2, h2, t, e2)
        if better:
            c, h, grip, edge_roll = better
        else:
            step *= 0.5
    moved = (grip - Vector(g("grip"))).length
    if DENSE:
        carry["grip_off"], carry["edge"] = grip - Vector(g("grip")), edge_roll
    for _ in range(4):
        h = wrist_within(R, c)
        c = solve_arm(pose, "r", grip - h @ off, h, g("elbow_r"))
    apply_arm(pose, "r", c, h)
    reach["arm_r"] = c["reach"]
    got = h @ R3["RightHand"].inverted() @ S0
    blade_off, edge_off = angle(got.col[2], blade), angle(-got.col[1], edge)
    # off hand: follows the forearm, turned by wrist_l = (roll, flex, side bend) degrees
    palm_note = ""
    if g("palm_l"):
        # or held as asked: fingers toward palm_l[0], palm facing palm_l[1]; the wrist bends as far as it can
        L = ARMS["l"]
        fing, palm = Vector(g("palm_l")[:3]), Vector(g("palm_l")[3:])
        want = frame(fing, palm) @ frame(L.f0, PALM0_L).transposed() @ R3["LeftHand"]
        c = solve_arm(pose, "l", g("hand_l"), want, g("elbow_l"))
        hl = wrist_within(L, c)
        for _ in range(3):
            c = solve_arm(pose, "l", g("hand_l"), hl, g("elbow_l"))
            hl = wrist_within(L, c)
        apply_arm(pose, "l", c, hl)
        got = hl @ R3["LeftHand"].inverted()
        f_off, p_off = angle(got @ L.f0, fing), angle(got @ PALM0_L, palm)
        if f_off > 8 or p_off > 15:
            palm_note = "   <-- PALM GAVE fingers %.0f deg, palm %.0f" % (f_off, p_off)
    else:
        c = solve_arm(pose, "l", g("hand_l"), None, g("elbow_l"))
        apply_arm(pose, "l", c, hand_from(ARMS["l"], c, *[math.radians(v) for v in g("wrist_l", (0, 0, 0))]))
    reach["arm_l"] = c["reach"]
    sh = pose.pre("RightArm").translation
    notes.append("f%-3d leg reach L %.2f R %.2f   arm reach R %.2f L %.2f   r.shoulder (%.2f %.2f %.2f)%s%s" % (
        state["frame"], reach["l"], reach["r"], reach["arm_r"], reach["arm_l"], sh.x, sh.y, sh.z,
        "   <-- OUT OF REACH" if max(reach.values()) > 1.0 else "",
        ("   <-- BLADE GAVE %.0f deg, edge %.0f" % (blade_off, edge_off)) if blade_off > 4 or edge_off > 45 else "")
        + (("   grip moved %.2f to (%.2f, %.2f, %.2f)" % (moved, grip.x, grip.y, grip.z)) if moved > 0.005 else "")
        + palm_note)
    return pose


arm.animation_data_create()
action = bpy.data.actions.new(NAME)
arm.animation_data.action = action
def pchip(xs, ys, x):
    """Curve through the keys that never overshoots them and rests where the value turns round."""
    k = max(i for i in range(len(xs) - 1) if xs[i] <= x)
    h = [xs[i + 1] - xs[i] for i in range(len(xs) - 1)]
    d = [(ys[i + 1] - ys[i]) / h[i] for i in range(len(xs) - 1)]

    def slope(i):
        if i == 0 or i == len(xs) - 1 or d[i - 1] * d[i] <= 0:
            return 0.0
        w1, w2 = 2 * h[i] + h[i - 1], h[i] + 2 * h[i - 1]
        return (w1 + w2) / (w1 / d[i - 1] + w2 / d[i])

    t = (x - xs[k]) / h[k]
    return ((2 * t ** 3 - 3 * t ** 2 + 1) * ys[k] + (t ** 3 - 2 * t ** 2 + t) * h[k] * slope(k)
            + (-2 * t ** 3 + 3 * t ** 2) * ys[k + 1] + (t ** 3 - t ** 2) * h[k] * slope(k + 1))


def every_frame(poses):
    """The pose sheet's intent (where the hips, feet, hands and blade are asked to be) at every frame.

    The limbs are then solved at each frame, so no frame is an unchecked blend of two solved poses."""
    full, cur = [], {}
    for p in poses:
        cur = dict(cur, **p)
        full.append(cur)
    xs = [p["frame"] for p in full]

    def chan(get, x):
        vals = [get(p) for p in full]
        if any(v is None for v in vals):
            return vals[max(i for i in range(len(xs)) if xs[i] <= x)]
        if isinstance(vals[0], (int, float)):
            return pchip(xs, vals, x)
        return tuple(pchip(xs, [v[i] for v in vals], x) for i in range(len(vals[0])))

    out = []
    for x in range(xs[0], xs[-1] + 1):
        q = dict(frame=x)
        for key in set().union(*full) - {"frame"}:
            if key.startswith("foot_"):
                q[key] = {sub: chan(lambda p: p[key].get(sub, (None if sub in ("ball", "knee") else 0.0)), x)
                          for sub in set().union(*(p[key] for p in full))}
                q[key] = {a: b for a, b in q[key].items() if b is not None}
            else:
                q[key] = chan(lambda p: p.get(key), x)
        out.append(q)
    return out


for p in (every_frame(POSES) if DENSE else POSES):
    pose = build(p)
    f = p["frame"]
    for name, basis in pose.basis.items():
        b = PB[name]
        loc, q, _ = basis.decompose()
        if name in last_q and last_q[name].dot(q) < 0:
            q.negate()
        last_q[name] = q
        b.rotation_quaternion = q
        b.keyframe_insert("rotation_quaternion", frame=f)
        if name == "Hips" or name.startswith("ctl_"):
            b.location = loc
            b.keyframe_insert("location", frame=f)

# fist round the handle, off hand loosely curled
def curl(side, deg, thumb):
    for b in PB:
        if not b.name.startswith(side):
            continue
        if any(k in b.name for k in ("Index", "Middle", "Ring", "Pinky")):
            b.rotation_quaternion = Quaternion(CURL_AXIS, math.radians(deg))
        elif "Thumb" in b.name:
            b.rotation_quaternion = Quaternion(CURL_AXIS, math.radians(thumb))
        else:
            continue
        b.keyframe_insert("rotation_quaternion", frame=POSES[0]["frame"])


CURL_AXIS = Vector(spec.get("CURL_AXIS", (1, 0, 0)))
SPREAD_AXIS = Vector(spec.get("SPREAD_AXIS", (0, 0, 1)))
curl("Right", spec.get("CURL", 75.0), spec.get("CURL_THUMB", 25.0))
if any("curl_l" in p for p in POSES):
    # the off hand's curl keyed with the poses: curl_l = (fingers, thumb) degrees, 0 = flat
    held = (spec.get("CURL_OFF", 25.0), 10.0)
    for p in (every_frame(POSES) if DENSE else POSES):
        held = p.get("curl_l") or held
        fingers, thumb = held[0], held[1]
        # optional third value: degrees the fingers close together at the first knuckle
        close = held[2] if len(held) > 2 else 0.0
        for b in PB:
            if not b.name.startswith("Left"):
                continue
            if any(k in b.name for k in ("Index", "Middle", "Ring", "Pinky")):
                q = Quaternion(CURL_AXIS, math.radians(fingers))
                if close and b.name.endswith("1"):
                    k = {"Index": 1.0, "Ring": -0.6, "Pinky": -1.0}.get(next((n for n in ("Index", "Ring", "Pinky") if n in b.name), ""), 0.0)
                    q = q @ Quaternion(SPREAD_AXIS, math.radians(-close * k))
                b.rotation_quaternion = q
            elif "Thumb" in b.name:
                b.rotation_quaternion = Quaternion(CURL_AXIS, math.radians(thumb))
            else:
                continue
            b.keyframe_insert("rotation_quaternion", frame=p["frame"])
else:
    curl("Left", spec.get("CURL_OFF", 25.0), 10.0)


def fcurves(act):
    if getattr(act, "layers", None):
        return [fc for layer in act.layers for strip in layer.strips for cb in strip.channelbags for fc in cb.fcurves]
    return list(act.fcurves)


for fc in fcurves(action):
    for kp in fc.keyframe_points:
        kp.interpolation = "CONSTANT" if MODE == "stepped" else "BEZIER"
        kp.handle_left_type = kp.handle_right_type = "AUTO_CLAMPED"
    fc.update()
# ------------------------------------------------------------------ joint audit
def audit(f):
    """Measure every limb joint of the keyed pose at frame f against LIM; returns the breaches."""
    scene.frame_set(f)
    bpy.context.view_layer.update()
    rot3 = lambda n: PB[n].matrix.to_3x3().normalized()
    pos = lambda n: PB[n].matrix.translation
    bad = []

    def flag(name, val, lim):
        if abs(val) > lim:
            bad.append("%s %.0f (max %.0f)" % (name, val, lim))

    for kind, limbs in (("arm", ARMS), ("leg", LEGS)):
        for key, L in limbs.items():
            tag = L.side[0] + " "
            joint = "elbow" if kind == "arm" else "knee"
            u, fo = (pos(L.lower) - pos(L.upper)).normalized(), (pos(L.end) - pos(L.lower)).normalized()
            par = PB[L.upper].parent.name
            pre = rot3(par) @ R3[par].inverted() @ R3[L.upper]
            _, tw = swing_twist(pre.inverted() @ rot3(L.upper), Vector((0, 1, 0)))
            hinge = rot3(L.upper) @ R3[L.upper].inverted() @ L.h0
            bend = angle(u, fo)
            flag(tag + joint, bend, LIM[joint])
            if bend > 15:
                flag(tag + joint + " bends off its hinge by", angle(hinge, u.cross(fo)), LIM["hinge_off"])
            plain = frame(fo, hinge) @ L.mf0.transposed()
            _, low_roll = swing_twist(rot3(L.lower) @ R3[L.lower].inverted() @ plain.inverted(), fo)
            carried = rot3(L.lower) @ R3[L.lower].inverted() @ R3[L.end]
            roll, flex, dev = L.end_angles(carried, rot3(L.end), fo)
            roll, flex, dev, tw = (math.degrees(v) for v in (roll + low_roll, flex, dev, tw))
            if kind == "arm":
                tw_lim, up_deg = shoulder_range(((rot3("Spine2") @ R3["Spine2"].inverted()).inverted() @ u).z)
                flag(tag + "upper arm roll", tw, tw_lim + 5)
                if up_deg > LIM["shoulder_up"] + 5:
                    bad.append("%supper arm %.0f above level (max %.0f): lower the hand or bring it forward" % (tag, up_deg, LIM["shoulder_up"]))
                flag(tag + "forearm roll", roll, LIM["pronation"] + 5)
                if L.strain(math.radians(flex), math.radians(dev)) > 1.08:
                    bad.append("%swrist bent %.0f flex %.0f side (max %.0f, -%.0f..%.0f)" % (tag, flex, dev, LIM["wrist_flex"], L.dev_lim[0], L.dev_lim[1]))
            else:
                pel = rot3("Hips") @ R3["Hips"].inverted()
                t = pel.inverted() @ u
                turn = perp(hinge, u).angle(perp(pel @ Vector((1, 0, 0)), u))
                flag(tag + "thigh rolled in its socket", math.degrees(min(turn, math.pi - turn)), LIM["hip_turn"])
                if L.sg * t.x < -math.sin(math.radians(LIM["hip_across"])):
                    bad.append("%sthigh %.0f across the midline (max %.0f): pelvis turned too far from this foot" % (
                        tag, math.degrees(math.asin(min(1.0, -L.sg * t.x))), LIM["hip_across"]))
                if L.sg * t.x > math.sin(math.radians(LIM["hip_out"])):
                    bad.append("%sthigh %.0f out to the side (max %.0f)" % (tag, math.degrees(math.asin(min(1.0, L.sg * t.x))), LIM["hip_out"]))
                if t.y > math.sin(math.radians(LIM["hip_back"])):
                    bad.append("%sthigh %.0f behind the pelvis (max %.0f): tip the pelvis forward or turn it" % (
                        tag, math.degrees(math.asin(min(1.0, t.y))), LIM["hip_back"]))
                flag(tag + "toes turned from knee", roll, LIM["toe_out"])
                if flex > LIM["ankle_plantar"] or -flex > LIM["ankle_dorsi"]:
                    bad.append("%sankle %.0f (range -%.0f..%.0f, + is toes down)" % (tag, flex, LIM["ankle_dorsi"], LIM["ankle_plantar"]))
                flag(tag + "ankle rolled", dev, LIM["ankle_roll"])
    return bad


scene.frame_start, scene.frame_end = POSES[0]["frame"], POSES[-1]["frame"]
print("MAKE", NAME, MODE, "keys", [p["frame"] for p in POSES])
for n in notes:
    print("MAKE", n)
for n in foot_notes:
    print("MAKE NOTE", n)
check = [p["frame"] for p in POSES] if MODE == "stepped" else range(POSES[0]["frame"], POSES[-1]["frame"] + 1)
clean = True
for f in check:
    for b in audit(f):
        clean = False
        print("MAKE JOINT f%-3d %s" % (f, b))
print("MAKE joints:", "all within range" if clean else "see JOINT lines above")
scene.frame_set(scene.frame_start)
os.makedirs(os.path.dirname(OUT), exist_ok=True)
bpy.ops.wm.save_as_mainfile(filepath=OUT)
print("MAKE wrote", OUT)
