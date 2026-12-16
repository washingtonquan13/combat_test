"""Bake the Hydrosphere lab textures with numpy.

Every texture here is generated from scratch (seeded noise, FFT ocean, Worley cells,
rasterised strokes). They are made to match the look and the measured statistics of the
textures the PoE2 Hydrosphere materials use, not copied from them.

Usage: python -I bake_textures.py <out_dir>
"""
import sys
import os
import numpy as np
from PIL import Image

RNG = np.random.default_rng(7151)


# ---------------------------------------------------------------- helpers
def save(name, arr, out):
    a = np.clip(arr, 0.0, 1.0)
    if a.ndim == 2:
        img = Image.fromarray((a * 255 + 0.5).astype(np.uint8), "L")
    elif a.shape[2] == 3:
        img = Image.fromarray((a * 255 + 0.5).astype(np.uint8), "RGB")
    else:
        img = Image.fromarray((a * 255 + 0.5).astype(np.uint8), "RGBA")
    img.save(os.path.join(out, name + ".png"))


def kgrid(n):
    k = np.fft.fftfreq(n) * n
    return np.meshgrid(k, k, indexing="xy")


def spectral_noise(n, lo, hi, power=1.0, aniso=(1.0, 1.0), seed=None):
    """Tileable band-limited noise: white noise filtered in the frequency domain."""
    rng = RNG if seed is None else np.random.default_rng(seed)
    kx, ky = kgrid(n)
    k = np.hypot(kx * aniso[0], ky * aniso[1])
    amp = np.where((k >= lo) & (k <= hi), 1.0 / np.maximum(k, 1.0) ** power, 0.0)
    f = np.fft.fft2(rng.standard_normal((n, n))) * amp
    a = np.real(np.fft.ifft2(f))
    return (a - a.mean()) / (a.std() + 1e-9)


def fbm(n, base=2, octaves=6, gain=0.5, seed=None, aniso=(1.0, 1.0)):
    rng = RNG if seed is None else np.random.default_rng(seed)
    out = np.zeros((n, n))
    amp = 1.0
    f = base
    for _ in range(octaves):
        out += amp * spectral_noise(n, f, f * 2, 0.0, aniso, int(rng.integers(1 << 30)))
        amp *= gain
        f *= 2
    return (out - out.mean()) / out.std()


def match(a, mean, std):
    return (a - a.mean()) / (a.std() + 1e-9) * std + mean


def worley(n, cells, seed=None, warp=None):
    """Tileable Worley F1, F2 (distances in cell units)."""
    rng = RNG if seed is None else np.random.default_rng(seed)
    pts = rng.random((cells, cells, 2))
    y, x = np.mgrid[0:n, 0:n] / n * cells
    if warp is not None:
        x = x + warp[0]
        y = y + warp[1]
    ix = np.floor(x).astype(int)
    iy = np.floor(y).astype(int)
    f1 = np.full((n, n), 9.0)
    f2 = np.full((n, n), 9.0)
    for oy in (-1, 0, 1):
        for ox in (-1, 0, 1):
            cx = ix + ox
            cy = iy + oy
            p = pts[cy % cells, cx % cells]
            d = np.hypot(cx + p[..., 0] - x, cy + p[..., 1] - y)
            f2 = np.where(d < f1, f1, np.minimum(f2, d))
            f1 = np.minimum(f1, d)
    return f1, f2


