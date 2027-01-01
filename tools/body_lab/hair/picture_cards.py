"""A baked hairstyle of single hairs (cut.res) -> the same hair as a few thousand textured triangles. For hair that hangs in cords: twists, braids.
  python -I picture_cards.py DUMP_DIR HEAD_STAGE OUT_DIR [key=value ...]
DUMP_DIR: what `bake_picture_cards.gd dump` took out of cut.res and of its fit to the head it was groomed on, whose stage HEAD_STAGE is.
Every picture is drawn from the hairs themselves. A cord becomes a tube that follows the outline of its strands, and three fins through its middle
that carry the loose hairs standing off it. Some cords are drawn, and all cords wear those pictures, each turned its own way. The short hair on the
skin becomes one shell a little over it, with one picture of all of it.
OUT_DIR: cards.json, cards.bin (the surfaces) and for each atlas NAME_way.png, NAME_look.png:
way r,g which way the hair looks (round the cord, out of it: +-1), b,a which way it runs (round, out); what is left is along it, always towards the tip.
look r tone, g chance, b how much deeper than the hair round it lies, of +-4, a how much of the place is hair."""
import sys, os, json, numpy as np
from scipy.spatial import cKDTree
from scipy.interpolate import CubicSpline
from scipy.ndimage import gaussian_filter, distance_transform_edt, map_coordinates
from PIL import Image
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); from heads import Head
SRC, STAGE, OUT = sys.argv[1:4]; os.makedirs(OUT, exist_ok=True)
# few: how many of the short hairs, as some of it drawn one by one sinks into the skin;
# ring: mm between the corners along a tube; weave: how much deeper its grooves are than measured, for what so few corners cut off; thick: of the hairs in
# a tube's picture (fuller: how much thicker a tube is than its strands' outline, for its flat sides and the hairs beyond it), since hair drawn one by one is never thinner than .6 pixels and a picture of true hairs would look smooth beside it
K = dict(drawn=8, window=120., beyond=8., ring=1.9, sides=8, weave=1.35, fuller=1.15, thick=1.8, fin_step=5., fin_half=12., size=2048, scalp_size=2048, scalp_grid=60, scalp_angle=128., lift=.5, few=.85, seed=3)
K.update({a.split('=')[0]: json.loads(a.split('=')[1]) for a in sys.argv[4:]}); rng = np.random.default_rng(K['seed'])
nz = lambda a: a / np.maximum(np.linalg.norm(a, axis=-1, keepdims=True), 1e-9); SS = 3


def unfold(a, b):
    p = np.stack([a, b], -1) / 127.5 - 1; z = 1 - np.abs(p).sum(-1); u = np.maximum(-z, 0); return nz(np.stack([p[..., 0] - np.where(p[..., 0] >= 0, u, -u), p[..., 1] - np.where(p[..., 1] >= 0, u, -u), z], -1))
