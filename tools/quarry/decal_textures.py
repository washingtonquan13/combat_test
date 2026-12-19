"""Draws the quarry's ground marks: ash, cart ruts, drag marks, cracked mud, spills.

    python tools/quarry/decal_textures.py <work dir>

Writes <mark>_color.png (sRGB, alpha = how much of the mark shows) and
<mark>_normal.png (OpenGL). ground_decals.gd packs them and places them.
"""
import os
import sys

import numpy as np
import scipy.ndimage as ndi
from PIL import Image

N = 1024


def ss(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def noise(rng, size, octaves=4, squash=(1, 1)):
    """0..1, flat histogram; `size` is a feature as a part of the picture."""
    out = np.zeros((N, N))
    for o in range(octaves):
        s = max(size * N / 2 ** o / 4, 0.6)
        n = ndi.gaussian_filter(rng.standard_normal((N, N)), (s * squash[0], s * squash[1]), mode="wrap")
        out += n / n.std() * 0.55 ** o
    order = np.empty(out.size)
    order[np.argsort(out, axis=None)] = np.linspace(0, 1, out.size)
    return order.reshape(N, N)


def save(d, name, rgb, alpha, height, strength):
    rgb = np.clip(rgb, 0, 1)
    out = np.dstack([rgb, np.clip(alpha, 0, 1)])
    Image.fromarray(np.round(out * 255).astype("u1"), "RGBA").save(os.path.join(d, name + "_color.png"))
    gy, gx = np.gradient(ndi.gaussian_filter(height, 1.0))
    n = np.dstack([-gx * strength, gy * strength, np.ones((N, N))])
    n /= np.linalg.norm(n, axis=2, keepdims=True)
    # The normal fades by the same alpha, so a mark's rim has no step.
    Image.fromarray(np.round((n * 0.5 + 0.5) * 255).astype("u1"), "RGB").save(os.path.join(d, name + "_normal.png"))


def flat(*rgb):
    return np.ones((N, N, 1)) * np.array(rgb) / 255.0


def mix(a, b, t):
    return a * (1 - t[..., None]) + b * t[..., None]


def main():
    d = sys.argv[1]
    os.makedirs(d, exist_ok=True)
    v, u = (np.mgrid[0:N, 0:N] + 0.5) / N * 2 - 1
    rng = np.random.default_rng(11)
    big, mid, fine = noise(rng, 0.25), noise(rng, 0.07), noise(rng, 0.015)
    edge = ss(1.0, 0.82, np.maximum(np.abs(u), np.abs(v)))

    # Ash: pale in the middle, a broken black ring, soot thinning outwards.
    r = np.hypot(u, v) + (big - 0.5) * 0.14 + (mid - 0.5) * 0.16 + (fine - 0.5) * 0.08
    ash = ss(0.55, 0.3, r) * ss(0.2, 0.6, mid * 0.6 + fine * 0.4 + 0.15)
    rgb = mix(flat(30, 27, 25), flat(132, 126, 117), ash * (0.55 + 0.45 * fine))
    coal = ss(0.93, 0.97, fine) * ss(0.6, 0.35, r)
    rgb = mix(rgb, flat(14, 12, 11), coal)
    alpha = ss(0.98, 0.45, r) ** 1.5 * (0.55 + 0.45 * ss(0.2, 0.8, mid * 0.5 + fine * 0.5)) * 0.88 * edge
    save(d, "ash", rgb, alpha, (fine * 0.5 + mid) * 3 * ss(0.7, 0.3, r) + coal * 3, 1.0)

    # Ruts: two wheel grooves along v, with the soil they pushed up beside them.
    wob = ndi.gaussian_filter1d(rng.standard_normal(N), 70, mode="wrap")
    wob = (wob / wob.std() * 0.018)[:, None]
    height = np.zeros((N, N))
    groove = np.zeros((N, N))
    for side in (-0.68, 0.68):
        x = np.abs(u - side - wob + (mid - 0.5) * 0.03)
        groove = np.maximum(groove, ss(0.15, 0.06, x))
        height += 9 * np.exp(-((x - 0.19) / 0.05) ** 2) * mid
    worn = ss(0.2, 0.55, noise(rng, 0.3, 3, (1.6, 0.6)) + 0.12)
    height -= groove * 14
    ends = ss(1.0, 0.6, np.abs(v) + (big - 0.5) * 0.3)
    alpha = groove * worn * ends * edge * (0.62 + 0.3 * fine)
    save(d, "ruts", mix(flat(64, 50, 37), flat(86, 69, 51), fine), alpha, height * worn + fine * 2, 0.55)

    # Drag: a sheaf of scrapes along v, deepest where the load first bit.
    grain = noise(rng, 0.05, 4, (14, 0.5))
    load = ss(0.62, 0.35, np.abs(u - 0.14 * np.sin(v * 2.2)) + (big - 0.5) * 0.2)
    scrape = load * ss(0.5, 0.75, grain)
    ends = ss(1.0, 0.55, np.abs(v) + (mid - 0.5) * 0.35)
    tone = mix(flat(78, 62, 46), flat(150, 130, 102), ss(0.82, 0.95, grain))
    save(d, "drag", tone, scrape * ends * edge * (0.55 + 0.35 * fine), -scrape * 8 + fine * 2, 0.6)

    # Cracked mud: the borders of cells, widest in the middle.
    pts = rng.random((150, 2)) * N
    tiled = np.concatenate([pts + [i * N, j * N] for i in (-1, 0, 1) for j in (-1, 0, 1)])
    from scipy.spatial import cKDTree
    yy, xx = np.mgrid[0:N, 0:N]
    q = np.stack([yy + (mid - 0.5) * 46 + (fine - 0.5) * 12, xx + (big - 0.5) * 60 + (fine - 0.5) * 12], -1)
    near = cKDTree(tiled).query(q.reshape(-1, 2), 2)[0].reshape(N, N, 2)
    gap = near[..., 1] - near[..., 0]
    r = np.hypot(u, v) + (big - 0.5) * 0.5
    dry = ss(0.95, 0.35, r)
    crack = ss(9 * dry + 1, 2 * dry, gap) * dry
    plate = ss(2, 34, gap)
    tone = mix(mix(flat(118, 98, 74), flat(142, 120, 92), big), flat(38, 30, 23), crack)
    save(d, "cracks", tone, np.maximum(crack * 0.95, dry * 0.38 * (0.6 + 0.4 * mid)) * edge, plate * 9 * dry + fine * 2, 0.6)

    # Spill: a dark patch soaked into the ground, with spatter round it.
    r = np.hypot(u * 1.15, v) + (big - 0.5) * 0.55 + (mid - 0.5) * 0.12
    pool = ss(0.62, 0.5, r)
    spots = ss(0.9, 0.93, noise(rng, 0.035, 2)) * ss(0.95, 0.6, r)
    rim = pool * ss(0.42, 0.56, r)
    save(d, "spill", mix(flat(46, 36, 27), flat(28, 22, 17), rim), np.maximum(pool * (0.6 + 0.15 * mid + 0.15 * rim), spots * 0.6) * edge,
         fine * 2, 0.5)


main()
