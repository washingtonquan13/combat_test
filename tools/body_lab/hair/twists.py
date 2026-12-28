"""Two-strand twists of single coily hairs, along lines traced from a model -> strands for strips.py.
  python -I twists.py LINES.npz SCALP.npz HEAD_STAGE OUT.npz [key=value ...]
LINES: for each twist its middle p0, p1 .. and two directions across it, u and w, a place every mm (x to his left, y back, z up). SCALP: pictures of the
scalp laid flat (see flat): hair how much grows, top the unshaved part, bare the partings, D the way it lies. HEAD_STAGE: the head they were traced on.
OUT: P n x 12 x 3; kind 5 hair in a twist, 6 frizz, 3 short hair on the scalp, 0 hidden filling; row the twist it goes with or -1; at0, at1 where on that
twist (0 root, 1 tip) the hair begins and ends; out which way each place looks; dark how deep it lies in the groove."""
import sys, json, struct, numpy as np
from scipy.spatial import cKDTree
from scipy.ndimage import gaussian_filter, gaussian_filter1d, map_coordinates
LINES, SCALP, HEAD, OUT = sys.argv[1:5]; M = 12
K = dict(radius=5., turn=12., cover=1.3, long=[9., 15.], width=[.13, .2], curl=.4, frizz=16., scalp=5., feed=600, fade=1.2, buried=.3, lower=15., stubble=.35, fat=.46, apart=.57, seed=4)
K.update({a.split('=')[0]: json.loads(a.split('=')[1]) for a in sys.argv[5:]}); rng = np.random.default_rng(K['seed']); U = rng.uniform
nz = lambda a: a / np.maximum(np.linalg.norm(a, axis=-1, keepdims=True), 1e-9)
z = np.load(LINES); LN = [[z[f'{k}{i}'] for k in 'ptuw'] for i in range(len(z.files) // 4)]
P, KI, ROW, A0, A1, O, DK, WD = [[] for _ in range(8)]
def add(p, kind, row, a0, a1, out, dark, wide):
    n = len(p); P.append(p); KI.append(np.full(n, kind)); ROW.append(np.full(n, row) if np.isscalar(row) else row); A0.append(np.broadcast_to(a0, n)); A1.append(np.broadcast_to(a1, n)); O.append(out); DK.append(np.broadcast_to(dark, (n, M))); WD.append(np.broadcast_to(wide, n))
t_ = np.linspace(0, 1, M)[None]
def wavy(n, size, along, period):                                                       # a hair's own kinks, two ways across it
    a = U(0, 6.28, (n, 2, 1)); f = 6.283 / (period * U(.75, 1.35, (n, 2, 1))); return size * U(.5, 1.4, (n, 1, 1)) * np.sin(a + f * along[:, None])
for i, (p, t, u, w) in enumerate(LN):
    N = len(p); L = N - 1.; s_ = np.arange(N); sg = 1 if p[N // 3, 0] > 0 else -1
    slow = lambda size, over: 1 + size * (lambda v: v / max(np.abs(v).max(), 1e-6))(gaussian_filter1d(rng.normal(size=N + 200), over)[100:100 + N])
    R = K['radius'] * U(.92, 1.08) * slow(.1, 6) * np.interp(s_, [0, 8, L - 14, L - 3, L], [.8, 1, .95, .62, .3]); ph = np.cumsum(6.283 / (K['turn'] * U(.9, 1.12)) * slow(.16, 9)) + U(0, 6.28)
    at = lambda F, s: np.stack([np.interp(s, s_, F[:, a]) for a in range(3)], -1) if F.ndim == 2 else np.interp(s, s_, F)
    def on(s, k, psi, rel):                                                             # a place on strand k of the twist: along it, round it, how far out
        r = at(R, s); f = sg * at(ph, s) + k * np.pi; uu, ww, tt = nz(at(u, s)), nz(at(w, s)), nz(at(t, s)); e = uu * np.cos(f)[..., None] + ww * np.sin(f)[..., None]; g = np.cross(tt, e); slope = 6.283 / K['turn'] * r * .5 * sg
        way = nz(tt + g * slope[..., None]); g = nz(np.cross(way, e)); mid = at(p, s) + e * (r * K['apart'])[..., None]; o = e * np.cos(psi)[..., None] + g * np.sin(psi)[..., None]; x = mid + o * (r * K['fat'] * rel)[..., None]
        return x, o, way, np.clip(1 - np.linalg.norm(x - at(p, s), axis=-1) / (r * 1.0), 0, 1)
    def hairs(n, lo, hi, kind, wide, rel, curl, spin):
        l = U(lo, hi, n); m = U(-3, L - 1, n); s = np.clip(m[:, None] + l[:, None] * (t_ - .5), 0, L); k = rng.integers(0, 2, n)[:, None]; psi = (U(-2.35, 2.35, n)[:, None] + spin * (t_ - .5) * l[:, None] / 10)
        c = wavy(n, curl, s, 2.9); end = 1 - .3 * np.maximum(1 - t_ * 7, 0) - .3 * np.maximum(1 - (1 - t_) * 7, 0); r = at(R, s) * K['fat']
        x, o, way, d = on(s, k, psi + c[:, 0] / np.maximum(r, .6), rel[:, None] * end * (1 + .09 * np.sin(psi * 2.2 + s * .55 + i) + .07 * np.sin(psi * 5.1 - s * 1.3)) + c[:, 1] / np.maximum(r, .6)); add(x, kind, i, s[:, 0] / L, s[:, -1] / L, o, d, wide)
    round_ = 2 * 4.7 * K['radius'] * K['fat']; n = int(K['cover'] * round_ * L / (np.mean(K['width']) * np.mean(K['long']) * .85))
    hairs(n, *K['long'], 5, U(*K['width'], n), U(.84, 1.06, n), K['curl'], -.9)
    n = int(round_ * L / (.8 * 11)); hairs(n, 9, 13, 0, np.full(n, .8), np.full(n, .72), .05, -.6)  # filling, so that no light comes through
    n = int(K['frizz'] * L); s0 = U(0, L, n); s0[:n // 9] = L - np.abs(rng.normal(0, 3, n // 9)); s0 = np.clip(s0, 0, L); x, o, way, d = on(s0, rng.integers(0, 2, n), U(-1.7, 1.7, n), np.full(n, .95))  # loose hairs standing off it
    l = U(1.6, 5.5, n) * np.where(rng.random(n) < .12, 1.7, 1); v = nz(way * U(-.4, 1.2, (n, 1)) + o * U(.15, .9, (n, 1)) + rng.normal(0, .35, (n, 3))); b = nz(np.cross(v, rng.normal(size=(n, 3)))); q = np.cross(v, b); c = wavy(n, .32, l[:, None] * t_, 2.4) * t_[:, None] ** .5
    y = x[:, None] + v[:, None] * (l[:, None] * t_)[..., None] - o[:, None] * (l[:, None] * .28 * t_ ** 2)[..., None] + b[:, None] * c[:, 0, :, None] + q[:, None] * c[:, 1, :, None]; add(y, 6, i, s0 / L, s0 / L, np.repeat(o[:, None], M, 1), (d[:, None] * (1 - t_)), U(.05, .085, n))
# ---- on the scalp: hair combed to the twist it is taken up in, and the fade
b = open(HEAD + '/head4.glb', 'rb').read(); m = struct.unpack('<I', b[12:16])[0]; J = json.loads(b[20:20 + m]); b = b[28 + m:]
def get(i): a = J['accessors'][i]; v = J['bufferViews'][a['bufferView']]; c = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3}[a['type']]; return np.frombuffer(b, {5126: '<f4', 5125: '<u4', 5123: '<u2'}[a['componentType']], a['count'] * c, v.get('byteOffset', 0) + a.get('byteOffset', 0)).reshape(-1, c)
pr = next(q for m_ in J['meshes'] for q in m_['primitives'] if J['materials'][q['material']]['name'] == 'skin_0'); zup = lambda v, k=1: np.stack([v[:, 0], -v[:, 2], v[:, 1]], 1).astype(float) * k
V, VN, T = zup(get(pr['attributes']['POSITION']), 1000), zup(get(pr['attributes']['NORMAL'])), get(pr['indices']).reshape(-1, 3).astype(int); T = T[V[T].mean(1)[:, 2] > -70]
area = np.linalg.norm(np.cross(V[T[:, 1]] - V[T[:, 0]], V[T[:, 2]] - V[T[:, 0]]), axis=1) / 2; SKIN = 400000; k = rng.choice(len(T), SKIN, p=area / area.sum()); f = rng.dirichlet((1, 1, 1), SKIN)[..., None]; S, SN = (V[T[k]] * f).sum(1), nz((VN[T[k]] * f).sum(1)); tree = cKDTree(S); ONE = area.sum() / SKIN
Cn, AX = np.array([0, 8., 60.]), nz(np.array([0, .35, .94])); E1 = np.array([1., 0, 0]); E2 = np.cross(AX, E1)
def flat(p): d = nz(p - Cn); r = np.arccos(np.clip(d @ AX, -1, 1)) / np.radians(132); x, y = d @ E1, d @ E2; h = np.maximum(np.hypot(x, y), 1e-9); return np.stack([.5 + .5 * r * x / h, .5 + .5 * r * y / h], -1)
sc = np.load(SCALP); look = lambda F, p, beyond=0.: map_coordinates(F, (flat(p) * 1024 - .5).T[::-1], order=1, mode='constant', cval=beyond); hair, top, bare = (np.clip(look(sc[k].astype(float), S), 0, 1) for k in ('hair', 'top', 'bare'))
def lie(p, v, l, up, curl, stray=.25):                                                             # a hair from p along v, kept on the skin and up mm above it (n x M)
    n = len(p); step = l / (M - 1); Q = [p]; a = rng.normal(0, stray, n); bend = rng.normal(0, .3, n)
    for j in range(M - 1):
        x = Q[-1]; i = tree.query(x, workers=6)[1]; nn = SN[i]; a = a + bend / M + rng.normal(0, curl, n); d = v(x) if callable(v) else v; d = nz(d - nn * (d * nn).sum(1, keepdims=True)); y = x + (d * np.cos(a)[:, None] + np.cross(nn, d) * np.sin(a)[:, None]) * step[:, None]; i = tree.query(y, workers=6)[1]; Q.append(y - SN[i] * ((y - S[i]) * SN[i]).sum(1, keepdims=True))
    Q = np.stack(Q, 1); nn = SN[tree.query(Q.reshape(-1, 3), workers=6)[1]].reshape(n, M, 3); return Q + nn * up[..., None], nn
root = np.array([q[0][6] for q in LN]); base = np.array([q[0][min(14, len(q[0]) - 1)] for q in LN]); r, near = cKDTree(root).query(S, k=2, workers=6)
gate = S[bare > .35]; free = cKDTree(gate).query(S, workers=6)[0] if len(gate) else np.full(SKIN, 99.)
# to the twists: every place of the unshaved part belongs to the nearest root on its own side of the parting
home = np.where((np.sign(root[near[:, 0], 0]) != np.sign(S[:, 0])) & (np.sign(root[near[:, 1], 0]) == np.sign(S[:, 0])), near[:, 1], near[:, 0]); d = np.linalg.norm(root[home] - S, axis=1)
w = top * (bare < .25) * (d < 26); n = int(K['feed'] * len(LN)); c = rng.choice(SKIN, n, p=w / w.sum()); h = home[c]; to = root[h]; l = np.clip(d[c] * U(.75, 1.1, n), 3, 24); u_ = np.where(l / np.maximum(d[c], .1) > .9, 1, .45)
x, nn = lie(S[c], lambda y: nz(to - y) * 1 + 1e-6, l, .12 + u_[:, None] * t_ ** 1.6 * U(.3, 2.4, (n, 1)), .16); add(x, 3, -1, 0, 0, nn, .12, U(.09, .15, n))
# short hair everywhere: under the twists thick, then the fade: shorter and fewer down to the skin
# the fade is clipped, not thinned: as many hairs, ever shorter, down to a finger's breadth over the ear and nape. The hairline in front stays sharp
sd = look(gaussian_filter(sc['sd'].astype(float), 9), S, -999.) * .44; IN = sd > 0; r_, i_ = cKDTree(S[IN]).query(S, k=60, workers=6); dn = S - S[IN][i_].mean(1); r_ = np.linalg.norm(dn, axis=1); down = np.clip((-dn[:, 2] / np.maximum(r_, 1e-6) - .25) / .4, 0, 1); side = np.clip((np.abs(S[:, 0]) - 56) / 8, 0, 1); side = np.maximum(side, np.clip((S[:, 1] - 20) / 20, 0, 1))
ear = (np.abs(S[:, 0]) > 80) & (np.abs(S[:, 1] - 38) < 28) & (np.abs(S[:, 2] - 8) < 44); depth = np.minimum(sd, 40); soft = lambda a, b, x: (lambda t: t * t * (3 - 2 * t))(np.clip((x - a) / (b - a), 0, 1))
clip = side * np.where(IN, 1, down) * ~ear * (top < .5);hair = hair * (1 - clip) + clip * soft(-K['lower'], -K['lower'] * .35, depth); g_ = np.where(clip > .5, soft(-K['lower'], 14, depth), hair)
full = hair * (1 - np.clip(bare * 1.6, 0, 1)); w = np.clip(full, 0, 1) ** .9 * np.where(top > .5, 1, K['fade']); n = int(K['scalp'] * w.sum() * ONE); lay = cKDTree(np.concatenate([q[0] for q in LN])).query(S + SN * 2, workers=6)[0] < K['radius'] * .85; w = np.where(lay, w * K['buried'], w)  # few under a twist, where they are seen only when it lifts
c = np.repeat(np.arange(SKIN), np.floor(w * K['scalp'] * ONE + rng.random(SKIN)).astype(int)); n = len(c); g = g_[c]
D = sc['D']; vx, vy = look(D[..., 0].astype(float), S[c]), look(D[..., 1].astype(float), S[c]); eps = 1.; e = flat(S[c]); nn0 = SN[c]; a_ = nz(np.cross(nn0, AX)); b_ = np.cross(nn0, a_); ga, gb = flat(S[c] + a_ * eps) - e, flat(S[c] + b_ * eps) - e; v = nz(a_ * (ga[:, :1] * vx[:, None] + ga[:, 1:] * vy[:, None]) + b_ * (gb[:, :1] * vx[:, None] + gb[:, 1:] * vy[:, None]) + 1e-6)
l = np.where(top[c] > .5, U(1.6, 4, n), K['stubble'] + 1.9 * g ** 1.4 * U(.6, 1.4, n)); at = S[c] + np.cross(SN[c], rng.normal(0, .8, (n, 3))); x, nn = lie(at, v, l, .04 + l[:, None] * .22 * np.sin(t_ * 2.2) * U(.4, 1.3, (n, 1)), .26, 1.3); add(x, 3, -1, 0, 0, nn, .1, np.where(top[c] > .5, U(.11, .17, n), U(.08, .12, n)))
out = dict(P=np.concatenate(P).astype('f4'), kind=np.concatenate(KI).astype('i1'), row=np.concatenate(ROW).astype('i2'), at0=np.concatenate(A0).astype('f4'), at1=np.concatenate(A1).astype('f4'), out=np.concatenate(O).astype('f4'), dark=np.concatenate(DK).astype('f4'), wide=np.concatenate(WD).astype('f4'))
np.savez(OUT, **out, **{f'line{i}': q[0].astype('f4') for i, q in enumerate(LN)}); print('hairs', len(out['P']), 'by kind', np.bincount(out['kind']))