def read():
    "pack.py backwards; places in mm. hair_soft.gdshader draws a hair half as wide as it is said to be"
    j = json.load(open(SRC + '/cut.json')); S = np.fromfile(SRC + '/cards.raw', 'u1').reshape(-1, 4).astype('f4'); lo, hi = np.array(j['low']), np.array(j['high']); G = []
    for g, t in zip(j['groups'], j['tris']):
        R = int(g['rows']); n = int(t // (R - 1) // 2); h = S[int(g['hairs_at']):][:n * 4].reshape(n, 4, 4); p = S[int(g['points_at']):][:n * R * 4].reshape(n, R, 4, 4); a, b, c, d = [p[:, :, k] for k in range(4)]
        G.append(dict(P=(lo + (hi - lo) * np.stack([a[..., 0] * 256 + a[..., 1], a[..., 2] * 256 + a[..., 3], b[..., 0] * 256 + b[..., 1]], -1) / 65535) * 1000, out=unfold(b[..., 2], b[..., 3]), way=unfold(d[..., 0], d[..., 1]), block=(c / 255 - .5) * 12.8,
            half=d[..., 2] / 510 * (.5 if g['soft'] else 1), tone=h[:, 0, 0] / 255, chance=h[:, 0, 1] / 255, kind=np.round(h[:, 0, 2] / 255 * 4).astype(int), cord=np.where(h[:, 3, 2] > 127, (h[:, 2, 0] * 256 + h[:, 2, 1]).astype(int), -1), long=h[:, 1, 3] / 510, soft=bool(g['soft'])))
    w, h = j['guides']; return j, G, np.fromfile(SRC + '/rest.raw', '<f4').reshape(h, w, 4)[..., :3].astype(float) * 1000


class Cord:
    "its middle, every quarter mm, 12 mm longer at the tip, and a frame that does not turn with it"
    def __init__(s, line):
        t = np.arange(len(line)); f = CubicSpline(t, line); x = np.linspace(0, t[-1], 2000); p = f(x); a = np.r_[0, np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))]; s.long = a[-1]; s.at = np.arange(0, s.long, .25)
        place = np.interp(s.at, a, x); s.place = place / t[-1]; s.p = f(place); d = nz(s.p[-1] - s.p[-8]); k = np.arange(1, 49) * .25
        s.p = np.r_[s.p, s.p[-1] + d * k[:, None]]; s.place = np.r_[s.place, np.ones(48)]; s.at = np.r_[s.at, s.at[-1] + k]; s.t = nz(np.gradient(s.p, axis=0))
        n = s.p[0] - np.array([0, 60., -8]); N = []
        for t_ in s.t: n = nz(n - t_ * (n @ t_)); N.append(n)
        s.n = np.array(N); s.b = np.cross(s.t, s.n); s.tree = cKDTree(s.p)
    def local(s, P):
        "along it, round it, how far out; and the frame there: along, round, out"
        i = s.tree.query(P, workers=6)[1]; d = P - s.p[i]; x, y = (d * s.n[i]).sum(-1), (d * s.b[i]).sum(-1); f = np.arctan2(y, x); return s.at[i] + (d * s.t[i]).sum(-1), f, np.hypot(x, y), i
    def frame(s, at): i = np.clip((np.asarray(at) / .25).round().astype(int), 0, len(s.p) - 1); return s.p[i], s.t[i], s.n[i], s.b[i], s.place[i]