def perlin(n, period, seed, wx=None, wy=None, period_y=None):
    """Tileable 2D gradient (Perlin) noise: `period` lattice cells across (period_y down, default the same),
    quintic fade. wx, wy: optional domain warp in texture widths."""
    py = period if period_y is None else period_y
    rng = np.random.default_rng(seed)
    ang = rng.random((py, period)) * 2 * np.pi
    gxv, gyv = np.cos(ang), np.sin(ang)
    y, x = np.mgrid[0:n, 0:n] / n
    if wx is not None:
        x = x + wx
        y = y + wy
    x, y = x * period, y * py
    x0 = np.floor(x).astype(int)
    y0 = np.floor(y).astype(int)
    fx, fy = x - x0, y - y0

    def dot(ix, iy, dx, dy):
        ix, iy = ix % period, iy % py
        return gxv[iy, ix] * dx + gyv[iy, ix] * dy

    u = fx * fx * fx * (fx * (fx * 6 - 15) + 10)
    v = fy * fy * fy * (fy * (fy * 6 - 15) + 10)
    a = dot(x0, y0, fx, fy) * (1 - u) + dot(x0 + 1, y0, fx - 1, fy) * u
    b = dot(x0, y0 + 1, fx, fy - 1) * (1 - u) + dot(x0 + 1, y0 + 1, fx - 1, fy - 1) * u
    return a * (1 - v) + b * v


def pfbm(n, period, octaves, gain, seed, wx=None, wy=None, ridged=False, period_y=None):
    """Octaves of Perlin noise ("render clouds"); ridged = 1 - 2|noise| per octave (creases)."""
    py = period if period_y is None else period_y
    out = np.zeros((n, n))
    amp = 1.0
    for o in range(octaves):
        v = perlin(n, period << o, seed + o, wx, wy, py << o)
        out += amp * ((1 - 2 * np.abs(v)) if ridged else v)
        amp *= gain
    return out


def blur(a, sigma):
    n = a.shape[0]
    kx, ky = kgrid(n)
    g = np.exp(-(kx ** 2 + ky ** 2) * (2 * np.pi ** 2) * (sigma / n) ** 2)
    if a.ndim == 2:
        return np.real(np.fft.ifft2(np.fft.fft2(a) * g))
    return np.stack([np.real(np.fft.ifft2(np.fft.fft2(a[..., c]) * g)) for c in range(a.shape[2])], -1)


def normal_from_height(h, strength):
    gx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * 0.5 * strength
    gy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * 0.5 * strength
    nz = 1.0 / np.sqrt(gx ** 2 + gy ** 2 + 1.0)
    return np.stack([-gx * nz, gy * nz, nz], -1) * 0.5 + 0.5


def stroke(canvas, pts, width, value):
    """Rasterise a poly-line of points (pixel coords) with soft round caps."""
    n = canvas.shape[0]
    for (x0, y0), (x1, y1), w in zip(pts[:-1], pts[1:], width):
        r = int(np.ceil(w + 2))
        xa, xb = int(min(x0, x1)) - r, int(max(x0, x1)) + r + 1
        ya, yb = int(min(y0, y1)) - r, int(max(y0, y1)) + r + 1
        xa, ya = max(xa, 0), max(ya, 0)
        xb, yb = min(xb, n), min(yb, n)
        if xa >= xb or ya >= yb:
            continue
        yy, xx = np.mgrid[ya:yb, xa:xb]
        dx, dy = x1 - x0, y1 - y0
        L2 = dx * dx + dy * dy + 1e-9
        t = np.clip(((xx - x0) * dx + (yy - y0) * dy) / L2, 0, 1)
        d = np.hypot(xx - (x0 + t * dx), yy - (y0 + t * dy))
        v = np.clip(w + 0.5 - d, 0, 1) * value
        canvas[ya:yb, xa:xb] = np.maximum(canvas[ya:yb, xa:xb], v)


def disc(canvas, x, y, r, value):
    n = canvas.shape[0]
    R = int(np.ceil(r + 2))
    xa, xb = max(int(x) - R, 0), min(int(x) + R + 1, n)
    ya, yb = max(int(y) - R, 0), min(int(y) + R + 1, n)
    if xa >= xb or ya >= yb:
        return
    yy, xx = np.mgrid[ya:yb, xa:xb]
    d = np.hypot(xx - x, yy - y)
    canvas[ya:yb, xa:xb] = np.maximum(canvas[ya:yb, xa:xb], np.clip(r + 0.5 - d, 0, 1) * value)


