"""Blade wipe: an off-palm enchant wipe along the flat, guard to tip.

The blade is raised high and out in front, hilt before the right shoulder,
tip pointing up and to the left. From the game camera (behind, above) the
palm runs ahead of and above the head, guard (right) to tip (upper left).
 0-2   the hips load first: sink and turn right; the sword hand dips
       a touch (anticipation); the off hand stays put
 4-12  the raise, one even arc: the right elbow leads, the tip hangs under
       the hand through 8, the wrist turns the blade over at 10 and it rises
       into the high diagonal; the off hand follows a beat behind
 12    the palm hovers a hand's width above the flat at the guard
       (it lands about 16% along the blade, by the hilt)
 14-16 placed, then the charge: hips sit back and hinge, the press goes
       down through the shoulders and the off elbow, knees soft, weight
       over the mid-foot, knees about 25 degrees, not a squat; head looking up at the hands
 18-36 the wipe, one long even 18-frame stroke (palm at 0/10/24/41/60/80/
       100% on keys 18-36); the sword hand barely moves; the pelvis rises a
       key ahead of the chest; the eyes ride the palm across and up
 37-40 the palm passes the tip, wrist extended (37), flicks off past the
       tip at head height, open (38), drops out and down, palm turned
       down (40)
 41-45 the off elbow drops first, the hand settling by the thigh; the
       hips lead the weight over the right leg as the blade arcs upright,
       fastest at 43-45
 49-56 the charged blade shown upright out to the right, the flat to the
       camera, clear of the head; the weight on the right leg; a breath
       in at 52, out at 56
 58-70 the lower, slow and even (tip under 8 m/s), the tip held back
       above the hand, the elbow tucking in, the head coming down last
 72    the stance
"""
import math


def _n(v):
    l = math.sqrt(sum(x * x for x in v))
    return tuple(x / l for x in v)


def _add(*vs):
    return tuple(sum(c) for c in zip(*vs))


def _mul(v, k):
    return tuple(x * k for x in v)


def _perp(v, n):
    d = sum(a * b for a, b in zip(v, n))
    return _n(tuple(a - b * d for a, b in zip(v, n)))


def _cross(a, b):
    return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])


def _palm(grip, blade, s, fing, palm, off=0.012):
    """hand_l and palm_l for a palm (facing `palm`) laid on the flat s metres
    from the grip along `blade`, fingers along `fing`."""
    fing = _perp(fing, palm)
    p = _add(grip, _mul(blade, s), _mul(palm, -off))
    wrist = _add(p, _mul(fing, -0.085), _mul(palm, -0.025))
    return dict(hand_l=wrist, palm_l=fing + palm)


def _down(b):
    """An edge for a hanging/low blade: the knuckle edge forward-down."""
    return _perp((0, -0.4, -0.9), b)


CAM = _n((0.0, 1.0, 0.7))       # towards the gameplay camera, behind and above
UPCAM = _n((0.0, 0.45, 1.0))    # the wiped flat faces up, a little toward the camera


def _show(b, k=0.5):
    """An edge that turns the flat of blade b toward the gameplay camera, k of
    the way from the wrist's natural edge (0 = knuckles forward-down, 1 = flat
    square to the camera)."""
    return _perp(_add(_mul(_down(b), 1 - k), _mul(_perp(_cross(b, CAM), b), k)), b)


L_HOME = (0.16, -0.12)
R_HOME = (-0.17, 0.04)

STANCE = dict(
    hips=(0.0, 0.0, 0.96), hips_rot=(-5, 0, 0),
    chest=(0, -2, 0), head=(5, 0, 0),
    foot_l=dict(ball=L_HOME, yaw=8, knee=(0.35, -1)),
    foot_r=dict(ball=R_HOME, yaw=-12, knee=(-0.4, -1)),
    grip=(-0.28, -0.02, 0.98), blade=(0.1, -0.9, -0.4), edge=(0, -0.4, -0.9),
    elbow_r=(-0.4, 0.4, -0.8),
    hand_l=(0.24, -0.04, 0.96), elbow_l=(0.3, 0.3, -0.9), wrist_l=(0, 0, 0), palm_l=None,
    curl_l=(25, 10, 0),
)


