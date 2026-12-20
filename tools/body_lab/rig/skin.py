"""skin.py -- our skeleton in plain numpy: bones, twist bones, poses, and the same 4-weights-per-vertex linear skinning Godot does."""
import numpy as np
TIP_ARM, TIP_LEG = .016, .010     # metres the elbow point and kneecap stand out when fully folded
KNEE, ELBOW = .70, .68              # how far through the joint the pivot sits, from the outside of the bend
unit = lambda v: v / np.linalg.norm(v)


def rot(axis, deg):
    a = {'X': (1, 0, 0), 'Y': (0, 1, 0), 'Z': (0, 0, 1)}.get(axis, axis) if isinstance(axis, str) else axis
    x, y, z = unit(np.asarray(a, float))
    K = np.array([[0, -z, y], [z, 0, -x], [-y, x, 0]])
    t = np.radians(deg)
    return np.eye(3) + np.sin(t) * K + (1 - np.cos(t)) * K @ K


def twist_angle(R, axis):                # the part of R that is a turn about axis, in radians
    q = np.array([R[2, 1] - R[1, 2], R[0, 2] - R[2, 0], R[1, 0] - R[0, 1]])
    w = 1 + np.trace(R)
    if w < 1e-6:
        return 0.
    return 2 * np.arctan2(q @ axis, w)