# ---------------------------------------------------------------- ocean set (StormyWater)
# Radial power profiles measured on the PoE2 originals (fraction of the channel's variance per band of
# cycles per texture; band edges below). Only these statistics are taken from the originals: every map
# is generated from my own wave field and then shaped band by band to the same profile.
BAND_EDGES = [0, 1, 1.5, 2, 3, 4, 6, 8, 12, 16, 24, 32, 48, 64, 96, 128, 192, 256, 512]
PROFILE = {
    "p_r": [0.0000, 0.5619, 0.0000, 0.1724, 0.1063, 0.1011, 0.0152, 0.0227, 0.0075, 0.0051, 0.0018, 0.0013, 0.0006, 0.0008, 0.0006, 0.0009, 0.0006, 0.0011],
    "p_g": [0.0209, 0.1597, 0.6073, 0.0467, 0.0528, 0.0784, 0.0075, 0.0157, 0.0041, 0.0034, 0.0009, 0.0007, 0.0003, 0.0003, 0.0002, 0.0003, 0.0002, 0.0005],
    "p_b": [0.0162, 0.2489, 0.4738, 0.0745, 0.0647, 0.0835, 0.0093, 0.0174, 0.0048, 0.0038, 0.0011, 0.0008, 0.0003, 0.0002, 0.0001, 0.0001, 0.0002, 0.0003],
    "n_r": [0.0000, 0.0588, 0.0002, 0.0485, 0.0683, 0.1303, 0.0365, 0.1089, 0.0704, 0.1010, 0.0749, 0.0953, 0.0663, 0.0738, 0.0344, 0.0225, 0.0042, 0.0049],
    "n_g": [0.0023, 0.0228, 0.1795, 0.0210, 0.0511, 0.1189, 0.0312, 0.1124, 0.0620, 0.0957, 0.0601, 0.0788, 0.0535, 0.0622, 0.0276, 0.0159, 0.0022, 0.0024],
    "n_b": [0.0013, 0.0101, 0.0397, 0.0372, 0.0372, 0.0690, 0.0539, 0.0757, 0.0766, 0.0991, 0.0796, 0.1221, 0.0855, 0.1024, 0.0517, 0.0376, 0.0096, 0.0108],
    "c_r": [0.0032, 0.0384, 0.1750, 0.0519, 0.0557, 0.1453, 0.0444, 0.1045, 0.0640, 0.0871, 0.0516, 0.0556, 0.0354, 0.0385, 0.0197, 0.0178, 0.0064, 0.0051],
    "c_g": [0.0103, 0.0967, 0.2960, 0.1025, 0.0677, 0.1550, 0.0473, 0.0683, 0.0370, 0.0394, 0.0208, 0.0202, 0.0114, 0.0113, 0.0055, 0.0051, 0.0023, 0.0031],
    # muddle_double.dds (512^2), measured 2026-12-16; bands past 256 cycles absent (zero).
    "md_r": [0.4467, 0.0737, 0.1313, 0.1400, 0.0695, 0.0896, 0.0203, 0.0161, 0.0057, 0.0041, 0.0013, 0.0009, 0.0003, 0.0002, 0.0002, 0.0002, 0.0001, 0.0],
    "md_g": [0.6679, 0.1104, 0.0290, 0.0652, 0.0341, 0.0604, 0.0142, 0.0106, 0.0036, 0.0025, 0.0009, 0.0006, 0.0002, 0.0002, 0.0001, 0.0001, 0.0001, 0.0],
    "md_b": [0.5048, 0.2059, 0.0064, 0.1240, 0.0727, 0.0449, 0.0164, 0.0146, 0.0043, 0.0034, 0.0010, 0.0008, 0.0002, 0.0002, 0.0001, 0.0001, 0.0001, 0.0],
    "md_a": [0.5334, 0.0671, 0.0176, 0.1948, 0.0718, 0.0737, 0.0172, 0.0141, 0.0046, 0.0031, 0.0010, 0.0007, 0.0002, 0.0002, 0.0001, 0.0002, 0.0001, 0.0],
    "c_b": [0.0039, 0.0339, 0.1774, 0.0509, 0.0716, 0.1747, 0.0573, 0.1073, 0.0654, 0.0853, 0.0471, 0.0542, 0.0288, 0.0235, 0.0068, 0.0042, 0.0024, 0.0047],
}


