"""Monte Carlo of the quantity PoE2's subsurface lookup encodes (our own computation, no source pixels).

Model (read off how SubsurfaceRefraction indexes the table and from the table's own values):
  a photon starts on the surface of a unit sphere (radius = subsurface depth) heading inward with
  cos(angle to the inward normal) = x; it marches in steps of DS; after each full step it scatters
  isotropically with probability 1 - exp(-DS / mfp), mfp = 1/y - 1 (y = 1/(rel_free_run + 1)); a step that
  would cross the boundary stops on it (exact distance): Fresnel (n = N_REL) decides reflect or leave, total
  internal reflection keeps it. The walk stops on leaving, after BOUNCE_CAP reflections, or at PATH_CAP.
  Evidence in the original table: R/G = (1 - exp(-0.01/mfp))/0.01 on every row (DS = 0.01); the grazing column
  G = 256 x 2x (bounce cap 256 with exact chords); the TIR edge sits at cos = 0.66..0.68 (n ~ 1.335);
  open columns follow chord 2x / (1 - Fresnel); the trapped plateau tends to ~9.5 as scattering -> 0.
  R = mean number of scatter events, G = mean path length (in depth units).
"""
import numpy as np

DS = 0.01
N_REL = 1.345
PATH_CAP = 9.53
BOUNCE_CAP = 256
HG_G = 0.0


def scatter_dirs(d, g, rng):
    if g == 0.0:
        v = rng.normal(size=d.shape)
        return v / np.linalg.norm(v, axis=1, keepdims=True)
    u = rng.random(len(d))
    sq = (1 - g * g) / (1 - g + 2 * g * u)
    ct = np.clip((1 + g * g - sq * sq) / (2 * g), -1, 1)
    st = np.sqrt(1 - ct * ct)
    ph = rng.random(len(d)) * 2 * np.pi
    a = np.where(np.abs(d[:, 2:3]) < 0.9, np.array([[0, 0, 1.0]]), np.array([[1.0, 0, 0]]))
    t1 = np.cross(d, a); t1 /= np.linalg.norm(t1, axis=1, keepdims=True)
    t2 = np.cross(d, t1)
    return d * ct[:, None] + (t1 * np.cos(ph)[:, None] + t2 * np.sin(ph)[:, None]) * st[:, None]


def fresnel(cos_i, n):
    # light inside (index n) hitting the boundary to air; unpolarised
    sin_t = n * np.sqrt(np.maximum(0.0, 1.0 - cos_i * cos_i))
    tir = sin_t >= 1.0
    cos_t = np.sqrt(np.maximum(0.0, 1.0 - sin_t * sin_t))
    rs = (n * cos_i - cos_t) / (n * cos_i + cos_t + 1e-12)
    rp = (cos_i - n * cos_t) / (cos_i + n * cos_t + 1e-12)
    r = 0.5 * (rs * rs + rp * rp)
    return np.where(tir, 1.0, r)


