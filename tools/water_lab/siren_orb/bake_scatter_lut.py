"""Own scattering lookup table for the SubsurfaceRefraction port.

What the table is (decoded from PoE2's SubsurfaceRefraction node and its
generator comment, then confirmed by simulation):
  x = (i + 0.5) / 64  -> cosine of the refracted ray to the normal
  y = (j + 0.5) / 64  -> "free run scale" s; free path = 1 / s - 1, in units of
                         the subsurface distance (1)
  R = average number of scatter events, G = average path length (relative).
The medium is a sphere of radius 1 (IOR 1.33, Fresnel at the wall, total
internal reflection past 48.75 deg), entered at the wall with the given cosine.
Photons march in steps of 0.01 (a step stops exactly at the wall) and scatter
with probability 1 - exp(-step / free path) per full step, Henyey-Greenstein
phase g = 0.15 (fitted: isotropic leaves the long walks ~10 % short); a walk
ends when it leaves the sphere, after path 10 (1000 steps) or 256 wall bounces.

This script simulates that model itself (no PoE data is read) and writes
textures/scatter_lut.png: RGBA8, R/G channels of the table each stored as a
16-bit log2 code (hi byte, lo byte), log2 range [-8, 8].
Run: python -I bake_scatter_lut.py [photons_per_texel] [raw_dump.npy]
"""
import os
import sys
import numpy as np
from PIL import Image

N_IOR = 1.33
DT = 0.01
STEPS = 1000
BOUNCES = 256
G_PHASE = float(os.environ.get('SIREN_LUT_G', '0.15'))  # Henyey-Greenstein g
W = H = 64
LO, HI = -8.0, 8.0


def fresnel_inside(ci):
    """Unpolarised reflectance for light inside water hitting the wall."""
    si = np.sqrt(np.maximum(0.0, 1.0 - ci * ci))
    st = N_IOR * si
    tir = st >= 1.0
    ct = np.sqrt(np.maximum(0.0, 1.0 - st * st))
    rs = ((N_IOR * ci - ct) / (N_IOR * ci + ct + 1e-12)) ** 2
    rp = ((N_IOR * ct - ci) / (N_IOR * ct + ci + 1e-12)) ** 2
    r = 0.5 * (rs + rp)
    r[tir] = 1.0
    return r


def simulate_row(j, n, rng):
    fs = (j + 0.5) / H
    free = 1.0 / fs - 1.0
    pscat = 1.0 - np.exp(-DT / free)
    cosx = np.repeat((np.arange(W) + 0.5) / W, n)
    m = cosx.size
    p = np.zeros((m, 3))
    p[:, 2] = 1.0
    d = np.zeros((m, 3))
    d[:, 2] = -cosx
    d[:, 0] = np.sqrt(1.0 - cosx * cosx)
    path = np.zeros(m)
    sc = np.zeros(m)
    bo = np.zeros(m, np.int32)
    alive = np.ones(m, bool)
    while True:
        idx = np.flatnonzero(alive)
        if idx.size == 0:
            break
        P = p[idx]
        D = d[idx]
        # exact wall intersection: a step never crosses the wall
        b = np.einsum('ij,ij->i', P, D)
        c = np.einsum('ij,ij->i', P, P) - 1.0
        t = -b + np.sqrt(np.maximum(0.0, b * b - c))
        hit = t < DT
        st = np.where(hit, t, DT)
        P = P + D * st[:, None]
        path[idx] += st
        live = np.ones(idx.size, bool)
        k = np.flatnonzero(hit)
        if k.size:
            nrm = P[k] / np.linalg.norm(P[k], axis=1, keepdims=True)
            ci = np.clip(np.einsum('ij,ij->i', D[k], nrm), 0.0, 1.0)
            refl = rng.random(k.size) < fresnel_inside(ci)
            D[k] = np.where(refl[:, None], D[k] - 2.0 * ci[:, None] * nrm, D[k])
            P[k] = nrm * (1.0 - 1e-9)
            bo[idx[k]] += 1
            live[k[~refl]] = False
        live &= (bo[idx] < BOUNCES) & (path[idx] < STEPS * DT - 1e-9)
        s = np.flatnonzero((rng.random(idx.size) < pscat) & live & ~hit)
        if s.size:
            D[s] = scatter_dir(D[s], rng)
            sc[idx[s]] += 1.0
        p[idx] = P
        d[idx] = D
        alive[idx[~live]] = False
    return sc.reshape(W, n).mean(1), path.reshape(W, n).mean(1)


def scatter_dir(w, rng):
    """Henyey-Greenstein scatter about the travel direction w (G_PHASE = 0 is isotropic)."""
    u = rng.random(w.shape[0])
    ph = rng.random(w.shape[0]) * 2.0 * np.pi
    g = G_PHASE
    if abs(g) < 1e-6:
        ct = 2.0 * u - 1.0
    else:
        ct = (1.0 + g * g - ((1.0 - g * g) / (1.0 - g + 2.0 * g * u)) ** 2) / (2.0 * g)
    stt = np.sqrt(np.maximum(0.0, 1.0 - ct * ct))
    a = np.where(np.abs(w[:, 2:3]) < 0.9, np.array([[0.0, 0.0, 1.0]]), np.array([[1.0, 0.0, 0.0]]))
    e1 = np.cross(w, a)
    e1 /= np.linalg.norm(e1, axis=1, keepdims=True)
    e2 = np.cross(w, e1)
    return w * ct[:, None] + e1 * (stt * np.cos(ph))[:, None] + e2 * (stt * np.sin(ph))[:, None]


def encode(v):
    c = np.clip((np.log2(np.maximum(v, 1e-9)) - LO) / (HI - LO), 0.0, 1.0)
    q = np.round(c * 65535.0).astype(np.uint32)
    return (q >> 8).astype(np.uint8), (q & 255).astype(np.uint8)


def main():
    n = int(sys.argv[1]) if len(sys.argv) > 1 else 4000
    here = os.path.dirname(os.path.abspath(__file__))
    rng = np.random.default_rng(20261216)
    lut = np.zeros((H, W, 2))
    for j in range(H):
        lut[j, :, 0], lut[j, :, 1] = simulate_row(j, n, rng)
        print('row', j, 'R %.3f..%.3f G %.3f..%.3f' % (lut[j, :, 0].min(), lut[j, :, 0].max(),
              lut[j, :, 1].min(), lut[j, :, 1].max()), flush=True)
    if len(sys.argv) > 2:   # optional raw float dump (outside the project) for error checks
        np.save(sys.argv[2], lut.astype(np.float32))
    rh, rl = encode(lut[:, :, 0])
    gh, gl = encode(lut[:, :, 1])
    Image.fromarray(np.dstack([rh, rl, gh, gl]), 'RGBA').save(os.path.join(here, 'textures', 'scatter_lut.png'))
    print('wrote textures/scatter_lut.png')


if __name__ == '__main__':
    main()