def flat(v):
    """Blade along v with its back flat square to the gameplay camera."""
    b = _n(v)
    return b, _n(_cross(b, _perp(UPCAM, b)))


def _lerp(a, b, t):
    return tuple(x + (y - x) * t for x, y in zip(a, b))




def _chain(pts, t):
    """A point along a polyline of key values, t 0..1 over the whole chain."""
    k = min(int(t * (len(pts) - 1)), len(pts) - 2)
    u = t * (len(pts) - 1) - k
    return _lerp(pts[k], pts[k + 1], u)


def _open(fing, palm):
    """An open hand: fingers along fing, palm facing palm."""
    return dict(palm_l=_perp(fing, _n(palm)) + _n(palm), wrist_l=(0, 0, 0))


# the blade is held out well in front of the face at eye height, hilt ahead
# of the right shoulder, the blade running left and a little up: from the
# game camera (behind, above) everything held forward shows above the head,
# so the palm's stroke guard (right) to tip (left) reads the whole way while
# the off elbow stays low and forward, clear of the skull. The sword hand
# holds still through the stroke, a 2 cm draw only
G_LAND = (-0.50, -0.61, 1.38)   # grip as the palm lands at the guard
G_TIP = (-0.49, -0.58, 1.36)    # grip as the palm reaches the tip
BL, EL = flat((0.84, -0.14, 0.47))
B_PRESS, E_PRESS = flat((0.84, -0.14, 0.43))   # the tip gives under the press
BT, ET = flat((0.84, -0.14, 0.50))             # and comes back up as the palm runs out
EL_OFF = (0.70, -0.20, -0.70)   # off elbow low and forward, under the reach
EL_SWORD = (-0.75, 0.0, -0.65)  # sword elbow down, in front of the ribs
KNEES_L = dict(ball=(0.16, -0.12), yaw=8, knee=(0.55, -1))    # knees over the toes
KNEES_R = dict(ball=(-0.17, 0.04), yaw=-12, knee=(-0.62, -1))
SOFT_L = dict(ball=(0.16, -0.12), yaw=8, knee=(0.42, -1))    # never standing tall
SOFT_R = dict(ball=(-0.17, 0.04), yaw=-12, knee=(-0.48, -1))
G_CHARGE = _add(G_LAND, (0, -0.015, -0.03))


def _g(t):
    return _lerp(G_CHARGE, G_TIP, t)


def _b(t):
    return flat(_lerp(B_PRESS, BT, t))


S_LAND = 0.16                  # the heel of the palm a hand's width up from the guard
S_TIP = 0.88                   # the palm's centre at the tip (grip to tip is 1.0 m)
FLAT = (0, 0, 16)              # open, fingers straight and closed together
FK0, FK1 = -0.85, -0.65


def _fing(b, t):
    """Fingers across the flat, pointing forward, the heel leading to the tip."""
    n = _perp(UPCAM, b)
    across = _n(_cross(n, b))
    if across[1] > 0:
        across = _mul(across, -1)
    return _n(_add(_mul(b, FK0 + (FK1 - FK0) * t), across))


def to_blade(b):
    """The wiping palm's facing: down onto the upturned flat."""
    return _mul(_perp(UPCAM, b), -1)


def _slide(frame, grip, be, s, t=None, **more):
    blade, edge = be
    t = (s - S_LAND) / (S_TIP - S_LAND) if t is None else t
    return dict(frame=frame, grip=grip, blade=blade, edge=edge, **more,
                **_palm(grip, blade, s, _fing(blade, t), to_blade(blade), off=0.003))


