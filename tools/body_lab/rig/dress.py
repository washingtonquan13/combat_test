"""dress.py -- plain fitted shorts and top for test renders.  A separate shell over the posed skin; the body itself is not touched."""
import numpy as np
import fixes


def cover(rig):
    """Signed field on the rest pose: above 0 is covered."""
    V, H = rig.V, rig.H
    arm = np.zeros(len(V))
    for i, b in enumerate(rig.bones):
        if any(k in b for k in ('UpperArm', 'LowerArm', 'Hand', 'Thumb', 'Index', 'Middle', 'Ring', 'Little')):
            arm += rig.W[:, i]
    hip, knee, sh, neck = H['LeftUpperLeg'], H['LeftLowerLeg'], H['LeftUpperArm'], H['Neck']
    x, z = np.abs(V[:, 0]), V[:, 2]
    body = (.5 - arm) * .12                             # stops where the arm takes over
    shorts = np.minimum.reduce([hip[2] + .10 - z, z - (hip[2] + .74 * (knee[2] - hip[2])), np.where(arm > .02, -.05, .05)])
    line = sh[2] - .02 + .045 * fixes.smooth01(x, .05, .11) - np.where(V[:, 1] < sh[1], .035 * (1 - fixes.smooth01(x, .04, .10)), 0)
    top = np.minimum.reduce([line - z, z - (hip[2] + .16), body])
    return np.maximum(shorts, top)


def cut(rig, f=None):
    """Faces clipped exactly at the edge of the cover -> corner points as (a, b, t) on skin edges, and triangles."""
    f, pts, tris, seen = cover(rig) if f is None else f, [], [], {}

    def pt(a, b, t):
        k = (a, b, round(float(t), 6))
        if k not in seen:
            seen[k] = len(pts)
            pts.append((a, b, t))
        return seen[k]
    for q in rig.Q[(f[rig.Q] > 0).any(1)]:
        poly = []
        for a, b in zip(q, np.roll(q, -1)):
            if f[a] > 0:
                poly.append(pt(a, a, 0))
            if (f[a] > 0) != (f[b] > 0):
                lo, hi = min(a, b), max(a, b)
                poly.append(pt(lo, hi, f[lo] / (f[lo] - f[hi])))
        tris += [(poly[0], poly[i], poly[i + 1]) for i in range(1, len(poly) - 1)]
    p = np.array(pts)
    return p[:, 0].astype(int), p[:, 1].astype(int), p[:, 2:], np.array(tris)


def skin_cut(rig):                       # skin clipped 4 mm under the hem, so none of it lies deeper under the cloth
    return cut(rig, .004 - cover(rig))


def bare(rig):                           # the same by whole faces, for quick test pictures
    return rig.Q[~(cover(rig)[rig.Q] > .003).all(1)]


def loosen(rig, values, A, rounds=120):
    """Evens out anything stored per point under the cloth, only near the crease between the legs. Stops it folding inside out
    there; the skin under the cloth is not drawn, so it need not clear every bump."""
    V, f = rig.V, cover(rig)
    mid = (np.abs(V[:, 0]) < .01) & (f > .008) & (V[:, 2] < rig.H['LeftUpperLeg'][2])
    far = np.hypot(V[:, 0], V[:, 2] - V[mid, 2].min() - .02)     # from the crease line, which runs front to back
    k = (fixes.smooth01(f, .03, .07) * (1 - fixes.smooth01(far, .045, .11)))[:, None]
    return values + (fixes.relax(values, A, rounds) - values) * k


def shell(rig, X, A, where, thick=.006):
    S = fixes.relax(X, A, 30)
    N = fixes.normals(S, rig.Q)
    need = ((X - S) * N).sum(1)
    out = np.maximum(need, 0)
    e = np.concatenate([rig.Q[:, [0, 1]], rig.Q[:, [1, 2]], rig.Q[:, [2, 3]], rig.Q[:, [3, 0]]])
    for _ in range(5):                                           # cloth bridges over small bumps instead of following them
        grown = out.copy()
        np.maximum.at(grown, e[:, 0], out[e[:, 1]])
        np.maximum.at(grown, e[:, 1], out[e[:, 0]])
        out = grown
    out = fixes.relax(out[:, None], A, 25)
    Y = S + N * (np.maximum(out, need[:, None]) + thick)         # never dips under the skin
    Y = loosen(rig, Y, A)
    a, b, t, _ = where
    return Y[a] * (1 - t) + Y[b] * t
