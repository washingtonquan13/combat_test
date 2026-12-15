"""Authors the fire wall's tileable greyscale noises, from scratch.

Usage: python -I gen_fire_noise.py <out_dir> [size]

Method (our own): a real caustic simulation. A smooth periodic "water
surface" height field bends a dense grid of light rays; where rays bunch
up they draw bright folded filaments, where they spread the floor goes
dark. Everything is built in Fourier space on a torus, so every output
tiles exactly. Target statistics (mean, contrast, cells per tile,
filament width) were measured from reference fire noises; only those
numbers are used, never their pixels.

Outputs:
  fire_caustic.png  thin crossing bright filaments on mid-grey (main flame grain)
  fire_hollows.png  softer caustic with broad dark hollows (body / breakup)
  fire_smoke.png    broad soft lumpy noise, lightly swirled (wobble / muddle source)
"""
import sys
import os
import numpy as np
from PIL import Image

FOCUS_MAIN = float(os.environ.get('FOCUS_MAIN', '1.6'))
FOCUS_SOFT = float(os.environ.get('FOCUS_SOFT', '1.2'))


def spectral_field(n, k_lo, k_hi, slope, rng, aniso=1.0):
    """Periodic random field with power ~ k^slope between k_lo and k_hi."""
    kx = np.fft.fftfreq(n) * n
    ky = np.fft.fftfreq(n) * n
    KX, KY = np.meshgrid(kx, ky)
    K = np.hypot(KX * aniso, KY)
    amp = np.where((K >= k_lo) & (K <= k_hi), (K + 1e-9) ** (slope / 2.0), 0.0)
    # soft roll-off at both band edges
    amp *= np.clip((K - k_lo + 1.0) / 1.0, 0, 1) * np.exp(-((K / k_hi) ** 4))
    phase = rng.uniform(0, 2 * np.pi, (n, n))
    f = amp * np.exp(1j * phase)
    h = np.real(np.fft.ifft2(f))
    return h / (h.std() + 1e-12)


def grad_periodic(h):
    n = h.shape[0]
    k = np.fft.fftfreq(n) * 2 * np.pi
    KX, KY = np.meshgrid(k, k)
    F = np.fft.fft2(h)
    gx = np.real(np.fft.ifft2(1j * KX * F))
    gy = np.real(np.fft.ifft2(1j * KY * F))
    return gx, gy


def blur_periodic(a, sigma):
    if sigma <= 0:
        return a
    n = a.shape[0]
    k = np.fft.fftfreq(n)
    KX, KY = np.meshgrid(k, k)
    g = np.exp(-2 * (np.pi * sigma) ** 2 * (KX ** 2 + KY ** 2))
    return np.real(np.fft.ifft2(np.fft.fft2(a) * g))


def bilinear_periodic(a, x, y):
    n = a.shape[0]
    x0 = np.floor(x).astype(np.int64)
    y0 = np.floor(y).astype(np.int64)
    fx = x - x0
    fy = y - y0
    x0 %= n
    y0 %= n
    x1 = (x0 + 1) % n
    y1 = (y0 + 1) % n
    return (a[y0, x0] * (1 - fx) * (1 - fy) + a[y0, x1] * fx * (1 - fy)
            + a[y1, x0] * (1 - fx) * fy + a[y1, x1] * fx * fy)


def caustic(n, height, focus, rays_per_px=4, blur=0.8):
    """Splat a ray grid displaced by grad(height) onto an n x n torus.
    focus 1 = the floor sits where the average bump first brings rays to
    a point; above 1 the rays cross and the filaments fold and multiply."""
    gx, gy = grad_periodic(height)
    hx, _ = grad_periodic(gx)
    _, hy = grad_periodic(gy)
    strength = focus / (np.sqrt(((hx + hy) ** 2).mean()) + 1e-12)
    m = n * rays_per_px
    s = (np.arange(m) + 0.5) / rays_per_px
    X, Y = np.meshgrid(s, s)
    dx = bilinear_periodic(gx, X - 0.5, Y - 0.5)
    dy = bilinear_periodic(gy, X - 0.5, Y - 0.5)
    px = (X + strength * dx - 0.5) % n
    py = (Y + strength * dy - 0.5) % n
    x0 = np.floor(px).astype(np.int64)
    y0 = np.floor(py).astype(np.int64)
    fx = (px - x0).ravel()
    fy = (py - y0).ravel()
    x0 = x0.ravel() % n
    y0 = y0.ravel() % n
    x1 = (x0 + 1) % n
    y1 = (y0 + 1) % n
    acc = np.zeros(n * n)
    for xi, yi, w in ((x0, y0, (1 - fx) * (1 - fy)), (x1, y0, fx * (1 - fy)),
                      (x0, y1, (1 - fx) * fy), (x1, y1, fx * fy)):
        acc += np.bincount(yi * n + xi, w, minlength=n * n)
    d = acc.reshape(n, n) / (rays_per_px ** 2)
    return blur_periodic(d, blur)


def remap(a, mean, std, skew_gamma=1.0):
    """Normalise to 0..1 by robust range, bend by gamma, then hit mean/std."""
    lo, hi = np.percentile(a, [0.5, 99.9])
    a = np.clip((a - lo) / (hi - lo), 0, 1) ** skew_gamma
    a = (a - a.mean()) / (a.std() + 1e-12) * std + mean
    return np.clip(a, 0, 1)


PCT = [0, 1, 5, 25, 50, 75, 95, 99, 100]


def to_percentiles(a, targets):
    """Keep our image's ordering, give it a measured value distribution
    (targets = values at the 0,1,5,25,50,75,95,99,100th percentiles)."""
    src = np.percentile(a, PCT)
    return np.interp(a, src, targets)