def _near(frame, grip, be, s, gap, **more):
    d = _slide(frame, grip, be, s, **more)
    d["hand_l"] = _add(d["hand_l"], _mul(to_blade(be[0]), -gap), (0, 0, gap), _mul(be[0], gap * 0.6))
    return d


B_WIND = _n((-0.05, -0.85, -0.45))  # pulled in: a small load
# the raise: the blade turns over about 15-30 degrees a key, never whipped
RAISE_F = [4, 6, 8, 10, 12]
RAISE_G = [(-0.30, 0.02, 0.95), (-0.40, -0.14, 1.04), (-0.48, -0.34, 1.11),
           (-0.53, -0.53, 1.30), (-0.45, -0.62, 1.43)]   # where the wrist makes the landing blade; the charge carries it out
RAISE_B = [B_WIND, _n((0.08, -0.95, -0.25)), _n((0.40, -0.88, -0.10)),
           _n((0.75, -0.50, 0.35)), BL]
RAISE_K = [0.0, 0.2, 0.5, 0.8, 1.0]  # how far the flat has turned to the camera
B_GUARD = _n((-0.34, -0.28, 0.90))   # the charged blade up out right, tip out
G_GUARD = (-0.62, -0.36, 1.20)
# chest and head are (yaw, pitch, roll): yaw + to the character's left,
# pitch + leans/looks forward and down. Chest is relative to the pelvis

# the stroke: long and nearly even, a mild ease in
WIPE_F = [18, 21, 24, 27, 30, 33, 36]
W = [0.0, 0.10, 0.24, 0.41, 0.60, 0.80, 1.0]
PRESS = dict(foot_l=KNEES_L, foot_r=KNEES_R)
SOFT = dict(foot_l=SOFT_L, foot_r=SOFT_R)
ST = dict(foot_l=STANCE["foot_l"], foot_r=STANCE["foot_r"])
SWAY_R = dict(foot_l=dict(ball=L_HOME, yaw=8, knee=(0.3, -1)),   # weight on the right leg
              foot_r=dict(ball=R_HOME, yaw=-14, knee=(-0.58, -1)))


# the hips and the off hand through the raise
RAISE_HIPS = [(-0.015, -0.01, 0.935), (-0.02, -0.03, 0.93), (-0.02, -0.05, 0.927),
              (-0.02, -0.07, 0.923), (-0.02, -0.08, 0.918)]
RAISE_ROT = [(-18, 2, -1), (-18, 1, -1), (-16, 0, -1), (-15, 0, -2), (-15, -1, -2)]
RAISE_CHEST = [(-4, 1, -2), (-8, 2, -1), (-12, 3, -1), (-16, 4, -2), (-19, 4, -2)]
RAISE_HEAD = [(0, 2, 0), (2, 0, 0), (4, -2, 0), (5, -3, 0), (5, -4, 0)]
RAISE_L = [(0.24, -0.06, 0.99), (0.18, -0.20, 1.10), (0.02, -0.40, 1.28), (-0.15, -0.55, 1.42)]

POSES = [
    dict(frame=0, **STANCE),
    # the hips load first: sink and turn right; the hands stay put in the world
    dict(frame=2,
         hips=(-0.01, -0.005, 0.935), hips_rot=(-13, 1, -1),
         chest=(3, 0, -1), head=(6, 2, 0),
         grip=(-0.28, 0.0, 0.92), blade=STANCE["blade"], edge=STANCE["edge"],
         elbow_r=(-0.4, 0.45, -0.78),
         hand_l=(0.24, -0.04, 0.95)),
]
# the raise: hilt forward and up, the blade turning over steadily; the off
# hand drifts up to meet it from the first lift
for k, f in enumerate(RAISE_F[:-1]):
    b = RAISE_B[k]
    POSES.append(dict(
        frame=f, grip=RAISE_G[k], blade=b,
        edge=_down(b) if k < 2 else _show(b, RAISE_K[k]),
        elbow_r=_lerp((-0.36, 0.5, -0.78), EL_SWORD, RAISE_K[k]),
        hips=RAISE_HIPS[k], hips_rot=RAISE_ROT[k], chest=RAISE_CHEST[k], head=RAISE_HEAD[k],
        hand_l=RAISE_L[k], elbow_l=_lerp(STANCE["elbow_l"], EL_OFF, RAISE_K[k]),
        curl_l=(18 - 4 * k, 8 - 1.5 * k)))
