"""Paints the cloud thickness maps for world/sky/sky_paint.gdshaderinc.

    python -P tools/sky/paint_sky.py <out_dir> [--width 4096] [name ...]

R = high thin layer, G = low layer, 8 bit, whole upper half of the sky.
Cloud detail is drawn on a flat sheet at the layer's height (so it recedes to
the horizon properly); WHERE the clouds go is painted by hand below, as soft
strokes in azimuth and elevation (deg; the day sun is at azimuth -62, dusk
-115). Owner doc: docs/systems/sky.md.
"""
import sys, os
import numpy as np, cv2

EARTH = 6371.0


def grid(w):
    h = w // 4
    az = (np.arange(w, dtype=np.float32) + .5) / w * 2 * np.pi
    t = 1 - (np.arange(h, dtype=np.float32) + .5) / h
    el = np.pi / 2 * t ** 1.5
    return np.meshgrid(az, el)


def sheet(az, el, km):
    """Where each view ray meets a shell km up: east/north km, and km/texel."""
    s = np.sin(el)
    d = -EARTH * s + np.sqrt((EARTH * s) ** 2 + 2 * EARTH * km + km * km)
    g = d * np.cos(el)
    foot = np.abs(np.gradient(g, axis=0)) + g * 2 * np.pi / az.shape[1]
    return g * np.sin(az), g * np.cos(az), foot


def _hash(ix, iy, seed):
    n = (ix.astype(np.int64) * 374761393 + iy.astype(np.int64) * 668265263 + seed * 974634541) & 0xFFFFFFFF
    n = ((n ^ (n >> 13)) * 1274126177) & 0xFFFFFFFF
    return ((n ^ (n >> 16)) & 0xFFFF).astype(np.float32) * (2 * np.pi / 65536)


def perlin(x, y, seed):
    ix, iy = np.floor(x), np.floor(y)
    fx, fy = (x - ix).astype(np.float32), (y - iy).astype(np.float32)
    ix, iy = ix.astype(np.int32), iy.astype(np.int32)
    u = fx * fx * fx * (fx * (fx * 6 - 15) + 10)
    v = fy * fy * fy * (fy * (fy * 6 - 15) + 10)

    def g(a, b):
        t = _hash(ix + a, iy + b, seed)
        return np.cos(t) * (fx - a) + np.sin(t) * (fy - b)
    return (g(0, 0) * (1 - u) + g(1, 0) * u) * (1 - v) + (g(0, 1) * (1 - u) + g(1, 1) * u) * v


def fbm(x, y, foot, size, seed, octaves=8, gain=.5, ridged=False):
    """size = km of the largest form. Detail finer than a texel fades out."""
    out, amp, tot = 0, 1., 0.
    for o in range(octaves):
        s = size / 2 ** o
        keep = np.clip(s / (foot * 2) - .5, 0, 1).astype(np.float32)
        n = perlin(x / s + 17.3 * o, y / s - 9.1 * o, seed + o) * 1.5
        if ridged:
            n = 1 - 2 * np.abs(n)
        out = out + n * amp * keep
        tot += amp
        amp *= gain
    return out / tot


def turn(x, y, deg):
    c, s = np.cos(np.radians(deg)), np.sin(np.radians(deg))
    return x * c + y * s, -x * s + y * c


