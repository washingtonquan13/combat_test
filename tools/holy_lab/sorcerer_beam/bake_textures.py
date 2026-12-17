"""Procedural stand-in textures for the sorcerer beam lab (one pass, rough role match only).

NOT PoE pixels: every texture here is our own numpy bake that only approximates the role of the
PoE texture of the same name (glow, gradient, caustic noise, muddle RG offsets, ...).
Run: python -I bake_textures.py  -> textures/<name>.png (RGBA8).
"""
import os
import struct
import zlib

import numpy as np

N = 256
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "textures")


def write_png(path, rgba):
    a = (np.clip(rgba, 0.0, 1.0) * 255.0 + 0.5).astype(np.uint8)
    h, w = a.shape[:2]
    raw = b"".join(b"\x00" + a[y].tobytes() for y in range(h))

    def chunk(t, d):
        c = struct.pack(">I", len(d)) + t + d
        return c + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)

    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(raw, 6)) + chunk(b"IEND", b"")
    with open(path, "wb") as f:
        f.write(png)


Y, X = np.mgrid[0:N, 0:N].astype(np.float64)
U, V = (X + 0.5) / N, (Y + 0.5) / N
R = np.hypot(U - 0.5, V - 0.5) * 2.0          # 0 centre .. 1 edge midpoints
ANG = np.arctan2(V - 0.5, U - 0.5)


def vnoise(freq, seed, u=U, v=V):
    """Tileable value noise, smooth interpolation."""
    rng = np.random.default_rng(seed)
    g = rng.random((freq, freq))
    x, y = u * freq, v * freq
    x0, y0 = np.floor(x).astype(int), np.floor(y).astype(int)
    fx, fy = x - x0, y - y0
    fx, fy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
    x0 %= freq; y0 %= freq
    x1, y1 = (x0 + 1) % freq, (y0 + 1) % freq
    a = g[y0, x0] * (1 - fx) + g[y0, x1] * fx
    b = g[y1, x0] * (1 - fx) + g[y1, x1] * fx
    return a * (1 - fy) + b * fy


def fbm(freq, seed, oct_=5, u=U, v=V):
    s, amp, tot = 0.0, 1.0, 0.0
    for o in range(oct_):
        s = s + vnoise(freq * 2 ** o, seed + o, u, v) * amp
        tot += amp
        amp *= 0.5
    return s / tot


def worley(freq, seed):
    rng = np.random.default_rng(seed)
    pts = rng.random((freq, freq, 2))
    x, y = U * freq, V * freq
    cx, cy = np.floor(x).astype(int), np.floor(y).astype(int)
    d = np.full(U.shape, 9.0)
    for oy in (-1, 0, 1):
        for ox in (-1, 0, 1):
            nx, ny = cx + ox, cy + oy
            p = pts[ny % freq, nx % freq]
            d = np.minimum(d, np.hypot(nx + p[..., 0] - x, ny + p[..., 1] - y))
    return np.clip(d, 0, 1)


def norm(a):
    return (a - a.min()) / max(1e-9, a.max() - a.min())


def caustic(freq, seed):
    w = fbm(freq, seed, 4)
    u2 = (U + (fbm(freq, seed + 50, 3) - 0.5) * 0.3) % 1.0
    v2 = (V + (w - 0.5) * 0.3) % 1.0
    c = 1.0 - np.abs(np.sin(fbm(freq, seed + 99, 4, u2, v2) * 18.0))
    return norm(c ** 3)


def gray(a, alpha=None):
    a = np.clip(a, 0, 1)
    return np.dstack([a, a, a, a if alpha is None else alpha])


def rg(r, g, alpha=None):
    return np.dstack([r, g, np.full_like(r, 0.5), np.ones_like(r) if alpha is None else alpha])


def radial(p):
    return np.clip(1.0 - R, 0, 1) ** p


