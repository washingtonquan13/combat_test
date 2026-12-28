"""A hairstyle groomed as strands -> thin cards, one a hair, on any head of the shared shape.
  python -I strips.py STRANDS.npz FROM_STAGE TO_STAGE OUT_DIR [key=value ...]
STRANDS: P n x 48 x 3, mm in the scan's axes (x to his left, y back, z up), before the men's heads were made smaller; kind 0 under, 1 lock, 2 loose
in front, 3 short hairs of the hairline, 4 flyaways. Or a file of twists.py, whose hairs each go with a place on a twist. FROM_STAGE, TO_STAGE: head4.glb of the head it was groomed on and of the one that is to wear
it; FROM_STAGE/hair.glb has the painted scalp, which goes along. OUT_DIR gets hair.bin + hair.json, scalp.bin.
The heads share their UVs, so every place on one skin is known on the other. A hair is carried by the skin near it: closely at its root, and by a
wider and wider stretch of it the further it stands off, so that hanging hair keeps its shape."""
import sys, os, json, struct, time, numpy as np
from scipy.spatial import cKDTree
from scipy.ndimage import gaussian_filter, gaussian_filter1d, map_coordinates
SRC, FROM, TO, OUT = sys.argv[1:5]; os.makedirs(OUT, exist_ok=True); T0 = time.time(); rng = np.random.default_rng(7); U = rng.uniform
K = dict(size=.94, twice=1.0, wide=[.10, .16], under=[.35, .6], edge=[.07, .11], fly=[.07, .1], step=11.0, most_rows=22, block=.11, guides=1536, deep_step=18., cast=.04, groove=3., tone=.15, soft=10., vellus=2.5, nape=1400, bare=.22)
K.update({a.split('=')[0]: json.loads(a.split('=')[1]) for a in sys.argv[5:]})
nz = lambda a: a / np.maximum(np.linalg.norm(a, axis=-1, keepdims=True), 1e-9)
say = lambda *a: print(*a, '%.0f s' % (time.time() - T0), flush=True)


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


def small(Q):
    "bodyshape/head_size.py's rule, metres"
    C = np.array([0, -.067, -.042]); y0 = -.10 + (.09 - Q[:, 2]) * .3; w = np.clip((Q[:, 1] - y0 + .06) / .06, 0, 1); w = w * w * (3 - 2 * w); return Q + (K['size'] - 1) * w[:, None] * (Q - C)


z = np.load(SRC); TW = 'row' in z; P = z['P'].astype(float); P = P if TW else P[:, np.round(np.linspace(0, 47, 24)).astype(int)]; kind = z['kind'].astype(int); n, M = P.shape[:2]
P = small(P.reshape(-1, 3)[:, [0, 2, 1]] * [1, 1, -1] / 1000).reshape(n, M, 3) * 1000
if K['twice'] and not TW:                                                                          # between two neighbours of a lock grows another
    c = np.flatnonzero(kind < 2); f = P[c][:, ::4].reshape(len(c), -1); j = cKDTree(f).query(f, k=5, workers=6)[1]; e = rng.choice(len(c), int(len(c) * K['twice']), False); o = j[e, rng.integers(1, 5, len(e))]; w = U(.25, .75, len(e))[:, None, None]
    P = np.concatenate([P, P[c[e]] * (1 - w) + P[c[o]] * w]); kind = np.r_[kind, kind[c[e]]]; n = len(P)
if TW: LINE = [small(z[f'line{i}'][:, [0, 2, 1]] * [1, 1, -1] / 1000) * 1000 for i in range(sum(k.startswith('line') for k in z.files))]; ROW = z['row'].astype(int)
A = Head(FROM); own = os.path.abspath(FROM) == os.path.abspath(TO); B = A if own else Head(TO)
# ---- the edges: a hairline thins out over some mm and is never a ruled line; fine hairs at the nape; none left lying alone over an ear
def cut(P, keep):                                                                       # keeps the first part of each hair, 0..1 of it
    x = np.linspace(0, 1, M)[None] * keep[:, None] * (M - 1); a = np.minimum(x.astype(int), M - 2); f = (x - a)[..., None]; k = np.arange(len(P))[:, None]; return P[k, a] * (1 - f) + P[k, a + 1] * f
