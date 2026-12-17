"""Procedural stand-in textures for the holy projectile lab (one pass, numpy).

Each PNG approximates the ROLE of the PoE texture of the same name (tileable
noise, caustic, flow map, spark atlas, bolt strip, ...). No PoE pixels are used.
Run:  python -I bake_textures.py
"""
import os
import struct
import sys
import zlib

import numpy as np

OUT = os.path.join(os.path.dirname(os.path.abspath(sys.argv[0] if sys.argv[0] else __file__)), "textures")


def save_png(path, img):
    """img: float array HxW or HxWxC in 0..1 -> 8-bit PNG (gray, RGB or RGBA)."""
    a = np.clip(np.rint(np.asarray(img) * 255.0), 0, 255).astype(np.uint8)
    if a.ndim == 2:
        a = a[:, :, None]
    h, w, c = a.shape
    ctype = {1: 0, 3: 2, 4: 6}[c]
    raw = b"".join(b"\x00" + a[y].tobytes() for y in range(h))

    def chunk(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)

    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, ctype, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(raw, 6)) + chunk(b"IEND", b"")
    with open(path, "wb") as f:
        f.write(png)


def norm(x):
    x = x - x.min()
    return x / max(x.max(), 1e-9)


def fbm(n, seed, beta=2.0, lo=2.0):
    """Tileable 1/f^beta noise via FFT (periodic by construction), 0..1."""
    rng = np.random.default_rng(seed)
    f = np.fft.fftfreq(n) * n
    k = np.sqrt(f[:, None] ** 2 + f[None, :] ** 2)
    amp = np.where(k > 0, 1.0 / np.maximum(k, lo) ** (beta / 2.0), 0.0)
    spec = (rng.standard_normal((n, n)) + 1j * rng.standard_normal((n, n))) * amp
    return norm(np.real(np.fft.ifft2(spec)))


def worley(n, cells, seed):
    """Tileable F1/F2 distances (in cell units)."""
    rng = np.random.default_rng(seed)
    pts = rng.random((cells * cells, 2)) * n
    ys, xs = np.mgrid[0:n, 0:n].astype(np.float32)
    f1 = np.full((n, n), 1e9, np.float32)
    f2 = np.full((n, n), 1e9, np.float32)
    for px, py in pts:
        dx = np.abs(xs - px); dx = np.minimum(dx, n - dx)
        dy = np.abs(ys - py); dy = np.minimum(dy, n - dy)
        d = np.sqrt(dx * dx + dy * dy)
        f2 = np.where(d < f1, f1, np.minimum(f2, d))
        f1 = np.minimum(f1, d)
    s = n / cells
    return f1 / s, f2 / s


def caustic(n, cells, seed, sharp):
    f1, f2 = worley(n, cells, seed)
    edge = np.exp(-(f2 - f1) * sharp)          # bright web along cell borders
    return norm(edge * (0.6 + 0.4 * fbm(n, seed + 7, 2.5)))


def flow(n, seed, beta=3.0):
    """RG flow map centred on 0.5."""
    r = fbm(n, seed, beta); g = fbm(n, seed + 1, beta)
    return np.dstack([r, g, np.full((n, n), 0.5)])


