"""Bakes the night sky's stars and Milky Way:
    python -P tools/sky/bake_stars.py <stars.6.json> assets/sky/stars
<stars.6.json>: d3-celestial (BSD 3-clause), the Hipparcos stars to magnitude 6.

star_catalogue.tres: a float texture read with texelFetch. Its first
6 * CELLS^2 texels are one per cell of a cube around the sky: (first star,
how many). Then the stars: (place on the cube face x, y, magnitude, B-V). A
star is listed in every cell its light reaches, so a pixel reads one cell.
Frame: z = the celestial pole, x = right ascension RA0.

milky_way.png: the band's glow, galactic longitude across, latitude +-LAT.
Painted, with its bright clouds and the Great Rift where the real ones are.
"""
import base64, json, os, sys
import numpy as np, cv2
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from paint_sheet import fbm

CELLS = 64
WIDTH = 256
# The right ascension due south at midnight of day 0: Orion stands high then.
RA0 = 75.0
LAT = 45.0
MW = (4096, 1024)
# Made-up stars below the catalogue's limit.
FAINT, FAINT_FROM, FAINT_TO = 17000, 5.9, 7.2
# Reach of a star's light, radians; realistic_sky.gdshader has the same.
REACH, GLOW_REACH, GLOW_MAG = 0.006, 0.02, 2.6

# Which axes are a cube face's x, y and outward, per pair of faces.
AX = [(1, 2, 0), (0, 2, 1), (0, 1, 2)]


def unit(lon, lat):
    lon, lat = np.radians(lon), np.radians(lat)
    return np.stack([np.cos(lat) * np.cos(lon), np.cos(lat) * np.sin(lon), np.sin(lat)], -1)


def galactic_axes():
    """Rows: toward the galactic centre, longitude 90, the north galactic pole."""
    pole, centre = unit(192.859 - RA0, 27.128), unit(266.405 - RA0, -28.936)
    return np.stack([centre, np.cross(pole, centre), pole])


def milky_way():
    w, h = MW
    u = (np.arange(w) + .5) / w
    v = (np.arange(h) + .5) / h
    x, y = np.meshgrid(u, v)
    l = (x * 360 + 180) % 360 - 180        # column 0 = the galactic centre
    b = LAT - y * 2 * LAT
    # Noise cells are about square: 360 degrees across, 90 down.
    n = lambda f, seed, o, g=.55: fbm(x, y, 4 * f, f, seed, o, g)
    wx, wy = x + .012 * n(2, 80, 4), y + .05 * n(2, 81, 4)
    nw = lambda f, seed, o, g=.55: fbm(wx, wy, 4 * f, f, seed, o, g)
    bump = lambda l0, b0, sl, sb: np.exp(-(((l - l0 + 180) % 360 - 180) / sl) ** 2 - ((b - b0) / sb) ** 2)
    c = np.exp(-(l / 60) ** 2)
    wide = 5.5 + 5 * c + 2 * n(1, 82, 2)
    g = (.13 + .72 * c) * np.exp(-np.abs(b / wide) ** 1.6) + .035 * np.exp(-np.abs(b) / 16)
    g += .75 * bump(0, -3, 13, 7) + .35 * bump(27, -2, 7, 4) + .38 * bump(75, 1, 13, 5) + .34 * bump(-73, -1, 14, 4) + .14 * bump(135, -1, 22, 5)
    g *= np.exp(2.2 * nw(3, 83, 8, .62))
    # Dust: torn lanes along the middle, deepest in the Great Rift (Cygnus to
    # the centre), with side branches.
    mid = b - 1.0 - 3.0 * n(2, 84, 3) - 2.0 * bump(40, 0, 45, 90)
    rift = np.exp(-(l - 30) ** 2 / 55 ** 2)
    lane = np.exp(-(mid / (2.0 + 2.2 * rift)) ** 2)
    torn = np.clip(.5 + 3.4 * nw(5, 85, 8, .62), 0, 1.6)
    side = np.clip(nw(3, 87, 7, .6) * 5 - .25, 0, 1.5) * np.exp(-(mid / 10) ** 2)
    tau = lane * torn * (.7 + 1.5 * rift) + side * (.45 + .8 * rift) * torn
    edge = np.clip((LAT - np.abs(b)) / 12, 0, 1)
    glow = g * edge * edge * (3 - 2 * edge)
    warm = np.clip(1.1 * np.exp(-(l / 45) ** 2 - (b / 14) ** 2), 0, 1)[..., None]
    tint = np.array([.62, .78, 1.0]) * (1 - warm) + np.array([1.0, .87, .72]) * warm
    rgb = glow[..., None] * tint * np.exp(-tau[..., None] * np.array([.75, .95, 1.2]))
    return rgb / np.percentile(rgb.max(-1), 99.9)


