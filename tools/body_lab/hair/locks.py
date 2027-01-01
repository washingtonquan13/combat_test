"""Hair that hangs loose -> flat cards, for picture_cards.py with loose=1. The published way (Auto Hair Card Extraction, arXiv 2505.18805; Unreal's card
generator works alike): hairs that run alike are grouped by k-means into locks; each lock becomes a flat strip along the mean of its hairs, as wide as
they spread, lying with the hair's own outside; some locks are drawn and the others wear the picture of the one most like them.
Ours: how high a hair lies over the skin counts when grouping, so that locks are thin and lie in layers as the hair does."""
import numpy as np
from scipy.ndimage import gaussian_filter1d
from scipy.spatial import cKDTree
nz = lambda a: a / np.maximum(np.linalg.norm(a, axis=-1, keepdims=True), 1e-9); dot = lambda a, b: (a * b).sum(-1)


def rows(g, R):
    "the same hairs with R places along each"
    n = g['P'].shape[1]; x = np.linspace(0, n - 1, R); a = np.minimum(x.astype(int), n - 2); f = x - a
    return {k: (v[:, a] * (1 - f).reshape(-1, *[1] * (v.ndim - 2)) + v[:, a + 1] * f.reshape(-1, *[1] * (v.ndim - 2)) if k in ('P', 'out', 'way', 'block', 'half') else v) for k, v in g.items()}
def roots(g, mm, R):
    "the first so many mm of each"
    n = g['P'].shape[1]; many = np.clip(mm / 1000 / np.maximum(g['long'], 1e-3), 0, 1) * (n - 1); x = np.linspace(0, 1, R)[None] * many[:, None]; a = np.minimum(x.astype(int), n - 2); f = x - a; k = np.arange(len(x))[:, None]
    return {q: (v[k, a] * (1 - f).reshape(-1, R, *[1] * (v.ndim - 2)) + v[k, a + 1] * f.reshape(-1, R, *[1] * (v.ndim - 2)) if q in ('P', 'out', 'way', 'block', 'half') else v) for q, v in g.items()}
def pile(gs): return {k: np.concatenate([g[k] for g in gs]) for k in gs[0] if k != 'soft'}
def part(g, k): return {a: v[k] for a, v in g.items()}


def alike(X, n, rng, turns=14):
    "k-means -> which group each is in"
    X = X.astype('f4'); M = X[rng.choice(len(X), n, False)].copy(); own = (X ** 2).sum(1)
    for t in range(turns):
        who = np.concatenate([((M ** 2).sum(1) - 2 * X[i:i + 8192] @ M.T).argmin(1) for i in range(0, len(X), 8192)]); many = np.bincount(who, minlength=n)
        S = np.stack([np.bincount(who, X[:, c], n) for c in range(X.shape[1])], 1); M = (S / np.maximum(many, 1)[:, None]).astype('f4'); none = np.flatnonzero(many == 0)
        if len(none): M[none] = X[rng.choice(len(X), len(none), False)]
    return np.unique(who, return_inverse=True)[1]


class Lock:
    "one group of hairs: its middle line, its frame, how wide it is, and where each hair lies in it"
    def __init__(s, g, w, tilt, least, most, wide):
        s.w = w; P = g['P'][w]; R = P.shape[1]; m = P.mean(0); t = nz(np.gradient(m, axis=0)); beyond = max(np.percentile(dot(P[:, -1] - m[-1], t[-1]), 98), 0); beyond = min(beyond, 20); before = np.clip(-np.percentile(dot(P[:, 0] - m[0], t[0]), 10), 0, 2)
        step = np.linalg.norm(np.diff(m, axis=0), axis=1); at = np.r_[0, np.cumsum(step)]; s.long = max(at[-1] + beyond + before, 1.); full = np.r_[-before, at, at[-1] + beyond]; line = np.r_[[m[0] - t[0] * before], m, [m[-1] + t[-1] * beyond]]
        x = np.linspace(-before, at[-1] + beyond, R); s.m = np.stack([np.interp(x, full, line[:, c]) for c in range(3)], 1); s.t = nz(np.gradient(s.m, axis=0)); s.f = (at + before) / s.long
        n = np.stack([np.interp(x, full, np.r_[q[:1], q, q[-1:]]) for q in g['out'][w].mean(0).T], 1); n = nz(n - s.t * dot(n, s.t)[:, None]); n = nz(gaussian_filter1d(n, 1.5, axis=0, mode='nearest')); n = nz(n - s.t * dot(n, s.t)[:, None])
        b = np.cross(s.t, n); s.n = n * np.cos(tilt) + b * np.sin(tilt); s.b = np.cross(s.t, s.n)
        d = P - m; fr = [np.stack([np.interp(s.f, np.linspace(0, 1, R), q[:, c]) for c in range(3)], 1) for q in (s.t, s.b, s.n)]; s.along = s.f[None] + dot(d, fr[0][None]) / s.long; s.x = dot(d, fr[1][None]); s.z = dot(d, fr[2][None])
        half = np.interp(np.linspace(0, 1, R), s.f, np.percentile(np.abs(s.x), 96, axis=0)); s.half = np.clip(gaussian_filter1d(half, 1., mode='nearest') * wide + .3, least, most)
        s.cover = (g['half'][w].mean() * 2 * len(w)) / (2 * s.half.mean()); s.follow = np.stack([g['follow'][w[np.abs(s.x - side * s.half.mean()).mean(1).argmin()]] for side in (-1, 1)]); s.tone = g['tone'][w].mean()
    def rows(s, turn, gap, least=3, most=20):
        "where along it its corners go: more of them where it bends"
        R = len(s.t); x = np.linspace(0, 1, R); cost = np.degrees(np.arccos(np.clip(dot(s.t[1:], s.t[:-1]), -1, 1))) / turn + s.long / (R - 1) / gap; near = np.clip(18 - x[:-1] * s.long, 0, s.long / (R - 1)); cost = cost + near / max(near.sum(), 1e-6); c = np.r_[0, np.cumsum(cost)]; n = int(np.clip(round(c[-1]) + 1, least, most)); return np.interp(np.linspace(0, c[-1], n), c, x)


