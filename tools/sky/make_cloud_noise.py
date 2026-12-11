"""Bake the tileable 3D cloud noise textures for the volumetric sky.

Writes PNG slice strips that Godot imports as Texture3D (the importer builds
the mipmaps):
    world/sky/noise/cloud_shape_128.png   128 x (128*128)  RGBA
        R = Perlin-Worley, G/B/A = Worley fBm (low / mid / high)
    world/sky/noise/cloud_detail_32.png    32 x (32*32)    RGBA
        RGB = Worley fBm, A = 255
plus matching .png.import files (importer="3d_texture"), and a preview sheet
at reports/sky/noise_preview.png. Spec: reports/sky/port_notes/tileable_noise.md

Usage:  python -I tools/sky/make_cloud_noise.py [--seed N] [--no-preview]

Port of the texture recipes in sebh/TileableVolumeNoise
    https://github.com/sebh/TileableVolumeNoise
Deviations from the original (by design, per the port notes):
  * Worley feature points use an independent 3-component random offset per
    cell instead of the original scalar offset (which put every feature point
    on its cell's main diagonal).
  * Hashes come from a seeded numpy RNG table indexed by the wrapped cell /
    lattice index, not fract(sin(n)) -- output is not byte-identical.
  * Perlin is a 3D periodic gradient noise (12 edge gradients, quintic fade)
    rather than GLM's 4D periodic perlin with w = 0.

Original licence:

    MIT License

    Copyright (c) 2017 Sébastien Hillaire

    Permission is hereby granted, free of charge, to any person obtaining a copy
    of this software and associated documentation files (the "Software"), to deal
    in the Software without restriction, including without limitation the rights
    to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
    copies of the Software, and to permit persons to whom the Software is
    furnished to do so, subject to the following conditions:

    The above copyright notice and this permission notice shall be included in
    all copies or substantial portions of the Software.

    THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
    IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
    FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
    AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
    LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
    OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
    THE SOFTWARE.
"""

import argparse
import os
import sys
import time

import numpy as np
from PIL import Image

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
OUT_DIR = os.path.join(ROOT, "world", "sky", "noise")
PREVIEW = os.path.join(ROOT, "reports", "sky", "noise_preview.png")

CHUNK = 16  # z-slices per vectorised chunk (keeps arrays ~a few MB)


# ---------------------------------------------------------------- primitives

class Tables:
    """Seeded per-cell-count feature points and per-period gradient indices."""

    def __init__(self, seed):
        self.seed = seed
        self._feat = {}
        self._grad = {}

    def features(self, cells):
        if cells not in self._feat:
            rng = np.random.default_rng([self.seed, 1, cells])
            self._feat[cells] = rng.random((cells, cells, cells, 3), dtype=np.float64)
        return self._feat[cells]

    def gradients(self, period):
        if period not in self._grad:
            rng = np.random.default_rng([self.seed, 2, period])
            self._grad[period] = rng.integers(0, 12, (period, period, period), dtype=np.int64)
        return self._grad[period]


GRAD12 = np.array([
    [1, 1, 0], [-1, 1, 0], [1, -1, 0], [-1, -1, 0],
    [1, 0, 1], [-1, 0, 1], [1, 0, -1], [-1, 0, -1],
    [0, 1, 1], [0, -1, 1], [0, 1, -1], [0, -1, -1],
], dtype=np.float64)


def worley(px, py, pz, cells, tab):
    """Tileable cellular noise: clamped SQUARED distance to nearest feature point.
    px/py/pz are texture coords in [0,1] (broadcastable). Callers use 1 - result."""
    feat = tab.features(cells)
    cx, cy, cz = px * cells, py * cells, pz * cells
    fx, fy, fz = np.floor(cx), np.floor(cy), np.floor(cz)
    ix, iy, iz = fx.astype(np.int64), fy.astype(np.int64), fz.astype(np.int64)
    rx, ry, rz = cx - fx, cy - fy, cz - fz
    d = np.full(np.broadcast(cx, cy, cz).shape, 1e10)
    for zo in (-1, 0, 1):
        wz = np.mod(iz + zo, cells)
        for yo in (-1, 0, 1):
            wy = np.mod(iy + yo, cells)
            for xo in (-1, 0, 1):
                wx = np.mod(ix + xo, cells)
                f = feat[wx, wy, wz]
                dx = rx - xo - f[..., 0]
                dy = ry - yo - f[..., 1]
                dz = rz - zo - f[..., 2]
                np.minimum(d, dx * dx + dy * dy + dz * dz, out=d)
    return np.clip(d, 0.0, 1.0)


def _fade(t):
    return t * t * t * (t * (t * 6.0 - 15.0) + 10.0)


