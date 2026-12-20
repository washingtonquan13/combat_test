"""lids.py BODY -- what sits between the skin and the eyeball, plus one small shape layer. Nothing in the base is changed.
Writes {body}_lids.npz:  fill   offsets for the body: eases the tucked-in slope under each eye
                         per side: rim (wet lid edge with the flesh in the inner corner) and cover (clear, follows the eyeball)
The outer edge of the rim is a blend of two lid vertices (a, b, t), so it can follow the lids when they move."""
import sys
import numpy as np, scipy.sparse as sp
from scipy.sparse.linalg import spsolve
OUT = '../../../reports/body_lab/skin'
body = sys.argv[1]
z = np.load(f'{OUT}/{body}_mesh.npz'); V, Q = z['V'].astype(float), z['Q']
T = np.floor(z['UV'].mean(1)[:, 0]).astype(int)
unit = lambda a: a / np.maximum(np.linalg.norm(a, axis=-1, keepdims=True), 1e-12)
step = lambda x, a, b: (lambda t: t * t * (3 - 2 * t))(np.clip((x - a) / (b - a), 0, 1))
N, K = 112, 9                                                    # points round the eye, steps across the lid edge
out = {}


def loop(faces):
    """The open edge of a patch, in order."""
    e = np.stack([faces, np.roll(faces, -1, 1)], 2).reshape(-1, 2)
    k, i, n = np.unique(np.sort(e, 1), axis=0, return_index=True, return_counts=True)
    nxt = dict(e[i[n == 1]].tolist()); a = [next(iter(nxt))]
    while nxt[a[-1]] != a[0]: a.append(nxt[a[-1]])
    return np.array(a)


H = Q[T == 0]; n = len(V)
e = np.stack([H, np.roll(H, -1, 1)], 2).reshape(-1, 2)
A = sp.coo_matrix((np.ones(len(e)), (e[:, 0], e[:, 1])), (n, n)).tocsr(); A = ((A + A.T) > 0).astype(float)
L = sp.eye(n) - sp.diags(1 / np.maximum(np.asarray(A.sum(1)).ravel(), 1)) @ A
M = (L.T @ L).tocsr()
fill, on_head = np.zeros_like(V), np.zeros(n, bool); on_head[np.unique(H)] = True

