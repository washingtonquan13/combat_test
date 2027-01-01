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
    def __init__(s, g, w, tilt, least, most):
        s.w = w; P = g['P'][w]; R = P.shape[1]; m = P.mean(0); t = nz(np.gradient(m, axis=0)); beyond = max(np.percentile(dot(P[:, -1] - m[-1], t[-1]), 92), 0); before = max(-np.percentile(dot(P[:, 0] - m[0], t[0]), 10), 0)
        step = np.linalg.norm(np.diff(m, axis=0), axis=1); at = np.r_[0, np.cumsum(step)]; s.long = max(at[-1] + beyond + before, 1.); full = np.r_[-before, at, at[-1] + beyond]; line = np.r_[[m[0] - t[0] * before], m, [m[-1] + t[-1] * beyond]]
        x = np.linspace(-before, at[-1] + beyond, R); s.m = np.stack([np.interp(x, full, line[:, c]) for c in range(3)], 1); s.t = nz(np.gradient(s.m, axis=0)); s.f = (at + before) / s.long
        n = np.stack([np.interp(x, full, np.r_[q[:1], q, q[-1:]]) for q in g['out'][w].mean(0).T], 1); n = nz(n - s.t * dot(n, s.t)[:, None]); n = nz(gaussian_filter1d(n, 1.5, axis=0, mode='nearest')); n = nz(n - s.t * dot(n, s.t)[:, None])
        b = np.cross(s.t, n); s.n = n * np.cos(tilt) + b * np.sin(tilt); s.b = np.cross(s.t, s.n)
        d = P - m; fr = [np.stack([np.interp(s.f, np.linspace(0, 1, R), q[:, c]) for c in range(3)], 1) for q in (s.t, s.b, s.n)]; s.along = s.f[None] + dot(d, fr[0][None]) / s.long; s.x = dot(d, fr[1][None]); s.z = dot(d, fr[2][None])
        half = np.interp(np.linspace(0, 1, R), s.f, np.percentile(np.abs(s.x), 94, axis=0)); s.half = np.clip(gaussian_filter1d(half, 1., mode='nearest') + .25, least, most)
        s.cover = (g['half'][w].mean() * 2 * len(w)) / (2 * s.half.mean()); o = ((P - m) ** 2).sum((1, 2)).argmin(); s.follow = g['follow'][w[o]]
    def rows(s, turn, gap, least=3, most=14):
        "where along it its corners go: more of them where it bends"
        R = len(s.t); x = np.linspace(0, 1, R); cost = np.degrees(np.arccos(np.clip(dot(s.t[1:], s.t[:-1]), -1, 1))) / turn + s.long / (R - 1) / gap; c = np.r_[0, np.cumsum(cost)]; n = int(np.clip(round(c[-1]) + 1, least, most)); return np.interp(np.linspace(0, c[-1], n), c, x)