def bend(P, by): t = np.linspace(0, 1, M)[None, :, None]; return P + by[:, None] * t ** 2
if not TW:
    root = P[:, 0]; grown = cKDTree(root[kind != 3]); bald = A.P[grown.query(A.P, workers=6)[0] > 3.]; fine = np.ones(n)
    edge, i = cKDTree(bald).query(root, workers=6); lump = rng.normal(size=400); seeds = root[rng.choice(n, 400)]; r, j = cKDTree(seeds).query(root, k=4, workers=6); w = 1 / (r + 2) ** 2; edge = np.maximum(edge - 2.5 + (lump[j] * w).sum(1) / w.sum(1) * 2., 0)
    deep = np.clip(edge / K['soft'], 0, 1); deep = deep * deep * (3 - 2 * deep); face = np.clip((root[:, 2] - 5) / 25, 0, 1); keep = rng.random(n) < 1 - face * (1 - (.16 + .84 * deep)); fine *= 1 - face * .45 * (1 - deep)
    c = np.flatnonzero((kind == 3) & (face > .3) & (edge < 3)); c = rng.choice(c, int(len(c) * min(K['vellus'] * .3, 1)), False); away = nz(bald[i[c]] - root[c]) * U(.5, 4.5, len(c))[:, None]; v = cut(P[c], U(.3, .8, len(c))) + away[:, None]; _, h, _ = A.at(v[:, 0]); v -= (A.at(v[:, 0])[0] * (h - .1)[:, None])[:, None]
    tips = P[:, -1]; low = np.flatnonzero((tips[:, 1] < np.percentile(tips[:, 1], 30)) & (tips[:, 2] < -25) & (kind < 2)); e = rng.choice(low, K['nape']); d = nz(P[e, -1] - P[e, -5]); y = P[e] + (np.linspace(0, 1, M) ** 3)[None, :, None] * (d * U(4, 20, len(e))[:, None] + rng.normal(0, 3.5, (len(e), 3)))[:, None]
    P = np.concatenate([P[keep], v, y]); kind = np.r_[kind[keep], np.full(len(v), 3), np.full(len(y), 4)]; fine = np.r_[fine[keep], np.full(len(v), .6), np.full(len(y), .75)]; n = len(P)
    i = np.floor(P.reshape(-1, 3) / 3).astype(int); i -= i.min(0) - 2; d_ = i.max(0) + 3; full = gaussian_filter(np.bincount(np.ravel_multi_index(i.T, d_), minlength=np.prod(d_)).reshape(d_).astype(float), 1.)[tuple(i.T)].reshape(n, M)
    ear = (np.abs(A.P[:, 0]) > 75) & (A.P[:, 1] > -28) & (A.P[:, 1] < 48) & (A.P[:, 2] < -14) & (A.P[:, 2] > -58); ears = cKDTree(A.P[ear]); by, _ = ears.query(P.reshape(-1, 3), distance_upper_bound=9, workers=6); over = np.isfinite(by).reshape(n, M) & (full < np.percentile(full, 25)); first = np.where(over.any(1), over.argmax(1), M - 1) / (M - 1)
    ok = first > .25; say('hairs lying alone over an ear, cut short', int((first < 1).sum()), 'gone', int((~ok).sum())); P = cut(P[ok], np.maximum(first[ok] - U(0, .08, ok.sum()) * (first[ok] < 1), .2)); kind, fine = kind[ok], fine[ok]; n = len(P)
    # hairs beneath the locks are drawn wide; those nothing covers must be as fine as any other, more of them, and of all lengths
    i = np.floor(P.reshape(-1, 3) / 3).astype(int); i -= i.min(0) - 2; d_ = i.max(0) + 3; full = gaussian_filter(np.bincount(np.ravel_multi_index(i.T, d_), minlength=np.prod(d_)).reshape(d_).astype(float), 1.5)
    full = full[tuple(i.T)].reshape(n, M)[:, M // 3:].mean(1); long_ = np.linalg.norm(np.diff(P, axis=1), axis=2).sum(1); t = P[:, -1]
    alone = (kind == 0) & (full < np.percentile(full[kind == 1], K['bare'] * 100)); burn = (long_ < 70) & (np.abs(t[:, 0]) > 55) & (t[:, 1] > -45) & (t[:, 1] < 20) & (t[:, 2] > -24) & (t[:, 2] < 18); say('in front of the ears', int(burn.sum()), 'by kind', np.bincount(kind[burn], minlength=5))
    c = np.flatnonzero(alone | burn); more = np.repeat(c, 2); v = bend(cut(P[more], U(.45, 1, len(more))) + rng.normal(0, 1., (len(more), 1, 3)), rng.normal(0, 1.6, (len(more), 3)))
    P[c] = bend(cut(P[c], U(.55, 1, len(c))), rng.normal(0, 1.5, (len(c), 3))); kind[c] = 3; fine[c] = np.where(burn[c], .8, 1); P = np.concatenate([P, v]); kind = np.r_[kind, np.full(len(v), 3)]; fine = np.r_[fine, fine[more]]; n = len(P); say('uncovered under-hairs', int(alone.sum()), 'hairs now', n)
q = P.reshape(-1, 3); nn, h, r = A.at(q); P = (q + nn * (np.maximum(.15 - h, 0) * (r < 10))[:, None]).reshape(n, M, 3)

# ---- what moves each hair: the bones of the hair it was groomed as (FROM_STAGE/hair.glb), taken from the places of that hair nearest to it
S8 = np.round(np.linspace(0, M - 1, 8)).astype(int); g = Glb(FROM + '/hair.glb'); p_ = g.part('sheets_rope' if TW else 'sheets')['attributes']; J = g.j['skins'][0]['joints']; names = [g.j['nodes'][k]['name'] for k in J]; up = {c: k for k, x in enumerate(g.j['nodes']) for c in x.get('children', [])}
def stands(k): return np.array(g.j['nodes'][k].get('translation', [0, 0, 0]), float) + (stands(up[k]) if k in up else 0)
joints = np.array([stands(k) for k in J]) * 1000
if not TW:
    goes = np.zeros((p_n := g.j['accessors'][p_['POSITION']]['count'], len(J)), 'f4'); jw = g.get(p_['WEIGHTS_0']).astype('f4'); jw /= jw.sum(1, keepdims=True); np.add.at(goes, (np.arange(p_n)[:, None], g.get(p_['JOINTS_0']).astype(int)), jw)
    r, i = cKDTree(g.get(p_['POSITION']).astype(float) * 1000).query(P[:, S8].reshape(-1, 3), k=6, workers=6); w = (1 / (r + 1.) ** 2).astype('f4'); w /= w.sum(1, keepdims=True); bone = np.zeros((len(i), len(J)), 'f4')
    for k in range(6): bone += goes[i[:, k]] * w[:, k:k + 1]
    bone = gaussian_filter1d(bone.reshape(n, 8, -1), .7, axis=1, mode='nearest'); say('moved by', len(J), 'bones; hairs that move at the tip %.0f %%' % ((bone[:, -1, names.index('head')] < .9).mean() * 100))
if not own:                                                                             # where each place of A's skin is on B
    t = cKDTree(B.uv); d, j = t.query(A.uv, workers=6); ok = d < 2e-4; move = np.zeros_like(A.V); move[ok] = B.V[j[ok]] - A.V[ok]; miss = np.flatnonzero(~ok)
    r, i = cKDTree(A.V[ok]).query(A.V[miss], k=8); w = 1 / (r + .2) ** 2; move[miss] = (np.flatnonzero(ok)[i][..., None] * 0 + move[np.flatnonzero(ok)[i]] * w[..., None]).sum(1) / w.sum(1, keepdims=True)
    go = A.spread(move); say('places found again on the other head %.1f %%,' % (ok.mean() * 100), 'they lie apart mm', np.percentile(np.linalg.norm(go, axis=1), [50, 95]).round(1))
    LEV = []                                                                            # the same, smoothed over wider and wider stretches of skin
    pick = np.random.default_rng(2).choice(len(A.P), 24000, False); pt = cKDTree(A.P[pick])
    for s_ in (1.5, 4., 9., 18., 32.):
        r, i = pt.query(A.P[pick], k=min(900, int(12 + s_ * s_ * 2)), workers=6); w = np.exp(-.5 * (r / s_) ** 2)[..., None]; LEV.append((go[pick][i] * w).sum(1) / w.sum(1))
    LEV = np.stack(LEV, 1)
    def carry(q, off):
        r, i = pt.query(q, k=8, workers=6); r = r - r[:, :1] * .8; w = np.exp(-.5 * (r / 3.) ** 2) + 1e-6; w /= w.sum(1, keepdims=True); L = (LEV[i] * w[..., None, None]).sum(1); x = np.interp(off, [0, 2, 8, 20, 45], [0, 1, 2, 3, 4]); a = np.minimum(x.astype(int), 3); f = (x - a)[:, None]; k_ = np.arange(len(q)); return q + L[k_, a] * (1 - f) + L[k_, a + 1] * f
    _, _, off = A.at(joints); joints = carry(joints, off)
    if TW: LINE = [carry(q, A.at(q)[2]) for q in LINE]
    q = P.reshape(-1, 3); _, h0, off = A.at(q); q2 = carry(q, off); nn, h1, far = B.at(q2); wide = (far < 16)
    push = np.where(wide, np.maximum(np.minimum(h0, 1.8) - h1, 0), 0).reshape(n, M); push = np.maximum(push, 0); push = np.maximum(gaussian_filter1d(push, 1.5, axis=1, mode='nearest'), push * .7); print('  pushed out of the skin: hairs over 1 mm %.1f %%, most %.1f mm' % ((push.max(1) > 1).mean() * 100, push.max())); P = (q2 + nn * push.reshape(-1, 1)).reshape(n, M, 3)

# ---- the painted scalp goes along, and lies on the new skin
g = Glb(FROM + '/hair.glb'); p = g.part('scalp'); a = p['attributes']; SV = g.get(a['POSITION']).astype(float) * 1000; h = A.at(SV)[1]
if not own: SV = carry(SV, np.zeros(len(SV)))
nn, h1, _ = B.at(SV); SV = SV + nn * (np.clip(h, .15, .5) - h1)[:, None] if not own else SV; SI = g.get(p['indices']).ravel().astype('<i4'); col = g.get(a['COLOR_0']); col = col / (1 if col.dtype.kind == 'f' else np.iinfo(col.dtype).max); col = np.c_[col, np.ones(len(col))][:, :4]
with open(OUT + '/scalp.bin', 'wb') as f:
    f.write(struct.pack('<II', len(SV), len(SI)))
    for x in (SV / 1000, nn, g.get(a['TEXCOORD_0']), col): f.write(np.ascontiguousarray(x, '<f4').tobytes())
    f.write(SI.tobytes())

# ---- how much hair lies between a place and any light: four numbers, blocked = 1 / (1 + exp(-(a + b.L))), L in the head's axes
L = np.linalg.norm(np.diff(P, axis=1), axis=2).sum(1); lo = P.reshape(-1, 3).min(0) - 12; dim = np.ceil((P.reshape(-1, 3).max(0) + 12 - lo) / 2).astype(int); weight = np.repeat(L / (M - 1) * np.where(kind == 0, 1.5, 1) * (kind != 3), M) * (np.repeat(z['wide'] / .13, M) * 1.5 if TW else 1)
i = np.floor((P.reshape(-1, 3) - lo) / 2).astype(int); G = np.bincount(np.ravel_multi_index(i.T, dim), weight, np.prod(dim)).reshape(dim) / 8 * .14 * (60000 / max(n, 60000)); G = gaussian_filter(G, .6)  # area of hair a mm of the way
c = np.stack(np.meshgrid(*[np.arange(m) * 2 + l + 1 for m, l in zip(dim, lo)], indexing='ij'), -1).reshape(-1, 3); _, h, r = B.at(c, 3); G = G + gaussian_filter(((h < -1.5) & (c[:, 1] > -125)).reshape(dim) * .5, .5)
big = gaussian_filter(G, 3.5); grad = -np.stack(np.gradient(big), -1)

# ---- each hair gets as many corners as its length needs
rows = np.array([4, 0, 0, 5, 0, 9, 6])[kind] if TW else np.clip(np.round(L / np.where(kind == 3, 4., np.where(kind == 0, K['deep_step'], K['step']))).astype(int) + 2, 4, K['most_rows']); rank = np.zeros(n); order = rng.permutation(n); rank[order] = (np.arange(n) + .5) / n
soft = kind >= 3 if not TW else np.isin(kind, (3, 6)); order = order[np.argsort(soft[order], kind='stable')]            # short and loose hairs last: hair_soft.gdshader draws them
start = np.r_[0, np.cumsum(rows[order])]; who = np.repeat(order, rows[order]); along = np.concatenate([np.linspace(0, 1, r_) for r_ in rows[order]]); x = along * (M - 1); a = np.minimum(x.astype(int), M - 2); f = (x - a)[:, None]
way = nz(np.gradient(P, axis=1)); X = P[who, a] * (1 - f) + P[who, a + 1] * f; W = nz(way[who, a] * (1 - f) + way[who, a + 1] * f); say('hairs', n, 'corners', len(X) * 2)
Xs, Ws = P[:, S8].reshape(-1, 3), way[:, S8].reshape(-1, 3)
near, h, _ = B.at(Xs, 4); q = ((Xs - lo) / 2 - .5).T; O = nz(np.stack([map_coordinates(grad[..., k], q, order=1) for k in range(3)], 1)); O = nz(O + near * np.clip(.6 - (O * near).sum(1), 0, 1.5)[:, None]); O = nz(O - Ws * (O * Ws).sum(1, keepdims=True) * .6)
if TW: O = nz(z['out'][:, S8].reshape(-1, 3)[:, [0, 2, 1]] * [1, 1, -1.])
DN = 24; k = np.arange(DN) + .5; ph = np.arccos(1 - 2 * k / DN); th = np.pi * (1 + 5 ** .5) * k; DIR = np.stack([np.cos(th) * np.sin(ph), np.sin(th) * np.sin(ph), np.cos(ph)], 1); tau = np.zeros((len(Xs), DN), 'f4')
from concurrent.futures import ThreadPoolExecutor
def one(k):
    for s_, l in ((1.5, 2.), (3.5, 3.), (7, 4.5), (13, 8), (24, 14), (42, 22)): tau[:, k] += map_coordinates(G, ((Xs + O * .4 + DIR[k] * s_ - lo) / 2 - .5).T, order=1, cval=0) * l
with ThreadPoolExecutor(5) as e: list(e.map(one, range(DN)))
b = np.clip(1 - np.exp(-tau * K['block']), .015, .985); room = 1 - b.mean(1); four = np.log(b / (1 - b)) @ np.linalg.pinv(np.c_[np.ones(DN), DIR]).T
if TW: four[:, 0] += z['dark'][:, S8].ravel() * K['groove']
say('light: open to the room', np.percentile(room, [10, 50, 90]).round(2))
y = along * 7; a = np.minimum(y.astype(int), 6); f = (y - a)[:, None]; spread = lambda v: (lambda v: v[who, a] * (1 - f) + v[who, a + 1] * f)(v.reshape(n, 8, -1)); O, four, h, lit = nz(spread(O)), spread(four), spread(h), spread(room)[:, 0]

# ---- shade: locks within locks, and every hair its own
Q = P[:, np.round(np.array([4, 10, 16, 22]) / 23 * (M - 1)).astype(int)].reshape(n, -1) * np.repeat([.6, 1, 1, .8], 3); tone = .3 * rng.normal(size=n)
for m, w in ((n // 7, .3), (n // 50, .5), (n // 220, .7), (n // 900, .45)):
    c = rng.choice(n, m, False); mine = cKDTree(Q[c]).query(Q, workers=6)[1]; tone += w * rng.normal(size=m)[mine]
tone = np.clip(.5 + tone / tone.std() * K['tone'], .02, .98); wide = np.zeros(n)
for k, name in enumerate(('under', 'wide', 'wide', 'edge', 'fly')): m = kind == k; wide[m] = U(*K[name], m.sum())
wide = z['wide'].astype(float) if TW else wide * fine
taper = np.interp(along, [0, .1, .6, .9, 1], [.75, 1, .95, .6, .15]); taper = np.where(kind[who] == 5, np.interp(along, [0, .15, .85, 1], [.4, 1, 1, .4]), np.where((kind[who] == 0) & TW, 1, taper)); fat = wide[who]; m = np.clip((lit - .28) / .17, 0, 1); fat = np.where((kind[who] == 0) & (not TW), fat + (np.minimum(fat, .14) - fat) * m, fat); half = fat * taper / 2  # an under-hair is wide only where nothing sees it
two = lambda v: np.repeat(np.asarray(v, 'f4').reshape(len(X), -1), 2, 0); side = np.tile([-1., 1.], len(X))[:, None]
# ---- the guides: a hair in the middle of each bunch of like hairs. The rest follow the two they are most like
from scipy.cluster.vq import kmeans2
if TW:                                                                                  # a twist goes as one: its middle is the guide of all its hairs
    GM, GN = 16, len(LINE); GP = np.stack([np.stack([np.interp(np.linspace(0, len(q) - 1, GM), np.arange(len(q)), q[:, a]) for a in range(3)], 1) for q in LINE]); GB = np.zeros((GN, GM, len(J))); roots = [j for j, m in enumerate(names) if m.endswith('_0')]; ch = np.stack([cKDTree(q).query(joints[roots])[0] + cKDTree(q).query(joints[[j + 2 for j in roots]])[0] for q in LINE]); from scipy.optimize import linear_sum_assignment
    from_, to_ = linear_sum_assignment(ch); print('  twist to its bones, mm', np.percentile(ch[from_, to_], [50, 100]).round(1))
    for i, c in zip(from_, to_):
        mine = [j for j, m in enumerate(names) if m.startswith(names[roots[c]][:-1])]; mine.sort(key=lambda j: int(names[j].split('_')[1])); s_ = [np.linalg.norm(GP[i] - joints[j], axis=1).argmin() for j in mine]
        for m in range(GM):                                                             # bone j carries the piece from its joint to the next, and they share a little about the joint
            x = np.interp(m, s_, np.arange(len(s_))) if s_[0] < m else -max(s_[0] - m, 0) / 3.; e = np.exp(-.5 * ((x - .5 - np.arange(-1, len(mine) - 1)) / .42) ** 2); e = e / e.sum(); GB[i, m, 0] = e[0]; GB[i, m, mine[:len(mine) - 1]] = e[1:]
    names = [m.replace('twist', 'hair') for m in names]; LL = np.array([np.linalg.norm(np.diff(q, axis=0), axis=1).sum() for q in GP]) / 1000
    follow = np.c_[ROW, np.zeros(n), np.full(n, 2.), np.where(ROW < 0, 0, LL[ROW])]; r = np.zeros((n, 2))
else:
    GN, GM = K['guides'], 16; full_ = P[:, np.round(np.linspace(0, M - 1, 4)).astype(int)].reshape(n, -1); some = rng.choice(n, min(n, 20000), False); mid, _ = kmeans2(full_[some], full_[rng.choice(some, GN, False)], iter=4, minit='matrix', missing='warn'); chosen = np.unique(cKDTree(full_).query(mid, workers=6)[1]); GN = len(chosen)
    r, i = cKDTree(full_[chosen]).query(full_, k=2, workers=6); follow = np.c_[i, 1 / (1 + ((r[:, 1] + .5) / (r[:, 0] + .5)) ** 2), np.linalg.norm(np.diff(P, axis=1), axis=2).sum(1) / 1000]
    at_ = np.linspace(0, M - 1, GM); a = np.minimum(at_.astype(int), M - 2); f = (at_ - a)[None, :, None]; GP = P[chosen][:, a] * (1 - f) + P[chosen][:, a + 1] * f; at_ = np.linspace(0, 7, GM); a = np.minimum(at_.astype(int), 6); f = (at_ - a)[None, :, None]; GB = bone[chosen][:, a] * (1 - f) + bone[chosen][:, a + 1] * f
k = np.argsort(-GB, axis=2)[..., :4]; v = np.take_along_axis(GB, k, 2); v /= v.sum(2, keepdims=True)
with open(OUT + '/guides.bin', 'wb') as f_: f_.write(struct.pack('<II', GM, GN)); [f_.write(np.ascontiguousarray(x, '<f4').tobytes()) for x in (np.concatenate([GP / 1000, np.repeat(rng.random(GN)[:, None, None], GM, 1)], 2), k, v)]
say('guides', GN, 'a hair is from its guide, mm', np.percentile(r[:, 0] / 2, [50, 95]).round(1))
F = follow[who]
if TW: F[:, 1] = z['at0'][who] * (1 - along) + z['at1'][who] * along; F[ROW[who] < 0, 0] = 0
C = np.c_[tone[who], rng.random(n)[who], np.minimum(kind[who], 4) / 4, wide[who] / .5]; own_ = np.arange(len(X)); last = np.zeros(len(X), bool); last[start[1:] - 1] = True; s_ = own_[~last] * 2; I = np.stack([s_, s_ + 1, s_ + 2, s_ + 1, s_ + 3, s_ + 2], 1); of = who[~last]
# a hair is left out once a pixel is this many mm (hair_strips.gdshader: least_pixels 0.5, share 1): longest seen first, so a shorter list is all that is needed from afar
def shorter(I, of, gone): o = np.argsort(-gone[of], kind='stable'); return I[o], of[o], {str(px): int((gone[of] > px).sum() * 6) for px in (.3, .4, .5, .6, .8, 1.2, 2., 3.5, 6., 12.)}
r_ = np.maximum(rank - 1 / 24, 1e-3); s_ = soft[of]; I2, of2, lists2 = shorter(I[s_], of[s_], wide / (.25 * r_)); I, of, lists = shorter(I[~s_], of[~s_], wide / (.5 * r_)); first = int(start[(~soft).sum()]) * 2; I2 = I2 - first
cast = I[rank[of] < K['cast']]                                 # shadows come from fewer, wider hairs
with open(OUT + '/hair.bin', 'wb') as f:
    for v in (two(X / 1000), two(O), np.c_[two(W), side], two(four), np.c_[two(half) * side, two(rank[who]), two(along), two(h)], two(C), two(F)): f.write(np.ascontiguousarray(v, '<f4').tobytes())
    f.write(I.astype('<i4').tobytes()); f.write(I2.astype('<i4').tobytes()); f.write(cast.astype('<i4').tobytes())
kids = {k: up.get(j) for k, j in enumerate(J)}; json.dump(dict(names=names, parents=[J.index(v) if v in J else -1 for v in kids.values()], at=(joints / 1000).round(5).tolist()), open(OUT + '/bones.json', 'w'))
json.dump(dict(points=len(X) * 2, triangles=len(I) * 2, soft=len(I2) * 2, soft_from=first, cast=len(cast) * 2, hairs=n, lists=lists, soft_lists=lists2), open(OUT + '/hair.json', 'w')); say(OUT, 'triangles', len(I) * 2, 'soft', len(I2) * 2, 'cast', len(cast) * 2, lists)