def flame_fb():
    img = np.zeros((N, N))
    h = N // 2
    for i in range(4):
        uu, vv = U[:h, :h] * 2, V[:h, :h] * 2
        n = fbm(4, 300 + i, 4, uu * 0.5 % 1.0, (vv * 0.25 + i * 0.13) % 1.0)
        shape = np.clip(1 - np.abs(uu - 0.5) * 2.4 - (1 - vv) * 0.6 + (n - 0.5) * 0.9, 0, 1) * vv ** 0.5
        oy, ox = (i // 2) * h, (i % 2) * h
        img[oy:oy + h, ox:ox + h] = shape
    return gray(norm(img))


def bake():
    os.makedirs(OUT, exist_ok=True)
    stripes = np.clip(fbm(6, 40, 4, U, V * 0.05 % 1.0), 0, 1)
    t = {
        "glow_flare_01": gray(radial(2.5) + 0.25 * radial(1) * np.abs(np.cos(ANG * 4)) ** 40),
        "gradient_radial_01": gray(radial(1.0)),
        "gradient_radial_02": gray(radial(2.0)),
        "gradient_radial_08": gray(np.clip((1 - R) * 1.6, 0, 1) ** 4),
        "gradient_radial_inverted_border": gray(np.clip(R, 0, 1) ** 3 * np.clip((1 - R) / 0.12, 0, 1)),   # bright rim, zero at the border (was lit to the corners)
        "gradient_fill_03": gray(U),
        "noise_cell_01": gray(worley(6, 1)),
        "noise_cell_2": gray(worley(10, 2)),
        "noise_cell_painted_01": gray(norm(worley(5, 3) * 0.7 + fbm(8, 3) * 0.3)),
        "noise_grain_03": gray(fbm(32, 4, 3)),
        "fire_flameFB_05": flame_fb(),
        "turbulent_flow": rg(fbm(4, 10), fbm(4, 11)),
        "noise_caustic_01": gray(caustic(4, 20)),
        "noise_caustic_06": gray(caustic(5, 21)),
        "noise_caustic_010": gray(caustic(3, 22)),
        "noise_caustic_011": gray(caustic(6, 23)),
        "noise_caustic_013": gray(caustic(4, 24)),
        "noise_caustic_014": gray(caustic(5, 25)),
        "glow_caustic_1_1": gray(caustic(4, 26) * radial(1.0) + radial(3.0) * 0.5),
        "poison_shimmer": rg(fbm(5, 30), fbm(5, 31), radial(1.0)),
        "ring_3_7": gray(np.exp(-((R - 0.7) / 0.12) ** 2) * (0.6 + 0.4 * fbm(8, 32))),
        "zoom_distort_2": rg(0.5 + 0.5 * np.cos(ANG) * radial(0.5), 0.5 + 0.5 * np.sin(ANG) * radial(0.5)),
        "caustics": rg(caustic(4, 33), caustic(4, 34)),
        "supercaustics": rg(caustic(3, 35), caustic(3, 36)),
        "Noise_025": gray(fbm(4, 37)),
        "Noise_028": gray(fbm(8, 38)),
        "Noise_075": gray(fbm(6, 39)),
        "Noise_076": gray(norm(stripes)),
        "Noise_077": gray(fbm(5, 41)),
        "noise_wave_2_5": gray(norm(np.sin((V + (fbm(4, 42) - 0.5) * 0.4) * 2 * np.pi * 5) * 0.5 + 0.5)),
        "smoke_puff_02": gray(np.clip(radial(1.2) * (0.4 + fbm(5, 43)), 0, 1)),
        "descry_circle": gray(np.clip(np.exp(-((R - 0.9) / 0.02) ** 2) + np.exp(-((R - 0.75) / 0.015) ** 2)
                                      + (np.abs(np.cos(ANG * 12)) > 0.97) * ((R > 0.75) & (R < 0.9)), 0, 1)),
        "noise_smoke_01": gray(fbm(4, 44, 6)),
        "muddle_double": rg(fbm(4, 45), fbm(4, 46)),
        "tile_wind_01": rg(fbm(3, 47, 4, U, V * 0.2 % 1.0), fbm(3, 48, 4, U, V * 0.2 % 1.0),
                           norm(fbm(8, 49, 4, U * 0.15 % 1.0, V))),
    }
    for name, img in t.items():
        write_png(os.path.join(OUT, name + ".png"), img)
    print("baked", len(t), "textures ->", OUT)


if __name__ == "__main__":
    bake()