def cards(name, g, high, shade, rng, lib, n, drawn, size, thick, few, least, most, tilt, sunk, turn, gap, flat):
    """All hairs g as n cards and a picture of `drawn` of them -> the parts of a surface. high: how far each place of each hair is off the skin, mm. shade(places): the light
    there, asked where a card's corners really are, as it runs straight between them and may lie higher than its hairs. thick, few: the hairs are drawn so much wider and so many of them: hair drawn one by one was never thinner than
    1.2 pixels, and a picture of true hairs looks like felt beside it. sunk: mm towards the skin."""
    X = np.c_[g['P'][:, ::3].reshape(len(g['P']), -1), high[:, ::3] * flat]; who = alike(X, n, rng); o = np.argsort(who, kind='stable'); ends = np.searchsorted(who[o], np.arange(who.max() + 2)); R = g['P'].shape[1]
    L = [Lock(g, o[a:b], rng.normal(0, np.radians(tilt)), least, most) for a, b in zip(ends[:-1], ends[1:])]
    # those most like each other share a picture
    like = np.array([[np.log(l.long) * 2.5, np.log(l.half.mean()) * 1.5, np.log(l.cover + .02) * 1.5, (l.half[-4:].mean() - l.half[:4].mean()) / l.half.mean()] for l in L]); weight = np.array([l.long * l.half.mean() for l in L]); k = alike(np.repeat(like, np.clip(weight / np.median(weight), 1, 8).astype(int), 0), min(drawn, len(L)), rng)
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
    texel = .1
    while lay(texel) is None: texel *= 1.02
    spot = lay(texel); SS = lib.SS; sheet = np.zeros((H, W, 8), 'f4'); sheet[..., 4:7] = .5; grid = np.linspace(0, 1, R)
    for q, (x, y, w, h) in spot.items():
        l = L[models[q]]; some = np.flatnonzero(rng.random(len(l.w)) < few) if len(l.w) > 12 else np.arange(len(l.w)); u = (PAD + l.along * (w - 2 * PAD)) * SS; hw = np.interp(l.along.clip(0, 1), grid, l.half); v = (.5 * h + l.x / hw * (h / 2 - PAD)) * SS; way = g['way'][l.w]; side = nz(np.cross(way, l.n[np.clip((l.along * (R - 1)).round().astype(int), 0, R - 1)])); half = g['half'][l.w] * thick
        fi = np.clip((l.along * (R - 1)).round().astype(int), 0, R - 1); who_, down, sd = lib.draw((h * SS, w * SS), np.arange(len(l.w)), u, v, half * dot(side, l.t[fi]) / l.long * (w - 2 * PAD) * SS, half * dot(side, l.b[fi]) / hw * (h / 2 - PAD) * SS, some[np.argsort(l.z.mean(1)[some])])
        def frame(i, j): a = np.clip(((j / SS - PAD) / (w - 2 * PAD)).clip(0, 1) * (R - 1), 0, R - 1).round().astype(int); return l.t[a], l.b[a], l.n[a]
        sheet[y:y + h, x:x + w] = lib.deeper(lib.paint(who_, down, sd, part(g, l.w), frame), texel)
    lib.keep(name, sheet); parts = []
    for i, l in enumerate(L):
        x, y, w, h = spot[wears[i]]; e = l.rows(turn, gap); c = len(e); mix = lambda A: np.stack([np.interp(e, grid, A[:, d]) for d in range(A.shape[1])], 1); p, t, b, nn = mix(l.m), nz(mix(l.t)), nz(mix(l.b)), nz(mix(l.n)); hw = np.interp(e, grid, l.half); p = p - nn * sunk; P = np.stack([p - b * hw[:, None], p + b * hw[:, None]], 1)
        uv = np.stack(np.broadcast_arrays(((x + PAD + e * (w - 2 * PAD)) / W)[:, None], ((y + np.array([PAD, h - PAD])) / H)[None]), -1); two = lambda A: np.repeat(A[:, None], 2, 1).reshape(-1, A.shape[1]); tip = np.interp(e, l.f, grid)
        parts.append([P.reshape(-1, 3), two(nn), np.c_[two(t), np.ones(2 * c)], uv.reshape(-1, 2), shade((P + nn[:, None] * .8).reshape(-1, 3)), np.tile(l.follow, (2 * c, 1)), np.c_[(P - p[:, None]).reshape(-1, 3) / 1000, np.repeat(tip, 2)], lib.strip(c, 2)])
    half = np.array([l.half.mean() for l in L]); print(f'{name}: {len(g["P"])} hairs in {len(L)} locks, {len(models)} drawn at {texel:.3f} mm a texel; half as wide as', np.percentile(half, [5, 50, 95]).round(1), 'mm, thick', np.percentile([l.z.std() * 2 for l in L], [50, 95]).round(1), 'sheet filled %.2f' % (sheet[..., 7] > .3).mean(), flush=True)
    return parts