def warp(a, wx, wy, amount):
    n = a.shape[0]
    Y, X = np.mgrid[0:n, 0:n].astype(np.float64)
    return bilinear_periodic(a, X + wx * amount, Y + wy * amount)


def save(a, path):
    Image.fromarray(np.round(np.clip(a, 0, 1) * 255).astype(np.uint8), "L").save(path)


def main():
    out = sys.argv[1]
    n = int(sys.argv[2]) if len(sys.argv) > 2 else 512
    os.makedirs(out, exist_ok=True)
    rng = np.random.default_rng(20261215)
    sc = n / 512.0

    # --- main caustic: ~5 cells per tile, folded so filaments cross.
    h = spectral_field(n, 2, 9, -4.0, rng)
    h2 = spectral_field(n, 6, 20, -3.0, rng)
    c1 = caustic(n, h + 0.12 * h2, FOCUS_MAIN, blur=0.7 * sc)
    # broad shading under the filaments: the mid-grey cells are not flat
    shade = spectral_field(n, 1, 6, -4.0, rng)
    ci = np.log1p(c1 * 1.4)
    ci = ci / ci.std()
    soft = blur_periodic(ci, 6 * sc)
    main_c = 0.75 * ci + 0.45 * soft + 0.45 * shade
    main_c = to_percentiles(main_c, [0.08, 0.17, 0.22, 0.29, 0.37, 0.50, 0.70, 0.87, 1.0])
    save(main_c, os.path.join(out, "fire_caustic.png"))

    # --- softer caustic with dark hollows: fewer, broader cells,
    # filaments blurred a little, multiplied by a slow hollowing field.
    h = spectral_field(n, 1.5, 6, -4.0, rng)
    c2 = caustic(n, h + 0.15 * spectral_field(n, 5, 14, -3.0, rng), FOCUS_SOFT, blur=1.4 * sc)
    c2 = np.log1p(c2 * 1.2)
    c2 = c2 / c2.std()
    hollow = spectral_field(n, 2, 7, -3.5, rng)
    hollow = 1.0 / (1.0 + np.exp(-1.6 * hollow))  # 0..1, broad dark pools
    body = (0.6 * c2 + 0.9 * blur_periodic(c2, 10 * sc)) * (0.35 + 0.65 * hollow)
    body = to_percentiles(body, [0.08, 0.20, 0.29, 0.39, 0.48, 0.59, 0.75, 0.87, 1.0])
    save(body, os.path.join(out, "fire_hollows.png"))

    # --- smoke: lumpy fBm, ~4 lumps per tile, gently swirled.
    s = spectral_field(n, 3, 48, -3.4, rng)
    wx = spectral_field(n, 1, 5, -4.0, rng)
    wy = spectral_field(n, 1, 5, -4.0, rng)
    s = warp(s, wx, wy, 10.0 * sc)
    s = to_percentiles(s, [0.0, 0.06, 0.13, 0.29, 0.42, 0.55, 0.76, 0.89, 1.0])
    save(s, os.path.join(out, "fire_smoke.png"))
    scorch(out, rng, main_c, s)
    print("wrote", out)


def scorch(out, rng, grain, smoke):
    """Ground decal for an 8 m wall: char (RGBA albedo) and ember glow (RGB).
    Texture spans 10 m x 2.5 m; the wall runs along x through the middle."""
    w, h = 1024, 256
    y, x = np.mgrid[0:h, 0:w].astype(np.float64)
    gx = (x / w - 0.5) * 10.0  # metres
    gy = (y / h - 0.5) * 2.5
    sm = np.tile(smoke, (1, 2))[:h * 1, :w]
    sm2 = np.tile(smoke[::2, ::2], (2, 4))[:h, :w]
    gr = np.tile(np.roll(grain, 131, axis=1)[::2, ::2], (1, 4))[:h, :w]
    # distance outside the burning strip (4.2 m half length, 0.55 m half width)
    dx = np.maximum(np.abs(gx) - 4.1, 0)
    dy = np.maximum(np.abs(gy) - 0.45, 0)
    d = np.hypot(dx, dy) + (sm - 0.45) * 0.6
    char = np.clip(1.0 - d / 0.75, 0, 1) ** 1.4
    char *= 0.75 + 0.25 * sm2
    alb = np.zeros((h, w, 4))
    alb[..., 0] = 0.035 + 0.03 * sm2
    alb[..., 1] = 0.028 + 0.02 * sm2
    alb[..., 2] = 0.024 + 0.015 * sm2
    alb[..., 3] = np.clip(char * 0.95, 0, 1)
    Image.fromarray(np.round(alb * 255).astype(np.uint8), "RGBA").save(os.path.join(out, "scorch.png"))
    # glow: hot under the flames, cracks from the caustic grain, fading out
    core = np.clip(1.0 - np.hypot(np.maximum(np.abs(gx) - 4.0, 0), np.maximum(np.abs(gy) - 0.3, 0)) / 0.55, 0, 1)
    cracks = np.clip((gr - 0.45) * 2.4, 0, 1)
    glow = core ** 1.5 * (0.35 + 0.65 * cracks) * (0.6 + 0.4 * sm)
    g = np.zeros((h, w, 3))
    g[..., 0] = glow
    g[..., 1] = glow ** 1.6 * 0.42
    g[..., 2] = glow ** 3 * 0.08
    Image.fromarray(np.round(np.clip(g, 0, 1) * 255).astype(np.uint8), "RGB").save(os.path.join(out, "scorch_glow.png"))


if __name__ == "__main__":
    main()