def shape_radial(a, profile):
    """Rescale each radial band of a's spectrum so its share of the variance matches profile.
    A real radial gain keeps the phases, so maps made from one wave field stay aligned."""
    n = a.shape[0]
    kx, ky = kgrid(n)
    r = np.hypot(kx, ky)
    F = np.fft.fft2(a - a.mean())
    P = np.abs(F) ** 2
    tot = P.sum()
    g = np.zeros((n, n))
    want = np.array(profile) / np.sum(profile)
    for (lo, hi), w in zip(zip(BAND_EDGES[:-1], BAND_EDGES[1:]), want):
        m = (r > lo) & (r <= hi)
        have = P[m].sum() / tot
        if have > 1e-12:
            g[m] = np.sqrt(w / have)
    return np.real(np.fft.ifft2(F * g))


def ocean_set(out, n=1024):
    """Recipe (worked out from the originals, 2026-12-16): one Tessendorf FFT ocean makes every map.
    ocean_p = choppy displacement (x, y) + height, ocean_norm = its slopes, cuspmap = foam from the fold
    (Jacobian) of the choppy displacement: the original's foam sits on that ocean's crests (corr -0.69 with
    P.B) and its thin crossing filaments are the Jacobian's fold lines; ocean_bubbles is the same foam
    blurred (corr 0.82 with the blurred cusp R). All four are 1024^2 like the originals."""
    kx, ky = kgrid(n)
    k = np.hypot(kx, ky)
    k[0, 0] = 1.0
    # Wind along +y: k^-4 power with cos^2 spreading (small floor), short-wave cut-off at 90 cycles.
    spec = 1.0 / k ** 4 * ((np.maximum(ky, 0) / k) ** 2 + 0.02) * np.exp(-(k / 90.0) ** 2)
    spec[0, 0] = 0
    rng = np.random.default_rng(5)
    H = (rng.standard_normal((n, n)) + 1j * rng.standard_normal((n, n))) * np.sqrt(spec / 2)
    ifft = lambda F: np.real(np.fft.ifft2(F))
    h = ifft(H)
    dx = ifft(-1j * kx / k * H)
    dy = ifft(-1j * ky / k * H)
    # P: choppy displacement xy + height, shaped to the measured profiles, mean 0.5, std (0.021, 0.040, 0.075).
    # Height sign chosen so the foam below anti-correlates with B as in the original (-0.69).
    P = np.stack([match(shape_radial(dx, PROFILE["p_r"]), 0.5, 0.021),
                  match(shape_radial(dy, PROFILE["p_g"]), 0.5, 0.040),
                  match(shape_radial(h, PROFILE["p_b"]), 0.5, 0.075)], -1)
    save("ocean_p", P, out)
    # Normal map from the wave field's own slopes, each channel shaped to its measured profile.
    gx = ifft(1j * kx * H)
    gy = ifft(1j * ky * H)
    nr = shape_radial(-gx, PROFILE["n_r"])
    ng = shape_radial(gy, PROFILE["n_g"])
    sl = np.hypot(nr / nr.std() * 0.135, ng / ng.std() * 0.198) * 2.0
    nb = shape_radial(-sl, PROFILE["n_b"])
    N = np.stack([match(nr, 0.5, 0.135), match(ng, 0.5, 0.198), np.clip(match(nb, 0.930, 0.059), 0, 1)], -1)
    save("ocean_norm", N, out)
    # Jacobian of x + lam*D: J = (1 + lam Dxx)(1 + lam Dyy) - (lam Dxy)^2, derivatives in units of their std.
    dxx, dyy, dxy = ifft(kx * kx / k * H), ifft(ky * ky / k * H), ifft(kx * ky / k * H)
    s = np.sqrt(dxx.var() + dyy.var())
    lam = 1.5
    J = (1 + lam * dxx / s) * (1 + lam * dyy / s) - (lam * dxy / s) ** 2
    # R: fresh cusp foam, (J_88% - J)^1.4: thin filaments on the fold lines, 12% of the map bare.
    f = np.clip(np.quantile(J, 0.88) - J, 0, None) ** 1.4
    R = np.clip(f / np.quantile(f, 0.99) * 0.59, 0, 1)
    # G: older foam: the fold field spread out (blur 16 px) plus a share of the fresh foam, log-normal shaped.
    fg = np.clip(np.quantile(J, 0.97) - J, 0, None)
    broad = blur(fg, 16.0)
    G = 0.3 * (R - R.mean()) / R.std() + (broad - broad.mean()) / broad.std()
    G = np.exp(0.25 * G / G.std())
    # B: thickness, dark where the folds are, light elsewhere.
    fb = np.clip(blur(np.clip(np.quantile(J, 0.85) - J, 0, None) ** 1.2, 2.5), 0, None)
    B = 1 - 0.40 * (fb / np.quantile(fb, 0.99)) ** 1.5
    save("cusp", np.stack([R, match(G, 0.128, 0.058), np.clip(B, 0, 1)], -1), out)
    # Foam colour: an approximation. The original (gushing_water_colour) looks photographed or simulated, so no
    # generator recipe exists; this is mottled Perlin fbm, lightly warped and stretched along x, with 35% ridged
    # creases, matched to its value histogram (mean .591, std .117) with its horizontal streak orientation.
    wx = pfbm(n, 4, 5, 0.5, 80) * 0.04
    wy = pfbm(n, 4, 5, 0.5, 81) * 0.04

    def mottled(seed):
        base = pfbm(n, 8, 7, 0.72, seed, wx, wy, period_y=12)
        rid = pfbm(n, 8, 6, 0.65, seed + 50, wx, wy, ridged=True, period_y=16)
        return base + 0.35 * rid / rid.std() * base.std()

    fc = mottled(90)
    foam = match(fc, 0.591, 0.117)
    save("foam_colour", np.stack([foam, foam, foam, match(mottled(190) + 0.5 * fc, 0.437, 0.137)], -1), out)
    # Interior bubbles: the cusp foam blurred 8 px plus 30% of independent 8 px noise, greyscale like the original.
    other = blur(np.random.default_rng(9).standard_normal((n, n)), 8.0)
    U = blur(R, 8.0)
    U = (U - U.mean()) / U.std() + 0.3 * other / other.std()
    U = np.exp(0.05 * U / U.std())
    save("ocean_bubbles", match(U, 0.235, 0.079), out)


