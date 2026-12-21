"""cards.py -- shared pieces for parts laid ON the skin (harpy_arms.py, harpy_thighs.py, harpy_wings.py) and for part UVs.
  roots(...)        scattered points on a masked patch of the base skin, about `gap` apart, with their surface normals
  surface_W(...)    the base's own skin weights at any points, read from the closest point of the base surface
  feather(...)      one feather card: a thin strip with a raised shaft, its UVs pointing into one cell of the feather sheet
  atlas_cell(...)   where each feather kind lives on the feather sheet (tile 11), shared with paint_parts.py
  box_uv(...)       non-overlapping UVs for a part's own skin: faces grouped by facing, flattened, packed into one tile
  write(...)        save a ringless part file the assembler reads"""
import _quiet
import numpy as np
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components
from scipy.spatial import cKDTree
from assemble import closest_on_surface

unit = lambda v: v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-12)
FEATHER_TILE = 11
# the feather sheet: left half = 4 long flight feathers (each 1/8 wide, full height); right half = 4 x 4 short feathers
KINDS = {'flight': [(k / 8, 0, 1 / 8, 1) for k in range(4)],
         'covert': [(.5 + k / 8, .5 + .25 * j, 1 / 8, .25) for j in range(2) for k in range(4)],
         'body': [(.5 + k / 8, .25 * j, 1 / 8, .25) for j in range(2) for k in range(4)]}


def quad_normals(V, Q):
    return unit(np.cross(V[Q[:, 2]] - V[Q[:, 0]], V[Q[:, 3]] - V[Q[:, 1]]))


def roots(base, mask_q, gap, seed):
    """Points on the base quads where mask_q is True, area-even, thinned so no two are closer than `gap`."""
    rng = np.random.default_rng(seed)
    V, Q = base.V, base.Q[mask_q]
    a = np.linalg.norm(np.cross(V[Q[:, 2]] - V[Q[:, 0]], V[Q[:, 3]] - V[Q[:, 1]]), axis=1) / 2
    n = int(a.sum() / (gap * gap) * 4) + 10
    f = rng.choice(len(Q), n, p=a / a.sum())
    u, v = rng.random(n), rng.random(n)
    A, B, C, D = (V[Q[f, k]] for k in range(4))
    P = (A * ((1 - u) * (1 - v))[:, None] + B * (u * (1 - v))[:, None] + C * (u * v)[:, None] + D * ((1 - u) * v)[:, None])
    N = quad_normals(V, Q)[f]
    keep, tree_pts = [], []
    taken = np.zeros(n, bool)
    tree = cKDTree(P)
    for i in rng.permutation(n):                           # greedy dart throwing: keep a point, block its neighbours
        if taken[i]:
            continue
        keep.append(i)
        taken[tree.query_ball_point(P[i], gap)] = True
    keep = np.array(keep)
    return P[keep], N[keep]


def surface_W(base, P):
    """Base skin weights (n, len(base.bones)) at points P, from the closest point of the base surface."""
    tri, bar, _ = closest_on_surface(base.V, base.Q, P)
    return np.einsum('nk,nkb->nb', bar, base.W[tri])


def feather(root, d, n, length, width, cell, rows=5, lift=.25, cup=.12, curl=.0):
    """One card from `root` along tangent `d`, leaning `lift` (radians-ish) off the surface with normal `n`.
    Three columns: left edge, raised shaft, right edge.  Returns V (rows+1)*3, Q rows*2 (local numbering), uv per quad corner."""
    d = unit(d - (d @ n) * n)
    side = unit(np.cross(n, d))
    V = []
    for i in range(rows + 1):
        t = i / rows
        c = root + length * (d * t + n * (np.sin(lift) * t - .5 * (lift + curl) * t * t))
        w = width * (.45 + .55 * np.sin(np.pi * min(t * 1.15 + .12, 1)))
        for s in (-1, 0, 1):
            V.append(c + side * s * w / 2 + n * (cup * width * (1 - abs(s)) * .5 + .002 * (1 - abs(s))))
    V = np.array(V)
    Q, UV = [], []
    x0, y0, cw, ch = cell
    for i in range(rows):
        for j in range(2):
            a = i * 3 + j
            Q.append((a, a + 1, a + 4, a + 3))
            corner = [(j, i), (j + 1, i), (j + 1, i + 1), (j, i + 1)]
            UV.append([(FEATHER_TILE + x0 + cw * cj / 2, y0 + ch * ci / rows) for cj, ci in corner])
    return V, np.array(Q), np.array(UV)