def faint_stars(mw):
    rng = np.random.default_rng(7)
    out, lum = [], mw.mean(-1) ** .8
    axes = galactic_axes()
    while len(out) < FAINT:
        d = rng.normal(size=(20000, 3))
        d /= np.linalg.norm(d, axis=1)[:, None]
        g = d @ axes.T
        x = (np.degrees(np.arctan2(g[:, 1], g[:, 0])) % 360 / 360 * MW[0]).astype(int) % MW[0]
        b = np.degrees(np.arcsin(np.clip(g[:, 2], -1, 1)))
        y = np.clip((LAT - b) / (2 * LAT) * MW[1], 0, MW[1] - 1).astype(int)
        out += list(d[rng.random(len(d)) < .16 + .84 * np.clip(lum[y, x] * 1.4, 0, 1)])
    d = np.array(out[:FAINT])
    # Numbers grow about 3x per magnitude.
    lo, hi = 10 ** (.5 * FAINT_FROM), 10 ** (.5 * FAINT_TO)
    mag = 2 * np.log10(lo + rng.random(FAINT) * (hi - lo))
    return d, mag, np.clip(rng.normal(.55, .45, FAINT), -.2, 1.8)


def face_of(d):
    """The shader's star_cell(): (face, q) with q.xy/|q.z| on the face."""
    a = np.abs(d)
    ax = 0 if a[0] >= a[1] and a[0] >= a[2] else 1 if a[1] >= a[2] else 2
    q = d[list(AX[ax])]
    return ax * 2 + (0 if q[2] > 0 else 1), q


def main():
    feats = json.load(open(sys.argv[1], encoding="utf8"))["features"]
    pos = np.array([f["geometry"]["coordinates"][:2] for f in feats], float)
    mag = np.array([f["properties"]["mag"] for f in feats], float)
    bv = np.array([float(f["properties"]["bv"] or .5) for f in feats])
    mw = milky_way()
    srgb = np.where(mw <= .0031308, mw * 12.92, 1.055 * np.clip(mw, 0, 4) ** (1 / 2.4) - .055)
    noise = np.random.default_rng(1).random(srgb.shape)
    cv2.imwrite(os.path.join(sys.argv[2], "milky_way.png"), np.clip(srgb * 255 + noise, 0, 255).astype(np.uint8)[..., ::-1])
    fd, fm, fb = faint_stars(mw)
    d = np.concatenate([unit(pos[:, 0] - RA0, pos[:, 1]), fd])
    mag, bv = np.concatenate([mag, fm]), np.concatenate([bv, fb])
    cells = [[] for _ in range(6 * CELLS * CELLS)]
    ring = np.array([(0, 0)] + [(np.cos(t), np.sin(t)) for t in np.arange(16) / 16 * 2 * np.pi])
    for i in range(len(d)):
        r = GLOW_REACH if mag[i] < GLOW_MAG else REACH
        s = np.cross(d[i], [0, 0, 1.] if abs(d[i][2]) < .9 else [1., 0, 0])
        s /= np.linalg.norm(s)
        t = np.cross(d[i], s)
        hit = set()
        for k in (1, .5):
            for e in ring * r * k:
                f, q = face_of(d[i] + s * e[0] + t * e[1])
                c = np.clip(((q[:2] / abs(q[2]) * .5 + .5) * CELLS).astype(int), 0, CELLS - 1)
                hit.add(f * CELLS * CELLS + c[1] * CELLS + c[0])
        for h in hit:
            cells[h].append(i)
    # A star is stored relative to the cell's own face, even from next door.
    index, stars = np.zeros((len(cells), 4), np.float32), []
    for c, ids in enumerate(cells):
        index[c, :2] = len(cells) + len(stars), len(ids)
        for i in ids:
            q = d[i][list(AX[c // (CELLS * CELLS) // 2])]
            stars.append((q[0] / abs(q[2]), q[1] / abs(q[2]), mag[i], bv[i]))
    data = np.concatenate([index, np.array(stars, np.float32)])
    rows = -(-len(data) // WIDTH)
    data = np.concatenate([data, np.zeros((rows * WIDTH - len(data), 4), np.float32)])
    print(len(feats), "real +", FAINT, "faint;", len(stars), "entries; most in a cell", max(map(len, cells)), "size", WIDTH, rows)
    b64 = base64.b64encode(data.astype("<f4").tobytes()).decode()
    with open(os.path.join(sys.argv[2], "star_catalogue.tres"), "w", newline="\n") as f:
        f.write('[gd_resource type="ImageTexture" load_steps=2 format=4]\n\n[sub_resource type="Image" id="1"]\ndata = {\n'
                f'"data": PackedByteArray("{b64}"),\n"format": "RGBAFloat",\n"height": {rows},\n"mipmaps": false,\n"width": {WIDTH}\n}}\n\n'
                '[resource]\nimage = SubResource("1")\n')


main()