def smooth01(t, a, b):
    t = np.clip((t - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


class Rig:
    def __init__(s, path, body):
        z = np.load(path, allow_pickle=False)
        s.V, s.Q = body['V'], body['Q']
        s.bones, s.parent = [str(b) for b in z['bones']], dict(zip(map(str, z['bones']), map(str, z['parents'])))
        s.H, s.T = dict(zip(s.bones, z['head'])), dict(zip(s.bones, z['tail']))
        s.W0 = z['W'].astype(float)
        s.drive = {}
        s.push = {}                      # helper bone -> how far it is pushed out when the joint is fully bent

    def axis(s, b):
        return unit(s.T[b] - s.H[b])

    def add(s, name, parent, head, tail, W):
        s.bones.append(name)
        s.parent[name], s.H[name], s.T[name] = parent, head, tail
        s.W0 = np.c_[s.W0, W]

    def col(s, b):
        return s.bones.index(b)

    def add_twists(s):
        for S in ('Left', 'Right'):
            u, l, h = S + 'UpperArm', S + 'LowerArm', S + 'Hand'
            for b, marks in ((u, ((0., 'Twist1'), (.5, 'Twist2'))), (l, ((.5, 'Twist1'), (1., 'Twist2')))):
                a, b1 = s.H[b], s.T[b]
                t = (s.V - a) @ (b1 - a) / ((b1 - a) @ (b1 - a))
                w = s.W0[:, s.col(b)].copy()
                if b == u:               # shoulder end keeps the swing but none of the turn; elbow end has all of it
                    k1 = 1 - smooth01(t, .12, .50)
                    k2 = smooth01(t, .12, .50) * (1 - smooth01(t, .50, .88))
                else:                    # elbow end has none of the hand's turn; wrist end has all of it
                    k1 = smooth01(t, .15, .55) * (1 - smooth01(t, .55, .95))
                    k2 = smooth01(t, .55, .95)
                s.W0[:, s.col(b)] = w * (1 - k1 - k2)
                for (f, n), k in zip(marks, (k1, k2)):
                    p = a + f * (b1 - a) * .98
                    s.add(b + n, s.parent[b] if b == u else b, a if b == u else p, b1 if b == u else b1 + (b1 - a) * .05, w * k)
                    s.drive[b + n] = (b, f) if b == u else (h, f)

    def even_weights(s, rounds, where):
        """Average each vertex's weights with its neighbours' where `where` is above 0: no sudden jumps, so no tears."""
        s.W0 = s.W0 / s.W0.sum(1, keepdims=True)
        a = np.r_[s.Q.ravel(), np.roll(s.Q, -1, 1).ravel()]
        b = np.r_[np.roll(s.Q, -1, 1).ravel(), s.Q.ravel()]
        e = where[a] > 0
        a, b = a[e], b[e]
        o = np.argsort(a, kind='stable')
        a, b = a[o], b[o]
        v, start, n = np.unique(a, return_index=True, return_counts=True)
        near = np.union1d(v, b)                                     # only the vertices and bones involved, so it is quick
        cols = np.flatnonzero(s.W0[near].sum(0))
        W = s.W0[np.ix_(near, cols)]
        iv, ib, k = np.searchsorted(near, v), np.searchsorted(near, b), where[v][:, None] * .6
        for _ in range(rounds):
            W[iv] += (np.add.reduceat(W[ib], start, 0) / n[:, None] - W[iv]) * k
        s.W0[np.ix_(near, cols)] = W

    def move_pivots(s):
        """Slide knees toward the back and elbows toward the front, where real ones fold: the fold then stays shallow."""
        for S in ('Left', 'Right'):
            for up, lo, d, f in (('UpperLeg', 'LowerLeg', (0, 1, 0), KNEE), ('UpperArm', 'LowerArm', (0, -1, 0), ELBOW)):
                u, l = S + up, S + lo
                ax, c = s.axis(l), s.H[l]
                d = np.asarray(d, float)
                d = unit(d - (d @ ax) * ax)
                m = (np.minimum(s.W0[:, s.col(u)], s.W0[:, s.col(l)]) > .02) & (abs((s.V - c) @ ax) < .015)
                r = (s.V[m] - c) @ d
                move = r.min() + f * np.ptp(r)
                if S == 'Left':
                    print(f'{l}: pivot {-r.min() / np.ptp(r):.2f} -> {f} of the depth, {move * 1000:+.0f} mm')
                s.H[l] = c + d * move
                s.T[u] = s.H[l]

    def add_halves(s):
        """A helper at each big joint that makes half the turn, so skin there goes round the bend instead of cutting across."""
        for S in ('Left', 'Right'):
            for j in ('UpperArm', 'LowerArm', 'UpperLeg', 'LowerLeg'):
                b = S + j
                p = s.parent[b]
                wa, wb = s.W0[:, s.col(p)], s.W0[:, s.col(b)]
                k = np.minimum(wa, wb)
                s.W0[:, s.col(p)], s.W0[:, s.col(b)] = wa - k, wb - k
                s.add(b + 'Half', p, s.H[b], s.H[b] + s.axis(b) * .05, 2 * k)
                s.drive[b + 'Half'] = (b, 'half')

    def add_tips(s):
        """The bony point of elbow and kneecap: turns half way like the half helper, and is pushed out as the joint bends."""
        for S in ('Left', 'Right'):
            for j, out, push, size in (('LowerArm', (0, 1, 0), TIP_ARM, .024), ('LowerLeg', (0, -1, 0), TIP_LEG, .034)):
                b, half = S + j, S + j + 'Half'
                ax, c = s.axis(b), s.H[b]
                d = np.asarray(out, float)
                d = unit(d - (d @ ax) * ax)
                r = s.V - c
                m = (s.W0[:, s.col(half)] > .2) & (np.linalg.norm(r - (r @ ax)[:, None] * ax, axis=1) < .12) & (abs(r @ ax) < .01)
                tip = c + d * (r[m] @ d).max()
                g = np.exp(-(np.linalg.norm(s.V - tip, axis=1) / size) ** 2)
                w = s.W0[:, s.col(half)] * g
                s.W0[:, s.col(half)] -= w
                s.add(b + 'Tip', s.parent[b], c, c + ax * .05, w)
                s.drive[b + 'Tip'] = (b, 'half')
                s.push[b + 'Tip'] = d * push

    def finish(s, n=4):
        W = np.maximum(s.W0, 0)
        W = W / W.sum(1, keepdims=True)
        W[np.argsort(np.argsort(-W, 1), 1) >= n] = 0
        s.W = W / W.sum(1, keepdims=True)

    def solve(s, pose, shift=(0, 0, 0)):
        """pose: bone -> rotation matrix in the rest pose's world axes, relative to its parent. Returns bone -> (R, t)."""
        G = {}
        for b in s.bones:
            R = pose.get(b, np.eye(3))
            if b in s.drive:
                src, f = s.drive[b]
                Rs, ax = pose.get(src, np.eye(3)), s.axis(b)
                if f == 'half':          # half of the joint's bend, none of its own twist
                    Rw = Rs @ rot(s.axis(src), -np.degrees(twist_angle(Rs, s.axis(src))))
                    v = np.array([Rw[2, 1] - Rw[1, 2], Rw[0, 2] - Rw[2, 0], Rw[1, 0] - Rw[0, 1]])
                    a = np.degrees(np.arctan2(np.linalg.norm(v), np.trace(Rw) - 1))
                    R = rot(v, a / 2) if a > 1e-3 else np.eye(3)
                    Rp, tp = G[s.parent[b]]
                    out = s.push.get(b, np.zeros(3)) * np.sin(np.radians(min(a, 150)) / 2)   # 0 straight, full when folded
                    G[b] = (Rp @ R, Rp @ (s.H[b] + R @ (out - s.H[b])) + tp)
                    continue
                tw = np.degrees(twist_angle(Rs, ax))
                # upper arm: the full swing, then part of the turn; forearm: only part of the hand's turn
                R = Rs @ rot(ax, -tw * (1 - f)) if 'UpperArm' in b else rot(ax, tw * f)
            p = s.parent[b]
            if not p:
                G[b] = (R, s.H[b] - R @ s.H[b] + np.asarray(shift, float))
            else:
                Rp, tp = G[p]
                G[b] = (Rp @ R, Rp @ (s.H[b] - R @ s.H[b]) + tp)
        return G

    def skin(s, G, V=None):
        V = s.V if V is None else V
        out = np.zeros_like(V)
        for k, b in enumerate(s.bones):
            m = s.W[:, k] > 0
            out[m] += s.W[m, k, None] * (V[m] @ G[b][0].T + G[b][1])
        return out