# ---------------------------------------------------------------- splash line drawing
def splash_strokes(n, seed, ring=False):
    rng = np.random.default_rng(seed)
    c = np.zeros((n, n))
    cx = n / 2
    cy = n / 2 if ring else n * 0.3
    count = 260 if not ring else 160
    for _ in range(count):
        if ring:
            ang = rng.uniform(0, 2 * np.pi)
            r0 = rng.uniform(0.22, 0.32) * n
        else:
            # crescent: the PoE splash opens upward, strokes fan from a U shape
            # crescent: a U of sheet along the lower half, filaments flying outward/up
            ang = rng.uniform(0.0, np.pi)
            r0 = rng.uniform(0.18, 0.36) * n
        x, y = cx + np.cos(ang) * r0, cy + np.sin(ang) * r0
        L = rng.uniform(0.06, 0.22) * n
        steps = 24
        d = np.array([np.cos(ang), -np.sin(ang) if not ring else np.sin(ang)])
        if not ring:
            # along the U, bending upward and outward
            tang = np.array([-np.sin(ang), np.cos(ang)]) * (1 if rng.random() > 0.5 else -1)
            radial = np.array([np.cos(ang), np.sin(ang)])
            d = 0.6 * tang + 0.8 * radial + np.array([0, -0.5])
            d = d / np.linalg.norm(d)
        pts = [(x, y)]
        curl = rng.normal(0, 0.12)
        for i in range(steps):
            th = curl * (1 if i < steps / 2 else -1)
            d = np.array([d[0] * np.cos(th) - d[1] * np.sin(th), d[0] * np.sin(th) + d[1] * np.cos(th)])
            x += d[0] * L / steps
            y += d[1] * L / steps
            pts.append((x, y))
        w = np.linspace(rng.uniform(0.6, 1.6), 0.25, len(pts) - 1)
        stroke(c, pts, w, rng.uniform(0.55, 1.0))
        # droplets at the tip
        for _ in range(rng.integers(0, 3)):
            disc(c, x + rng.normal(0, 4), y + rng.normal(0, 4), rng.uniform(0.6, 2.2), rng.uniform(0.6, 1.0))
    return c


