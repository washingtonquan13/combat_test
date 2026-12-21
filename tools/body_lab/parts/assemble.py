"""assemble.py -- get(body, parts=[]) -> a rig shaped like rig/build.py's, with demonoid parts laid on the untouched base.
A part file (see harpy_legs.py) removes some base vertices, adds its own skin, bones and cage weights.  A part with no
ring (harpy_arms.py, harpy_wings.py: claws, feather cards, wings) drops nothing and lies on the skin with its own weights.  Here:
  * kept base vertices keep their position, weights and correction shapes exactly (asserted);
  * the 52 humanoid bones keep their names; a part may move a bone's head (Foot, Toes) and append its own bones;
  * new skin within SEAM metres below the ring takes the base's weights from the closest point of the FULL base surface
    (the dropped skin included), easing into the cage weights below that; then a few smoothing rounds on new skin only;
  * correction shapes are carried over through the kept map; new vertices get none (the flesh solve is not re-run).
With no parts it returns exactly build.get(body)."""
import _quiet
import copy
import numpy as np
from scipy.spatial import cKDTree
from _quiet import PARTS
import build
from skin import smooth01
SEAM, EVEN = .12, 4
base_get = build.get                     # held here, so a wrapper may point build.get at us (check_parts.py)


def closest_on_surface(V, Q, P):
    """For points P: the closest point on the quad surface (V, Q) as (triangle corners (n,3), barycentric (n,3))."""
    T = np.r_[Q[:, [0, 1, 2]], Q[:, [0, 2, 3]]]
    tree = cKDTree(V[T].mean(1))
    _, cand = tree.query(P, k=24)
    A, B, C = (V[T[cand][..., k]] for k in range(3))
    p = P[:, None]
    # Ericson's closest point on triangle, vectorised
    ab, ac, ap = B - A, C - A, p - A
    d1, d2 = (ab * ap).sum(-1), (ac * ap).sum(-1)
    bp = p - B; d3, d4 = (ab * bp).sum(-1), (ac * bp).sum(-1)
    cp = p - C; d5, d6 = (ab * cp).sum(-1), (ac * cp).sum(-1)
    va, vb, vc = d3 * d6 - d5 * d4, d5 * d2 - d1 * d6, d1 * d4 - d3 * d2
    den = np.where(np.abs(va + vb + vc) < 1e-30, 1e-30, va + vb + vc)
    v, w = vb / den, vc / den
    bar = np.stack([1 - v - w, v, w], -1)
    cases = [((d1 <= 0) & (d2 <= 0), lambda: np.stack([np.ones_like(d1), 0 * d1, 0 * d1], -1)),
             ((d3 >= 0) & (d4 <= d3), lambda: np.stack([0 * d1, np.ones_like(d1), 0 * d1], -1)),
             ((d6 >= 0) & (d5 <= d6), lambda: np.stack([0 * d1, 0 * d1, np.ones_like(d1)], -1))]
    t = np.clip(d1 / np.where(d1 - d3 == 0, 1e-30, d1 - d3), 0, 1)
    eab = (vc <= 0) & (d1 >= 0) & (d3 <= 0)
    t2 = np.clip(d2 / np.where(d2 - d6 == 0, 1e-30, d2 - d6), 0, 1)
    eac = (vb <= 0) & (d2 >= 0) & (d6 <= 0)
    t3 = np.clip((d4 - d3) / np.where((d4 - d3) + (d5 - d6) == 0, 1e-30, (d4 - d3) + (d5 - d6)), 0, 1)
    ebc = (va <= 0) & ((d4 - d3) >= 0) & ((d5 - d6) >= 0)
    for m, val in ((ebc, np.stack([0 * t3, 1 - t3, t3], -1)), (eac, np.stack([1 - t2, 0 * t2, t2], -1)),
                   (eab, np.stack([1 - t, t, 0 * t], -1))):
        bar = np.where(m[..., None], val, bar)
    for m, f in cases[::-1]:
        bar = np.where(m[..., None], f(), bar)
    X = bar[..., :1] * A + bar[..., 1:2] * B + bar[..., 2:] * C
    best = np.linalg.norm(X - p, axis=-1).argmin(1)
    i = np.arange(len(P))
    return T[cand[i, best]], bar[i, best], np.linalg.norm(X[i, best] - P, axis=1)