def perlin_periodic(x, y, z, period, tab):
    """3D classic gradient noise with lattice period `period`; roughly [-1, 1]."""
    g = tab.gradients(period)
    fx, fy, fz = np.floor(x), np.floor(y), np.floor(z)
    ix, iy, iz = fx.astype(np.int64), fy.astype(np.int64), fz.astype(np.int64)
    tx, ty, tz = x - fx, y - fy, z - fz
    out = None
    corners = {}
    for cz in (0, 1):
        for cy in (0, 1):
            for cx in (0, 1):
                gi = g[np.mod(ix + cx, period), np.mod(iy + cy, period), np.mod(iz + cz, period)]
                gv = GRAD12[gi]
                corners[(cx, cy, cz)] = (gv[..., 0] * (tx - cx) + gv[..., 1] * (ty - cy)
                                         + gv[..., 2] * (tz - cz))
    u, v, w = _fade(tx), _fade(ty), _fade(tz)
    lerp = lambda a, b, t: a + t * (b - a)
    x00 = lerp(corners[(0, 0, 0)], corners[(1, 0, 0)], u)
    x10 = lerp(corners[(0, 1, 0)], corners[(1, 1, 0)], u)
    x01 = lerp(corners[(0, 0, 1)], corners[(1, 0, 1)], u)
    x11 = lerp(corners[(0, 1, 1)], corners[(1, 1, 1)], u)
    out = lerp(lerp(x00, x10, v), lerp(x01, x11, v), w)
    return out


def perlin_fbm(px, py, pz, frequency, octaves, tab):
    """PerlinNoise() from the original: weights 0.5, 0.25, 0.0625 (squared), freq x2."""
    weight, total, wsum = 0.5, 0.0, 0.0
    freq = int(frequency)
    for _ in range(octaves):
        total = total + perlin_periodic(px * freq, py * freq, pz * freq, freq, tab) * weight
        wsum += weight
        weight *= weight
        freq *= 2
    return np.clip((total / wsum) * 0.5 + 0.5, 0.0, 1.0)


# ---------------------------------------------------------------- recipes

def shape_texels(px, py, pz, tab):
    """Shape recipe -> (R, G, B, A) float arrays in [0, 1]."""
    perlin = perlin_fbm(px, py, pz, 8, 3, tab)
    # Perlin-Worley: cellCount 4, frequenceMul 2, 8, 14
    w8 = 1.0 - worley(px, py, pz, 8, tab)
    w32 = 1.0 - worley(px, py, pz, 32, tab)
    w56 = 1.0 - worley(px, py, pz, 56, tab)
    wfbm = w8 * 0.625 + w32 * 0.25 + w56 * 0.125
    r = wfbm + perlin * (1.0 - wfbm)  # remap(perlin, 0, 1, wfbm, 1)
    # Worley fBm octaves: 8/16/32/64 cells (4 cells unused). w8, w32 reused.
    w16 = 1.0 - worley(px, py, pz, 16, tab)
    w64 = 1.0 - worley(px, py, pz, 64, tab)
    g = w8 * 0.625 + w16 * 0.25 + w32 * 0.125
    b = w16 * 0.625 + w32 * 0.25 + w64 * 0.125
    a = w32 * 0.75 + w64 * 0.25
    return r, g, b, a


def detail_texels(px, py, pz, tab):
    """Detail recipe -> (R, G, B, A) float arrays in [0, 1]; A = 1."""
    w2 = 1.0 - worley(px, py, pz, 2, tab)
    w4 = 1.0 - worley(px, py, pz, 4, tab)
    w8 = 1.0 - worley(px, py, pz, 8, tab)
    w16 = 1.0 - worley(px, py, pz, 16, tab)
    r = w2 * 0.625 + w4 * 0.25 + w8 * 0.125
    g = w4 * 0.625 + w8 * 0.25 + w16 * 0.125
    b = w8 * 0.75 + w16 * 0.25
    return r, g, b, np.ones_like(r)


def bake(recipe, size, tab):
    """Return float32 volume [z, y, x, 4]."""
    vol = np.empty((size, size, size, 4), dtype=np.float32)
    idx = np.arange(size, dtype=np.float64) / size
    py = idx[None, :, None]
    px = idx[None, None, :]
    for z0 in range(0, size, CHUNK):
        pz = idx[z0:z0 + CHUNK][:, None, None]
        chans = recipe(px, py, pz, tab)
        for c, arr in enumerate(chans):
            vol[z0:z0 + CHUNK, :, :, c] = np.broadcast_to(arr, (len(pz), size, size))
    return vol


def to_bytes(vol):
    return (255.0 * vol).astype(np.uint8)  # int(255*v): truncation, as the original


# ---------------------------------------------------------------- output

IMPORT_TEMPLATE = """[remap]

importer="3d_texture"
type="CompressedTexture3D"

[deps]

source_file="res://{res_path}"

[params]

compress/mode=0
compress/high_quality=false
compress/lossy_quality=0.7
compress/hdr_compression=1
compress/channel_pack=0
mipmaps/generate=true
mipmaps/limit=-1
slices/horizontal=1
slices/vertical={slices}
"""


