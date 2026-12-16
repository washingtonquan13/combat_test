"""Bake the Siren water orb lab textures with numpy.

Everything is generated from scratch: seeded spectral noise, tileable Worley
cells, analytic rings and streaks. Each texture stands in for one the PoE2
Siren orb materials use. The tileable noises are matched to that texture's
measured value percentiles (noise_stats.py: 1/5/25/50/75/95/99) and to its
feature scale (cycles per tile). None of PoE's pixels are used.

Usage: python -I bake_textures.py <out_dir>
"""
import os
import sys

import numpy as np
from PIL import Image

RNG = np.random.default_rng(2604)


def save(name, arr, out):
    a = (np.clip(arr, 0.0, 1.0) * 255 + 0.5).astype(np.uint8)
    mode = {2: "L", 3: "RGB", 4: "RGBA"}[a.ndim if a.ndim == 2 else a.shape[2]]
    Image.fromarray(a, mode).save(os.path.join(out, name + ".png"))


def kgrid(n):
    k = np.fft.fftfreq(n) * n
    return np.meshgrid(k, k, indexing="xy")


def spectral(n, slope, lo=1.0, hi=None, seed=None):
    """Tileable noise with a power-law spectrum |k|^slope (power) between lo and hi cycles."""
    rng = np.random.default_rng(seed if seed is not None else int(RNG.integers(1 << 30)))
    kx, ky = kgrid(n)
    k = np.hypot(kx, ky)
    hi = hi or n / 2
    amp = np.where((k >= lo) & (k <= hi), np.maximum(k, 1.0) ** (slope / 2.0), 0.0)
    a = np.real(np.fft.ifft2(np.fft.fft2(rng.standard_normal((n, n))) * amp))
    return (a - a.mean()) / (a.std() + 1e-9)


def quantile_map(a, pct):
    """Remap a so its 0/1/5/25/50/75/95/99/100 percentiles land on the measured ones."""
    qs = np.array([0, 1, 5, 25, 50, 75, 95, 99, 100], float)
    lo = max(0.0, pct[0] - (pct[1] - pct[0]))
    hi = min(1.0, pct[-1] + (pct[-1] - pct[-2]))
    target = np.array([lo] + list(pct) + [hi])
    src = np.percentile(a, qs)
    return np.interp(a, src, target)


def worley(n, cells, seed, warp=None, warp_amt=0.0):
    """Tileable Worley F1 and F2 (in cell units) on a cells x cells jittered grid."""
    rng = np.random.default_rng(seed)
    pts = (np.stack(np.meshgrid(np.arange(cells), np.arange(cells), indexing="xy"), -1)
           + rng.random((cells, cells, 2)))
    y, x = np.mgrid[0:n, 0:n] / n * cells
    if warp is not None:
        x = x + warp[0] * warp_amt
        y = y + warp[1] * warp_amt
    f1 = np.full((n, n), 9.0)
    f2 = np.full((n, n), 9.0)
    # The wrapped distance makes it tile: each point is counted once.
    for j in range(cells):
        for i in range(cells):
            d = np.hypot(np.mod(x - pts[j, i, 0] + cells / 2, cells) - cells / 2,
                         np.mod(y - pts[j, i, 1] + cells / 2, cells) - cells / 2)
            m = d < f1
            f2 = np.where(m, f1, np.minimum(f2, d))
            f1 = np.where(m, d, f1)
    return f1, f2


def blur(a, sigma):
    """Tileable gaussian blur in the frequency domain, sigma in pixels."""
    n = a.shape[0]
    kx, ky = kgrid(n)
    g = np.exp(-(kx ** 2 + ky ** 2) * (2 * np.pi * sigma / n) ** 2 / 2)
    return np.real(np.fft.ifft2(np.fft.fft2(a) * g))


def normal_from_height(h, strength):
    gx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * strength
    gy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * strength
    nz = 1.0 / np.sqrt(gx * gx + gy * gy + 1)
    return np.stack([-gx * nz * 0.5 + 0.5, gy * nz * 0.5 + 0.5, nz], -1)


def polar(n):
    y, x = (np.mgrid[0:n, 0:n] + 0.5) / n * 2 - 1
    return np.hypot(x, y), np.arctan2(y, x), x, y


def angular_noise(theta, count, seed, sharp=1.0):
    """Tileable-in-angle noise: random streak strengths per angle bin, smooth between."""
    rng = np.random.default_rng(seed)
    v = rng.random(count) ** sharp
    t = (theta / (2 * np.pi) + 0.5) * count
    i0 = np.floor(t).astype(int) % count
    f = t - np.floor(t)
    f = f * f * (3 - 2 * f)
    return v[i0] * (1 - f) + v[(i0 + 1) % count] * f


