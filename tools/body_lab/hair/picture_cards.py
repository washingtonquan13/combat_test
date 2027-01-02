"""A baked hairstyle of single hairs (cut.res) -> the same hair as a few thousand textured triangles. For hair that hangs in cords: twists, braids.
  python -I picture_cards.py DUMP_DIR HEAD_STAGE OUT_DIR [key=value ...]
DUMP_DIR: what `bake_picture_cards.gd dump` took out of cut.res and of its fit to the head it was groomed on, whose stage HEAD_STAGE is.
Every picture is drawn from the hairs themselves. A cord becomes a tube that follows the outline of its strands, and three fins through its middle
that carry the loose hairs standing off it (two are enough in a braid). Some cords are drawn, and all cords wear those pictures, each turned its own way. The short hair on the
skin becomes one shell a little over it, with one picture of all of it.
OUT_DIR: cards.json, cards.bin (the surfaces) and for each atlas NAME_way.png, NAME_look.png:
way r,g which way the hair looks (round the cord, out of it: +-1), b,a which way it runs (round, out); what is left is along it, always towards the tip.
look r tone, g chance, b how much deeper than the hair round it lies, of +-4, a how much of the place is hair."""
import sys, os, json, numpy as np
from scipy.spatial import cKDTree
from scipy.interpolate import CubicSpline
from scipy.ndimage import gaussian_filter, distance_transform_edt, map_coordinates
from PIL import Image
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); from heads import Head; import woven, locks
SRC, STAGE, OUT = sys.argv[1:4]; os.makedirs(OUT, exist_ok=True)
# few: how many of the short hairs, as some of it drawn one by one sinks into the skin;
# ring: mm between the corners along a tube; weave: how much deeper its grooves are than measured, for what so few corners cut off; thick: of the hairs in
# a tube's picture (fuller: how much thicker a tube is than its strands' outline, for its flat sides and the hairs beyond it), since hair drawn one by one is never thinner than .6 pixels and a picture of true hairs would look smooth beside it
K = dict(drawn=8, window=120., beyond=8., ring=1.9, sides=8, weave=1.35, fuller=1.15, thick=1.8, fin_step=5., fin_half=12., size=2048, scalp_size=2048, scalp_grid=60, scalp_angle=128., lift=.5, few=.85, seed=3, loose=0, braids='', corners=12, corners_under=10, lobes=16, braid_fin=18., bend=34., deeper=.95, spread=.11)
# loose: 1 for hair that is in no cords (locks.py): locks, inner: how many cards the hairs and those beneath them get, stray: how many of the loose ones on top lie on one card; drawn: how many of them have a picture of their own; tilt: degrees they lie askew;
# turn, gap: a card gets another pair of corners for so many degrees of bend, for so many mm; layer: how much more a mm off the skin counts than one along it when hairs are grouped; roots: how much light the roots get back, for black hair; 0 for light hair, whose roots are not black; ends_lone: the light that the see-through ends of locks pass on, as `lone` in hair_strips.gdshaderinc. 0.4 is what the locks have; without it the style's own, which light hair shows as pale blotches; singles: [low corner, high corner], ... of boxes, mm: hairs that begin or end in one stay single hairs on see-through cards, for a wisp too thin for a lock, as a sideburn; edge: [azimuth from, to, height from, to, how deep], degrees seen from the middle of the head, 180 in front: so do the hairs along the edge towards the face there, which flat cards would cut into steps; each: so many of them on a card; spots: [x, y, z, how far round it, closed], ...: places where the shell under the locks reaches skin that has no roots, as in a parting; closed 1: with no gap in it; shadow_round: how much of the way others' shadows are looked up goes out of the head and not out of the lock, whose outside may point into the hair, shadow_out: how far, m
if any(a == 'loose=1' for a in sys.argv[4:]): K.update(locks=1750, inner=420, stray=14, drawn=56, drawn_inner=8, drawn_stray=14, tilt=10., turn=13., gap=55., layer=1.5, thick=2., thick_inner=3., sheet=[2048, 2048], stray_sheet=[2048, 1024], dark=.07, spread=0., few=.7, depth=.45, wide=1.5, light=2.5, roots=1., ends_lone=None, singles=[], edge=None, each=1, spots=[], trim=[], shadow_round=0., shadow_out=.02, lone=11., near_skin=3.5, cap=32., scalp_grid=54)
# trim: [locks, inner or stray, which card, from, to], ...: that card keeps only so much of its width, 0 to 1, where one hair drawn along its edge hangs free; which card it is holds for the same settings only
# spread: of the shine, for curly hair (hair_strips.gdshaderinc); 0 where hair lies straight along its strand
# braids: for three-strand braids, the file woven.py writes; corners: of the tube, for each lobe of the weave (_under: of the thinner braids beneath the others); bend: degrees within one triangle beyond which it is cut in four; lobes: how many of them a picture shows, which
# then repeat; braid_fin: mm between the corners of its fins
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
            half=d[..., 2] / 510 * (.5 if g['soft'] else 1), tone=h[:, 0, 0] / 255, chance=h[:, 0, 1] / 255, kind=np.round(h[:, 0, 2] / 255 * 4).astype(int), cord=np.where(h[:, 3, 2] > 127, (h[:, 2, 0] * 256 + h[:, 2, 1]).astype(int), -1), long=h[:, 1, 3] / 510, follow=np.stack([h[:, 2, 0] * 256 + h[:, 2, 1], h[:, 2, 2] * 256 + h[:, 2, 3], h[:, 1, 2] / 255, h[:, 1, 3] / 510], 1).astype(float), soft=bool(g['soft'])))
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