class Builder:
    """Collects cards (or any pieces) with their weights, then writes one ringless part file."""
    def __init__(s, base):
        s.base, s.V, s.Q, s.UV, s.W, s.claw, s.n = base, [], [], [], [], [], len(base.V)
        s.bones = list(base.bones)
        s.add = []

    def col(s, b):
        if b not in s.bones:
            s.bones.append(b)
        return s.bones.index(b)

    def piece(s, V, Q, UV, W, claw=False):
        """W: one weight row (n_bones,) for the whole piece, or one row per vertex."""
        o = s.n + sum(len(v) for v in s.V)
        s.V.append(V); s.Q.append(Q + o); s.UV.append(UV)
        W = np.atleast_2d(W)
        s.W.append(np.repeat(W, len(V), 0) if len(W) == 1 else W)
        s.claw.append(np.full(len(Q), claw))

    def write(s, path):
        nb = len(s.bones)
        W = np.zeros((sum(len(v) for v in s.V), nb))
        o = 0
        for w in s.W:
            W[o:o + len(w), :w.shape[1]] = w
            o += len(w)
        keep = W.sum(0) > 0
        W = W[:, keep]
        names = [b for b, k in zip(s.bones, keep) if k]
        extra = {}
        if s.add:
            extra = dict(add_name=[a[0] for a in s.add], add_parent=[a[1] for a in s.add],
                         add_head=[a[2] for a in s.add], add_tail=[a[3] for a in s.add])
        np.savez(path, base_n=s.n, V=np.concatenate(s.V), Q=np.concatenate(s.Q), W=W / W.sum(1, keepdims=True), W_bones=names,
                 uv=np.concatenate(s.UV).astype(np.float32), claw=np.concatenate(s.claw), **extra)
        print(f'[cards] {path}: vertices {o}, quads {sum(len(q) for q in s.Q)}, bones used {len(names)}, new bones {len(s.add)}')


def box_uv(V, Q, tile, S=2048, pad=6, fill=.62):
    """UVs for skin with no UVs of its own: faces grouped by which of the 6 axis directions they face, each connected group
    flattened onto that axis plane (never mirrored) and shelf-packed into tile `tile`.  Returns uv per quad corner (n,4,2)
    and the texel size in metres."""
    N = quad_normals(V, Q)
    ax = np.abs(N).argmax(1)
    lab = ax * 2 + (N[np.arange(len(N)), ax] < 0)
    # faces sharing an edge and facing the same way are one chart
    e = np.stack([Q, np.roll(Q, -1, 1)], -1).reshape(-1, 2)
    e.sort(1)
    f = np.repeat(np.arange(len(Q)), 4)
    key = e[:, 0].astype(np.int64) * (len(V) + 1) + e[:, 1]
    o = np.argsort(key, kind='stable')
    k, fo = key[o], f[o]
    same = (k[1:] == k[:-1]) & (lab[fo[1:]] == lab[fo[:-1]])
    a, b = fo[:-1][same], fo[1:][same]
    n, chart = connected_components(coo_matrix((np.ones(len(a)), (a, b)), shape=(len(Q),) * 2), directed=False)
    # flatten: axis plane coordinates, oriented so each chart reads like the surface from outside
    plane = {0: (1, 2), 1: (0, 2), 2: (0, 1)}
    flip = {0: (False, True), 1: (True, False), 2: (False, True), 3: (False, False), 4: (False, True), 5: (False, False)}
    xy = np.zeros(Q.shape + (2,))
    for l in range(6):
        m = lab == l
        p = V[Q[m]][..., list(plane[l // 2])]
        if flip[l][0]:
            p[..., 0] *= -1
        if l in (1, 2, 5):
            p[..., 0] *= -1
        xy[m] = p
    lo = np.full((n, 2), np.inf); hi = np.full((n, 2), -np.inf)
    np.minimum.at(lo, chart, xy.min(1)); np.maximum.at(hi, chart, xy.max(1))
    size = hi - lo
    area = (size[:, 0] * size[:, 1]).sum()
    scale = np.sqrt(fill * S * S / area)
    while True:                                           # shelf packing, tallest first; shrink until it fits
        px = np.ceil(size * scale) + pad
        order = np.argsort(-px[:, 1])
        at = np.zeros((n, 2)); x = y = row = 0
        for c in order:
            if x + px[c, 0] > S:
                x, y, row = 0, y + row, 0
            at[c] = (x, y); x += px[c, 0]; row = max(row, px[c, 1])
        if y + row <= S:
            break
        scale *= .96
    uvp = (xy - lo[chart][:, None]) * scale + at[chart][:, None] + pad / 2
    uv = np.stack([tile + uvp[..., 0] / S, 1 - uvp[..., 1] / S], -1)
    print(f'[box_uv] tile {tile}: {n} charts, {1000 / scale:.3f} mm per texel at {S}')
    return uv, 1 / scale