def main(out):
    os.makedirs(out, exist_ok=True)

    # Caustic web (noise_caustic_03 colour): 4 cycles a tile of bright warped
    # filaments ~10 px wide on dark cells; skewed bright (pct below).
    n = 512
    warp = (spectral(n, -4.0, 1, 8, 11), spectral(n, -4.0, 1, 8, 12))
    f1, f2 = worley(n, 5, 31, warp, 0.35)
    web = np.exp(-(f2 - f1) / 0.09)
    web = blur(web, 1.5)
    web = quantile_map(web, [0.00, 0.01, 0.10, 0.27, 0.53, 0.93, 0.98])
    save("caustic_web", np.dstack([web, web, web, web]), out)
    # Its NormalAoGloss: normal from the web height, B occlusion, A gloss
    # (glossy water, rough blotches where the soft noise is high).
    h = blur(web, 3.0)
    nrm = normal_from_height(h, 6.0)
    blot = quantile_map(spectral(n, -4.0, 2, 32, 13), [0.0, 0.05, 0.6, 0.85, 0.95, 1.0, 1.0])
    save("caustic_nag", np.dstack([nrm[..., 0], nrm[..., 1], 1 - 0.25 * web, blot]), out)

    # Thickness (Noise_017): grey fbm, slope -2.4, with fine bubbly grain.
    th = spectral(n, -2.4, 1, 256, 21)
    save("thickness", quantile_map(th, [0.13, 0.22, 0.35, 0.45, 0.55, 0.68, 0.77]), out)

    # Smoke (noise_smoke_4_2): 2 cycles, slope -3.8, dark-skewed.
    sm = spectral(n, -3.84, 2, 128, 22)
    save("smoke", quantile_map(sm, [0.06, 0.08, 0.18, 0.30, 0.46, 0.67, 0.73]), out)
    # Soft smoke (noise_smoke_1): 256, 1 cycle, bright-skewed.
    s1 = spectral(256, -3.4, 1, 64, 23)
    save("smoke_soft", quantile_map(s1, [0.42, 0.45, 0.52, 0.59, 0.68, 0.84, 0.94]), out)

    # Crack (noise_crack_4_2): soft warped cell walls, 2 cycles, 4 px filaments.
    warp = (spectral(n, -4.0, 1, 8, 24), spectral(n, -4.0, 1, 8, 25))
    f1, f2 = worley(n, 3, 41, warp, 0.3)
    crack = np.exp(-(f2 - f1) / 0.05) * 0.6 + 0.4 * (spectral(n, -3.5, 2, 64, 26) * 0.5 + 0.5)
    save("crack", quantile_map(crack, [0.09, 0.13, 0.29, 0.43, 0.59, 0.79, 0.86]), out)

    # Soft caustic (noise_caustic_021): smooth bright ridges, 1-2 cycles, dark.
    warp = (spectral(n, -4.0, 1, 6, 27), spectral(n, -4.0, 1, 6, 28))
    f1, f2 = worley(n, 3, 51, warp, 0.4)
    cs = np.exp(-(f2 - f1) / 0.22)
    save("caustic_soft", quantile_map(cs, [0.02, 0.05, 0.12, 0.23, 0.36, 0.54, 0.62]), out)

    # Turbulent flow: two smooth noise channels (a UV offset field).
    m = 256
    fr = quantile_map(spectral(m, -4.5, 1, 16, 29), [0.1, 0.2, 0.35, 0.5, 0.65, 0.8, 0.9])
    fg = quantile_map(spectral(m, -4.5, 1, 16, 30), [0.1, 0.2, 0.35, 0.5, 0.65, 0.8, 0.9])
    save("flow", np.dstack([fr, fg, np.zeros_like(fr)]), out)

    # Cells (noise_cell_2 / noise_cell_10_1): Worley F1, used as fade masks.
    f1, _ = worley(m, 6, 61)
    save("cells", quantile_map(f1, [0.05, 0.12, 0.3, 0.45, 0.6, 0.78, 0.9]), out)

    # Dots (noise_dots_3): sparse soft dots for grittiness.
    rng = np.random.default_rng(71)
    dots = np.zeros((m, m))
    yy, xx = np.mgrid[0:m, 0:m]
    for _ in range(140):
        cx, cy, r = rng.random() * m, rng.random() * m, 1.0 + rng.random() * 2.5
        dx = np.mod(xx - cx + m / 2, m) - m / 2
        dy = np.mod(yy - cy + m / 2, m) - m / 2
        dots = np.maximum(dots, np.clip(1 - np.hypot(dx, dy) / r, 0, 1))
    save("dots", dots, out)

    # Marble (noise_T_marble_1_1): veined sine of fbm, for the foam sphere.
    mb = 0.5 + 0.5 * np.sin(np.linspace(0, 8 * np.pi, m)[None, :] + spectral(m, -3.0, 1, 64, 72) * 3.0)
    save("marble", quantile_map(mb ** 2, [0.0, 0.02, 0.15, 0.4, 0.7, 0.95, 1.0]), out)

    # Wall mask (mask_wall2_1, 512 x 256): bright lower body with a ragged
    # noisy top edge, a dark lip at the very bottom.
    w, hgt = 512, 256
    u = np.arange(w) / w
    knots = np.random.default_rng(74).random(9)
    knots[-1] = knots[0]
    edge = 0.35 + 0.12 * np.interp(u, np.linspace(0, 1, 9), knots)
    edge = edge + 0.05 * np.sin(u * 2 * np.pi * 5 + 1.3)
    v = (np.arange(hgt) / hgt)[:, None]
    body = np.clip((v - edge[None, :] * 0.8) / 0.25, 0, 1)
    grain = blur(np.random.default_rng(73).random((w, w)), 4.0)[:hgt, :]
    grain = (grain - grain.min()) / (np.ptp(grain) + 1e-9)
    wall = body * (0.65 + 0.35 * grain) * np.clip((1 - v) / 0.06, 0, 1)
    save("wall_mask", wall, out)

    # Radial gradient (gradient_radial_01): soft round falloff, 1 at centre.
    r, th_, x, y = polar(m)
    save("radial", np.clip(1 - r, 0, 1) ** 1.6, out)

    # Ring (ring_3_10): broken bright ring at ~0.6 of the radius, streaky.
    s = angular_noise(th_, 48, 81, 2.0)
    ring = np.exp(-((r - 0.62 - 0.05 * (s - 0.5)) / 0.06) ** 2) * (0.35 + 0.65 * s)
    ring += 0.25 * np.exp(-((r - 0.45) / 0.12) ** 2) * angular_noise(th_, 23, 82, 3.0)
    ring *= np.clip((1 - r) / 0.1, 0, 1)
    save("ring", ring, out)

    # AoE ring (aoe_ring): a thin crisp bright rim near the edge, faint inside.
    s = angular_noise(th_, 64, 83, 1.5)
    aoe = np.exp(-((r - 0.86) / 0.035) ** 2) * (0.6 + 0.4 * s) + 0.08 * np.clip(r / 0.86, 0, 1) ** 4
    aoe *= np.clip((1 - r) / 0.05, 0, 1)
    save("aoe_ring", aoe, out)

    # Zoom distort (zoom_distort_2): RG radial vector, B starburst streaks,
    # A soft radial falloff.
    m2 = 512
    r, th_, x, y = polar(m2)
    streak = angular_noise(th_, 160, 84, 3.0) * np.clip(1 - r, 0, 1) ** 0.7
    dx = np.where(r > 1e-4, x / np.maximum(r, 1e-4), 0)
    dy = np.where(r > 1e-4, y / np.maximum(r, 1e-4), 0)
    mag = streak * np.clip(r * 4, 0, 1)
    save("zoom_distort", np.dstack([0.5 + 0.5 * dx * mag, 0.5 + 0.5 * dy * mag, streak,
                                    np.clip(1 - r, 0, 1) ** 1.5]), out)

    # Splash atlas (splash_goo_01, 2 x 2): a ragged splat with flung drops per
    # cell, in alpha.
    cell = 256
    atlas = np.zeros((cell * 2, cell * 2))
    for k in range(4):
        rr, tt, cx, cy = polar(cell)
        lob = angular_noise(tt, 9 + k * 2, 90 + k, 2.5)
        edge = 0.35 + 0.45 * lob
        splat = np.clip((edge - rr) / 0.06, 0, 1)
        rng = np.random.default_rng(95 + k)
        for _ in range(14):
            a = rng.random() * 2 * np.pi
            d = 0.55 + rng.random() * 0.35
            rad = 0.025 + rng.random() * 0.05
            splat = np.maximum(splat, np.clip(1 - np.hypot(cx - np.cos(a) * d, cy - np.sin(a) * d) / rad, 0, 1) * 1.5)
        splat *= np.clip(0.7 + 0.6 * (spectral(cell, -3.0, 2, 64, 99 + k) * 0.25 + 0.5), 0, 1)
        atlas[(k // 2) * cell:(k // 2 + 1) * cell, (k % 2) * cell:(k % 2 + 1) * cell] = splat
    save("splash_atlas", atlas, out)
    print("baked to", out)


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), "textures"))