def spark_atlas(n_cell=64, grid=5, seed=11):
    rng = np.random.default_rng(seed)
    out = np.zeros((n_cell * grid, n_cell * grid), np.float32)
    ys, xs = (np.mgrid[0:n_cell, 0:n_cell] + 0.5) / n_cell - 0.5
    for i in range(grid * grid):
        cell = np.zeros((n_cell, n_cell), np.float32)
        for _ in range(rng.integers(3, 9)):
            c = rng.normal(0, 0.12, 2); r = rng.uniform(0.02, 0.08)
            cell += rng.uniform(0.4, 1.0) * np.exp(-((xs - c[0]) ** 2 + (ys - c[1]) ** 2) / (r * r))
        cell *= np.clip(1.0 - np.sqrt(xs ** 2 + ys ** 2) * 2.0, 0, 1)
        y0, x0 = (i // grid) * n_cell, (i % grid) * n_cell
        out[y0:y0 + n_cell, x0:x0 + n_cell] = np.clip(cell, 0, 1)
    return out


def zoom_distort(n=256):
    ys, xs = (np.mgrid[0:n, 0:n] + 0.5) / n * 2.0 - 1.0
    r = np.sqrt(xs * xs + ys * ys)
    fall = np.clip(np.sin(np.clip(r, 0, 1) * np.pi), 0, 1)
    d = np.where(r > 1e-6, 1.0 / np.maximum(r, 1e-6), 0.0)
    return np.dstack([0.5 + 0.5 * xs * d * fall, 0.5 + 0.5 * ys * d * fall, np.full((n, n), 0.5), fall])


def bolt_strip(w=512, h=256, frames=4, seed=21):
    """4x1 atlas; each frame a jagged bolt running along V, core 1 with soft glow."""
    rng = np.random.default_rng(seed)
    fw = w // frames
    out = np.zeros((h, w), np.float32)
    xs = np.arange(fw)[None, :].astype(np.float32)
    for f in range(frames):
        path = np.cumsum(rng.normal(0, 2.2, h))
        path = path - np.linspace(path[0], path[-1], h) + fw / 2
        path += np.cumsum(rng.normal(0, 0.6, h)) * 0.3
        d = np.abs(xs - path[:, None])
        out[:, f * fw:(f + 1) * fw] = np.clip(np.exp(-d * d / 4.0) + 0.45 * np.exp(-d / 9.0), 0, 1)
    return out


def shockwave(n=256):
    ys, xs = (np.mgrid[0:n, 0:n] + 0.5) / n * 2.0 - 1.0
    r = np.sqrt(xs * xs + ys * ys)
    ring = np.exp(-((r - 0.7) / 0.12) ** 2) + 0.35 * np.exp(-(r / 0.45) ** 2)
    ang = np.arctan2(ys, xs)
    streak = 0.75 + 0.25 * np.cos(ang * 23.0) * np.cos(ang * 7.0)
    return np.clip(ring * streak * (r < 1.0), 0, 1)


def main():
    os.makedirs(OUT, exist_ok=True)
    N = 256
    gray3 = lambda g: np.dstack([g, g, g])
    tex = {
        "noise_caustic_04": gray3(caustic(N, 6, 401, 6.0)),
        "noise_caustic_011": gray3(caustic(N, 8, 411, 5.0)),
        "noise_caustic_01": gray3(caustic(N, 5, 101, 7.0)),
        "noise_caustic_05": gray3(caustic(N, 7, 501, 6.0)),
        "muddle": flow(N, 601),
        "muddle_double": flow(N, 611, 2.5),
        "flow_muddle_01": flow(N, 621, 3.5),
        "Noise_001": gray3(fbm(N, 1001, 2.0)),
        "Noise_009": gray3(fbm(N, 1009, 1.6)),
        "noise_grunge_03": gray3(norm(fbm(N, 3003, 1.4) ** 1.6)),
        "noise_grunge_04": gray3(norm(fbm(N, 3004, 1.2) ** 1.8)),
        "noise_wave_2_10": np.dstack([fbm(N, 2101, 3.0), fbm(N, 2102, 3.0), fbm(N, 2103, 3.0)]),
        "powder_sparkFB_01": gray3(spark_atlas()),
        "zoom_distort_2": zoom_distort(),
        "strike02_4x1": gray3(bolt_strip()),
        "shockwave_impact_02": gray3(shockwave()),
    }
    for k, v in tex.items():
        save_png(os.path.join(OUT, k + ".png"), v)
        print(k, np.asarray(v).shape)


if __name__ == "__main__":
    main()