def simulate(x, y, n_photons, rng, ds=DS, n_rel=N_REL, path_cap=PATH_CAP, bounce_cap=BOUNCE_CAP, jitter=False, g=HG_G):
    """x, y: 1D arrays of cell centres (same length); returns R, G per cell."""
    cells = len(x)
    cid = np.repeat(np.arange(cells), n_photons)
    m = len(cid)
    if jitter:
        xs = np.clip(x[cid] + (rng.random(m) - 0.5) / 64.0, 1e-5, 1.0)
        ys = np.clip(y[cid] + (rng.random(m) - 0.5) / 64.0, 1e-5, 1.0 - 1e-6)
    else:
        xs, ys = x[cid].copy(), y[cid].copy()
    mfp = 1.0 / ys - 1.0
    p_sc = -np.expm1(-ds / np.maximum(mfp, 1e-9))
    p = np.zeros((m, 3)); p[:, 2] = 1.0
    d = np.stack([np.sqrt(1.0 - xs * xs), np.zeros(m), -xs], 1)
    path = np.zeros(m); nsc = np.zeros(m); bounces = np.zeros(m)
    alive = np.ones(m, bool)
    while alive.any():
        i = np.nonzero(alive)[0]
        pi, di = p[i], d[i]
        b = np.einsum('ij,ij->i', pi, di)
        c = np.einsum('ij,ij->i', pi, pi) - 1.0
        t = np.maximum(-b + np.sqrt(np.maximum(b * b - c, 0.0)), 0.0)  # exact distance to the boundary
        u = rng.random(len(i))
        k = np.where(p_sc[i] >= 1.0, 1.0, np.floor(np.log1p(-u) / np.log1p(-np.minimum(p_sc[i], 1 - 1e-16))) + 1.0)
        dist_sc = k * ds
        room = path_cap - path[i]
        scat = dist_sc < t
        move = np.minimum(np.where(scat, dist_sc, t), room)
        capped = move >= room
        p[i] = pi + di * move[:, None]
        path[i] += move
        s_ok = scat & ~capped
        js = i[s_ok]
        if len(js):
            nsc[js] += 1
            d[js] = scatter_dirs(d[js], g, rng)
        b_ok = ~scat & ~capped
        jb = i[b_ok]
        if len(jb):
            nrm = p[jb] / np.linalg.norm(p[jb], axis=1, keepdims=True)
            cos_i = np.einsum('ij,ij->i', d[jb], nrm)
            refl = rng.random(len(jb)) < fresnel(np.clip(cos_i, 0, 1), n_rel)
            alive[jb[~refl]] = False
            jr = jb[refl]
            nr = nrm[refl]
            d[jr] = d[jr] - 2.0 * np.einsum('ij,ij->i', d[jr], nr)[:, None] * nr
            p[jr] = nr
            bounces[jr] += 1
            alive[jr[bounces[jr] >= bounce_cap]] = False
        alive[i[capped]] = False
    G = np.bincount(cid, path, cells) / n_photons
    R = np.bincount(cid, nsc, cells) / n_photons
    return R, G


def bake_png(table, png_path):
    """64x64 RGBA8 PNG, two 16-bit values per texel, high byte first, row 0 = y row 0:
    R,G = log2(avg scatter events) mapped from [-8, 8]; B,A = rel avg path mapped from [0, 16].
    hydrosphere.gd decodes it to an RG float texture."""
    from PIL import Image
    lr = np.clip((np.log2(np.maximum(table[..., 0], 2.0 ** -8)) + 8.0) / 16.0, 0, 1)
    lg = np.clip(table[..., 1] / 16.0, 0, 1)
    a = np.round(lr * 65535).astype(np.uint32)
    b = np.round(lg * 65535).astype(np.uint32)
    px = np.stack([a >> 8, a & 255, b >> 8, b & 255], -1).astype(np.uint8)
    Image.fromarray(px, "RGBA").save(png_path)


if __name__ == "__main__":
    # scatter_sim.py <out> [photons]      simulate, write <out>.npy and <out>.png
    # scatter_sim.py --png <in.npy> <out.png>   bake an existing run
    import sys
    from pathlib import Path
    if sys.argv[1] == "--png":
        bake_png(np.load(sys.argv[2]), sys.argv[3])
        sys.exit(0)
    n = int(sys.argv[2]) if len(sys.argv) > 2 else 4096
    rng = np.random.default_rng(20261216)
    xc = (np.arange(64) + 0.5) / 64.0
    X, Y = np.meshgrid(xc, xc)
    R = np.zeros((64, 64)); G = np.zeros((64, 64))
    for row in range(64):
        R[row], G[row] = simulate(X[row], Y[row], n, rng)
        print(row, end=' ', flush=True)
    table = np.stack([R, G], -1)
    np.save(Path(sys.argv[1]).with_suffix('.npy'), table)
    bake_png(table, Path(sys.argv[1]).with_suffix('.png'))
    print('done')