def ss(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def strokes(az, el, items):
    """Soft brush strokes: (azimuth, elevation, half width, half height, tilt, strength)."""
    a, e = np.degrees(az), np.degrees(el)
    out = np.zeros_like(a)
    for (a0, e0, w, h, tilt, k) in items:
        d = (a - a0 + 180) % 360 - 180
        d = d * np.cos(np.radians(min(e0, 60)))
        x, y = turn(d, e - e0, tilt)
        out = np.maximum(out, k * np.exp(-(x / w) ** 2 - (y / h) ** 2))
    return out


def cirrus(az, el, place, seed, wind=20, stretch=7., size=26.):
    """Long combed ice strands that hook and fray."""
    x, y, f = sheet(az, el, 9.)
    wx = fbm(x, y, f, 60, seed + 50, 4) * 22
    wy = fbm(x, y, f, 60, seed + 60, 4) * 22
    x, y = turn(x + wx, y + wy, wind)
    f2 = f
    body = fbm(x / stretch, y, f2, size, seed, 5, .55)
    comb = fbm(x / (stretch * 2.2), y, f2, size / 5, seed + 20, 6, .62)
    fray = fbm(x / 2.2, y, f2, size / 6, seed + 30, 6, .6)
    v = .62 * body + .34 * comb + .22 * fray
    return np.clip(ss(.42 - .62 * place, 1.05 - .62 * place, v + .12) * ss(0, .35, place), 0, 1)


def stratus(az, el, place, seed, km=2.6, wind=100, stretch=4.5, size=9., soft=.42):
    """Flat torn sheets: smooth long body, ragged thin edges."""
    x, y, f = sheet(az, el, km)
    wx = fbm(x, y, f, 14, seed + 50, 5) * 5
    wy = fbm(x, y, f, 14, seed + 60, 5) * 5
    x, y = turn(x + wx, y + wy, wind)
    body = fbm(x / stretch, y, f, size, seed, 7, .52)
    tear = fbm(x / 1.8, y, f, size / 5, seed + 20, 6, .58)
    v = .8 * body + .2 * tear
    return np.clip(ss(.40 - .75 * place, .40 + soft - .75 * place, v) * ss(0, .3, place), 0, 1)


def deck(az, el, place, seed, km=2.8, wind=70, size=8.):
    """A rolling overcast: soft rows with thinner lanes between them."""
    x, y, f = sheet(az, el, km)
    wx = fbm(x, y, f, 22, seed + 50, 5) * 7
    wy = fbm(x, y, f, 22, seed + 60, 5) * 7
    x, y = turn(x + wx, y + wy, wind)
    big = fbm(x / 2.6, y, f, size * 2.2, seed, 7, .5)
    rows = fbm(x / 3.2, y, f, size * .55, seed + 20, 6, .5)
    wisps = fbm(x / 1.5, y, f, size * .3, seed + 30, 6, .6)
    v = .50 * big + .36 * rows + .20 * wisps
    return np.clip(.42 + 2.1 * v, .03, 1) ** 1.4 * ss(.02, .7, place + .9 * v)


def lonely(az, el):
    hi = cirrus(az, el, strokes(az, el, [
        (48, 24, 80, 9, -5, .95), (-30, 36, 60, 10, 8, .8),
        (150, 24, 90, 12, 4, .95), (-130, 30, 75, 10, -5, .85)]), 11, wind=-30, stretch=10, size=18)
    lo = stratus(az, el, strokes(az, el, [
        (14, 10, 42, 3.2, 2, 1.0), (50, 5.8, 48, 2.2, -1, 1.05), (-20, 5, 44, 2.0, 1, 1.0),
        (-75, 8.5, 38, 2.8, -2, .9), (120, 7.5, 60, 3.0, 2, 1.0), (175, 5, 60, 2.2, 0, 1.05),
        (-140, 6.5, 50, 2.6, 1, 1.0)]), 3)
    return hi, lo


def uneasy(az, el):
    e = np.degrees(el)
    place = ss(4.5, 16, e) * (1 - .55 * strokes(az, el, [(-50, 15, 45, 9, -6, 1), (130, 18, 40, 10, 5, .8)]))
    lo = deck(az, el, place, 7)
    bank = stratus(az, el, strokes(az, el, [(20, 3.4, 60, 1.1, 0, .8), (-110, 3.8, 60, 1.3, 0, .8),
                                            (150, 3.2, 60, 1.2, 0, .8)]), 23)
    hi = cirrus(az, el, np.full_like(az, .5), 31)
    return hi, np.maximum(lo, .55 * bank)


def open_day(az, el):
    hi = cirrus(az, el, strokes(az, el, [
        (30, 26, 70, 18, 24, .95), (-45, 34, 45, 16, 30, .85), (100, 40, 60, 18, 20, .9),
        (-160, 28, 80, 18, 18, .9)]), 41, wind=35, stretch=5.5, size=20)
    lo = stratus(az, el, strokes(az, el, [
        (10, 4.5, 50, 1.6, 0, .7), (70, 6, 40, 1.8, 1, .6), (-120, 5, 70, 1.8, 0, .7),
        (170, 5, 60, 1.8, 0, .7)]), 43, size=7)
    return hi, lo


SKIES = {"lonely": lonely, "uneasy": uneasy, "open": open_day}

def clean(img):
    """No specks in the clear gaps: the thin veil is smoothed and its last
    trace dropped, thick cloud is left as painted."""
    pad = 32
    b = cv2.GaussianBlur(np.hstack([img[:, -pad:], img, img[:, :pad]]), (0, 0), 2.2)[:, pad:-pad]
    w = ss(6, 30, b)
    o = b * (1 - w) + img * w
    return np.where(o < 24, np.maximum(o - 3, 0) * 24 / 21, o)


# The plane the ground shadows are cast from: its height (m) and the map's
# half size (m). Same numbers as SkyPainting.shadow_height / shadow_half_size.
SHADOW_HEIGHT, SHADOW_HALF = 150.0, 900.0


def shadow(img, depth, floor, size=1024):
    """Seen from above: what the low layer lets through of the sun, laid on a
    flat plane so a point right under a cloud in the painting is shaded by it."""
    p = (np.arange(size, dtype=np.float32) + .5) / size * 2 - 1
    x, z = np.meshgrid(p * SHADOW_HALF, p * SHADOW_HALF)  # u = x, v = z
    r = np.hypot(x, z)
    el = np.arctan2(SHADOW_HEIGHT, r)
    h, w = img.shape[:2]
    mx = ((np.arctan2(x, z) / (2 * np.pi)) % 1.0) * w - .5
    my = np.clip(1 - (el / (np.pi / 2)) ** (2 / 3), .001, .998) * h - .5
    low = cv2.GaussianBlur(img[..., 1].astype(np.float32), (0, 0), 3)
    tau = cv2.remap(low, mx, my.astype(np.float32), cv2.INTER_LINEAR, borderMode=cv2.BORDER_WRAP) / 255 * depth
    t = np.exp(-tau)
    # Full sun in the thin gaps, the floor under the thick banks.
    lo, hi = np.percentile(t[r < .6 * SHADOW_HALF], [10, 90])
    t = np.clip((t - lo) / (hi - lo), 0, 1)
    # Past the map's rim the light sees one even value, so blend to it there.
    inside = r < .6 * SHADOW_HALF
    t = t + (t[inside].mean() - t) * ss(.6, .97, r / SHADOW_HALF)
    t = floor + (1 - floor) * t
    srgb = np.where(t <= .0031308, t * 12.92, 1.055 * t ** (1 / 2.4) - .055)
    return np.clip(srgb * 255 + .5, 0, 255).astype(np.uint8)


def paint(job):
    name, out, w = job
    cv2.setNumThreads(1)
    az, el = grid(w)
    hi, lo = SKIES[name](az, el)
    img = np.stack([np.zeros_like(hi), lo, hi], -1) * 255  # cv2 is BGR
    img = clean(img.astype(np.float32))
    img += np.random.default_rng(1).random(img.shape, dtype=np.float32) * [0, 1, 1]
    cv2.imwrite(os.path.join(out, name + ".png"), np.clip(img, 0, 255).astype(np.uint8))
    return "%s: high %.3f low %.3f" % (name, hi.mean(), lo.mean())


if __name__ == "__main__":
    from multiprocessing import Pool
    args = sys.argv[1:]
    if args and args[0] == "--shadow":  # --shadow <painting.png> <low paint_depth> <floor>
        out = shadow(cv2.imread(args[1]), float(args[2]), float(args[3]))
        cv2.imwrite(args[1][:-4] + "_shadow.png", out)
        sys.exit()
    w = 4096
    if "--width" in args:
        i = args.index("--width")
        w = int(args[i + 1])
        del args[i:i + 2]
    out = args[0]
    os.makedirs(out, exist_ok=True)
    jobs = [(n, out, w) for n in args[1:] or SKIES]
    with Pool(min(3, len(jobs))) as pool:  # about 1 GB each at 4096
        for line in pool.imap_unordered(paint, jobs):
            print(line, flush=True)