POSES += [
    _near(12, RAISE_G[-1], (BL, EL), S_LAND, 0.12,
          hips=RAISE_HIPS[-1], hips_rot=RAISE_ROT[-1], chest=RAISE_CHEST[-1], head=RAISE_HEAD[-1],
          elbow_r=EL_SWORD, elbow_l=EL_OFF, curl_l=FLAT),
    # placed: the press goes down through the legs, the pelvis forward over
    # the balls of the feet and tucked under, chest upright, eyes on the hands
    _slide(14, _add(G_LAND, (0, -0.01, -0.015)), (B_PRESS, E_PRESS), S_LAND,
           hips=(-0.02, -0.05, 0.93), hips_rot=(-15, 2, -3), chest=(-20, 12, -2), head=(5, 0, 0),
           elbow_r=EL_SWORD, elbow_l=EL_OFF, **PRESS),
    # the charge: still sinking into it, shoulders down
    _slide(16, G_CHARGE, (B_PRESS, E_PRESS), S_LAND,
           hips=(-0.02, -0.05, 0.92), hips_rot=(-15, 3, -3), chest=(-21, 13, -3), head=(5, -1, 0),
           elbow_r=EL_SWORD, elbow_l=_add(EL_OFF, (0.06, 0, -0.08)), **PRESS),
]

# the stroke: the palm runs guard to tip, nearly even; the pelvis rises out
# of the press a key ahead of the chest, never standing tall; the eyes ride
# the palm across and up
for k, f in enumerate(WIPE_F):
    t = W[k]
    s = S_LAND + 0.01 + (S_TIP - S_LAND - 0.01) * t
    lead = W[min(k + 1, len(W) - 1)]
    lag = W[k - 1] if k else 0.0
    POSES.append(_slide(
        f, _g(t), _b(t), s, t=t,
        hips=(-0.02 + 0.04 * lead, -0.05 - 0.03 * lead, 0.915 + 0.05 * lead),
        hips_rot=(-15 + 5 * lead, 3 - 3 * lead, -3 + 4 * lead),
        chest=(-21 + 33 * lag, 13 - 3 * lag, -3 + 3 * lag),
        head=(5 + 32 * t, -4 - 16 * t, 0),
        elbow_r=EL_SWORD, elbow_l=_lerp(_add(EL_OFF, (0.12, 0, -0.04)), (0.85, -0.15, -0.5), t),
        **(PRESS if t < 0.8 else SOFT)))

TIP = _add(G_TIP, _mul(BT, 0.84))   # the wrist with the fingers past the tip
FLICK = dict(grip=G_TIP, blade=BT, edge=ET, elbow_r=EL_SWORD)
# the turn up to the show: about 20 degrees a key, the wrist leading, the
# hips going onto the right leg a key ahead of the blade
B_OVER = _n((-0.39, -0.28, 0.88))    # about 8 degrees past the show, out right


def _turn(k):
    """The blade turns upright on an arc, the tip swinging back over the
    head rather than cutting the chord."""
    arc = math.sin(math.pi * k)
    b = _n(_add(_lerp(BT, B_GUARD, k), (0, 0.30 * arc, 0.25 * arc)))
    return dict(grip=_add(_lerp(G_TIP, G_GUARD, k), (0, 0.04 * arc, 0.05 * arc)),
                blade=b, edge=_show(b, 0.8 + 0.1 * k))


SHOW_L = dict(elbow_l=(0.3, 0.3, -0.9))   # the off hand hangs by the thigh, relaxed
SHOW_E = (-0.80, 0.25, -0.55)                # sword elbow in by the ribs, bent square