def draw(shape, hairs, u, v, half_u, half_v, order, high=None):
    """Hairs, rows along each, as places on a picture SS times as fine, the later in `order` over the earlier, or the higher over the lower (1: on the outline; what lies far under it is left out) -> which hair, where along it and where across
    it each texel shows (-1: none)."""
    H, W = shape; top = np.full(H * W, -1e9, 'f4'); who = np.full(H * W, -1, 'i4'); down = np.zeros(H * W, 'f4'); side = np.zeros(H * W, 'f4'); R = u.shape[1]
    size = np.hypot(np.diff(u), np.diff(v)).sum(1).mean() * 1.6 * max(3, np.hypot(half_u, half_v).mean() * 3)                # of one hair, in spots
    for c in np.array_split(order, max(1, int(len(order) * size / 6e6), 0 if high is None else len(order) // 1200)):
        n = int(np.ceil(np.percentile(np.hypot(np.diff(u[c]), np.diff(v[c])).sum(1), 99) * 1.6)) + 1; m = max(3, int(np.ceil(np.percentile(np.hypot(half_u[c], half_v[c]), 99) * 2 * 1.5)) | 1)
        x = np.linspace(0, R - 1 - 1e-4, n); a = x.astype(int); f = (x - a)[None]; mix = lambda A: A[c][:, a] * (1 - f) + A[c][:, a + 1] * f; w = np.linspace(-1, 1, m)[None, None]
        U = (mix(u)[..., None] + mix(half_u)[..., None] * w); V_ = (mix(v)[..., None] + mix(half_v)[..., None] * w); i, j = np.floor(V_).astype(int), np.floor(U).astype(int); ok = (i >= 0) & (i < H) & (j >= 0) & (j < W); at = (i * W + j)[ok]
        if high is not None: up_ = np.broadcast_to(mix(high)[..., None], ok.shape)[ok].astype('f4'); np.maximum.at(top, at, up_); ok[ok] = (up_ >= top[at]) & (up_ > .82); at = (i * W + j)[ok]
        who[at] = np.broadcast_to(hairs[c][:, None, None], ok.shape)[ok]; down[at] = np.broadcast_to(x[None, :, None], ok.shape)[ok]; side[at] = np.broadcast_to(w, ok.shape)[ok]
    return who.reshape(shape), down.reshape(shape), side.reshape(shape)


def paint(who, down, side, g, frame):
    "what the texels show -> way and look, averaged down. frame(rows, cols) -> along, round, out at those texels"
    H, W = who.shape; i, j = np.nonzero(who >= 0); h = who[i, j]; a = down[i, j].astype(int); f = (down[i, j] - a)[:, None]; mix = lambda A: A[h, a] * (1 - f) + A[h, a + 1] * f
    way, out = nz(mix(g['way'])), nz(mix(g['out'])); n = nz(out - way * (out * way).sum(1, keepdims=True) * .7); n = nz(n + np.cross(way, n) * side[i, j][:, None] * .35); A, B, N = frame(i, j); dot = lambda x, y: (x * y).sum(1)
    along = dot(way, A); s = np.where(along < 0, -1, 1); cover = g['cover'][h] if 'cover' in g else np.ones(len(h)); val = np.stack([dot(n, B), dot(n, N), s * dot(way, B), s * dot(way, N), g['tone'][h], g['chance'][h], mix(g['block'][..., :1])[:, 0], np.ones(len(h)), cover], 1).astype('f4')
    F = np.zeros((H // SS * (W // SS), 9), 'f4'); k = i // SS * (W // SS) + j // SS
    for c in range(9): F[:, c] = np.bincount(k, val[:, c], len(F))
    F = F.reshape(H // SS, W // SS, 9); m = F[..., 7:8]; F[..., :7] /= np.maximum(m, 1); F = np.dstack([F[..., :7], F[..., 8] / SS / SS])
    some = F[..., 7] > 0; near = distance_transform_edt(~some, return_distances=False, return_indices=True); F[..., :7] = F[near[0], near[1]][..., :7]                     # no seams where there is no hair
    return F
def deeper(F, texel, much=1):
    "the depth of every texel against that of the hair within some mm"
    w = F[..., 7] + 1e-3; b = gaussian_filter(F[..., 6] * w, 4 / texel) / gaussian_filter(w, 4 / texel); F[..., 6] = np.clip((F[..., 6] - b) / 8 * much + .5, 0, 1); return F
def keep(name, F):
    byte = lambda x: (np.clip(x, 0, 1) * 255).round().astype('u1'); Image.fromarray(byte(F[..., :4] * .5 + .5), 'RGBA').save(f'{OUT}/{name}_way.png'); Image.fromarray(byte(F[..., 4:]), 'RGBA').save(f'{OUT}/{name}_look.png')


J, G, REST = read(); cords = [Cord(r) for r in REST]; WOVEN = np.load(K['braids']) if K['braids'] else None
if WOVEN is not None: cords = [woven.Braid(WOVEN, i, c) for i, c in enumerate(cords)]; print('braids lie off their bones by', np.percentile(np.concatenate([c.guide_off for c in cords]), [50, 99]).round(1), 'mm')
surfaces = []; L = np.array([c.long for c in cords])
def surface(name, atlas, soft, shadow, P, N, T, UV, block, follow, off, tris, tone=None):
    surfaces.append((dict(name=name, atlas=atlas, soft=soft, shadow=shadow, points=len(P), triangles=len(tris), toned=tone is not None), [np.asarray(x, '<f4') for x in (P / 1000, N, T, UV, block, follow, off) + (() if tone is None else (tone,))], np.asarray(tris, '<i4')))
    print(f'{name}: {len(tris)} triangles, {len(P)} points')
def join(parts): o = np.cumsum([0] + [len(p[0]) for p in parts]); return [np.concatenate([p[k] for p in parts]) for k in range(7)] + [np.concatenate([p[7] + a for p, a in zip(parts, o)])] + ([np.concatenate([p[8] for p in parts])] if len(parts[0]) > 8 else [])
def strip(rows, cols, flip=None):
    a = (np.arange(rows - 1)[:, None] * cols + np.arange(cols - 1)[None]); b, c, d = a + 1, a + cols, a + cols + 1; one = np.stack([a, c, b, b, c, d], -1); two = np.stack([a, c, d, a, d, b], -1); return (one if flip is None else np.where(flip[..., None], two, one)).reshape(-1, 3)

# ---- the cords
lock, loose = [dict(g) for g in G if (g['kind'] == 4).all()] if not K['loose'] else (None, None)
if loose and lock['soft']: lock, loose = loose, lock
combed = []
if WOVEN is not None:                                                                  # hair combed over the skin to the braids goes under the first one's name
    def part(g, k): return {a: (v[k] if isinstance(v, np.ndarray) else v) for a, v in g.items()}
    for g in (lock, next(g for g in G if (g['kind'] == 0).all())): off_ = np.stack([cords[0].tree.query(g['P'][:, x])[0] for x in (0, -1)], 1).max(1) > 1.6 * cords[0].R.max(); combed.append(part(g, (g['cord'] == 0) & off_))
    lock = part(lock, ~((lock['cord'] == 0) & (np.stack([cords[0].tree.query(lock['P'][:, x])[0] for x in (0, -1)], 1).max(1) > 1.6 * cords[0].R.max())))
if WOVEN is None and loose:
    for g in (lock, loose):
        n, R = g['P'].shape[:2]; s, f, r, fi = [np.zeros((n, R)) for _ in range(4)]
        for i, c in enumerate(cords): w = np.flatnonzero(g['cord'] == i); a = c.local(g['P'][w].reshape(-1, 3)); s[w], f[w], r[w], fi[w] = [x.reshape(-1, R) for x in a]
        g['s'], g['r'], g['f'], g['i'] = s, r, np.unwrap(f, axis=1), fi.astype(int)

# ---- twists: their outline is measured
def twists():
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
    return tubes, fins

# ---- braids: their weave is known, and a picture is laid out by its lobes, so that it fits every braid
def braids():
    W = K['size'] // 2; ROUND, EDGE, FIN, N = 256, 8, 192, K['lobes']; BAND = ROUND + 2 * EDGE + FIN + 16; atlas = np.zeros((K['size'], K['size'], 8), 'f4'); atlas[..., 4:7] = .5; PX = W / (N + 2); thick = np.array([c.R.max() for c in cords])
    lobes = np.array([c.q[-1] - c.q[0] for c in cords]); hand = np.array([c.fl for c in cords]); score = np.where(thick > np.median(thick) * .9, lobes, 0); best = np.concatenate([np.flatnonzero(hand == h)[np.argsort(-score[hand == h])[:K['drawn'] // 2]] for h in (1, -1)])     # a braid wears only pictures of its own hand
    tubes, fins = [], []; E = woven.outline(); rim = lambda q, f: map_coordinates(E, [q % 1 * len(E) - .5, (f / 2 / np.pi + .5) * E.shape[1] - .5], order=1, mode='grid-wrap')
    for e, i in enumerate(best):
        c = cords[i]; top, left = (e // 2) * BAND, (e % 2) * W; w = np.flatnonzero(lock['cord'] == i); q0 = np.floor(c.q[-1] - 1.5) - N - 1; assert q0 >= c.q[0] - 1, 'a braid too short to be drawn'; mm = (c.where(q0 + N + 2) - c.where(q0)) / W                                        # a texel
        g = lock; s, f, r, fi = [x.reshape(len(w), -1) for x in c.local(g['P'][w].reshape(-1, 3))]; k = r.max(1) > .55 * c.R[fi[:, 0]]; w, s, f, r, fi = w[k], s[k], f[k], r[k], fi[k]; f = np.unwrap(f, axis=1); u = (c.lobe(s) - q0) * PX * SS; per = ROUND * SS / 2 / np.pi; side = np.cross(g['way'][w], g['out'][w]); su = (side * c.t[fi]).sum(-1); sv = (side * (c.b[fi] * np.cos(f)[..., None] - c.n[fi] * np.sin(f)[..., None])).sum(-1)
        h_, w_ = (ROUND + 2 * EDGE) * SS, W * SS; v = (f[:, :1] + np.pi) % (2 * np.pi) + f - f[:, :1]; half = g['half'][w] * K['thick']; rad = np.maximum(r, 2.); three = lambda x: np.concatenate([x] * 3)
        who, down, sd = draw((h_, w_), three(w), three(u), np.concatenate([(v + a * 2 * np.pi) * per + EDGE * SS for a in (-1, 0, 1)]), three(half * su / mm * SS), three(half * sv / rad * per), np.arange(3 * len(w)), three(r / c.R[fi] / rim(c.lobe(s), f * c.fl)))
        def frame(a_, b_): fi = (a_ / SS - EDGE) / ROUND * 2 * np.pi - np.pi; p, t, n_, b2, _ = c.frame(c.where(q0 + b_ / SS / PX)); o = n_ * np.cos(fi)[:, None] + b2 * np.sin(fi)[:, None]; return t, np.cross(t, o), o
        F = paint(who, down, sd, g, frame); print('braid', i, 'of its tube is hair %.2f' % F[..., 7].mean(), 'a texel %.3f mm' % mm); atlas[top:top + h_ // SS, left:left + W] = deeper(F, mm)
        # the loose hairs of one plane: the flat side's, or the one across it
        g = loose; plane = np.pi / 2 * (e % 2); w = np.flatnonzero(g['cord'] == i); R = g['P'].shape[1]; s, f, r, fi = [x.reshape(len(w), R) for x in c.local(g['P'][w].reshape(-1, 3))]; k = (f[:, R // 2] - plane + np.pi / 4) % np.pi < np.pi / 2; w, s, fi = w[k], s[k], fi[k]
        h_ = FIN * SS; e_ = np.cos(plane) * c.n[fi] + np.sin(plane) * c.b[fi]; v = (((g['P'][w] - c.p[fi]) * e_).sum(-1) / K['fin_half'] * .5 + .5) * h_; side = nz(np.cross(g['way'][w], np.cross(c.t[fi], e_))); half = np.maximum(g['half'][w], .015)
        who, down, sd = draw((h_, w_), w, (c.lobe(s) - q0) * PX * SS, v, half * (side * c.t[fi]).sum(-1) / mm * SS, half * (side * e_).sum(-1) / (2 * K['fin_half']) * h_, rng.permutation(len(w)))
        def frame(a_, b_): p, t, n_, b2, _ = c.frame(c.where(q0 + b_ / SS / PX)); o = n_ * np.cos(plane) + b2 * np.sin(plane); return t, o, np.cross(o, t)
        y = top + ROUND + 2 * EDGE + 8; atlas[y:y + FIN, left:left + W] = deeper(paint(who, down, sd, g, frame), mm)
    keep('cords', atlas); tiles = [woven.tile(n, K['deeper']) for n in (K['corners'], K['corners_under'])]; fat = np.array([c.R.max() for c in cords]) > np.median(thick) * .9
    for i, c in enumerate(cords):
        tq, tf, tr, tt, far_out = tiles[0 if fat[i] else 1]; ends = [g['P'][g['cord'] == i].reshape(-1, 3) for g in (lock, loose)]; nb = np.concatenate([g['block'][g['cord'] == i].reshape(-1, 4) for g in (lock, loose)]); near = np.concatenate(ends); _, _, r, fi = c.local(near); ok = r > .6 * c.R[fi]; tree = cKDTree(near[ok]); nb = nb[ok]
        def shade(P): r, k = tree.query(P, k=48, workers=6); w_ = 1 / (r + .6)[..., None]; return (nb[k] * w_).sum(1) / w_.sum(1)
        mine = np.flatnonzero(hand[best] == c.fl); e = int(np.flatnonzero(best == i)[0]) if i in best else int(rng.choice(mine)); start = int(rng.integers(0, N)); k = np.arange(int(np.floor(c.q[0])) - 1, int(np.ceil(c.q[-1])) + 1)
        v_ = np.stack([np.broadcast_to(tt[None, ..., 0], (len(k), *tt.shape[:2])), k[:, None, None] + tt[None, ..., 1], np.broadcast_to((k + start)[:, None, None] % N - k[:, None, None], (len(k), *tt.shape[:2]))], -1).reshape(-1, 3)        # corner, lobe, how far its picture is from its place
        q = tq[v_[:, 0]] + v_[:, 1]; out_ = ((q < c.q[0]) | (q > c.q[-1])).reshape(-1, 3).all(1); v_ = v_.reshape(-1, 3, 3)[~out_]; v_, tri = np.unique(v_.reshape(-1, 3), axis=0, return_inverse=True); tri = tri.reshape(-1, 3); tri = tri[:, ::c.fl]; q, f, r, shift = tq[v_[:, 0]] + v_[:, 1], tf[v_[:, 0]], tr[v_[:, 0]], v_[:, 2]
        # where a braid bends sharply every triangle becomes four; at the edge of such a stretch the new corners stay on the old lines, so that nothing gapes
        T_ = c.frame(c.where(q))[1]; bent = np.stack([np.degrees(np.arccos(np.clip((T_[tri[:, a]] * T_[tri[:, (a + 1) % 3]]).sum(1), -1, 1))) for a in range(3)], 1).max(1) > K['bend']; X = tri[bent]; ed_ = np.sort(np.stack([X, np.roll(X, -1, 1)], -1), -1).reshape(-1, 2); ed_, at_, many = np.unique(ed_, axis=0, return_inverse=True, return_counts=True); m0 = len(q) + at_.reshape(-1, 3); line = np.r_[np.zeros(len(q), bool), many < 2]; old = len(q)
        half_ = lambda x: x[ed_].mean(1); q, f, shift = [np.r_[x, half_(x)] for x in (q, f, shift)]; r = np.r_[r, far_out(q[old:], f[old:])]; tri = np.concatenate([tri[~bent], np.stack([X[:, 0], m0[:, 0], m0[:, 2]], 1), np.stack([m0[:, 0], X[:, 1], m0[:, 1]], 1), np.stack([m0[:, 2], m0[:, 1], X[:, 2]], 1), m0])
        s = c.where(q); f = f * c.fl; p, t, n_, b, place = c.frame(s); r = np.interp(s, c.at, c.R) * r * K['fuller']; tip = q > c.q[-1]; r[tip] = .15; o = n_ * np.cos(f)[:, None] + b * np.sin(f)[:, None]; P = p + o * r[:, None] + t * (.8 * tip)[:, None]; P[line] = P[ed_].mean(1)[line[old:]]
        top, left = (e // 2) * BAND, (e % 2) * W; uv = np.stack([(left + np.clip((q + shift + 1) * PX, 1, W - 1)) / K['size'], (top + EDGE + (f + np.pi) / 2 / np.pi * ROUND) / K['size']], -1); fo = lambda place: np.stack([np.full(len(place), i), place, np.full(len(place), 2.), np.full(len(place), c.long / 1000)], -1)
        tubes.append([P, o, np.c_[t, np.ones(len(P))], uv, shade(P), fo(place), np.c_[(P - p) / 1000, np.zeros(len(P))], tri])
        for a in (0, 1):                                                               # its fins; a picture that repeats is cut where it begins again
            y = int(rng.choice(np.flatnonzero((hand[best] == c.fl) & (np.arange(len(best)) % 2 == a)))); plane = np.pi / 2 * a; x0 = c.q[0] + .0; cut = np.arange(x0, c.q[-1], N); top, left = (y // 2) * BAND + ROUND + 2 * EDGE + 8, (y % 2) * W
            for b0 in cut:
                b1 = min(b0 + N, c.q[-1] + .9); long_ = c.where(b1) - c.where(b0); m = max(1, int(round(long_ / K['braid_fin']))) + 1; q = np.linspace(b0, b1, m); s = c.where(q); p, t, n_, b, place = c.frame(s); p = p + t * (np.maximum(q - c.q[-1], 0) * 7)[:, None]; d = n_ * np.cos(plane) + b * np.sin(plane)
                P = np.stack([p - d * K['fin_half'], p + d * K['fin_half']], 1); NN = np.repeat(np.cross(d, t)[:, None], 2, 1); T = np.concatenate([np.repeat(t[:, None], 2, 1), np.ones((m, 2, 1))], -1)
                uv = np.stack(np.broadcast_arrays(((left + np.clip((q - b0 + 1) * PX, 1, W - 1)) / K['size'])[:, None], (top + np.array([.5, FIN - .5])[None]) / K['size']), -1); at = np.stack([p - d * 5.5, p + d * 5.5], 1)
                fins.append([P.reshape(-1, 3), NN.reshape(-1, 3), T.reshape(-1, 4), uv.reshape(-1, 2), shade(at.reshape(-1, 3)), np.repeat(fo(place)[:, None], 2, 1).reshape(-1, 4), np.c_[(P - p[:, None]).reshape(-1, 3) / 1000, np.zeros(2 * m)], strip(m, 2)])
    return tubes, fins


A = Head(STAGE)
def along_edge(P, e, much=1.):
    "which hairs run along the edge of the hair towards the face; those further in stay in their locks as well, or a slit would open"
    if not e: return np.zeros(len(P), bool)
    from scipy.ndimage import label
    def cell(p): d = nz(p - np.array([0, 60., -8])); return ((np.degrees(np.arctan2(-d[..., 0], -d[..., 2])) % 360) * 2).astype(int) % 720, ((np.degrees(np.arcsin(d[..., 1].clip(-1, 1))) + 90) * 2).astype(int).clip(0, 359)
    f = np.linspace(0, 1, 8)[:, None, None, None]; x, y = cell((P[:, :-1][None] * (1 - f) + P[:, 1:][None] * f).reshape(-1, 3)); some = np.zeros((360, 720), bool); some[y, x] = True; L = label(~some)[0]; far = distance_transform_edt(L != L[180, 360]) / 2
    x, y = cell(P); return ((far[y, x] < e[4] * much) & (x > e[0] * 2) & (x < e[1] * 2) & (y > e[2] * 2 + 180) & (y < e[3] * 2 + 180)).sum(1) >= 3
def trimmed(name, parts):
    "the cards that are to be narrower; they stay where they are, and so does the picture on them"
    for what, i, a, b in K['trim']:
        if what != name: continue
        for k in (0, 3, 4, 6): x = np.array(parts[i][k], float); l, r = x[::2].copy(), x[1::2].copy(); x[::2], x[1::2] = l + (r - l) * a, l + (r - l) * b; parts[i][k] = x
    return parts
def hanging():
    "loose hair: the locks, what lies beneath them, the strays; and what is left for the skin's own picture"
    import types; lib = types.SimpleNamespace(draw=draw, paint=paint, deeper=lambda F, t: deeper(F, t, K['depth']), keep=keep, strip=strip, SS=SS, light=K['light'], roots=K['roots'], over=lambda p: A.at(p.reshape(-1, 3))[1].reshape(p.shape[:-1])); R = 22
    off = lambda g: A.at(g['P'].reshape(-1, 3))[1].reshape(g['P'].shape[:2]); every = [locks.rows(g, R) for g in G]; hard = locks.pile([g for g in every if not g['soft']]); soft = locks.pile([g for g in every if g['soft']])
    # where hairs are so few that one sees between them, a picture that is there or not would be a solid ribbon: they go with the strays, which are blended
    r = np.stack([cKDTree(np.concatenate([hard['P'][:, q], soft['P'][:, q]])).query(hard['P'][:, q], k=151, workers=6)[0][:, -1] for q in (R * 2 // 3, R * 5 // 6)]).min(0); low = (np.percentile(off(hard), 85, axis=1) < K['near_skin']) & (hard['long'] < .045); lone = ((r > K['lone']) | (r > K['lone'] * .6) & low) & (hard['kind'] != 0); print('hairs with few others by them', int(lone.sum()), 'of', len(lone), 'how near the 150th is', np.percentile(r, [10, 50, 90, 98]).round(1), flush=True)
    moved = {k: v.copy() for k, v in locks.part(hard, lone).items()}; moved['kind'][:] = 2; soft = locks.pile([soft, moved]); hard = locks.part(hard, ~lone); h = off(soft); near = ((np.percentile(h, 85, axis=1) < K['near_skin']) | (soft['kind'] == 3)) & (soft['long'] < .045); print('soft hairs', len(near), 'near the skin', int(near.sum()))
    wisp = None
    if K['singles'] or K['edge']: end = hard['P'][:, [0, -1]]; own = np.any([((end > a) & (end < b)).all(2).any(1) for a, b in K['singles']] + [along_edge(hard['P'], K['edge'])], axis=0); wisp = locks.part(hard, own); hard = locks.part(hard, ~own | along_edge(hard['P'], K['edge']) & ~along_edge(hard['P'], K['edge'], .4)); print('hairs kept single', int(own.sum()))
    near_by = cKDTree(hard['P'][:, 1::2].reshape(-1, 3)); every_ = hard['block'][:, 1::2].reshape(-1, 4)
    def shade(p): r, i = near_by.query(p, k=10, workers=6); w = 1 / (r + .3)[..., None]; return (every_[i] * w).sum(1) / w.sum(1)
    h_ = off(hard); under = hard['kind'] == 0; hard['tone'] = np.clip(hard['tone'] - K['dark'] * under, 0, 1); out = []; ends = []
    for name, g, hi, n, drawn, size, thick, few, least, most, tilt, sunk in (('locks', locks.part(hard, ~under), h_[~under], K['locks'], K['drawn'], K['sheet'], K['thick'], K['few'], 2., 9., K['tilt'], 0.), ('inner', locks.part(hard, under), h_[under], K['inner'], K['drawn_inner'], [1024, 1024], K['thick_inner'], 1., 3., 16., 0., 1.8), ('stray', locks.part(soft, ~near), h[~near], int(np.clip((~near).sum() / K['stray'], 120, 500)), K['drawn_stray'], K['stray_sheet'], 1.5, 1., 2., 9., K['tilt'], 0.)):
        if n and len(g['P']):
            made, tips = locks.cards(name, g, hi, shade, rng, lib, min(n, len(g['P']) // 3), drawn, size, thick, few, least, most, tilt, sunk, K['turn'], K['gap'], K['layer'], crossed=name == 'stray', wide=K['wide'] if name == 'inner' else 1.); out.append((name, join(trimmed(name, made))))
            if name != 'stray': ends.append((name, join(trimmed(name, tips))))
    if wisp: surface_last.append(('single', join(locks.cards('single', wisp, off(wisp), shade, rng, lib, int(len(wisp['P']) / K['each']), 14, [1024, 256], 1.5, 1., .3, 2., 0., 0., K['turn'] * (1 if K['edge'] else 1.5), K['gap'] * (.4 if K['edge'] else 1.5), K['layer'])[0])))
    # the skin's picture also takes the roots of all hair, as the published ones do: no bald skin shows between two locks
    return out, ends, locks.rows(locks.part(soft, near), 9), locks.roots(hard, K['cap'], 9)


surface_last = []
if K['loose']:
    tufts, ends, short, cap = hanging(); sparse = np.ones(len(short['P']), bool)
    for name, part_ in tufts[:-1]: surface(name, name, False, True, *part_)
else: tubes, fins = twists() if WOVEN is None else braids(); surface('tubes', 'cords', False, True, *join(tubes))

# ---- the short hair on the skin: one picture of it all, laid flat from above and behind
if not K['loose']: short = next(g for g in G if (g['kind'] == 3).all()); sparse = rng.random(len(short['P'])) < K['few']
if combed:                                                                             # the same picture takes the combed hair; all with as many places along them
    def same(g, R=9): x = np.linspace(0, g['P'].shape[1] - 1, R); a = np.minimum(x.astype(int), g['P'].shape[1] - 2); f = x - a; return {k: (v[:, a] * (1 - f).reshape(-1, *[1] * (v.ndim - 2)) + v[:, a + 1] * f.reshape(-1, *[1] * (v.ndim - 2)) if k in ('P', 'out', 'way', 'block', 'half') else v) for k, v in g.items()}
    all_ = [same(g) for g in (short, *combed)]; fills = np.r_[np.zeros(sum(len(g['P']) for g in all_[:-1]), bool), np.ones(len(all_[-1]['P']), bool)]; short = {k: np.concatenate([g[k] for g in all_]) for k in ('P', 'out', 'way', 'block', 'half', 'tone', 'chance')}; sparse = np.r_[sparse, np.ones(len(short['P']) - len(sparse), bool)]
C, AX = np.array([0, 60., -8]), nz(np.array([0, .94, -.35])); E1 = np.array([1., 0, 0]); E2 = np.cross(AX, E1); WIDE = np.radians(K['scalp_angle']); Q = K['scalp_size']
def flat(p): d = nz(p - C); r = np.arccos(np.clip(d @ AX, -1, 1)) / WIDE; x, y = d @ E1, d @ E2; h = np.maximum(np.hypot(x, y), 1e-9); return np.stack([.5 + .5 * r * x / h, .5 + .5 * r * y / h], -1)
def up(uv): q = (uv - .5) * 2; r = np.linalg.norm(q, axis=-1, keepdims=True); d = q / np.maximum(r, 1e-9); r = r * WIDE; return AX * np.cos(r) + (E1 * d[..., :1] + E2 * d[..., 1:]) * np.sin(r)
def on_skin(name, short, soft, Q, grid, lift, least):
    "hair that lies on the skin, as one shell of grid x grid places; least: as how much of a place a hair counts that covers less of it (0: each as all)"
    P = short['P']; mid = P[:, P.shape[1] // 2]; few_ = max(1, min(9, len(mid) // 3000)); grown = cKDTree(mid[::few_]); skin = np.flatnonzero((grown.query(A.P, workers=6)[0] < 2.5) | (not soft and np.any([np.linalg.norm(A.P - s[:3], axis=1) < s[3] for s in K['spots']] or [np.zeros(len(A.P), bool)], axis=0))); D = cKDTree(nz(A.P[skin] - C)); M = grid; lin = np.linspace(0, 1, M + 1); uv = np.stack(np.meshgrid(lin, lin), -1); way = up(uv)
    r, k = D.query(way.reshape(-1, 3), k=12, workers=6); w = 1 / (r + .004)[..., None] ** 2; w /= w.sum(1, keepdims=True); S, N = (A.P[skin][k] * w).sum(1), nz((A.PN[skin][k] * w).sum(1)); far = r[:, 0] * 90
    bare = S; nn, off, _ = A.at(mid[::few_]); r, k = grown.query(S, k=60, workers=6); high = np.clip(np.median(off[k], 1), 0, 1.6) * .6 + lift; S = S + N * high[:, None]
    if not soft and K['spots']: by = np.any([np.linalg.norm(S - s[:3], axis=1) < s[3] + 4 for s in K['spots']], axis=0); S[by] += N[by] * np.clip(.7 - A.at(S[by])[1], 0, 3)[:, None]; print('the shell raised in the places given by', (.7 - A.at(bare[by])[1]).max().round(1))     # between its corners it runs straight, and there under the skin
    eps = 1e-3; T = (up(uv + [eps, 0]) - up(uv - [eps, 0])).reshape(-1, 3); T = nz(T - N * (T * N).sum(1, keepdims=True))
    off = A.at(mid)[1]; side = np.cross(short['way'], short['out']); F0 = flat(P) * Q * SS; F1 = flat(P + side * short['half'][..., None]) * Q * SS - F0
    if least: short['cover'] = np.clip(short['half'].mean(1) * least * 10 / (2 * WIDE * 90 / Q / SS), least, 1)
    who, down, sd = draw((Q * SS, Q * SS), np.arange(len(P)), F0[..., 0], F0[..., 1], F1[..., 0], F1[..., 1], (lambda o: o[sparse[o]] if soft else o)(np.argsort(off)))
    N_, T_ = N.reshape(M + 1, M + 1, 3), T.reshape(M + 1, M + 1, 3)
    def frame(i, j):
        y, x = i / SS / Q * M, j / SS / Q * M; a, b = y.astype(int).clip(0, M - 1), x.astype(int).clip(0, M - 1); f, g = (y - a)[:, None], (x - b)[:, None]; mix = lambda X: (X[a, b] * (1 - g) + X[a, b + 1] * g) * (1 - f) + (X[a + 1, b] * (1 - g) + X[a + 1, b + 1] * g) * f
        n = nz(mix(N_)); t = nz(mix(T_)); return t, np.cross(t, n), n
    F = paint(who, down, sd, short, frame)
    if not soft and K['spots']:
        q = (np.arange(Q) + .5) / Q * M; y, x = [v.ravel() for v in np.meshgrid(q, q, indexing='ij')]; a, b = y.astype(int), x.astype(int); f, g = (y - a)[:, None], (x - b)[:, None]; S_ = S.reshape(M + 1, M + 1, 3); at = (S_[a, b] * (1 - g) + S_[a, b + 1] * g) * (1 - f) + (S_[a + 1, b] * (1 - g) + S_[a + 1, b + 1] * g) * f
        for s in [s for s in K['spots'] if s[4]]: F[(np.linalg.norm(at - s[:3], axis=1) < s[3]).reshape(Q, Q), 7] = 1
    texel = 2 * WIDE * 90 / Q; keep(name, deeper(F, texel)); print(name, 'picture: %.3f mm a texel,' % texel, 'hair on %.2f of it' % (F[..., 7] > 0).mean())
    cell = np.add.reduceat(np.add.reduceat(F[..., 7], (np.arange(M) * Q // M), 0), (np.arange(M) * Q // M), 1); tris = strip(M + 1, M + 1).reshape(M, M, 2, 3)[cell > 2].reshape(-1, 3); q = bare[tris]; q = np.concatenate([q, (q + q[:, [1, 2, 0]]) / 2, q.mean(1, keepdims=True)], 1); tris = tris[np.abs(A.at(q.reshape(-1, 3))[1]).reshape(-1, 7).max(1) < 1.8];    # none across the gap behind an ear
    print('the shell lies off the hair by', np.percentile(far[np.unique(tris)], [50, 99]).round(1))
    on_top = (off >= np.median(off[cKDTree(mid[::2]).query(mid, k=24, workers=6)[1] * 2], 1)) & ~fills if combed else np.ones(len(P), bool)     # what is seen of combed hair is the upper half
    bt = cKDTree(mid[on_top]); r, k = bt.query(S, k=80, workers=6); w = 1 / (r + .8)[..., None]; block = (short['block'][on_top, P.shape[1] // 2][k] * w).sum(1) / w.sum(1); used, tris = np.unique(tris, return_inverse=True); tris = tris.reshape(-1, 3); z = np.zeros((len(used), 4))
    surface(name, name, soft, False, S[used], N[used], np.c_[T[used], np.ones(len(used))], uv.reshape(-1, 2)[used], block[used], z, z, tris, None if soft else np.full(len(used), .5 - K['dark'] * .5 if K['loose'] else .5))
on_skin('scalp', short, True, Q, K['scalp_grid'], K['lift'], .3 if K['loose'] else .5 if combed else 0)
if K['loose']: on_skin('cap', cap, False, 1024, 44, .1, 0)
if K['loose']:
    for name, part_ in ends: surface('tips', name, True, False, *part_)     # the last of every lock once more, see-through: hair thins out towards its end, a cut-out picture only stops
    surface('fins', tufts[-1][0], True, False, *tufts[-1][1])
    for name, part_ in surface_last: surface(name, name, True, False, *part_)
else: surface('fins', 'cords', True, False, *join(fins))
with open(OUT + '/cards.bin', 'wb') as f:
    for _, a, t in surfaces: [f.write(x.tobytes()) for x in a]; f.write(t.tobytes())
json.dump(dict(spread=K['spread'], loose=bool(K['loose']), **{k: K[k] for k in ('ends_lone', 'shadow_round', 'shadow_out') if K.get(k) and K.get('shadow_round' if k == 'shadow_out' else k)}, surfaces=[s[0] for s in surfaces]), open(OUT + '/cards.json', 'w')); print('all', sum(s[0]['triangles'] for s in surfaces), 'triangles')