def cards(name, g, high, shade, rng, lib, n, drawn, size, thick, few, least, most, tilt, sunk, turn, gap, flat, crossed=False, wide=1.):
    """All hairs g as n cards and a picture of `drawn` of them -> the parts of a surface. high: how far each place of each hair is off the skin, mm. shade(places): the light
    there, asked where a card's corners really are, as it runs straight between them and may lie higher than its hairs. thick, few: the hairs are drawn so much wider and so many of them: hair drawn one by one was never thinner than
    1.2 pixels, and a picture of true hairs looks like felt beside it. sunk: mm towards the skin, and every root a little more, or the blunt
    ends of the cards show along the parting. wide: so much wider than its hairs, for those that are to close what is open between others. crossed: every
    other card stands on its edge, for hairs that are to show beyond the outline; locks that hang before the face get both, and are as full from every side. Each edge of a card goes with the hair nearest to it, or locks that swing apart would open slits."""
    X = np.c_[g['P'][:, ::3].reshape(len(g['P']), -1), high[:, ::3] * flat]; who = alike(X, n, rng); o = np.argsort(who, kind='stable'); ends = np.searchsorted(who[o], np.arange(who.max() + 2)); R = g['P'].shape[1]
    lean = lambda i: rng.normal(0, np.radians(tilt)) + (np.pi / 2 * (i % 2) if crossed else 0); thick_ones = lambda w: crossed and np.median(g['kind'][w]) == 2
    L = [Lock(g, o[a:b], lean(j), least, most, wide) for i, (a, b) in enumerate(zip(ends[:-1], ends[1:])) for j in ((0, 1) if thick_ones(o[a:b]) else (i,))]; bends = [np.degrees(np.arccos(np.clip(dot(l.t[1:], l.t[:-1]), -1, 1))).sum() for l in L]; far, wild = np.percentile([l.long for l in L], 95) * 1.6, np.percentile(bends, 95) * 1.8; L = [l for l, q in zip(L, bends) if l.long < far and q < wild]     # a hair gone wild would only make the picture coarse for all
    # those most like each other share a picture
    like = np.array([[np.log(l.long) * 2.5, np.log(l.half.mean()) * 1.5, np.log(l.cover + .02) * 3, (l.half[-4:].mean() - l.half[:4].mean()) / l.half.mean()] for l in L]); weight = np.array([l.long * l.half.mean() for l in L]); k = alike(np.repeat(like, np.clip(weight / np.median(weight), 1, 8).astype(int), 0), min(drawn, len(L)), rng)
    rep = np.repeat(np.arange(len(L)), np.clip(weight / np.median(weight), 1, 8).astype(int)); mid = np.stack([like[rep[k == q]].mean(0) for q in range(k.max() + 1)]); models = np.unique([((like - m) ** 2).sum(1).argmin() for m in mid]); wears = ((like[:, None] - like[models][None]) ** 2).sum(-1).argmin(1)
    # the sheet: every picture a strip from root to tip, as fine as all fit
    W, H = size; PAD = 4
    def lay(texel):
        x = y = tall = 0; out = {}
        for q in sorted(range(len(models)), key=lambda q: -L[models[q]].half.max()):
            l = L[models[q]]; w, h = int(l.long / texel) + 2 * PAD, int(2 * l.half.max() / texel) + 2 * PAD
            if w > W: return None
            if x + w > W: x, y, tall = 0, y + tall, 0
            out[q] = (x, y, w, h); x += w; tall = max(tall, h)
            if y + h > H: return None
        return out
    texel = .1; usual = np.median([l.cover for l in L]); print('hairs over each other', np.percentile([l.cover for l in L], [2, 10, 25, 50, 90]).round(2), 'on thin locks', np.mean([len(l.w) < 20 for l in L]).round(2))
    while lay(texel) is None: texel *= 1.02
    spot = lay(texel); SS = lib.SS; sheet = np.zeros((H, W, 8), 'f4'); sheet[..., 4:7] = .5; grid = np.linspace(0, 1, R)
    for q, (x, y, w, h) in spot.items():
        l = L[models[q]]; full = min(1., (l.cover / usual) ** .7); some = np.flatnonzero(rng.random(len(l.w)) < 1 - (1 - few) * full) if len(l.w) > 12 else np.arange(len(l.w)); u = (PAD + l.along * (w - 2 * PAD)) * SS; hw = np.interp(l.along.clip(0, 1), grid, l.half); v = (.5 * h + l.x / hw * (h / 2 - PAD)) * SS; way = g['way'][l.w]; side = nz(np.cross(way, l.n[np.clip((l.along * (R - 1)).round().astype(int), 0, R - 1)])); half = g['half'][l.w] * (1 + (thick - 1) * full * np.clip(1.6 - 1.6 * np.linspace(0, 1, R), 0, 1))                # a thin lock stays thin: one sees through it
        fi = np.clip((l.along * (R - 1)).round().astype(int), 0, R - 1); who_, down, sd = lib.draw((h * SS, w * SS), np.arange(len(l.w)), u, v, half * dot(side, l.t[fi]) / l.long * (w - 2 * PAD) * SS, half * dot(side, l.b[fi]) / hw * (h / 2 - PAD) * SS, some[np.argsort(l.z.mean(1)[some])])
        def frame(i, j): q = ((j / SS - PAD) / (w - 2 * PAD)).clip(0, 1) * (R - 1); a = np.minimum(q.astype(int), R - 2); f = (q - a)[:, None]; return [nz(A[a] * (1 - f) + A[a + 1] * f) for A in (l.t, l.b, l.n)]     # as smooth as the card's own, or the sheen falls into tiles
        sheet[y:y + h, x:x + w] = lib.deeper(lib.paint(who_, down, sd, part(g, l.w), frame), texel)
    lib.keep(name, sheet); parts = []; tips = []
    for i, l in enumerate(L):
        x, y, w, h = spot[wears[i]]; e = l.rows(turn, gap); c = len(e); mix = lambda A: np.stack([np.interp(e, grid, A[:, d]) for d in range(A.shape[1])], 1); p, t, b, nn = mix(l.m), nz(mix(l.t)), nz(mix(l.b)), nz(mix(l.n)); hw = np.interp(e, grid, l.half); p = p - nn * (sunk + 1.2 * np.clip(1 - e * l.long / 6, 0, 1)[:, None]); P = np.stack([p - b * hw[:, None], p + b * hw[:, None]], 1)
        if not crossed: P = P - nn[:, None] * np.clip(lib.over(P) - lib.over(p)[:, None], 0, hw[:, None] ** 2 / (20 if sunk else 60))[..., None]                     # a flat card on a round head: its corners come down to where its middle is
        if sunk: P = p[:, None] + (P - p[:, None]) * np.where(lib.over(P) - lib.over(p)[:, None] > 1.5, .25, 1)[..., None]                    # and where it stands on edge, as round an ear, it is narrow, or it shows beyond the outline
        uv = np.stack(np.broadcast_arrays(((x + PAD + e * (w - 2 * PAD)) / W)[:, None], ((y + np.array([PAD, h - PAD])) / H)[None]), -1); two = lambda A: np.repeat(A[:, None], 2, 1).reshape(-1, A.shape[1]); tip = np.interp(e, l.f, grid)
        root = np.clip(1.5 - e * l.long / 20, 0, 1) * (not crossed) * lib.roots      # in a parting one sees the topmost hairs, which are lit; the mean of all there is black
        parts.append([P.reshape(-1, 3), two(nn), np.c_[two(t), np.ones(2 * c)], uv.reshape(-1, 2), shade((P + nn[:, None] * (lib.light + 4 * (sunk > 0) + 5 * root)[:, None, None]).reshape(-1, 3)) - np.repeat(root, 2)[:, None] * [1.1, 0, 0, 0], np.tile(l.follow, (c, 1)), np.c_[(P - p[:, None]).reshape(-1, 3) / 1000, np.repeat(tip, 2)], lib.strip(c, 2), np.full(2 * c, np.clip(l.tone - L[models[wears[i]]].tone, -.5, .5) + .5)])
        k = 2 * min(max(np.searchsorted(e, .5) - 1, 0), c - 2); tips.append([a[k:] for a in parts[-1][:7]] + [lib.strip(c - k // 2, 2), parts[-1][8][k:]])
    print('locks differ in tone by', np.std([l.tone for l in L]).round(3)); half = np.array([l.half.mean() for l in L]); print(f'{name}: {len(g["P"])} hairs in {len(L)} locks, {len(models)} drawn at {texel:.3f} mm a texel; half as wide as', np.percentile(half, [5, 50, 95]).round(1), 'mm, long', np.percentile([l.long for l in L], [5, 50, 100]).round(), 'mm, thick', np.percentile([l.z.std() * 2 for l in L], [50, 95]).round(1), 'sheet filled %.2f' % (sheet[..., 7] > .3).mean(), flush=True)
    return parts, tips
