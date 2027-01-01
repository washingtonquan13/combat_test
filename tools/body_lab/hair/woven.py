"""Three-strand braids for picture_cards.py: where the weave of each braid stands, and a tube of few triangles that follows it.
  python -I woven.py BRAIDS.py LINES.npz OUT.npz      reads the weave off the groom's own script: for each braid its middle p, which way its flat side
looks n, half its width R and the weave's turn ph, a place every mm (head4.glb's axes), and fl, which hand it is braided with.
The weave repeats every third of a turn, with the strands changing places: one lobe on each side. So one lobe is made once and laid along every braid."""
import sys, numpy as np
from scipy.spatial import Delaunay, cKDTree
from scipy.ndimage import map_coordinates
LOBE = 2 * np.pi / 3; A, B, RW, RT, PER = .48, .22, .52, .48, 3.6                     # as in the groom; in half widths
nz = lambda a: a / np.maximum(np.linalg.norm(a, axis=-1, keepdims=True), 1e-9)


def outline(rows=60, cols=120):
    "how far out the braid reaches, in half widths: along one lobe, round it (from its flat side, -pi..pi)"
    f, th = [x.ravel() for x in np.meshgrid(np.arange(1500) / 1500 * 2 * np.pi, np.arange(500) / 500 * 2 * np.pi)]; curve = lambda f: np.stack([A * np.sin(f), B * np.sin(2 * f), f * PER / 2 / np.pi], -1)
    t = nz(curve(f + 1e-3) - curve(f - 1e-3)); e = nz(np.stack([t[:, 2], 0 * f, -t[:, 0]], -1)); p = curve(f) + e * (RW * np.cos(th))[:, None] + np.cross(t, e) * (RT * np.sin(th))[:, None]
    i = (p[:, 2] / PER * 3 % 1 * rows).astype(int) % rows; j = ((np.arctan2(p[:, 0], p[:, 1]) / 2 / np.pi + .5) * cols).astype(int) % cols; r = np.zeros(rows * cols); np.maximum.at(r, i * cols + j, np.hypot(p[:, 0], p[:, 1])); return r.reshape(rows, cols)


