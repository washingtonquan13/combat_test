"""Textures of the ground slam (scenes/vfx/ground_slam/), all made here from noise; nothing is taken from another game.
  python -I tools/vfx/make_ground_slam_textures.py OUTDIR
writes raw arrays; then
  godot --headless --path . -s res://tools/vfx/pack_ground_slam_textures.gd -- OUTDIR
packs them into assets/vfx/ground_slam/*.res (16-bit heights: 8 bits stair-steps the crack walls).
  plates  1024 half   height of stone plates, 0 in the seams, tiles
  gravel  512  half   overlapping angular gravel, tiles
  rock    1024 rgba8  normal xy, occlusion, tone of broken rock, tiles
  puff    1024 rgba8  2x2 dust puffs: normal xy, light through, density
"""
import sys
import numpy as np
from scipy.ndimage import gaussian_filter
from scipy.spatial import cKDTree

OUT = sys.argv[1]
rng = np.random.default_rng(27)


def grid(n):
    a = (np.arange(n) + 0.5) / n
    return np.meshgrid(a, a)  # x, y


def fbm(n, base, octaves, gain=0.5, seed=0):
    """Tiling noise, about -1..1: filtered spectrum per octave."""
    r = np.random.default_rng(seed)
    out = np.zeros((n, n)); amp = 1.0; total = 0.0
    x, y = grid(n)
    for o in range(octaves):
        f = base * 2 ** o
        g = r.uniform(0, 2 * np.pi, (f, f))
        xi, yi = np.floor(x * f).astype(int), np.floor(y * f).astype(int)
        xf, yf = x * f - xi, y * f - yi
        s = lambda t: t * t * t * (t * (t * 6 - 15) + 10)
        def c(i, j):
            a = g[(yi + j) % f, (xi + i) % f]
            return np.cos(a) * (xf - i) + np.sin(a) * (yf - j)
        u, v = s(xf), s(yf)
        out += amp * ((c(0, 0) * (1 - u) + c(1, 0) * u) * (1 - v) + (c(0, 1) * (1 - u) + c(1, 1) * u) * v)
        total += amp * 0.7; amp *= gain
    return out / total


def points(k, jitter, seed):
    r = np.random.default_rng(seed)
    i, j = np.meshgrid(np.arange(k), np.arange(k))
    return (np.stack([i.ravel(), j.ravel()], 1) + 0.5 + r.uniform(-jitter, jitter, (k * k, 2))) / k


def cells(x, y, pts):
    """Per pixel: nearest cell, and distance to the nearest border (true bisector distance), tiling."""
    m = len(pts)
    tiled = np.concatenate([pts + [i, j] for i in (-1, 0, 1) for j in (-1, 0, 1)])
    q = np.stack([np.mod(x, 1).ravel(), np.mod(y, 1).ravel()], 1)
    _, idx = cKDTree(tiled).query(q, k=5, workers=4)
    a = tiled[idx[:, 0]]
    d = np.full(len(q), 9.0)
    for n in range(1, 5):
        b = tiled[idx[:, n]]
        e = b - a
        d = np.minimum(d, ((0.5 * (a + b) - q) * e).sum(1) / np.linalg.norm(e, axis=1))
    return (idx[:, 0] % m).reshape(x.shape), d.reshape(x.shape), (q - a).reshape(*x.shape, 2)


def plates(n=1024):
    x, y = grid(n)
    # Broken edges: the borders are warped, coarse then fine.
    wx = x + 0.05 * fbm(n, 3, 6, 0.55, 1); wy = y + 0.05 * fbm(n, 3, 6, 0.55, 2)
    k = 6
    who, d, off = cells(wx, wy, points(k, 0.8, 3))
    r = np.random.default_rng(4)
    level = r.uniform(0.42, 1.0, k * k)[who]
    tilt = r.normal(0, 1.0, (k * k, 2))[who]
    big = np.clip(d * k / 0.42, 0, 1)
    # Pieces within a plate, whose seams only open towards its rim.
    who2, d2, off2 = cells(wx + 0.01 * fbm(n, 16, 3, 0.6, 5), wy + 0.01 * fbm(n, 16, 3, 0.6, 6), points(19, 0.45, 7))
    piece = r.uniform(0, 1, 19 * 19)[who2]
    small = np.clip(d2 * 19 / 0.16, 0, 1)
    rim = 1 - np.clip(big / 0.75, 0, 1)
    h = level * big ** 0.75 * (1 + 0.9 * (tilt * off).sum(-1) * k * 0.35)
    h *= 1 - rim * (0.55 * (1 - small) + 0.45 * piece)
    # Some plates are snapped across.
    who3, d3, _ = cells(wx + 0.02 * fbm(n, 12, 4, 0.6, 8), wy + 0.02 * fbm(n, 12, 4, 0.6, 10), points(9, 0.8, 11))
    h *= 0.55 + 0.45 * np.clip(d3 * 9 / 0.035, 0, 1)
    h *= 1 + 0.10 * fbm(n, 32, 4, 0.6, 9)
    h = np.clip(h, 0, None)
    return np.clip(h / np.percentile(h, 99.5), 0, 1)


