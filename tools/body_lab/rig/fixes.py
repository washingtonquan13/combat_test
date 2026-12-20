"""fixes.py -- correction shapes for shoulders and hips, as layers on top of the rig (nothing in the body or weights changes).
Each shape belongs to one direction of the upper arm or thigh.  It is worked out, not sculpted: pose the limb there, let the solid
flesh under the skin settle round the bones (flesh.py), and keep the difference, carried back to the rest pose.
In between, shapes mix by how near the limb points to each direction, and the rest pose mixes to exactly nothing."""
import numpy as np
from scipy.sparse import coo_matrix, diags
import poses
from flesh import Flesh
from skin import rot, smooth01, unit
WIDTH = np.radians(42)                   # how far a shape's direction reaches
ARM = {'down': (.14, 0, -1), 'side': (1, 0, 0), 'front': (.12, -1, 0), 'up': (.16, -.05, 1), 'across': (-.45, -1, -.1), 'back': (.35, .8, -.6)}
LEG = {'front60': (60, 5), 'front110': (110, 12), 'back30': (-30, 4), 'out45': (10, 45)}    # thigh raised, thigh out
AREA = {'UpperArm': (.13, .21), 'UpperLeg': (.20, .29)}         # full inside the first distance from the joint, gone by the second
SOFT = {'UpperArm': 10, 'UpperLeg': 36}  # rounds of smoothing that keep tight creases from crumpling
AMOUNT = {'up': .4, 'front110': .85}      # with the arm overhead the settled flesh pinches on top of the shoulder
STEPS = 6                                # the limb is bent this gradually while its flesh settles


def smoother(rig):
    q = rig.Q
    a = np.r_[q.ravel(), np.roll(q, -1, 1).ravel()]
    b = np.r_[np.roll(q, -1, 1).ravel(), q.ravel()]
    A = (coo_matrix((np.ones(len(a)), (a, b)), shape=(len(rig.V),) * 2).tocsr() > 0).astype(float)
    n = np.asarray(A.sum(1)).ravel()
    first = A.indices[A.indptr[:-1]]
    return diags(1 / n) @ A, first


def normals(V, Q):
    n = np.cross(V[Q[:, 2]] - V[Q[:, 0]], V[Q[:, 3]] - V[Q[:, 1]])
    N = np.zeros_like(V)
    for k in range(4):
        np.add.at(N, Q[:, k], n)
    return N / np.linalg.norm(N, axis=1, keepdims=True)


def relax(V, A, rounds):
    for _ in range(rounds):
        V = V + .6 * (A @ V - V)
    return V


def pose_for(rig, S, joint, how, t=1.):
    """The limb a share t of the way from rest."""
    P = {}
    if joint == 'UpperArm':
        a = rig.axis('LeftUpperArm')
        poses.arm(P, rig, S, unit((1 - t) * a + t * unit(np.array(how, float))))
    else:
        poses.leg(P, S, thigh=how[0] * t, out=how[1] * t)
    return P


def phi(a, b):                           # nearness of directions a (n,3) and b (m,3)
    return np.exp(-(np.arccos(np.clip(a @ b.T, -1, 1)) / WIDTH) ** 2)


def add(rig, strength=1.):
    A = smoother(rig)[0]
    N = normals(rig.V, rig.Q)
    rig.fix = []                         # (bone, directions with rest first, inverse table, names, shapes)
    ids = [rig.col(b) for b in rig.bones]
    for joint, table in (('UpperArm', ARM), ('UpperLeg', LEG)):
        for S in ('Left', 'Right'):
            b = S + joint
            near = 1 - smooth01(np.linalg.norm(rig.V - rig.H[b], axis=1), *AREA[joint])
            flesh = Flesh(rig, b, N, AREA[joint][1] + .05)
            dirs, shapes = [rig.axis(b)], []
            for name, how in table.items():
                P = pose_for(rig, S, joint, how)
                G = rig.solve(P)
                X = rig.skin(G)
                want = X.copy()
                want[flesh.v], left = flesh.settle([rig.solve(pose_for(rig, S, joint, how, (k + 1) / STEPS)) for k in range(STEPS)])
                M = np.einsum('nk,kij->nij', rig.W, np.array([G[n][0] for n in rig.bones]))
                D = np.zeros_like(X)
                m = near > 0
                # least squares with a little damping: where bones disagree the plain inverse would blow up
                Mt = M[m].transpose(0, 2, 1)
                D[m] = np.linalg.solve(Mt @ M[m] + .02 * np.eye(3), np.einsum('nij,nj->ni', Mt, (want - X)[m] * strength * AMOUNT.get(name, 1))[..., None])[..., 0]
                shapes.append(relax(D, A, SOFT[joint]) * near[:, None])
                dirs.append(P[b] @ rig.axis(b))
            dirs = np.array(dirs)
            rig.fix.append((b, dirs, np.linalg.inv(phi(dirs, dirs)), [f'{b}_{n}' for n in table], np.array(shapes)))


def amounts(fix, R, axis):
    b, dirs, inv, names, _ = fix
    return np.clip((phi((R @ axis)[None], dirs) @ inv)[0, 1:], 0, 1.1)


def pose(rig, P):
    V = rig.V
    for f in rig.fix:
        if f[0] in P:
            V = V + np.tensordot(amounts(f, P[f[0]], rig.axis(f[0])), f[4], 1)
    return rig.skin(rig.solve(P), V)
