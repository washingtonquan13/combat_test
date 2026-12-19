"""Bakes a wind sky's cloud sheet, which repeats seamlessly:
    python -P tools/sky/paint_sheet.py <out.png> [size]
Raw noise (0.5 = zero, see ENC), shaped in world/sky/sky_wind.gdshaderinc.
R high streaks, G low deck, B torn low scraps, A gap mask. x = the long axis.
"""
import sys
import numpy as np, cv2

ENC = 1.2
N = 4096


def perlin(x, y, px, py, seed):
    ix, iy = np.floor(x).astype(np.int32), np.floor(y).astype(np.int32)
    fx, fy = (x - ix).astype(np.float32), (y - iy).astype(np.float32)
    ang = np.random.default_rng(seed).random((py, px), dtype=np.float32) * 2 * np.pi
    u, v = (t * t * t * (t * (t * 6 - 15) + 10) for t in (fx, fy))

    def g(a, b):
        t = ang[(iy + b) % py, (ix + a) % px]
        return np.cos(t) * (fx - a) + np.sin(t) * (fy - b)
    return (g(0, 0) * (1 - u) + g(1, 0) * u) * (1 - v) + (g(0, 1) * (1 - u) + g(1, 1) * u) * v


def fbm(x, y, fx, fy, seed, octaves, gain=.5):
    out, amp, tot = 0, 1., 0.
    for o in range(octaves):
        px, py = fx << o, fy << o
        tot += amp
        if max(px, py) <= N // 3:
            out = out + amp * 1.5 * perlin(x * px, y * py, px, py, seed * 100 + o)
        amp *= gain
    return (out / tot).astype(np.float32)


def warped(x, y, f, amount, seed, octaves=5):
    return x + fbm(x, y, f, f, seed, octaves) * amount, y + fbm(x, y, f, f, seed + 1, octaves) * amount


def main():
    global N
    if len(sys.argv) > 2:
        N = int(sys.argv[2])
    t = (np.arange(N, dtype=np.float64) + .5) / N
    x, y = np.meshgrid(t, t)
    # High streaks, tile 160 km.
    a, b = warped(x, y, 3, .13, 50, 4)
    hi = .62 * fbm(a, b, 1, 6, 1, 5, .55) + .34 * fbm(a, b, 2, 31, 2, 6, .62) + .22 * fbm(a, b, 17, 37, 3, 6, .6)
    # Low deck, tile 44 km.
    a, b = warped(x, y, 2, .16, 60)
    lo = .50 * fbm(a, b, 1, 3, 11, 8) + .36 * fbm(a, b, 3, 10, 12, 7) + .20 * fbm(a, b, 12, 18, 13, 7, .6)
    # Scraps, tile 16 km: small torn pieces gathered in loose groups.
    a, b = warped(x, y, 7, .045, 70)
    sc = .55 * fbm(x, y, 2, 3, 21, 2) + .55 * fbm(a, b, 5, 11, 22, 7, .55) + .30 * fbm(a, b, 19, 34, 23, 6, .62)
    gap = fbm(x, y, 4, 4, 31, 4)
    img = np.stack([sc, lo, hi, gap], -1)  # cv2 order: B G R A
    print("std B G R A", img.std((0, 1)), "p90", np.percentile(img[::4, ::4], 90, (0, 1)))
    img = (.5 + img * ENC) * 255 + np.random.default_rng(1).random(img.shape, dtype=np.float32)
    cv2.imwrite(sys.argv[1], np.clip(img, 0, 255).astype(np.uint8))


if __name__ == "__main__":
    main()