def gravel(n=512):
    x, y = grid(n)
    h = np.zeros((n, n))
    for k, size, seed in ((7, 1.0, 20), (12, 0.8, 21), (21, 0.6, 22), (38, 0.42, 23)):
        who, d, off = cells(x + 0.004 * fbm(n, 16, 4, 0.6, seed), y + 0.004 * fbm(n, 16, 4, 0.6, seed + 50), points(k, 0.48, seed))
        r = np.random.default_rng(seed + 9)
        lift = r.uniform(-0.15, 0.55, k * k)[who]
        tilt = r.normal(0, 0.5, (k * k, 2))[who]
        face = size * (lift + (tilt * off).sum(-1) * k * 0.45 + 0.35 * np.clip(d * k / 0.2, 0, 1))
        h = np.maximum(h, face)
    h += 0.03 * fbm(n, 32, 3, 0.6, 30)
    lo, hi = np.percentile(h, [1, 99.5])
    return np.clip((h - lo) / (hi - lo), 0, 1)


def normal_of(h, strength):
    gx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * 0.5 * strength
    gy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * 0.5 * strength
    l = np.sqrt(gx * gx + gy * gy + 1)
    return -gx / l, -gy / l


def rock(n=1024):
    x, y = grid(n)
    h = np.zeros((n, n))
    for k, amp, seed in ((5, 1.0, 40), (13, 0.42, 41), (31, 0.17, 42)):
        w = 0.35 / k
        who, d, off = cells(x + w * fbm(n, 8, 5, 0.6, seed), y + w * fbm(n, 8, 5, 0.6, seed + 60), points(k, 0.48, seed))
        r = np.random.default_rng(seed + 3)
        h += amp * (r.uniform(0, 0.6, k * k)[who] + (r.normal(0, 0.5, (k * k, 2))[who] * off).sum(-1) * k * 0.6)
    h += 0.16 * fbm(n, 24, 5, 0.62, 45)
    h = gaussian_filter(h, 0.9, mode='wrap')
    nx, ny = normal_of(h, n / 26.0)
    ao = np.ones((n, n))
    for s in (3, 9, 26):
        ao -= 0.75 * np.clip(gaussian_filter(h, s, mode='wrap') - h, 0, 1)
    tone = 0.5 + 0.28 * fbm(n, 4, 6, 0.6, 46) + 0.12 * (h - h.mean())
    return np.stack([nx * 0.5 + 0.5, ny * 0.5 + 0.5, np.clip(ao, 0, 1), np.clip(tone, 0, 1)], -1)


def puffs(n=512):
    """Four torn puffs of dust: a few soft billows dragged apart by strong turbulence, so no round ball is left."""
    out = np.zeros((n * 2, n * 2, 4))
    a = np.linspace(-1, 1, n); x, y = np.meshgrid(a, a)
    for q in range(4):
        r = np.random.default_rng(70 + q)
        wx = x + 0.34 * fbm(n, 2, 6, 0.6, 80 + q); wy = y + 0.34 * fbm(n, 2, 6, 0.6, 90 + q)
        d = np.zeros((n, n))
        for _ in range(26):
            ang = r.uniform(0, 2 * np.pi); far = 0.5 * r.uniform(0, 1) ** 0.6; s = r.uniform(0.14, 0.34)
            cx, cy = np.cos(ang) * far, np.sin(ang) * far
            d += r.uniform(0.4, 1.0) * np.exp(-((wx - cx) ** 2 + (wy - cy) ** 2) / (s * s) * 1.6)
        d *= np.clip(1.0 + 0.9 * fbm(n, 5, 6, 0.62, 100 + q), 0.05, None)
        d *= np.clip((1 - np.hypot(x, y)) / 0.4, 0, 1) ** 1.2
        z = gaussian_filter(np.sqrt(d), 3.0)
        gy, gx = np.gradient(z, 2 / n)
        gx, gy = gx * 0.24, gy * 0.24
        l = np.sqrt(gx * gx + gy * gy + 1)
        ao = np.clip(1 - 1.6 * np.clip(gaussian_filter(z, 16) - z, 0, 1), 0.3, 1)
        j, i = divmod(q, 2)
        out[j * n:(j + 1) * n, i * n:(i + 1) * n] = np.stack([-gx / l * 0.5 + 0.5, -gy / l * 0.5 + 0.5, ao, 1 - np.exp(-d * 0.75)], -1)
    return np.clip(out, 0, 1)


p, g, k, u = plates(), gravel(), rock(), puffs()
print('plates 10/50/90', np.percentile(p, [10, 50, 90]).round(2), 'gravel', np.percentile(g, [10, 50, 90]).round(2))
p.astype('<f2').tofile(f'{OUT}/plates.raw'); g.astype('<f2').tofile(f'{OUT}/gravel.raw')
for name, t in (('rock', k), ('puff', u)): (t * 255 + 0.5).astype(np.uint8).tofile(f'{OUT}/{name}.raw')
if '--look' in sys.argv:
    from PIL import Image
    im = lambda a: Image.fromarray((np.clip(a, 0, 1) * 255).astype(np.uint8)).resize((640, 640))
    s = Image.new('RGB', (1920, 1280))
    s.paste(im(p), (0, 0)); s.paste(im(g), (640, 0)); s.paste(im(k[..., :3]), (1280, 0)); s.paste(im(k[..., 3]), (0, 640))
    s.paste(im(u[..., 3]), (640, 640)); s.paste(im(u[..., :3]), (1280, 640)); s.save(f'{OUT}/look.jpg')