def splash_set(out, n=256):
    c = splash_strokes(n, 501)
    # fine wet filaments inside the strokes
    c = np.clip(c * (0.75 + 0.35 * fbm(n, 30, 2, 0.5, 502)), 0, 1)
    save("splash", np.stack([c, c, c, np.ones_like(c)], -1), out)
    h = blur(c, 1.2)
    N = normal_from_height(h, 6.0)
    save("splash_nrm", N, out)
    # circular splash: teal translucent sheet ring + white droplets
    r = np.hypot(*(np.mgrid[0:n, 0:n] - n / 2 + 0.5)) / n
    sheet = np.exp(-((r - 0.27) / 0.08) ** 2) * (0.6 + 0.4 * fbm(n, 4, 3, 0.5, 503))
    sheet = np.clip(sheet, 0, 1)
    dro = splash_strokes(n, 504, ring=True)
    col = np.stack([sheet * 0.18, sheet * 0.38, sheet * 0.40], -1)
    col = np.maximum(col, dro[..., None] * np.array([0.95, 1.0, 1.0]))
    save("circular_splash", np.concatenate([col, np.ones((n, n, 1))], -1), out)


# ---------------------------------------------------------------- energy / caustic / cells
def cells_set(out):
    n = 256
    wx = 0.25 * fbm(n, 2, 3, 0.5, 601)
    wy = 0.25 * fbm(n, 2, 3, 0.5, 602)
    f1, f2 = worley(n, 5, 603, (wx, wy))
    e = np.exp(-((f2 - f1) / 0.11) ** 2) * 0.85 + 0.25 * (1 - np.clip(f1 / 0.8, 0, 1))
    e = blur(e, 1.0)
    save("energy", np.clip(match(e, 0.22, 0.169), 0, 1), out)
    f1, f2 = worley(n, 5, 611, (0.08 * fbm(n, 3, 3, 0.5, 612), 0.08 * fbm(n, 3, 3, 0.5, 613)))
    cell = 1 - np.exp(-(f1 / 0.38) ** 2)  # dark soft cell centres, light borders
    save("cellnoise", match(blur(cell, 2.0), 0.519, 0.141), out)
    n = 512
    f1, f2 = worley(n, 8, 621, (0.35 * fbm(n, 2, 3, 0.5, 622), 0.35 * fbm(n, 2, 3, 0.5, 623)))
    lines = np.exp(-((f2 - f1) / 0.05) ** 2)
    f1b, f2b = worley(n, 13, 624, (0.3 * fbm(n, 3, 3, 0.5, 625), 0.3 * fbm(n, 3, 3, 0.5, 626)))
    lines = lines * 0.85 + 0.45 * np.exp(-((f2b - f1b) / 0.04) ** 2) + 0.4 * blur(fbm(n, 3, 4, 0.5, 627), 2)
    save("noise_caustic", match(blur(lines, 0.7), 0.409, 0.156), out)


