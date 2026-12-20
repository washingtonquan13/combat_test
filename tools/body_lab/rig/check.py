"""check.py BODY -- numbers for each test pose, with and without the correction shapes: crumpled faces, sharpest folds, volume."""
import sys
import numpy as np
import fixes, poses
from build import get
r = get(sys.argv[1])
A, _ = fixes.smoother(r)
Q = r.Q
W = r.W
print(sys.argv[1], 'bones', len(r.bones), 'sum err %.0e' % abs(W.sum(1) - 1).max(), 'max weights', (W > 0).sum(1).max(), 'rest moved %.0e' % abs(r.pose({}) - r.V).max())
L = lambda b: np.linalg.norm(r.V - r.H[b], axis=1)
arm, hip = np.minimum(L('LeftUpperArm'), L('RightUpperArm')) < .2, np.minimum(L('LeftUpperLeg'), L('RightUpperLeg')) < .26
def fn(X):
    n = np.cross(X[Q[:, 2]] - X[Q[:, 0]], X[Q[:, 3]] - X[Q[:, 1]])
    return n / np.linalg.norm(n, axis=1, keepdims=True)
E = {}
for i, q in enumerate(Q):
    for k in range(4):
        E.setdefault((min(q[k], q[k-1]), max(q[k], q[k-1])), []).append(i)
P2 = np.array([v for v in E.values() if len(v) == 2])
def stats(X):
    n = fn(X)
    s = fixes.normals(fixes.relax(X, A, 12), Q)
    bad = (n * s[Q].mean(1)).sum(1) < 0
    ang = np.degrees(np.arccos(np.clip((n[P2[:, 0]] * n[P2[:, 1]]).sum(1), -1, 1)))
    o = []
    for m in (arm, hip):
        f = m[Q].all(1)
        a = ang[f[P2].all(1)]
        o.append('%4d crumpled %4d edges>60' % ((bad & f).sum(), (a > 60).sum()))
    v = np.einsum('ij,ij->i', X[Q[:, 0]], np.cross(X[Q[:, 1]], X[Q[:, 2]]) + np.cross(X[Q[:, 2]], X[Q[:, 3]])).sum() / 6
    return ' | '.join(o), v
s0, v0 = stats(r.V)
print('%-8s %-6s shoulders %s   (hips second)' % ('rest', '', s0))
for p in ('down', 'tpose', 'up', 'forward', 'squat', 'lunge', 'windup', 'strike'):
    P = poses.make(r, p)
    for t, X in (('before', r.skin(r.solve(P))), ('after', r.pose(P))):
        s, v = stats(X)
        print('%-8s %-6s           %s   volume %+.1f%%' % (p, t, s, (v / v0 - 1) * 100))
