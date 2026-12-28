"""The heads of the lab, for the hair tools: a head's skin, and how what stands on one head is carried to another. The heads share their UVs, so
every place on one skin is known on the other."""
import json, struct, numpy as np
from scipy.spatial import cKDTree
nz = lambda a: a / np.maximum(np.linalg.norm(a, axis=-1, keepdims=True), 1e-9)


class Glb:
    def __init__(s, path): b = open(path, 'rb').read(); n = struct.unpack('<I', b[12:16])[0]; s.j = json.loads(b[20:20 + n]); s.b = b[28 + n:]
    def get(s, i):
        a = s.j['accessors'][i]; w = s.j['bufferViews'][a['bufferView']]; c = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4}[a['type']]
        return np.frombuffer(s.b, {5126: '<f4', 5125: '<u4', 5123: '<u2', 5121: 'u1'}[a['componentType']], a['count'] * c, w.get('byteOffset', 0) + a.get('byteOffset', 0)).reshape(-1, c)
    def part(s, name): return next(p for m in s.j['meshes'] for p in m['primitives'] if s.j['materials'][p['material']]['name'] == name)


class Head:
    def __init__(s, stage):
        g = Glb(stage + '/head4.glb'); s.uv, V, N, T = [], [], [], []; o = 0
        for k, name in enumerate(('skin_0', 'skin_1')):
            p = g.part(name); A = p['attributes']; v = g.get(A['POSITION']).astype(float); V.append(v); N.append(g.get(A['NORMAL']).astype(float)); s.uv.append(np.c_[g.get(A['TEXCOORD_0']) + [k * 10, 0]]); T.append(g.get(p['indices']).reshape(-1, 3).astype(int) + o); o += len(v)
        s.V, s.N, s.T, s.uv = map(np.concatenate, (V, N, T, s.uv)); s.V = s.V * 1000
        f = np.linalg.norm(np.cross(s.V[s.T[:, 1]] - s.V[s.T[:, 0]], s.V[s.T[:, 2]] - s.V[s.T[:, 0]]), axis=1); r = np.random.default_rng(1); s.k = r.choice(len(s.T), 300000, p=f / f.sum()); s.w = r.dirichlet((1, 1, 1), len(s.k)); s.P = s.spread(s.V); s.PN = nz(s.spread(s.N)); s.tree = cKDTree(s.P)
    def spread(s, a): return (a[s.T[s.k]] * s.w[..., None]).sum(1)
    def at(s, p, k=6):
        r, j = s.tree.query(p, k=k, workers=6); w = 1 / (r + .3) ** 2; w /= w.sum(1, keepdims=True); n = nz((s.PN[j] * w[..., None]).sum(1)); return n, ((p - (s.P[j] * w[..., None]).sum(1)) * n).sum(1), r[:, 0]


def smaller(Q, size):
    "bodyshape/head_size.py's rule, metres"
    C = np.array([0, -.067, -.042]); y0 = -.10 + (.09 - Q[:, 2]) * .3; w = np.clip((Q[:, 1] - y0 + .06) / .06, 0, 1); w = w * w * (3 - 2 * w); return Q + (size - 1) * w[:, None] * (Q - C)


def carrier(A, B, say=print):
    "carry(q, off): places q, mm, off mm from A's skin, as they would stand on B"
    # where each place of A's skin is on B
    t = cKDTree(B.uv); d, j = t.query(A.uv, workers=6); ok = d < 2e-4; move = np.zeros_like(A.V); move[ok] = B.V[j[ok]] - A.V[ok]; miss = np.flatnonzero(~ok)
    r, i = cKDTree(A.V[ok]).query(A.V[miss], k=8); w = 1 / (r + .2) ** 2; move[miss] = (np.flatnonzero(ok)[i][..., None] * 0 + move[np.flatnonzero(ok)[i]] * w[..., None]).sum(1) / w.sum(1, keepdims=True)
    go = A.spread(move); say('places found again on the other head %.1f %%,' % (ok.mean() * 100), 'they lie apart mm', np.percentile(np.linalg.norm(go, axis=1), [50, 95]).round(1))
    LEV = []  # the same, smoothed over wider and wider stretches of skin
    pick = np.random.default_rng(2).choice(len(A.P), 24000, False); pt = cKDTree(A.P[pick])
    for s_ in (1.5, 4., 9., 18., 32.):
        r, i = pt.query(A.P[pick], k=min(900, int(12 + s_ * s_ * 2)), workers=6); w = np.exp(-.5 * (r / s_) ** 2)[..., None]; LEV.append((go[pick][i] * w).sum(1) / w.sum(1))
    LEV = np.stack(LEV, 1)
    def carry(q, off):
        r, i = pt.query(q, k=8, workers=6); r = r - r[:, :1] * .8; w = np.exp(-.5 * (r / 3.) ** 2) + 1e-6; w /= w.sum(1, keepdims=True); L = (LEV[i] * w[..., None, None]).sum(1); x = np.interp(off, [0, 2, 8, 20, 45], [0, 1, 2, 3, 4]); a = np.minimum(x.astype(int), 3); f = (x - a)[:, None]; k_ = np.arange(len(q)); return q + L[k_, a] * (1 - f) + L[k_, a + 1] * f
    return carry