# ---------------------------------------------------------------- rings / shockwave / radial
def rings_set(out):
    n = 256
    y, x = (np.mgrid[0:n, 0:n] - n / 2 + 0.5) / (n / 2)
    r = np.hypot(x, y)
    a = np.arctan2(y, x)
    wob = 0.012 * np.sin(a * 5 + 1.3) + 0.008 * np.sin(a * 9 + 0.4)
    rr = r - 0.80 - wob
    ring = np.exp(-(rr / 0.018) ** 2) + 0.35 * np.exp(-(rr / 0.06) ** 2)
    inner = 0.10 * np.clip(1 - np.abs(r - 0.6) / 0.25, 0, 1) * (0.5 + 0.5 * np.cos(a - 1.2))
    crack = np.exp(-(((a + np.pi / 2 + 0.25) / 0.02) ** 2)) * np.exp(-((r - 0.74) / 0.06) ** 2) * 0.8
    shine = 0.45 * np.exp(-((a + np.pi / 2) / 0.6) ** 2) * np.exp(-(rr / 0.03) ** 2)
    g = np.clip(ring * (0.55 + 0.45 * np.abs(np.sin(a * 1.5 + 0.8))) + inner + crack + shine, 0, 1)
    g = blur(g, 1.2)
    save("ring", g * 0.75, out)
    n = 512
    y, x = (np.mgrid[0:n, 0:n] - n / 2 + 0.5) / (n / 2)
    r = np.hypot(x, y)
    a = np.arctan2(y, x)
    # wispy radial burst: angular noise stretched along the radius, dark centre
    # sample a tileable noise in polar coordinates with bilinear filtering: wisps along the radius
    m = 256
    ang_noise = fbm(m, 3, 5, 0.6, 701, (1.0, 0.35))
    u = (a / (2 * np.pi) + 0.5) * m
    v = np.clip(r, 0, 0.999) * m * 0.5
    x0 = np.floor(u).astype(int); y0 = np.floor(v).astype(int)
    fx = u - x0; fy = v - y0
    def S(yy, xx):
        return ang_noise[yy % m, xx % m]
    nz = (S(y0, x0) * (1 - fx) + S(y0, x0 + 1) * fx) * (1 - fy) + (S(y0 + 1, x0) * (1 - fx) + S(y0 + 1, x0 + 1) * fx) * fy
    wisp = np.clip(nz * 0.45 + 0.4, 0, 1) ** 3
    env = np.exp(-((r - 0.45) / 0.2) ** 2) * (1 - np.exp(-(r / 0.22) ** 4))
    sw = np.clip(blur(wisp * env * 1.2, 0.8), 0, 1)
    save("shockwave", sw, out)
    n = 512
    y, x = (np.mgrid[0:n, 0:n] - n / 2 + 0.5) / (n / 2)
    r = np.hypot(x, y)
    g = 1 - np.clip((r - 0.62) / 0.3, 0, 1)
    save("grad_radial", g * g * (3 - 2 * g), out)