def get(body, parts=(), verbose=True):
    base = base_get(body)
    if not parts:
        return base
    r = copy.copy(base)
    r.bones, r.parent, r.H, r.T = list(base.bones), dict(base.parent), dict(base.H), dict(base.T)
    r.drive, r.push = dict(base.drive), dict(base.push)
    n0 = len(base.V)
    drop = np.zeros(n0, bool)
    zs = [np.load(f'{PARTS}/{body}_{p}.npz', allow_pickle=False) for p in parts]
    for z in zs:
        assert int(z['base_n']) == n0, 'part was made for a different base'
        if 'drop' in z.files:
            drop[z['drop']] = True
    keep = np.nonzero(~drop)[0]
    num = np.full(n0, -1)
    num[keep] = np.arange(len(keep))
    Vs, Qs, Ws, UV, CLAW, rings, moved = [base.V[keep]], [num[base.Q[(~drop)[base.Q].all(1)]]], [], [], [], [], set()
    off = len(keep)
    for p, z in zip(parts, zs):
        for name, parent, h, t in (zip(z['add_name'], z['add_parent'], z['add_head'], z['add_tail']) if 'add_name' in z.files else ()):
            assert str(name) not in r.H
            r.bones.append(str(name)); r.parent[str(name)] = str(parent); r.H[str(name)], r.T[str(name)] = h, t
        for name, h, t in (zip(z['move_name'], z['move_head'], z['move_tail']) if 'move_name' in z.files else ()):
            name = str(name)
            d = base.T[name] - base.H[name]
            r.H[name] = h
            r.T[name] = t if not np.isnan(t).any() else h + d     # no tail given: keep the human direction and length
            moved.add(name)
        nv = len(z['V'])
        q = z['Q']
        assert (q[q < n0] >= 0).all() and not drop[q[q < n0]].any(), 'a part quad uses a dropped base vertex'
        Qs.append(np.where(q < n0, num[np.minimum(q, n0 - 1)], q - n0 + off))
        Vs.append(z['V'])
        Ws.append((off, z['W'], [str(b) for b in z['W_bones']]))
        UV.append(z['uv']); CLAW.append(z['claw'])
        for S in ('Left', 'Right') if 'ring_Left' in z.files else ():      # a part laid ON the skin (claws, feathers) has no ring
            rings.append((num[z['ring_' + S]], off, nv))
        off += nv
    r.V, r.Q = np.concatenate(Vs), np.concatenate(Qs)
    r.part_uv, r.part_claw = np.concatenate(UV), np.concatenate(CLAW)
    r.part_quads = np.arange(len(r.Q)) >= len(Qs[0])
    r.keep, r.n_keep, r.rings = keep, len(keep), rings
    nb = len(r.bones)
    W = np.zeros((len(r.V), nb))
    W[:len(keep), :len(base.bones)] = base.W[keep]
    # new skin: base weights from the closest point of the whole base surface near the ring, cage weights below
    for o, Wc, names in Ws:
        cols = [r.bones.index(b) for b in names]
        n = len(Wc)
        P = r.V[o:o + n]
        cage = np.zeros((n, nb))
        cage[:, cols] = Wc
        if not any(ro == o for _, ro, _ in rings):           # no ring: the part's own weights, as given
            W[o:o + n] = cage
            continue
        ringz = np.mean([r.V[rg, 2].mean() for rg, ro, _ in rings if ro == o])
        depth = ringz - P[:, 2]
        t = 1 - smooth01(depth, 0, SEAM)                     # 1 at the ring, 0 from SEAM below it
        near = t > 0
        tri, bar, dist = closest_on_surface(base.V, base.Q, P[near])
        Wb = np.zeros((near.sum(), nb))
        Wb[:, :len(base.bones)] = np.einsum('nk,nkb->nb', bar, base.W[tri])
        cage[near] = Wb * t[near, None] + cage[near] * (1 - t[near, None])
        W[o:o + n] = cage
        if verbose:
            print(f'[assemble] seam: {near.sum()} new vertices within {SEAM * 100:.0f} cm of the ring take base weights '
                  f'(closest surface {dist.max() * 1000:.1f} mm at most)')
    r.W0 = W
    new = np.arange(len(r.V)) >= len(keep)
    r.even_weights(EVEN, new.astype(float))
    r.finish()
    r.W[:len(keep)] = 0
    r.W[:len(keep), :len(base.bones)] = base.W[keep]         # exactly as before, not renormalised
    assert (r.W[:len(keep), :len(base.bones)] == base.W[keep]).all()
    bad = [b for b in moved if (r.W[:len(keep), r.bones.index(b)] > 0).any()]
    assert not bad, f'kept vertices carry weight on moved bones {bad}'
    assert np.allclose(r.W.sum(1), 1) and (r.W > 0).sum(1).max() <= 4
    r.moved = sorted(moved)
    if hasattr(base, 'fix'):
        r.fix = [(b, d, inv, nm, np.concatenate([sh[:, keep], np.zeros((len(sh), len(r.V) - len(keep), 3))], 1))
                 for b, d, inv, nm, sh in base.fix]
        import fixes
        r.pose = lambda P: fixes.pose(r, P)
    else:
        r.pose = lambda P: r.skin(r.solve(P))
    if verbose:
        print(f'[assemble] {body} + {list(parts)}: vertices {len(r.V)} (kept {len(keep)}), quads {len(r.Q)}, bones {nb}, '
              f'moved {r.moved}, kept vertices moved {abs(r.V[:len(keep)] - base.V[keep]).max()}')
    return r