for side, sg in (('left', 1), ('right', -1)):
    half = V[Q].mean(1)[:, 0] * sg > 0
    ball = np.unique(Q[(T == 4) & half]); mid = (V[ball].min(0) + V[ball].max(0)) / 2; R = np.ptp(V[ball][:, 0]) / 2
    mid[1] = V[ball][:, 1].max() - R                             # the front bulges, so centre on the back half
    d = V[ball] - mid; ang = np.arccos(np.clip(-unit(d)[:, 1], -1, 1)); o = np.argsort(ang)
    bins = np.linspace(0, np.pi, 60); r_of = np.interp(bins, ang[o], np.linalg.norm(d, axis=1)[o])
    surf = lambda D: np.interp(np.arccos(np.clip(-D[:, 1], -1, 1)), bins, r_of)
    ring = loop(Q[(T == 8) & half]); P = V[ring]
    if ((np.roll(P, -1, 0) - P)[:, 0] * (P - P.mean(0))[:, 2]).sum() < 0: ring = ring[::-1]; P = V[ring]
    seg = np.linalg.norm(np.roll(P, -1, 0) - P, axis=1); s = np.r_[0, np.cumsum(seg)]
    q = np.arange(N) / N * s[-1]; a = np.searchsorted(s, q, 'right') - 1; t = (q - s[a]) / seg[a]; b = (a + 1) % len(ring)
    p = P[a] * (1 - t)[:, None] + P[b] * t[:, None]
    # smooth copy of the edge, so the line that meets the eyeball has no corners
    ps = p.copy()
    for _ in range(10): ps = (np.roll(ps, 1, 0) + 2 * ps + np.roll(ps, -1, 0)) / 4
    c = p.mean(0); inner = 1 - step(np.linalg.norm(p - p[(p[:, 0] * sg).argmin()], axis=1), .0012, .0055)     # 1 at the corner by the nose
    away = unit(c - ps); reach = (.00055 + .0032 * inner)[:, None]
    q = ps + away * reach; D = unit(q - mid); q = mid + D * (surf(D) - .00006)[:, None]
    face = unit(p - mid); grid, u = [], np.linspace(0, 1, K)
    for x in u:                                                  # a low rounded ridge, higher in the corner
        g = p * (1 - x) + q * x + face * ((.00010 + .00055 * inner) * np.sin(np.pi * x ** .8))[:, None]
        grid.append(g)
    grid = np.array(grid); i, j = np.meshgrid(np.arange(K - 1), np.arange(N), indexing='ij'); j2 = (j + 1) % N
    F = np.stack([i * N + j, i * N + j2, (i + 1) * N + j2, (i + 1) * N + j], -1).reshape(-1, 4)
    x, w = np.repeat(u, N), np.tile(inner, K)
    col = np.array([.62, .33, .27]) * (1 - x)[:, None] + np.array([.50, .17, .14]) * x[:, None]
    col = col * (1 - .5 * w[:, None]) + np.array([.60, .20, .17]) * .5 * w[:, None]
    # clear cover: rings from the rim to the middle, always a hair above the eyeball
    m = unit(q.mean(0) - mid); rows = np.linspace(0, 1, 22) ** .8; C = []
    for k in rows[:-1]:
        D = unit(unit(q - mid) * (1 - k) + m * k); C.append(mid + D * (surf(D) + .00012)[:, None])
    C = np.concatenate(C + [(mid + m * (surf(m[None]) + .00012))[None]]); k = len(rows) - 1
    i, j = np.meshgrid(np.arange(k - 1), np.arange(N), indexing='ij'); j2 = (j + 1) % N
    G = np.stack([i * N + j, i * N + j2, (i + 1) * N + j2, (i + 1) * N + j], -1).reshape(-1, 4)
    last = (k - 1) * N; jj = np.arange(N); G = np.concatenate([G, np.stack([last + jj, last + (jj + 1) % N, np.full(N, k * N), np.full(N, k * N)], 1)])
    gap = q[None] - C[:, None]; far = np.linalg.norm(gap, axis=2)
    soft = lambda size, wt: (np.exp(-(far / size) ** 2) * wt).max(1)
    above = np.clip((q - q.mean(0))[:, 2] / np.ptp(q[:, 2]) * 2.4, 0, 1)
    dark = np.clip(.42 * soft(.0030, above) + .34 * soft(.0011, 1 - .3 * above), 0, .75)
    tint = 1 - dark[:, None] * np.array([.72, 1., 1.])
    out.update({f'{side}_rim': grid.reshape(-1, 3), f'{side}_rim_f': F, f'{side}_rim_c': col, f'{side}_cover': C, f'{side}_cover_f': G, f'{side}_cover_c': tint,
                f'{side}_a': ring[a], f'{side}_b': ring[b], f'{side}_t': t})
    # under the eye the lid bulges and the skin tucks in below it: ease that slope, from just under the lid edge to the cheek
    e0 = V[ring].mean(0); spot = e0 + np.array([sg * .003, 0, -.0115])
    clear = np.linalg.norm(V[:, None] - V[ring][None], axis=2).min(1)
    free = np.where(on_head & (np.hypot((V[:, 0] - spot[0]) / 1.5, V[:, 2] - spot[2]) < .0125) & (clear > .0010) & (V[:, 2] < e0[2] - .004) & (V[:, 1] < -.03))[0]
    fx = np.setdiff1d(np.unique(H), free)
    X = spsolve(M[free][:, free].tocsc(), -(M[free][:, fx] @ V[fx])); dv = X - V[free]
    fill[free, 1] = .75 * dv[:, 1]
    print(body, side, 'under-eye slope eased by %.2f to %.2f mm over %d points; inner corner flesh %d points' % (fill[free, 1].min() * 1e3, fill[free, 1].max() * 1e3, len(free), (inner > .3).sum()))
np.savez(f'{OUT}/{body}_lids.npz', fill=fill, **out)