# ---------------------------------------------------------------- distortion / muddles
def distortion_set(out):
    n = 256
    vx = match(fbm(n, 2, 4, 0.5, 801), 0.567, 0.075)
    vy = match(fbm(n, 2, 4, 0.5, 802), 0.553, 0.134)
    al = np.clip(match(-np.abs(fbm(n, 2, 4, 0.5, 803)), 0.857, 0.131) + 0.05, 0, 1)
    save("caustics", np.stack([vx, vy, np.zeros_like(vx), al], -1), out)
    # turbulent_flow: two octaves of Perlin noise on a 4-cell lattice (smooth, coherence ~0.9 like the original).
    flx = match(pfbm(n, 4, 2, 0.35, 811), 0.483, 0.188)
    fly = match(pfbm(n, 4, 2, 0.35, 812), 0.506, 0.198)
    save("turbulent_flow", np.stack([flx, fly, np.zeros_like(flx)], -1), out)
    n = 512
    # muddle_double: shaped to the original's radial profile (most variance in the first harmonic; it
    # drives the droplets' VTX_DisplacementField and the splash muddles), same mean/std per channel.
    kx, ky = kgrid(n)
    k = np.hypot(kx, ky)
    k[0, 0] = 1.0
    md = []
    for i, key in enumerate(("md_r", "md_g", "md_b", "md_a")):
        rng = np.random.default_rng(830 + i)
        F = (rng.standard_normal((n, n)) + 1j * rng.standard_normal((n, n))) / k ** 1.5
        F[0, 0] = 0
        f = shape_radial(np.real(np.fft.ifft2(F)), PROFILE[key])
        md.append(match(f, (0.503, 0.486, 0.418, 0.437)[i], (0.122, 0.151, 0.138, 0.137)[i]))
    save("muddle_double", np.stack(md, -1), out)
    # muddle: the original's RGB is muddle_double's RGB (mean abs difference 0.0025, compression only).
    save("muddle", np.stack(md[:3], -1), out)
    # bubbles: packed spheres as a normal-like vector map
    n = 256
    h = np.zeros((n, n))
    rng = np.random.default_rng(830)
    yy, xx = np.mgrid[0:n, 0:n]
    for _ in range(90):
        cx, cy, rad = rng.uniform(0, n), rng.uniform(0, n), rng.uniform(6, 34)
        dx = (xx - cx + n / 2) % n - n / 2
        dy = (yy - cy + n / 2) % n - n / 2
        d2 = 1 - (dx * dx + dy * dy) / (rad * rad)
        h = np.maximum(h, np.sqrt(np.clip(d2, 0, 1)) * rad / 34)
    bn = normal_from_height(h, 3.0)
    save("bubbles", np.stack([match(bn[..., 0], 0.339, 0.135), match(bn[..., 1], 0.662, 0.135),
                              match(h, 0.532, 0.13)], -1), out)
    # water normal: small ripples
    hw = fbm(n, 6, 4, 0.55, 840) + 0.6 * np.abs(fbm(n, 12, 3, 0.5, 841))
    save("water_normal", normal_from_height(hw, 0.9), out)


def grit_set(out):
    n = 512
    # noise_perlin03: RGB = levels on ridged Perlin ("difference clouds": wispy creases), A = clouds minus
    # their own creases.
    p = pfbm(n, 4, 6, 0.55, 40, ridged=True)
    p = (p - p.min()) / np.ptp(p)
    blobs = np.clip((p - 0.55) / 0.30, 0, 1) ** 2.0
    soft = match(pfbm(n, 5, 6, 0.55, 60) - 0.6 * np.abs(pfbm(n, 5, 6, 0.55, 70)), 0.707, 0.104)
    save("perlin", np.stack([blobs, blobs, blobs, soft], -1), out)
    # dark red wet albedo and bumpy normal for the trail (the trail material hue-shifts it blue)
    n = 256
    v = match(fbm(n, 4, 5, 0.55, 911), 0.181, 0.026)
    save("trail_clr", np.stack([v, v * 0.12, v * 0.1], -1), out)
    hb = np.abs(fbm(n, 5, 4, 0.5, 912)) + 0.5 * fbm(n, 12, 3, 0.5, 913)
    save("trail_nrm", normal_from_height(-hb, 1.4), out)


if __name__ == "__main__":
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    ocean_set(out)
    splash_set(out)
    cells_set(out)
    rings_set(out)
    distortion_set(out)
    grit_set(out)
    print("baked into", out)