POSES += [
    dict(frame=37, **FLICK,
         hips=(0.02, -0.13, 0.915), hips_rot=(-10, 2, 1), chest=(10, 13, 0), head=(34, -12, 0),
         hand_l=_add(TIP, _mul(BT, 0.08), (0.0, 0.03, 0.03)), elbow_l=(0.8, -0.05, -0.45),
         palm_l=None, wrist_l=(0, -35, 0), curl_l=(-4, -4, 0), **SOFT),
    # flung up and out above the head, the chest giving to the left, the open
    # palm turned to the camera, fingers trailing
    dict(frame=38, **dict(FLICK, grip=(-0.44, -0.61, 1.30)),
         hips=(0.025, -0.12, 0.92), hips_rot=(-9, 2, 2), chest=(15, 11, 2), head=(30, -14, 0),
         hand_l=(0.50, -0.62, 1.70), elbow_l=(0.75, 0.0, -0.65),
         **_open((0.40, -0.50, 0.75), (0.0, 0.60, 0.80)), curl_l=(10, 5, 0), **SOFT),
    # the overshoot out and down; the shoulder comes back
    dict(frame=40, **FLICK,
         hips=(0.02, -0.10, 0.92), hips_rot=(-10, 2, 1), chest=(11, 9, 0), head=(24, -10, 0),
         hand_l=(0.52, -0.45, 1.45), elbow_l=(0.6, 0.15, -0.78),
         **_open((0.75, -0.30, -0.45), (0.35, 0.0, -0.94)), curl_l=(12, 5, 0), **SOFT),
    # the off elbow drops first, the forearm trailing above it; the hips
    # start over to the right and the wrist starts the blade turning up
    dict(frame=41, **_turn(0.10), elbow_r=EL_SWORD,
         hips=(-0.0, -0.08, 0.915), hips_rot=(-11, 1, 0), chest=(9, 8, 0), head=(18, -8, 0),
         hand_l=(0.45, -0.30, 1.22), elbow_l=(0.3, 0.3, -0.9),
         palm_l=None, wrist_l=(0, -25, 0), curl_l=(10, 4, 0), **SOFT),
    # the forearm swings through; the tip arcs back over the head
    dict(frame=43, **_turn(0.38), elbow_r=(-0.80, 0.08, -0.6),
         hips=(-0.05, -0.05, 0.905), hips_rot=(-12, 0, -2), chest=(2, 6, 1), head=(4, -8, 0),
         hand_l=(0.34, -0.14, 1.08), elbow_l=(0.3, 0.25, -0.92),
         wrist_l=(0, -10, 0), curl_l=(16, 6, 0), **SWAY_R),
    dict(frame=45, **_turn(0.72), elbow_r=(-0.85, 0.06, -0.52),
         hips=(-0.10, -0.03, 0.89), hips_rot=(-13, 0, -5), chest=(-8, 4, 4), head=(-18, -8, 0),
         hand_l=(0.24, -0.04, 0.965), **SHOW_L, curl_l=(20, 8, 0), **SWAY_R),
    # and back: the charged blade shown, the weight over the right leg, the
    # eyes on it; a breath only through the hold
    dict(frame=49,
         grip=G_GUARD, blade=B_GUARD, edge=_show(B_GUARD, 0.9), elbow_r=SHOW_E,
         hips=(-0.13, -0.02, 0.885), hips_rot=(-12, 0, -6), chest=(-9, 2, 4), head=(-28, -18, 0),
         hand_l=(0.24, -0.04, 0.965), **SHOW_L, curl_l=(22, 9, 0), **SWAY_R),
    # the breath in: chest lifts, the tip drifts up a few cm
    dict(frame=52,
         grip=_add(G_GUARD, (0, 0.0, 0.01)), blade=_n(_add(B_GUARD, (0.0, -0.01, 0.03))),
         edge=_show(_n(_add(B_GUARD, (0.0, -0.01, 0.03))), 0.9), elbow_r=SHOW_E,
         hips=(-0.13, -0.02, 0.888), hips_rot=(-12, -1, -6), chest=(-9, -1, 4), head=(-28, -20, 0),
         hand_l=(0.24, -0.04, 0.965), **SHOW_L, curl_l=(22, 9, 0), **SWAY_R),
    dict(frame=56,
         grip=_add(G_GUARD, (0, 0.005, -0.012)), blade=_n(_add(B_GUARD, (0.02, 0.02, 0))),
         edge=_show(_n(_add(B_GUARD, (0.02, 0.02, 0))), 0.9), elbow_r=SHOW_E,
         hips=(-0.13, -0.02, 0.879), hips_rot=(-12, 0, -6), chest=(-9, 4, 4), head=(-27, -17, 0),
         hand_l=(0.24, -0.04, 0.96), **SHOW_L, curl_l=(22, 9, 0), **SWAY_R),
]