def draw(shape, hairs, u, v, half_u, half_v, order):
    """Hairs, rows along each, as places on a picture SS times as fine, the later in `order` over the earlier -> which hair, where along it and where across
    it each texel shows (-1: none)."""
    H, W = shape; who = np.full(H * W, -1, 'i4'); down = np.zeros(H * W, 'f4'); side = np.zeros(H * W, 'f4'); R = u.shape[1]
    for c in np.array_split(order, max(1, len(order) // 20000)):
        n = int(np.ceil(np.percentile(np.hypot(np.diff(u[c]), np.diff(v[c])).sum(1), 99) * 1.6)) + 1; m = max(3, int(np.ceil(np.percentile(np.hypot(half_u[c], half_v[c]), 99) * 2 * 1.5)) | 1)
        x = np.linspace(0, R - 1 - 1e-4, n); a = x.astype(int); f = (x - a)[None]; mix = lambda A: A[c][:, a] * (1 - f) + A[c][:, a + 1] * f; w = np.linspace(-1, 1, m)[None, None]
        U = (mix(u)[..., None] + mix(half_u)[..., None] * w); V_ = (mix(v)[..., None] + mix(half_v)[..., None] * w); i, j = np.floor(V_).astype(int), np.floor(U).astype(int); ok = (i >= 0) & (i < H) & (j >= 0) & (j < W); at = (i * W + j)[ok]
        who[at] = np.broadcast_to(hairs[c][:, None, None], ok.shape)[ok]; down[at] = np.broadcast_to(x[None, :, None], ok.shape)[ok]; side[at] = np.broadcast_to(w, ok.shape)[ok]
    return who.reshape(shape), down.reshape(shape), side.reshape(shape)


def paint(who, down, side, g, frame):
    "what the texels show -> way and look, averaged down. frame(rows, cols) -> along, round, out at those texels"
    H, W = who.shape; i, j = np.nonzero(who >= 0); h = who[i, j]; a = down[i, j].astype(int); f = (down[i, j] - a)[:, None]; mix = lambda A: A[h, a] * (1 - f) + A[h, a + 1] * f
    way, out = nz(mix(g['way'])), nz(mix(g['out'])); n = nz(out - way * (out * way).sum(1, keepdims=True) * .7); n = nz(n + np.cross(way, n) * side[i, j][:, None] * .35); A, B, N = frame(i, j); dot = lambda x, y: (x * y).sum(1)
    along = dot(way, A); s = np.where(along < 0, -1, 1); val = np.stack([dot(n, B), dot(n, N), s * dot(way, B), s * dot(way, N), g['tone'][h], g['chance'][h], mix(g['block'][..., :1])[:, 0], np.ones(len(h))], 1).astype('f4')
    F = np.zeros((H // SS * (W // SS), 8), 'f4'); k = i // SS * (W // SS) + j // SS
    for c in range(8): F[:, c] = np.bincount(k, val[:, c], len(F))
    F = F.reshape(H // SS, W // SS, 8); m = F[..., 7:]; F[..., :7] /= np.maximum(m, 1); F[..., 7] /= SS * SS
    some = F[..., 7] > 0; near = distance_transform_edt(~some, return_distances=False, return_indices=True); F[..., :7] = F[near[0], near[1]][..., :7]                     # no seams where there is no hair
    return F
def deeper(F, texel):
    "the depth of every texel against that of the hair within some mm"
    w = F[..., 7] + 1e-3; b = gaussian_filter(F[..., 6] * w, 4 / texel) / gaussian_filter(w, 4 / texel); F[..., 6] = np.clip((F[..., 6] - b) / 8 + .5, 0, 1); return F
def keep(name, F):
    byte = lambda x: (np.clip(x, 0, 1) * 255).round().astype('u1'); Image.fromarray(byte(F[..., :4] * .5 + .5), 'RGBA').save(f'{OUT}/{name}_way.png'); Image.fromarray(byte(F[..., 4:]), 'RGBA').save(f'{OUT}/{name}_look.png')


J, G, REST = read(); cords = [Cord(r) for r in REST]; surfaces = []; L = np.array([c.long for c in cords])
def surface(name, atlas, soft, shadow, P, N, T, UV, block, follow, off, tris):
    surfaces.append((dict(name=name, atlas=atlas, soft=soft, shadow=shadow, points=len(P), triangles=len(tris)), [np.asarray(x, '<f4') for x in (P / 1000, N, T, UV, block, follow, off)], np.asarray(tris, '<i4')))
    print(f'{name}: {len(tris)} triangles, {len(P)} points')
def join(parts): o = np.cumsum([0] + [len(p[0]) for p in parts]); return [np.concatenate([p[k] for p in parts]) for k in range(7)] + [np.concatenate([p[7] + a for p, a in zip(parts, o)])]
def strip(rows, cols, flip=None):
    a = (np.arange(rows - 1)[:, None] * cols + np.arange(cols - 1)[None]); b, c, d = a + 1, a + cols, a + cols + 1; one = np.stack([a, c, b, b, c, d], -1); two = np.stack([a, c, d, a, d, b], -1); return (one if flip is None else np.where(flip[..., None], two, one)).reshape(-1, 3)

# ---- the cords
lock, loose = [dict(g) for g in G if (g['kind'] == 4).all()]
if lock['soft']: lock, loose = loose, lock
locals_ = []
for g in (lock, loose):
    n, R = g['P'].shape[:2]; s, f, r, fi = [np.zeros((n, R)) for _ in range(4)]
    for i, c in enumerate(cords): w = np.flatnonzero(g['cord'] == i); a = c.local(g['P'][w].reshape(-1, 3)); s[w], f[w], r[w], fi[w] = [x.reshape(-1, R) for x in a]
    g['s'], g['r'], g['f'], g['i'] = s, r, np.unwrap(f, axis=1), fi.astype(int)
best = np.argsort(-np.minimum(L, K['window']) + rng.uniform(0, 1e-3, len(L)))[:K['drawn']]; W = K['size'] // 2; TEX = (K['window'] + K['beyond']) / W; ROUND, EDGE, FIN = 256, 8, 192; BAND = ROUND + 2 * EDGE + FIN + 16; assert BAND * -(-len(best) // 2) <= K['size']
atlas = np.zeros((K['size'], K['size'], 8), 'f4'); atlas[..., 4:7] = .5; SHAPE, FAT = {}, {}
SB, FB = np.arange(0, 200., 1.), 32
def fat_of(i):
    "how thick a cord is along it, mm: half its width without its weave"
    w = lock['cord'] == i; s, r = lock['s'][w].ravel(), lock['r'][w].ravel(); k = (s / 2).astype(int).clip(0); m = int(L[i] / 2) + 1; y = np.array([np.percentile(r[k == q], 85) if (k == q).sum() > 20 else np.nan for q in range(m)]); ok = ~np.isnan(y); return gaussian_filter(np.interp(np.arange(0, 200, 2.), np.flatnonzero(ok) * 2. + 1, y[ok]), 2)
for i in range(len(cords)): FAT[i] = fat_of(i)
fat = lambda i, s: np.interp(s, np.arange(0, 200, 2.), FAT[i])
for e, i in enumerate(best):
    c = cords[i]; top, left = (e // 2) * BAND, (e % 2) * W; start = L[i] - K['window']; rr = lock['r'][lock['cord'] == i]; ss, ff = lock['s'][lock['cord'] == i], lock['f'][lock['cord'] == i]
    # its outline: how far out its strands reach, along it and round it
    a = np.floor(ss).astype(int).clip(0, 199); b = np.floor((ff / 2 / np.pi % 1) * FB).astype(int) % FB; q = a * FB + b; o = np.lexsort((rr.ravel(), q.ravel())); qs, rs = q.ravel()[o], rr.ravel()[o]; first = np.searchsorted(qs, np.arange(200 * FB)); last = np.searchsorted(qs, np.arange(200 * FB), 'right'); some = last > first
    E = np.where(some, rs[np.clip(first + ((last - first) * .8).astype(int), 0, len(rs) - 1)], 0.).reshape(200, FB); m = some.reshape(200, FB) * 1.; blur = lambda x: gaussian_filter(x, (.7, .8), mode=('nearest', 'wrap')); SHAPE[i] = blur(E * m) / np.maximum(blur(m), 1e-3)
    # the tube's picture
    g = lock; w = np.flatnonzero(g['cord'] == i); h_ = (ROUND + 2 * EDGE) * SS; w_ = W * SS; per = ROUND * SS / 2 / np.pi; side = np.cross(g['way'][w], g['out'][w]); fr = g['i'][w]; su, sv = (side * c.t[fr]).sum(-1), (side * c.b[fr] * np.cos(g['f'][w])[..., None] - side * c.n[fr] * np.sin(g['f'][w])[..., None]).sum(-1)
    u = (g['s'][w] - start) / TEX * SS; v = (g['f'][w] % (2 * np.pi))[:, :1] + g['f'][w] - g['f'][w][:, :1]; half = g['half'][w] * K['thick']; rad = np.maximum(g['r'][w], 2.); order = np.argsort(g['r'][w].mean(1)); all_u, all_v, all_w = [], [], []
    near = loose; n = np.flatnonzero((near['cord'] == i) & (near['r'].mean(1) < fat(i, near['s'].mean(1)) * 1.12))       # loose hairs that lie on it
    def both(turn): return v * per + EDGE * SS + turn * ROUND * SS
    U, V_, HU, HV, WH, OR = [np.concatenate([x] * 3) for x in (u, v, half * su / TEX * SS, half * sv / rad * per, w, np.argsort(order.argsort()))]; k = len(w); V_ = np.concatenate([both(-1), both(0), both(1)])
    who, down, sd = draw((h_, w_), WH, U, V_, HU, HV, np.argsort(OR, kind='stable'))
    def frame(a_, b_): fi = (a_ / SS - EDGE) / ROUND * 2 * np.pi; p, t, n_, b2, _ = c.frame(start + b_ / SS * TEX); o = n_ * np.cos(fi)[:, None] + b2 * np.sin(fi)[:, None]; return t, np.cross(t, o), o
    F = paint(who, down, sd, g, frame); print('cord', i, 'long %.0f' % L[i], 'of its tube is hair %.2f' % F[:, int(max(0, -start) / TEX) + 20:int((L[i] - start) / TEX) - 30, 7].mean()); atlas[top:top + h_ // SS, left:left + W] = deeper(F, TEX)
    # and the loose hairs: a third of them, those nearest to one plane through its middle
    g = loose; w = np.flatnonzero(g['cord'] == i); mid = g['f'][w, 3]; plane = np.pi / 3 * (e % 3); off = (mid - plane + np.pi / 6) % np.pi; w = w[off < np.pi / 3]; x = c.p[g['i'][w]]; h_ = FIN * SS; d = g['P'][w] - x; e_ = np.cos(plane) * c.n[g['i'][w]] + np.sin(plane) * c.b[g['i'][w]]
    side = nz(np.cross(g['way'][w], np.cross(c.t[g['i'][w]], e_))); half = np.maximum(g['half'][w], .015); u = (g['s'][w] - start) / TEX * SS; v = ((d * e_).sum(-1) / K['fin_half'] * .5 + .5) * h_
    who, down, sd = draw((h_, w_), w, u, v, half * (side * c.t[g['i'][w]]).sum(-1) / TEX * SS, half * (side * e_).sum(-1) / (2 * K['fin_half']) * h_, rng.permutation(len(w)))
    def frame(a_, b_): p, t, n_, b2, _ = c.frame(start + b_ / SS * TEX); o = n_ * np.cos(plane) + b2 * np.sin(plane); return t, o, np.cross(o, t)
    y = top + ROUND + 2 * EDGE + 8; atlas[y:y + FIN, left:left + W] = deeper(paint(who, down, sd, g, frame), TEX)
keep('cords', atlas)

tubes, fins = [], []
far_from = lambda P, p: np.concatenate([(P - p[:, None]) / 1000, np.zeros((*P.shape[:2], 1))], -1).reshape(-1, 4)     # of each corner from its cord's middle, metres
for i, c in enumerate(cords):
    w = lock['cord'] == i; near = np.concatenate([lock['P'][w].reshape(-1, 3), loose['P'][loose['cord'] == i].reshape(-1, 3)]); nb = np.concatenate([lock['block'][w].reshape(-1, 4), loose['block'][loose['cord'] == i].reshape(-1, 4)]); nr = np.concatenate([lock['r'][w].ravel() / fat(i, lock['s'][w].ravel()), np.ones(int((loose['cord'] == i).sum()) * loose['P'].shape[1])]); ok = nr > .8; tree = cKDTree(near[ok]); nb = nb[ok]
    def shade(P): r, k = tree.query(P, k=48, workers=6); w_ = 1 / (r + .6)[..., None]; return (nb[k] * w_).sum(1) / w_.sum(1)
    can = [e for e in range(len(best)) if L[best[e]] >= L[i] - 4]; own = np.flatnonzero(best == i); e = int(own[0]) if len(own) else int(rng.choice(can if can else [0])); x = best[e]; turn = 0. if len(own) else rng.uniform(0, 2 * np.pi); squeeze = min(1., min(L[x], K['window']) / L[i])
    m = max(4, int(round(L[i] / K['ring']))) + 1; s = np.r_[np.linspace(0, L[i] - .4, m - 1), L[i] + .8]; n = K['sides']; f = np.arange(n + 1) / n * 2 * np.pi; sx = L[x] - (L[i] - s) * squeeze; p, t, nn, b, place = c.frame(s)
    a = np.clip(sx, 0, 198.); r = map_coordinates(np.c_[SHAPE[x], SHAPE[x][:, :1]], np.stack(np.broadcast_arrays(a[:, None] - .5, f[None] / 2 / np.pi * FB - .5)).reshape(2, -1) % np.array([[1e9], [FB]]), order=1, mode='nearest').reshape(m, n + 1)
    r = r * (fat(i, s) / fat(x, sx))[:, None]; m_ = r[:, :-1].mean(1, keepdims=True); r = np.clip(m_ + (r - m_) * K['weave'], .5 * m_, 1.25 * fat(i, s)[:, None]) * K['fuller']; r[-1] = .15
    o = nn[:, None] * np.cos(f + turn)[None, :, None] + b[:, None] * np.sin(f + turn)[None, :, None]; P = p[:, None] + o * r[..., None]; top, left = (e // 2) * BAND, (e % 2) * W
    uv = np.stack(np.broadcast_arrays((left + np.clip((sx - L[x] + K['window'])[:, None] / TEX, 1, W - 1)) / K['size'], (top + EDGE + f[None] / 2 / np.pi * ROUND) / K['size']), -1); T = np.concatenate([np.broadcast_to(t[:, None], P.shape), np.ones((m, n + 1, 1))], -1)
    fo = lambda k: np.repeat(np.stack([np.full(len(s), i), place, np.full(len(s), 2.), np.full(len(s), L[i] / 1000)], -1)[:, None], k, 1).reshape(-1, 4); d1, d2 = np.linalg.norm(P[:-1, :-1] - P[1:, 1:], axis=-1), np.linalg.norm(P[:-1, 1:] - P[1:, :-1], axis=-1)
    tubes.append([P.reshape(-1, 3), o.reshape(-1, 3), T.reshape(-1, 4), uv.reshape(-1, 2), shade(P.reshape(-1, 3)), fo(n + 1), far_from(P, p), strip(m, n + 1, d1 < d2)])
    s = np.linspace(1., L[i] + K['beyond'] - .5, int(round(L[i] / K['fin_step'])) + 2); p, t, nn, b, place = c.frame(s)
    for q in range(3):
        y = (e + q) % len(best); x = best[y]; can_ = min(1., (min(L[x], K['window']) + K['beyond']) / (L[i] + K['beyond'])); sx = L[x] + K['beyond'] - (L[i] + K['beyond'] - s) * can_; top, left = (y // 2) * BAND + ROUND + 2 * EDGE + 8, (y % 2) * W; a = turn + np.pi / 3 * (q + e % 3)
        d = nn * np.cos(a) + b * np.sin(a); P = np.stack([p - d * K['fin_half'], p + d * K['fin_half']], 1); N = np.repeat(np.cross(d, t)[:, None], 2, 1); T = np.concatenate([np.repeat(t[:, None], 2, 1), np.ones((len(s), 2, 1))], -1)
        uv = np.stack(np.broadcast_arrays(((left + np.clip((sx - L[x] + K['window']) / TEX, 1, W - 1)) / K['size'])[:, None], (top + np.array([.5, FIN - .5])[None]) / K['size']), -1); at = np.stack([p - d * 5.5, p + d * 5.5], 1)
        fins.append([P.reshape(-1, 3), N.reshape(-1, 3), T.reshape(-1, 4), uv.reshape(-1, 2), shade(at.reshape(-1, 3)), fo(2), far_from(P, p), strip(len(s), 2)])
surface('tubes', 'cords', False, True, *join(tubes))

# ---- the short hair on the skin: one picture of it all, laid flat from above and behind
short = next(g for g in G if (g['kind'] == 3).all()); C, AX = np.array([0, 60., -8]), nz(np.array([0, .94, -.35])); E1 = np.array([1., 0, 0]); E2 = np.cross(AX, E1); WIDE = np.radians(K['scalp_angle']); Q = K['scalp_size']
def flat(p): d = nz(p - C); r = np.arccos(np.clip(d @ AX, -1, 1)) / WIDE; x, y = d @ E1, d @ E2; h = np.maximum(np.hypot(x, y), 1e-9); return np.stack([.5 + .5 * r * x / h, .5 + .5 * r * y / h], -1)
def up(uv): q = (uv - .5) * 2; r = np.linalg.norm(q, axis=-1, keepdims=True); d = q / np.maximum(r, 1e-9); r = r * WIDE; return AX * np.cos(r) + (E1 * d[..., :1] + E2 * d[..., 1:]) * np.sin(r)
A = Head(STAGE); P = short['P']; mid = P[:, 1]; grown = cKDTree(mid[::3]); skin = np.flatnonzero((grown.query(A.P, workers=6)[0] < 2.5)); D = cKDTree(nz(A.P[skin] - C)); M = K['scalp_grid']; lin = np.linspace(0, 1, M + 1); uv = np.stack(np.meshgrid(lin, lin), -1); way = up(uv)
r, k = D.query(way.reshape(-1, 3), k=12, workers=6); w = 1 / (r + .004)[..., None] ** 2; w /= w.sum(1, keepdims=True); S, N = (A.P[skin][k] * w).sum(1), nz((A.PN[skin][k] * w).sum(1)); far = r[:, 0] * 90
bare = S; nn, off, _ = A.at(mid[::3]); r, k = grown.query(S, k=60, workers=6); high = np.clip(np.median(off[k], 1), 0, 1.6) * .6 + K['lift']; S = S + N * high[:, None]; eps = 1e-3; T = (up(uv + [eps, 0]) - up(uv - [eps, 0])).reshape(-1, 3); T = nz(T - N * (T * N).sum(1, keepdims=True))
off = A.at(mid)[1]; side = np.cross(short['way'], short['out']); F0 = flat(P) * Q * SS; F1 = flat(P + side * short['half'][..., None]) * Q * SS - F0; who, down, sd = draw((Q * SS, Q * SS), np.arange(len(P)), F0[..., 0], F0[..., 1], F1[..., 0], F1[..., 1], (lambda o: o[rng.random(len(o)) < K['few']])(np.argsort(off)))
N_, T_ = N.reshape(M + 1, M + 1, 3), T.reshape(M + 1, M + 1, 3)
def frame(i, j):
    y, x = i / SS / Q * M, j / SS / Q * M; a, b = y.astype(int).clip(0, M - 1), x.astype(int).clip(0, M - 1); f, g = (y - a)[:, None], (x - b)[:, None]; mix = lambda X: (X[a, b] * (1 - g) + X[a, b + 1] * g) * (1 - f) + (X[a + 1, b] * (1 - g) + X[a + 1, b + 1] * g) * f
    n = nz(mix(N_)); t = nz(mix(T_)); return t, np.cross(t, n), n
F = paint(who, down, sd, short, frame); texel = 2 * WIDE * 90 / Q; keep('scalp', deeper(F, texel)); print('scalp picture: %.3f mm a texel,' % texel, 'hair on %.2f of it' % (F[..., 7] > 0).mean())
cell = np.add.reduceat(np.add.reduceat(F[..., 7], (np.arange(M) * Q // M), 0), (np.arange(M) * Q // M), 1); tris = strip(M + 1, M + 1).reshape(M, M, 2, 3)[cell > 2].reshape(-1, 3); q = bare[tris]; q = np.concatenate([q, (q + q[:, [1, 2, 0]]) / 2, q.mean(1, keepdims=True)], 1); tris = tris[np.abs(A.at(q.reshape(-1, 3))[1]).reshape(-1, 7).max(1) < 1.8];    # none across the gap behind an ear
print('the shell lies off the hair by', np.percentile(far[np.unique(tris)], [50, 99]).round(1))
bt = cKDTree(mid); r, k = bt.query(S, k=80, workers=6); w = 1 / (r + .8)[..., None]; block = (short['block'][:, 1][k] * w).sum(1) / w.sum(1); used, tris = np.unique(tris, return_inverse=True); tris = tris.reshape(-1, 3); z = np.zeros((len(used), 4))
surface('scalp', 'scalp', True, False, S[used], N[used], np.c_[T[used], np.ones(len(used))], uv.reshape(-1, 2)[used], block[used], z, z, tris)
surface('fins', 'cords', True, False, *join(fins))
with open(OUT + '/cards.bin', 'wb') as f:
    for _, a, t in surfaces: [f.write(x.tobytes()) for x in a]; f.write(t.tobytes())
json.dump(dict(surfaces=[s[0] for s in surfaces]), open(OUT + '/cards.json', 'w')); print('all', sum(s[0]['triangles'] for s in surfaces), 'triangles')