def tile(corners, deeper=1.2, seam=2):
    """one lobe of the tube -> q along it (0..1), f round it, r how far out of each corner, and triangles of (corner, lobes further). A corner is put where the
    tube is furthest off the outline, over and over; then all are moved in or out till it is neither too thick nor too thin. It is cut open at the back. deeper: how much
    deeper the grooves are made than they are, for what so few corners cut off. Also -> the outline it follows, as a function of q and f"""
    E = outline(); E = E.mean(0) + (E - E.mean(0)) * deeper; m, n = E.shape; on = lambda q, f: map_coordinates(E, [q % 1 * m - .5, (f / 2 / np.pi + .5) * n - .5], order=1, mode='grid-wrap'); S = PER / 3
    qs, fs = [x.ravel() for x in np.meshgrid((np.arange(40) + .5) / 40, (np.arange(80) + .5) / 80 * 2 * np.pi - np.pi, indexing='ij')]; line = np.arange(seam) / seam
    heavy = .35 + np.sin(fs) ** 2                                                             # the sides matter most: there the lobes stand against what is behind
    free = np.array([[.25, .6 * np.pi]])                                                      # of one side; the other is the same, half a lobe further
    def mesh(free):
        free = np.r_[free, np.c_[(free[:, 0] + .5) % 1, -free[:, 1]]]
        q, f = np.r_[line, line, free[:, 0]], np.r_[np.full(seam, -np.pi), np.full(seam, np.pi), free[:, 1]]; k = len(q); Q = np.concatenate([q + a for a in (-2, -1, 0, 1, 2)]); F = np.tile(f, 5); t = Delaunay(np.c_[Q * S, F * .85]); s = t.simplices
        flat = np.abs((Q[s[:, 1]] - Q[s[:, 0]]) * (F[s[:, 2]] - F[s[:, 0]]) - (Q[s[:, 2]] - Q[s[:, 0]]) * (F[s[:, 1]] - F[s[:, 0]])) < 1e-6; at = t.find_simplex(np.c_[qs * S, fs * .85]); c = np.floor(Q[s].mean(1) + 1e-9); mine = s[(c == 0) & ~flat]
        d = np.einsum('nij,nj->ni', t.transform[at, :2], np.c_[qs * S, fs * .85] - t.transform[at, 2]); return q, f, k, s[at], np.c_[d, 1 - d.sum(1)], mine
    place = lambda q, f, r: np.stack([r * np.sin(f), r * np.cos(f), q * S], -1)
    def off(q, f, k, s, w, r): P = (place(q[s % k] + s // k - 2, f[s % k], r[s % k]) * w[..., None]).sum(1); return on(P[:, 2] / S, fs) - P[:, 0] * np.sin(fs) - P[:, 1] * np.cos(fs)
    def fitted(free, rounds):
        q, f, k, s, w, mine = mesh(free); r = on(q, f)
        for _ in range(rounds):
            e = off(q, f, k, s, w, r); g = np.bincount((s % k).ravel(), (w * e[:, None]).ravel(), k) / np.maximum(np.bincount((s % k).ravel(), w.ravel(), k), 1e-9); g[:seam] = g[seam:2 * seam] = (g[:seam] + g[seam:2 * seam]) / 2; r = r + .5 * g
        return q, f, r, mine, off(q, f, k, s, w, r), k
    while len(free) * 2 + seam < corners: e = fitted(free, 15)[4] * (fs > .1); i = (np.abs(e) * heavy).argmax(); free = np.r_[free, [[qs[i], fs[i]]]]
    best = fitted(free, 60); rng = np.random.default_rng(1); score = lambda b: (b[4] ** 2 * heavy).mean()
    for a in range(1500):                                                                     # and shaken: what lies better stays
        x = free + rng.normal(0, .06 if a < 900 else .02, free.shape) * [1, 2.5] * (rng.random((len(free), 1)) < .3); x[:, 1] = np.clip(x[:, 1], .1, 2.9); b = fitted(x, 12)
        if score(b) < score(best): best, free = b, x
    q, f, r, mine, e, k = fitted(free, 80); u = mine; o = place(q[u % k] + u // k - 2, f[u % k], r[u % k]); n_ = np.cross(o[:, 1] - o[:, 0], o[:, 2] - o[:, 0]); turn = (n_ * (o.mean(1) * [1, 1, 0])).sum(1) < 0; u[turn] = u[turn][:, ::-1]
    print('a lobe:', k - seam, 'corners,', len(u), 'triangles, off the outline by', np.abs(e).mean().round(3), 'at most', np.abs(e).max().round(3), 'of half a width'); return q, f, r, np.stack([u % k, u // k - 2], -1), on


class Braid:
    "picture_cards.Cord for a braid: its middle every quarter mm, its flat side always the same way, and which lobe each place is in"
    def __init__(s, z, i, guide):
        p, n, R, ph = [z[k + str(i)] for k in ('p', 'n', 'R', 'ph')]; s.fl = int(z['fl'][i]); x = np.arange(len(p)) * 1.; s.long = x[-1]; s.at = np.arange(0, s.long + 1e-6, .25); on = lambda F: np.stack([np.interp(s.at, x, F[:, a]) for a in range(3)], -1)
        s.p = on(p); s.t = nz(on(np.gradient(p, axis=0))); s.n = on(n); s.n = nz(s.n - s.t * (s.n * s.t).sum(1, keepdims=True)); s.b = np.cross(s.t, s.n); s.R = np.interp(s.at, x, R); s.q = np.interp(s.at, x, ph) / LOBE; s.tree = cKDTree(s.p); s.place = guide.place[guide.tree.query(s.p)[1]]
        s.guide_off = guide.tree.query(s.p)[0]
    def local(s, P): i = s.tree.query(P, workers=6)[1]; d = P - s.p[i]; x, y = (d * s.n[i]).sum(-1), (d * s.b[i]).sum(-1); return s.at[i] + (d * s.t[i]).sum(-1), np.arctan2(y, x), np.hypot(x, y), i
    def frame(s, at): i = np.clip((np.asarray(at) / .25).round().astype(int), 0, len(s.p) - 1); return s.p[i], s.t[i], s.n[i], s.b[i], s.place[i]
    def lobe(s, at): return np.interp(at, s.at, s.q)
    def where(s, lobe): return np.interp(lobe, s.q, s.at)


if __name__ == '__main__':
    src, lines, out = sys.argv[1:4]; s = open(src, encoding='utf8').read(); s = s[:s.index('# ---- the scalp')]; a = '    at = lambda F, s: np.stack([np.interp'; assert s.count(a) == 1
    REC = []; sys.argv = ['x', lines, '', '', '', '']; exec(s.replace(a, '    REC.append((p, nn, R, ph, fl))\n' + a)); up = lambda v: np.stack([v[:, 0], v[:, 2], -v[:, 1]], 1)
    np.savez(out, fl=[r[4] for r in REC], **{k + str(i): f for i, r in enumerate(REC) for k, f in (('p', up(r[0])), ('n', up(r[1])), ('R', r[2]), ('ph', r[3]))})
