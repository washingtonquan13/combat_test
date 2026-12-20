"""make_humans.py SRC OUT -- our two base humans, adult male and adult female, from the bare Vitruvian (CC0) skin.
Mesh only, neutral, soles on z = 0, same vertices and faces in both.  Writes OUT/male.npz and OUT/female.npz (V, Q, F).
Run with python -X utf8 -I."""
import sys
import numpy as np
from scipy.sparse import coo_matrix, diags, identity
from scipy.sparse.csgraph import connected_components
from scipy.sparse.linalg import splu

SRC, OUT = sys.argv[1:3]
SKIN, MARKED = 4, 5                      # the source's own material slots; MARKED = chest and hip patches it calls private
a = np.load(SRC + '/faces_mat.npz', allow_pickle=False)
F, mi = a['F'], a['mi']
base = np.load(SRC + '/Default.npy', allow_pickle=False)
n = len(base)


def morph(name):
    z = np.load(f'{SRC}/shapes/{name}.npz', allow_pickle=False)
    d = np.zeros((n, 3))
    d[z['idx']] = z['delta']
    return d


r = np.concatenate([F[:, i] for i in range(4)] + [F[:, (i + 1) % 4] for i in range(4)])
c = np.concatenate([F[:, (i + 1) % 4] for i in range(4)] + [F[:, i] for i in range(4)])
A = coo_matrix((np.ones(len(r)), (r, c)), (n, n)).tocsr()
A.data[:] = 1
L = (identity(n) - diags(1 / np.asarray(A.sum(1)).ravel()) @ A).tocsr()

# the neutral patches: refilled from their rims with the smoothest surface (bi-Laplace)
marked = np.zeros(n, bool)
marked[np.unique(F[mi == MARKED])] = True
x, y, z = base.T
groin = marked & (z < 1.1) & (abs(x) < .050) & (y < .075) & (z < .925)
chest = np.zeros(n, bool)
e = np.linalg.norm(base[r] - base[c], axis=1)
edge = np.bincount(r, e, n) / np.bincount(r, minlength=n)
for s in (-1, 1):                        # each chest patch is centred where the source packs its vertices tightest
    m = marked & (z > 1.2) & (x * s > 0) & (y < 0)
    tip = base[m][edge[m].argmin()]
    chest |= m & (np.linalg.norm(base - tip, axis=1) < .042)
    print('chest patch', tip.round(3))
front = y < np.interp(z, (1.0, 1.4), (0, -.02))
stripe = (abs(x) < .016) & front & (z > 1.085) & (z < 1.40) & np.isin(np.arange(n), np.unique(F[np.isin(mi, (SKIN, MARKED))]))
hole = groin | chest | stripe
body = np.isin(np.arange(n), np.unique(F[np.isin(mi, (SKIN, MARKED))]))


def dome(W, hole, band, degree):
    """Refill a hole with the plain rounded surface its surroundings lie on: a low-degree height field over the rim's own plane."""
    LC = L[hole]
    P = W.copy()
    P[hole] = splu(LC[:, hole].tocsc()).solve(-(LC[:, ~hole] @ W[~hole]))      # where each vertex sits across the patch
    near = hole.copy()
    for _ in range(14):
        near |= ((A @ near) > 0) & body
    ring = near & ~hole
    rim = ring & ((A @ hole) > 0)
    mid = W[rim].mean(0)
    ring &= np.linalg.norm(W - mid, axis=1) < np.linalg.norm(W[rim] - mid, axis=1).max() + band
    _, _, ax = np.linalg.svd(W[rim] - mid, full_matrices=False)
    terms = [(i, j) for i in range(degree + 1) for j in range(degree + 1 - i)]
    B = lambda p: np.stack([((p - mid) @ ax[0] / .05) ** i * ((p - mid) @ ax[1] / .05) ** j for i, j in terms], 1)
    h = lambda p: (p - mid) @ ax[2]
    fit = np.linalg.lstsq(B(W[ring]), h(W[ring]), rcond=None)[0]
    # carry the rim's misfit smoothly inwards so the patch meets its surroundings
    miss = np.zeros(n)
    miss[~hole] = np.where(rim, h(W) - B(W) @ fit, 0)[~hole]
    miss[hole] = splu(LC[:, hole].tocsc()).solve(-(LC[:, ~hole] @ miss[~hole]))
    P[hole] += np.outer(B(P[hole]) @ fit + miss[hole] - h(P[hole]), ax[2])
    return P


def soften(W):
    near = chest | groin
    for _ in range(3):
        near |= (A @ near) > 0
    for _ in range(25):
        W[near] -= .5 * (L @ W)[near]
    return W


def neutral(V, flat):
    LL = (L @ L).tocsr()[hole]
    lu = splu(LL[:, hole].tocsc())
    W = V.copy()
    W[hole] = lu.solve(-(LL[:, ~hole] @ V[~hole]))
    W = dome(W, groin, .035, 2)
    if not flat:
        for s in (-1, 1):
            W = dome(W, chest & (x * s > 0), .03, 2)
        return soften(W)
    # a flat chest's patches sit on a fold, where that overshoots into a cone: stretch them flat instead, then soften the rim
    LC = L[chest]
    W[chest] = splu(LC[:, chest].tocsc()).solve(-(LC[:, ~chest] @ W[~chest]))
    return soften(W)


_, part = connected_components(A, False)
keep = part == np.bincount(part).argmax()
for s in np.unique(F[mi == 3]):          # keep the eyeballs
    keep[s] = True
idx = np.cumsum(keep) - 1
Q = idx[F[keep[F].all(1)]]

# the two base humans: sums of the source's own shapes, so both keep the same vertices and faces
BODIES = {
    'male': (1.80, {'Gender_Male': 1, 'BodyType_Muscular': .6, 'BodyType_MesoMorph': .6, 'Shoulders_ShoulderWidth': 1,
                    'Shoulders_ShoulderTrapeziusSize': .5, 'Neck_Girth': .8, 'Torso_RibWidth': .5, 'Waist_Hips_Width': -.45,
                    'Arms_BicepSize': .6, 'Arms_TricepSize': .5, 'Arms_Forearm_Girth': .5, 'Legs_Quad_Size': .3}),
    'female': (1.68, {'Gender_Female': 1, 'BodyType_Muscular': .15, 'BodyType_MesoMorph': .25}),
}
for name, (height, shapes) in BODIES.items():
    shaped = base + sum(w * morph(k) for k, w in shapes.items())
    smooth = neutral(shaped, flat=name == 'male')
    V = smooth[keep]
    floor = V[:, 2].min()
    V[:, 2] -= floor
    scale = height / V[:, 2].max()
    V *= scale
    # the same body as separate layers over the untouched source, for make_blend.py
    np.savez(f'{OUT}/{name}_layers.npz', names=list(shapes), weights=list(shapes.values()), smoothing=smooth - shaped,
             floor=floor, scale=scale, keep=keep)
    np.savez(f'{OUT}/{name}.npz', V=V, Q=Q, F=Q)
    print(name, V.shape, Q.shape, 'height', height, 'span', np.ptp(V[:, 0]).round(3))
