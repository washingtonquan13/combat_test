"""poses.py -- the test poses, as turns about the rest pose's world axes (X = side to side, Y = front to back, Z = up).
The shoulder girdle always shares the work of raising the arm, about one part in three, as in a real shoulder."""
import numpy as np
from skin import rot, unit

REST = np.array((.61, 0, -.79))          # where the left arm points at rest


def aim(a, b):                           # shortest turn taking direction a to direction b
    a, b = unit(np.asarray(a, float)), unit(np.asarray(b, float))
    c = np.cross(a, b)
    d = np.degrees(np.arctan2(np.linalg.norm(c), a @ b))
    return rot(c, d) if d > 1e-3 else np.eye(3)


def arm(P, rig, S, to, turn=0, elbow=0, hand_turn=0, wrist=None):
    """Point the upper arm at `to` (x = outward), turn it about itself, bend the elbow, turn the palm."""
    k = 1 if S == 'Left' else -1
    to = unit(np.array((to[0] * k, to[1], to[2])))
    out = unit(np.array((to[0] * k, to[1], to[2])))
    lift = np.degrees(np.arccos(np.clip(-out[2], -1, 1)))          # 0 = hanging, 180 = straight up
    up = np.interp(lift, (0, 40, 90, 180), (-3, 0, 14, 34))
    fwd = -out[1] * 16                                              # reaching forward slides the blade forward
    C = rot('Z', -fwd * k) @ rot('Y', -up * k)
    P[S + 'Shoulder'] = C
    ax = rig.axis(S + 'UpperArm')
    P[S + 'UpperArm'] = C.T @ aim(ax, to) @ rot(ax, turn * k)
    la = rig.axis(S + 'LowerArm')
    hinge = unit(np.cross(la, (0, -1, 0)))                          # the forearm closes toward the front
    P[S + 'LowerArm'] = rot(hinge, elbow)
    P[S + 'Hand'] = (wrist if wrist is not None else np.eye(3)) @ rot(la, hand_turn * k)


def leg(P, S, thigh, out=0, knee=0, ankle=0, toes=0, turn=0):
    k = 1 if S == 'Left' else -1
    P[S + 'UpperLeg'] = rot('Y', -out * k) @ rot('X', -thigh) @ rot('Z', turn * k)
    P[S + 'LowerLeg'] = rot('X', knee)
    P[S + 'Foot'] = rot('X', -ankle)
    P[S + 'Toes'] = rot('X', -toes)


def spine(P, lean=0, turn=0, side=0, bones=('Spine', 'Chest', 'UpperChest')):
    for b in bones:
        P[b] = rot('Z', turn / len(bones)) @ rot('X', lean / len(bones)) @ rot('Y', side / len(bones))


def fist(P, rig, S, curl=70):
    k = 1 if S == 'Left' else -1
    for f in ('Index', 'Middle', 'Ring', 'Little'):
        for g, a in (('Proximal', 1), ('Intermediate', 1.2), ('Distal', .7)):
            b = S + f + g
            P[b] = rot(unit(np.cross(rig.axis(b), (-k, 0, -.3))), curl * a)


def make(rig, name):
    P, drop = {}, 0.
    if name == 'down':
        for S in ('Left', 'Right'):
            arm(P, rig, S, (.14, 0, -1), elbow=12)
    elif name == 'tpose':
        for S in ('Left', 'Right'):
            arm(P, rig, S, (1, 0, 0))
    elif name == 'up':
        for S in ('Left', 'Right'):
            arm(P, rig, S, (.16, -.05, 1), turn=-50, elbow=8)
    elif name == 'forward':
        for S in ('Left', 'Right'):
            arm(P, rig, S, (.12, -1, 0), elbow=4)
    elif name == 'bend':
        arm(P, rig, 'Left', (.35, -.2, -1), elbow=125, hand_turn=60)
        arm(P, rig, 'Right', (1, -.25, .05), turn=-60, elbow=100, hand_turn=-80)
    elif name == 'squat':
        P['Hips'] = rot('X', 18)
        spine(P, lean=18)
        P['Neck'] = rot('X', -18)
        for S in ('Left', 'Right'):
            leg(P, S, thigh=112, out=20, knee=118, ankle=30, turn=12)
            arm(P, rig, S, (.2, -1, -.1), elbow=15)
    elif name == 'lunge':
        P['Hips'] = rot('X', 8)
        spine(P, lean=8)
        leg(P, 'Left', thigh=75, out=3, knee=72, ankle=3)
        leg(P, 'Right', thigh=-22, out=3, knee=35, ankle=-28, toes=48)
        arm(P, rig, 'Left', (.3, .6, -1), elbow=60)
        arm(P, rig, 'Right', (.3, -.7, -1), elbow=80)
    elif name == 'windup':
        P['Hips'] = rot('Z', -20)
        spine(P, lean=-8, turn=-38, side=-6)
        P['Neck'] = rot('Z', 45)
        arm(P, rig, 'Right', (.75, .25, .75), turn=-75, elbow=105)
        arm(P, rig, 'Left', (.15, -1, .12), elbow=25)
        leg(P, 'Left', thigh=28, out=6, knee=25, ankle=0)
        leg(P, 'Right', thigh=-10, out=12, knee=15, ankle=-5)
        fist(P, rig, 'Right')
    elif name == 'strike':
        P['Hips'] = rot('Z', 28) @ rot('X', 10)
        spine(P, lean=22, turn=42, side=4)
        P['Neck'] = rot('Z', -30) @ rot('X', -15)
        arm(P, rig, 'Right', (-.30, -1, -.35), turn=10, elbow=22)
        arm(P, rig, 'Left', (.8, .7, -.6), elbow=40)
        leg(P, 'Left', thigh=62, out=8, knee=62, ankle=5)
        leg(P, 'Right', thigh=-28, out=8, knee=22, ankle=-30, toes=35)
        fist(P, rig, 'Right')
    return P