# the lower: the body leads, the elbow carries the hilt down and in, the tip
# lagging above the hand, the flat kept to the camera, a touch past the rest
LOWER_F = [58, 60, 62, 64, 66, 68, 70]
LOWER_G = [(-0.60, -0.36, 1.16), (-0.55, -0.30, 1.10), (-0.49, -0.22, 1.04), (-0.42, -0.13, 0.99),
           (-0.35, -0.05, 0.96), (-0.29, 0.04, 0.95), STANCE["grip"]]
LOWER_B = [_n((-0.38, -0.32, 0.86)), _n((-0.36, -0.45, 0.78)), _n((-0.30, -0.62, 0.60)),
           _n((-0.20, -0.80, 0.30)), _n((-0.08, -0.92, 0.0)), _n((0.04, -0.90, -0.30)),
           _n(STANCE["blade"])]
LOWER_E = [(-0.78, 0.26, -0.58), (-0.68, 0.3, -0.66), (-0.55, 0.36, -0.75), (-0.45, 0.4, -0.8),
           (-0.37, 0.4, -0.84), (-0.37, 0.4, -0.82), (-0.4, 0.4, -0.8)]
LOWER_HIPS = [(-0.12, -0.019, 0.886), (-0.09, -0.015, 0.888), (-0.06, -0.011, 0.895),
              (-0.035, -0.007, 0.91), (-0.015, -0.003, 0.93), (-0.005, 0.0, 0.95), (0.0, 0.0, 0.96)]
LOWER_ROT = [(-11, 0, -3), (-10, 0, -2), (-8, 0, -1), (-7, 0, 0), (-6, 0, 0), (-5, 0, 0), (-5, 0, 0)]
LOWER_CHEST = [(-7, 1, 2), (-6, 2, 1), (-4, 2, 1), (-2, 1, 0), (-1, 0, 0), (0, -1, 0), (0, -2, 0)]
LOWER_HEAD = [(-24, -14, 0), (-16, -6, 0), (-6, 0, 0), (0, 3, 0), (3, 3, 0), (4, 1, 0), (5, 0, 0)]
LOWER_L = [(0.24, -0.04, 0.96)] * 7
for k, f in enumerate(LOWER_F):
    b = LOWER_B[k]
    feet = SWAY_R if k < 2 else ST
    POSES.append(dict(
        frame=f, grip=LOWER_G[k], blade=b,
        edge=_show(b, 0.7 - 0.12 * k) if k < 4 else _down(b), elbow_r=LOWER_E[k],
        hips=LOWER_HIPS[k], hips_rot=LOWER_ROT[k], chest=LOWER_CHEST[k], head=LOWER_HEAD[k],
        hand_l=LOWER_L[k], elbow_l=STANCE["elbow_l"], curl_l=(20 + k, 7 + 0.5 * k, 0), **feet))
POSES += [
    dict(frame=72, **STANCE),
]