def write_strip(vol_u8, name):
    size = vol_u8.shape[0]
    strip = vol_u8.reshape(size * size, size, 4)  # slice z at rows [z*size, (z+1)*size)
    path = os.path.join(OUT_DIR, name)
    Image.fromarray(strip, "RGBA").save(path, optimize=False, compress_level=9)
    res_path = os.path.relpath(path, ROOT).replace(os.sep, "/")
    with open(path + ".import", "w", newline="\n", encoding="utf-8") as fh:
        fh.write(IMPORT_TEMPLATE.format(res_path=res_path, slices=size))
    return path


def write_preview(shape_u8, detail_u8):
    """Rows: shape R,G,B,A then detail R,G,B. Columns: 4 slices, each tiled 2x2
    so seams would be visible."""
    cell = 256
    gap = 4

    def tile2(img):
        return np.tile(img, (2, 2))

    rows = []
    for vol, chans in ((shape_u8, 4), (detail_u8, 3)):
        n = vol.shape[0]
        zs = [0, n // 4, n // 2, n - 1]
        for c in range(chans):
            tiles = []
            for z in zs:
                im = Image.fromarray(tile2(vol[z, :, :, c])).resize((cell, cell), Image.NEAREST)
                tiles.append(np.asarray(im))
                tiles.append(np.full((cell, gap), 40, np.uint8))
            rows.append(np.concatenate(tiles[:-1], axis=1))
            rows.append(np.full((gap, rows[-1].shape[1]), 40, np.uint8))
    sheet = np.concatenate(rows[:-1], axis=0)
    os.makedirs(os.path.dirname(PREVIEW), exist_ok=True)
    Image.fromarray(sheet, "L").save(PREVIEW)


# ---------------------------------------------------------------- checks

def tiling_report(name, vol_u8, recipe, tab):
    """Per axis: mean/max |wrap step| (last -> first slice) vs mean/max interior
    neighbour step; plus exact check that evaluating at coord 1.0 reproduces
    face 0 (all 6 faces: the 0-face and the 1.0-face of each axis)."""
    v = vol_u8.astype(np.int16)
    size = v.shape[0]
    lines = []
    for axis, label in ((2, "x"), (1, "y"), (0, "z")):
        first = np.take(v, 0, axis=axis)
        last = np.take(v, size - 1, axis=axis)
        wrap = np.abs(first - last)
        inner = np.abs(np.diff(v, axis=axis))
        lines.append(f"  {name} {label}: wrap mean {wrap.mean():.3f} max {wrap.max()} | "
                     f"interior mean {inner.mean():.3f} max {inner.max()}")
    # Evaluate the generator at coord = 1.0 on each axis and compare with coord 0.
    idx = np.arange(size, dtype=np.float64) / size
    one = np.array([[[1.0]]])
    worst = 0.0
    for axis in range(3):
        coords = [idx[None, None, :], idx[None, :, None], idx[:1][:, None, None]]  # x, y, z
        c0 = list(coords)
        c1 = list(coords)
        c0[axis] = np.zeros((1, 1, 1))
        c1[axis] = one
        a = np.stack([np.broadcast_to(ch, np.broadcast(*c0).shape) for ch in recipe(*c0, tab)])
        b = np.stack([np.broadcast_to(ch, np.broadcast(*c1).shape) for ch in recipe(*c1, tab)])
        worst = max(worst, float(np.abs(a - b).max()))
    lines.append(f"  {name} generator f(1.0) vs f(0) max abs diff over 3 axes: {worst:.3e}")
    return lines


def range_report(name, vol_f, chans):
    out = []
    for c in range(chans):
        ch = vol_f[..., c]
        out.append(f"  {name} {'RGBA'[c]}: min {ch.min():.4f} max {ch.max():.4f} "
                   f"mean {ch.mean():.4f}")
    return out


# ---------------------------------------------------------------- main

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--seed", type=int, default=2017)
    ap.add_argument("--no-preview", action="store_true")
    args = ap.parse_args()
    os.makedirs(OUT_DIR, exist_ok=True)
    tab = Tables(args.seed)

    t0 = time.perf_counter()
    shape = bake(shape_texels, 128, tab)
    t1 = time.perf_counter()
    detail = bake(detail_texels, 32, tab)
    t2 = time.perf_counter()
    shape_u8, detail_u8 = to_bytes(shape), to_bytes(detail)
    write_strip(shape_u8, "cloud_shape_128.png")
    write_strip(detail_u8, "cloud_detail_32.png")
    t3 = time.perf_counter()
    if not args.no_preview:
        write_preview(shape_u8, detail_u8)

    print(f"timing: shape {t1 - t0:.2f} s, detail {t2 - t1:.2f} s, png write {t3 - t2:.2f} s")
    for line in range_report("shape", shape, 4) + range_report("detail", detail, 3):
        print(line)
    for line in (tiling_report("shape", shape_u8, shape_texels, tab)
                 + tiling_report("detail", detail_u8, detail_texels, tab)):
        print(line)
    return 0


if __name__ == "__main__":
    sys.exit(main())
