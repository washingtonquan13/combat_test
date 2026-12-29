"""One overworld layout drawn at three degrees of abstraction (docs/plans/overworld_greybox.md).
python -I tools/overworld_lab/greybox.py OUT_DIR [ABCD] [SLOPE]   writes each of them: height.bin, color.bin, solid.bin, soft.bin, paint.bin, route.json

Where things are never differs between them. Only `STYLES` does. SLOPE is how high a mass south of the
route may rise for each metre it stands from it, so the avatar stays in view: 1.6 for a camera 60 degrees down, .95 for 45.
Metres; x east, z south, sea level 0.
"""
import sys, os, json
import numpy as np
from scipy.ndimage import gaussian_filter, zoom

N, STEP = 1024, 2.0
HALF = N * STEP / 2
AX = np.arange(N) * STEP - HALF
X, Z = np.meshgrid(AX, AX)

STYLES = {
    # relief: how many times higher the land. house, block, tree: one mass each, in metres.
    'A': dict(relief=1.0, terrace=0, main=12, inter=24, path=5, deck=12, hump=3, house=(9, 12, 6), house_gap=17, wall=5,
              tree=(4.5, 13, 11), pylon=(30, 5, 140), mast=(90, 4), water=(28, 10), tower=(38, 125), hall=(40, 26), truss=(10, 1.2)),
    'B': dict(relief=2.0, terrace=0, main=20, inter=36, path=8, deck=18, hump=6, house=(17, 24, 13), house_gap=33, wall=9,
              tree=(12, 22, 21), pylon=(44, 9, 180), mast=(110, 8), water=(44, 20), tower=(58, 125), hall=(62, 42), truss=(20, 2.4)),
    'C': dict(relief=3.0, terrace=8, main=30, inter=52, path=12, deck=26, hump=10, house=(34, 42, 23), house_gap=60, wall=14,
              tree=(33, 36, 46), pylon=(60, 15, 240), mast=(120, 15), water=(60, 32), tower=(92, 125), hall=(92, 60), truss=(34, 4.5)),
}
# D: B's sizes, C's composed districts among ordinary buildings, each landmark blown up by itself, and land that rain has worn.
STYLES['D'] = dict(STYLES['B'], relief=3.0, worn=True, house_gap=28, water=(58, 27), tower=(80, 140), hall=(76, 58), truss=(30, 3.4), mast=(130, 12))
SLOPE = dict(A=1.6, B=1.6, C=1.6, D=.95)

# ---- the layout ----
SETTLE, TOWER, HALL, MAST = (-300, 800), (262, -520), (-436, -700), (-150, -935)
SHIP, SHIP_TURN = (-72, 806), -.78
PLANE, PLANE_TURN = (-300, 48), -.35
# Ramps between the interstate and the main road: where one leaves the deck and on which side, the bends between, where it
# meets the road and on which side.
# Over the main road and back from the grass on either side: to be walked as a test.
CROSS = [(-215, 420), (-300, 400), (-215, 455), (-190, 395), (-290, 350), (-190, 330)]
RAMPS = [((-430, -365), 1, [(-285, -62), (-212, -34), (-166, 6)], (44, 70), -1), ((240, 185), -1, [(122, -86), (78, -128), (58, -172)], (-212, -240), 1)]
MAIN = [(-300, 800), (-290, 640), (-250, 480), (-170, 350), (-150, 240), (-150, 120), (-90, -50), (40, -220), (90, -330), (170, -430)]
BLOCKED = [(170, -430), (150, -560), (60, -700), (-60, -800), (-150, -880)]
INTER = [(-1030, -20), (-700, -60), (-350, -90), (-50, -80), (250, -30), (480, 40), (760, 130), (1030, 200)]
PATH = [(170, -430), (60, -470), (-90, -430), (-220, -400), (-330, -470), (-370, -560), (-365, -630), (-290, -760), (-150, -880)]
# D's way through town keeps to the streets, and goes round the block where a fallen building bars one (WRECK).
WRECK = (76, -426)
TOWN = [(170, -430), (98, -426), (98, -470), (54, -470), (54, -426), (-166, -426)]
RIVER = [(-1030, 120), (-600, 220), (-350, 170), (-150, 230), (60, 250), (250, 330), (500, 330)]
# D's river swings; a bend it has left lies by itself. Levees follow it from bend to sea, broken where BREACH let it into
# the low neighbourhood.
BENDS = [(-1060, 200), (-930, 180), (-800, 330), (-660, 330), (-590, 180), (-470, 130), (-370, 215), (-250, 262), (-150, 232), (-30, 215), (70, 290), (200, 345), (310, 280), (470, 290), (620, 330)]
OXBOW = [(-715, 455), (-660, 545), (-575, 530), (-535, 450), (-575, 395)]
BREACH, LEVEE = (72, 372), 82      # LEVEE: metres from the middle of the river to the crest
FORESTS = [(-540, 560, 250), (-660, -620, 270), (300, -860, 150)]
SUNKEN = (30, 440, 120)
CITY = (110, -390, 235, 215)
PLACES = [("Settlement", 0), ("Water tower", 330), ("River bridge", 575), ("Interstate", 840), ("Ruined city", 1080),
          ("Great tower", 1290), ("Wetland", 1660), ("Domed hall", 1960), ("Radio mast", 2250)]


def curve(points, step=4.0):
    p = np.array(points, float)
    for _ in range(4):
        q = np.empty((len(p) * 2, 2)); q[0] = p[0]; q[-1] = p[-1]
        q[1:-1:2] = p[:-1] * .75 + p[1:] * .25; q[2:-1:2] = p[:-1] * .25 + p[1:] * .75
        p = q
    s = np.r_[0, np.cumsum(np.hypot(*np.diff(p, axis=0).T))]
    at = np.linspace(0, s[-1], int(s[-1] / step) + 1)
    return np.c_[np.interp(at, s, p[:, 0]), np.interp(at, s, p[:, 1])]


def corners(points, r=5):
    """A way that turns at its points like a street, each corner held to about `r` metres."""
    p = np.array(points, float); out = [p[0]]
    for a, b, c in zip(p, p[1:], p[2:]):
        u, v = (a - b) / np.hypot(*(a - b)), (c - b) / np.hypot(*(c - b)); out += [b + u * r * 2.5, b + u * r, b + v * r, b + v * r * 2.5]      # and never the last, which what follows brings
    return [tuple(q) for q in out]


def nearest(line, x, z):
    """Distance to a line, and which of its points is nearest."""
    from scipy.spatial import cKDTree
    d, i = cKDTree(line).query(np.c_[np.ravel(x), np.ravel(z)])
    return d.reshape(np.shape(x)), i.reshape(np.shape(x))


def noise(cells, seed):
    r = np.random.default_rng(seed).uniform(-1, 1, (cells + 3, cells + 3))
    return zoom(r, N / cells, order=3)[:N, :N]


def stand_y(h, x, z):
    return h[int(np.clip((z + HALF) / STEP, 0, N - 1)), int(np.clip((x + HALF) / STEP, 0, N - 1))]


def strip(line, width):
    from shapely import LineString
    return LineString(line).buffer(width / 2, cap_style='flat', join_style='round')


def outline(x, z, w, d, turn=0.0):
    """What a building covers, seen from above."""
    from shapely import Polygon
    o = np.array([(-w, -d), (w, -d), (w, d), (-w, d)]) / 2; c, s = np.cos(turn), np.sin(turn)
    return Polygon(np.c_[x + o[:, 0] * c - o[:, 1] * s, z + o[:, 0] * s + o[:, 1] * c])


def across(line, i, deep, wide, shift=0.0):
    """A rectangle lying across a line at its point i, `deep` along it and `wide` over it."""
    from shapely import Polygon
    d = line[min(i + 1, len(line) - 1)] - line[max(i - 1, 0)]; d = d / np.hypot(*d); q = np.array([-d[1], d[0]]); c = line[i] + d * shift
    return Polygon([c - d * deep / 2 - q * wide / 2, c + d * deep / 2 - q * wide / 2, c + d * deep / 2 + q * wide / 2, c - d * deep / 2 + q * wide / 2])


def joined(parts, corner=14):
    """One outline from many, its inner corners rounded out as a kerb is."""
    from shapely import unary_union
    return unary_union(parts).buffer(corner).buffer(-corner)


def heights(parts):
    """The height of a paved place from the roads through it, each (line, its heights, its width): the nearer the more."""
    fine = []
    for line, y, width in parts:      # a point every quarter metre, or the road would climb in steps
        k = np.arange(len(line)); f = np.linspace(0, k[-1], int(k[-1] * 16) + 1); fine.append((np.c_[np.interp(f, k, line[:, 0]), np.interp(f, k, line[:, 1])], np.interp(f, k, y), width))
    def at(x, z):
        up, down = 0.0, 0.0
        for line, y, width in fine:
            d, i = nearest(line, x, z); w = np.maximum(d - width * .4, .3) ** -4.0; up = up + w * y[i]; down = down + w
        return up / down
    return at


def ramp(a, b, v):
    t = np.clip((v - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


# ---- masses ----
class Shapes:
    def __init__(self): self.v, self.c = [], []

    def tris(self, t, colour):
        t = np.asarray(t, float).reshape(-1, 3)
        self.v.append(t); self.c.append(np.tile(colour, (len(t), 1)))

    def prism(self, base, top, y0, y1, colour, turn=0.0, at=(0, 0), lean=(0, 0)):
        """base, top: outlines of equal length, seen from above, clockwise in x east, z south."""
        co, si = np.cos(turn), np.sin(turn)
        def put(o, y, off):
            o = np.asarray(o, float)
            return np.c_[at[0] + off[0] + o[:, 0] * co - o[:, 1] * si, np.full(len(o), y), at[1] + off[1] + o[:, 0] * si + o[:, 1] * co]
        a, b = put(base, y0, (0, 0)), put(top, y1, lean)
        t = []
        for i in range(len(a)):
            j = (i + 1) % len(a)
            t += [a[i], b[i], b[j], a[i], b[j], a[j]]
            t += [b.mean(0), b[j], b[i]]
        self.tris(np.array(t)[::-1], colour)

    def box(self, x, z, w, d, y0, y1, colour, turn=0.0, taper=1.0, lean=(0, 0)):
        o = np.array([(-w, -d), (w, -d), (w, d), (-w, d)]) / 2
        self.prism(o, o * taper, y0, y1, colour, turn, (x, z), lean)

    def round(self, x, z, r, y0, y1, colour, n=10, taper=1.0):
        a = np.arange(n) * 2 * np.pi / n
        o = np.c_[np.cos(a), np.sin(a)] * r
        self.prism(o, o * taper, y0, y1, colour, 0, (x, z))

    def dome(self, x, z, r, y0, h, colour, n=8, rings=3):
        for k in range(rings):
            a, b = k / rings * np.pi / 2, (k + 1) / rings * np.pi / 2
            self.round(x, z, r * np.cos(a), y0 + h * np.sin(a), y0 + h * np.sin(b), colour, n, max(np.cos(b) / np.cos(a), .02))

    def house(self, x, z, w, d, y0, h, colour, turn):
        self.box(x, z, w, d, y0 - 4, y0 + h * .6, colour, turn)
        o = np.array([(-w, -d), (w, -d), (w, d), (-w, d)]) / 2 * 1.08
        self.prism(o, o * (.04, 1), y0 + h * .6, y0 + h, np.array(colour) * .72, turn, (x, z))

    def sheet(self, poly, y, up, down, colour):
        """Any outline as one solid: its top `up` over the height y(x, z), its sides `down` below that."""
        from shapely import box, constrained_delaunay_triangles, get_parts, intersection, orient_polygons, segmentize
        t = []
        for part in get_parts(poly):
            if part.geom_type != 'Polygon' or part.area < .5: continue
            part = orient_polygons(segmentize(part, 4.0))
            # In squares of 10 m, so that the surface follows the road's rise in its middle as well as at its edges.
            a, b, c, d = part.bounds; i, j = np.meshgrid(np.arange(np.floor(a / 10), np.ceil(c / 10)) * 10, np.arange(np.floor(b / 10), np.ceil(d / 10)) * 10)
            cells = get_parts(intersection(part, box(i.ravel(), j.ravel(), i.ravel() + 10, j.ravel() + 10))); cells = [q for q in cells if q.geom_type == 'Polygon' and q.area > 1e-4]
            top = np.array([q.exterior.coords[:3] for q in get_parts(constrained_delaunay_triangles(np.array(cells)))])[..., :2]
            e1, e2 = top[:, 1] - top[:, 0], top[:, 2] - top[:, 0]; back = e1[:, 0] * e2[:, 1] - e1[:, 1] * e2[:, 0] < 0; top[back] = top[back][:, ::-1]
            f = top.reshape(-1, 2); t.append(np.c_[f[:, 0], y(*f.T) + up, f[:, 1]])
            for ring in (part.exterior, *part.interiors):
                c = np.array(ring.coords)[:, :2]; g = y(*c.T); hi = np.c_[c[:, 0], g + up, c[:, 1]]; lo = np.c_[c[:, 0], g - down, c[:, 1]]
                t.append(np.stack([lo[:-1], lo[1:], hi[1:], lo[:-1], hi[1:], hi[:-1]], 1).reshape(-1, 3))
        if t: self.tris(np.concatenate(t), colour)

    def band(self, line, y, width, thick, colour, keep=None):
        d = np.gradient(line, axis=0); d /= np.linalg.norm(d, axis=1)[:, None]
        side = np.c_[-d[:, 1], d[:, 0]] * width / 2
        l, r = line - side, line + side
        def p(o, i, dy): return (o[i, 0], y[i] + dy, o[i, 1])
        t = []
        for i in range(len(line) - 1):
            if keep is not None and not (keep[i] and keep[i + 1]): continue
            j = i + 1
            t += [p(l, i, 0), p(l, j, 0), p(r, j, 0), p(l, i, 0), p(r, j, 0), p(r, i, 0)]
            for o, a, b in ((l, i, j), (r, j, i)):
                t += [p(o, a, -thick), p(o, b, -thick), p(o, b, 0), p(o, a, -thick), p(o, b, 0), p(o, a, 0)]
        if t: self.tris(t, colour)

    def save(self, path):
        v = np.concatenate(self.v).astype('<f4'); c = np.concatenate(self.c)
        # Every face looks outward: Godot's front is clockwise, so the normal is the reversed cross product.
        a, b, q = v[0::3], v[1::3], v[2::3]
        n = np.cross(q - a, b - a); n /= np.maximum(np.linalg.norm(n, axis=1), 1e-9)[:, None]
        with open(path, 'wb') as f:
            # As FileAccess.get_var() reads them: 36 is a PackedVector3Array, 37 a PackedColorArray.
            for kind, data in ((36, v), (36, np.repeat(n, 3, 0)), (37, np.c_[c, np.ones(len(c))])):
                data = data.astype('<f4').tobytes()
                f.write(np.array([len(data) + 8, kind, len(v)], '<u4').tobytes()); f.write(data)
        return len(v) // 3


SIGN, HULL, RUST, WHITE = (.15, .34, .24), (.23, .27, .34), (.42, .20, .15), (.80, .80, .78)
GREY, HOME, ROAD, CONCRETE = (.60, .60, .62), (.66, .58, .50), (.20, .20, .22), (.52, .51, .50)
MARK, DOOR, BLOCK, LEAF, DEAD = (.74, .70, .62), (.80, .52, .20), (.50, .25, .20), (.20, .30, .20), (.33, .32, .26)


def rain(h, drops=70000, steps=60, seed=3):
    """Wears gullies and spurs into the land: drops run downhill, take soil where they are fast and leave it where they slow."""
    rng = np.random.default_rng(seed); h = h.copy(); batch = 7000
    for _ in range(drops // batch):
        x, y = rng.uniform(1, N - 3, (2, batch)); dx = np.zeros(batch); dy = np.zeros(batch); load = np.zeros(batch); speed = np.ones(batch); water = np.ones(batch)
        for _ in range(steps):
            i, j = y.astype(int), x.astype(int); v, u = y - i, x - j
            a, b, c, d = h[i, j], h[i, j + 1], h[i + 1, j], h[i + 1, j + 1]
            gx = (b - a) * (1 - v) + (d - c) * v; gy = (c - a) * (1 - u) + (d - b) * u
            here = a * (1 - u) * (1 - v) + b * u * (1 - v) + c * (1 - u) * v + d * u * v
            dx = dx * .3 - gx * .7; dy = dy * .3 - gy * .7; l = np.hypot(dx, dy) + 1e-9; dx /= l; dy /= l
            nx = np.clip(x + dx, 1, N - 3); ny = np.clip(y + dy, 1, N - 3)
            p, q = ny.astype(int), nx.astype(int); t, s = ny - p, nx - q
            there = h[p, q] * (1 - s) * (1 - t) + h[p, q + 1] * s * (1 - t) + h[p + 1, q] * (1 - s) * t + h[p + 1, q + 1] * s * t
            fall = here - there; can = np.maximum(fall, .01) * speed * water * 5
            take = np.where(fall < 0, -np.minimum(-fall, load), np.where(load > can, -(load - can) * .3, np.minimum((can - load) * .3, np.maximum(fall, 0))))
            load += take
            for e, f, w in ((i, j, (1 - u) * (1 - v)), (i, j + 1, u * (1 - v)), (i + 1, j, (1 - u) * v), (i + 1, j + 1, u * v)): np.subtract.at(h, (e, f), take * w * .6)
            speed = np.sqrt(np.maximum(speed ** 2 + fall * 4, .01)).clip(0, 6); water *= .97; x, y = nx, ny
    return gaussian_filter(h, .8)


def build(name, out, slope=None):
    slope = slope or SLOPE[name]
    S = STYLES[name]; rng = np.random.default_rng(7)
    R = S['relief']
    # Land: a coast in the east, high ground in the west, a river across, a city on low ground.
    coast = 330 + 90 * np.sin(Z / 210) + 60 * noise(9, 1) + 190 * np.exp(-((Z + 390) / 190) ** 2) - X
    hills = 15 * ramp(-.15, .75, noise(8, 2)) + 5 * noise(16, 3) + 2
    hills += 34 * ramp(-520, -900, X + 80 * noise(5, 4)) + 30 * np.exp(-((X + 150) ** 2 + (Z + 920) ** 2) / 170 ** 2)
    hills += 13 * np.exp(-((X + 300) ** 2 + (Z - 800) ** 2) / 130 ** 2)
    high = np.maximum(hills, 0) * R
    if S['terrace']:
        k = high / S['terrace']; f = k - np.floor(k)
        high = high * .15 + .85 * S['terrace'] * (np.floor(k) + ramp(.62, 1.0, f))
    river = curve(BENDS if name == 'D' else RIVER); off_river = nearest(river, X, Z)[0]
    if S.get('worn'):
        # Ridges with sharp backs where the land is high, and rain over it all.
        back = 1 - 2 * abs(noise(11, 21)) + .5 * (1 - 2 * abs(noise(23, 22)))
        high = high * (.75 + .35 * back)
        # The river's own plain, wide towards the sea: low, nearly level, its edge wandering.
        plain = ramp(1.25, .7, off_river / (150 + 130 * ramp(-800, 0, X)) + .3 * noise(12, 41)); high = high * (1 - plain) + (.6 + .9 * noise(20, 42)) * plain
        high = np.maximum(rain(np.maximum(high, 0)), 0)
    h = 3 + high
    wet = np.exp(-(((X + 270) / 240) ** 2 + ((Z + 330) / 180) ** 2) ** 2)
    h = h * (1 - wet) + wet * (.1 + 3.2 * noise(26, 5))
    city = ramp(1.15, .95, np.maximum(abs(X - CITY[0]) / CITY[2], abs(Z - CITY[1]) / CITY[3]))
    soft_edge = name == 'D'
    # How far out of the city a place is: 1 at its edge. D's edge wanders and runs out slowly.
    out_of_town = np.maximum(abs(X - CITY[0]) / CITY[2], abs(Z - CITY[1]) / CITY[3])
    if soft_edge:
        out_of_town = ((abs(X - CITY[0]) / CITY[2]) ** 3 + (abs(Z - CITY[1]) / CITY[3]) ** 3) ** (1 / 3) + .16 * noise(9, 31) + .07 * noise(26, 32)
        city = ramp(1.5, .92, out_of_town)
    h = h * (1 - city) + city * (3.5 - 5.2 * ramp(185, 215, X + 12 * noise(24, 6)))
    sunk = ramp(1.25, .85, np.hypot(X - SUNKEN[0], Z - SUNKEN[1]) / SUNKEN[2] + .45 * noise(18, 10))
    h = h * (1 - sunk) - 1.6 * sunk
    # The sea has come up into the low ground: pools and creeks, wherever the land is not high.
    flood = ramp(.18, .42, noise(22, 11) + .35 * noise(50, 12)) * ramp(9, 4, np.maximum(hills, 0)) * (1 - city)
    h = h * (1 - flood) - 1.5 * flood
    h = np.where(coast > 0, h, h) * ramp(-10, 70, coast) - 9 * ramp(40, -70, coast)
    rd = off_river
    if name == 'D':
        # Marsh where the land runs out into the sea: hardly above it, cut by creeks, then only islands.
        marsh = ramp(230, 150, coast + 50 * noise(16, 43)) * ramp(-230, -130, coast + 40 * noise(16, 43)) * np.maximum(ramp(-30, 60, Z), ramp(-640, -720, Z))
        wander = noise(22, 44) + .35 * noise(60, 48); creeks = np.maximum(ramp(.24, .02, abs(wander)), .8 * ramp(.2, .02, abs(noise(38, 49))))
        h = h * (1 - marsh) + marsh * (1.0 - 2.2 * ramp(110, -190, coast) + 1.5 * gaussian_filter(noise(64, 45), 2) - 2.6 * creeks)
        off_bend = nearest(curve(OXBOW), X, Z)[0]; bend = ramp(30, 12, off_bend + 4 * noise(40, 46)); h = h * (1 - bend) - 2.2 * bend
    if soft_edge:
        # The furrow the aeroplane ploughed, and the berth the ship lies in.
        co, si = np.cos(PLANE_TURN), np.sin(PLANE_TURN); u, v = (X - PLANE[0]) * co + (Z - PLANE[1]) * si, -(X - PLANE[0]) * si + (Z - PLANE[1]) * co
        scar = ramp(11, 5, abs(v) + 3 * noise(60, 33)) * ramp(-125, -95, u) * ramp(48, 30, u)
        h = h * (1 - scar) + np.minimum(h, 2.2) * scar
        co, si = np.cos(SHIP_TURN), np.sin(SHIP_TURN); u, v = (X - SHIP[0]) * co + (Z - SHIP[1]) * si, -(X - SHIP[0]) * si + (Z - SHIP[1]) * co
        berth = ramp(1.35, .85, np.hypot(u / 118, v / 34) + .2 * noise(20, 34)); h = h * (1 - berth) - 2.0 * berth
    rd = rd + 8 * noise(24, 8)
    h = h * ramp(26, 62, rd) - (3 + 2 * R) * ramp(46, 20, rd)
    if name == 'D':
        # The bank between river and levee is dry and whole; then the levees: a crest one can walk, above every flood but the one that broke it. They sink into the land at both ends.
        h = np.where((off_river > 40) & (off_river < LEVEE), np.maximum(h, 1.6 - 11 * ramp(60, 30, rd) - 60 * ramp(230, 330, X)), h)
        torn = np.hypot(X - BREACH[0], Z - BREACH[1]) + 5 * noise(60, 47)
        gone = ramp(44, 24, torn); h = h * (1 - gone) + np.minimum(h, -2.0) * gone
        crest = 9 - 10 * ramp(-520, -600, X) - 10 * ramp(250, 330, X) - 60 * ramp(330, 400, X) - 13 * ramp(52, 30, torn)
        levee = crest - np.maximum(abs(off_river - LEVEE) - 5, 0) / 2.2; h = np.maximum(h, levee)
    # Level ground under what stands alone.
    for (x, z), r in ((SETTLE, 75), (HALL, S['hall'][0] * .8), (MAST, 30)):
        i, j = int((z + HALF) / STEP), int((x + HALF) / STEP)
        k = ramp(r * 1.5, r, np.hypot(X - x, Z - z)); h = h * (1 - k) + max(h[i, j], 3) * k

    main, blocked, inter, path = map(curve, (MAIN, BLOCKED, INTER, corners(TOWN + [(-215, -402)]) + PATH[4:] if name == 'D' else PATH))
    route = np.r_[main, path[1:]]
    def ground(x, z):
        i = np.clip((np.asarray(z) + HALF) / STEP, 0, N - 1.001); j = np.clip((np.asarray(x) + HALF) / STEP, 0, N - 1.001)
        a, b = i.astype(int), j.astype(int); u, v = i - a, j - b
        return (h[a, b] * (1 - v) + h[a, b + 1] * v) * (1 - u) + (h[a + 1, b] * (1 - v) + h[a + 1, b + 1] * v) * u
    def lay(line, width, least, hump, lift=None):
        """The road's own height along the line, and the ground made to meet it, save where it bridges the river."""
        nonlocal h
        y = np.convolve(np.pad(np.maximum(ground(*line.T), least), 20, 'edge'), np.ones(41) / 41, 'valid')
        over = nearest(river, *line.T)[0]
        y = y + hump * ramp(120, 45, over)
        if lift: y = np.maximum(y, lift(over)); y = np.convolve(np.pad(y, 4, 'edge'), np.ones(9) / 9, 'valid')
        at = np.arange(len(line)); fine = np.linspace(0, at[-1], len(line) * 6)
        d, i = nearest(np.c_[np.interp(fine, at, line[:, 0]), np.interp(fine, at, line[:, 1])], X, Z)
        full = np.interp(fine, at, y)
        k = ramp(width / 2 + 10 + 4 * R, width / 2 + 2, d) * ramp(44, 60, rd)
        h = h * (1 - k) + (full[i] - .35) * k
        return y, d, over
    path_y, path_d, _ = lay(path, S['path'], .9, 0)
    if name == 'D': lift = lambda over: 9.8 - np.maximum(over - LEVEE - 8, 0) * .08      # the road goes over the levees, not through them
    main_y, main_d, main_over = lay(main, S['main'], 2.6, S['hump'], lift if name == 'D' else None)
    block_y, block_d, _ = lay(blocked, S['main'], 2.6, 0)
    main_y = main_y + 1.0; block_y = block_y + 1.0; path_y = path_y + .5      # every road stands on a bed of its own

    solid, soft, lines_on_roads = Shapes(), Shapes(), Shapes()
    # Roads are outlines first: every road on one level is joined into one shape, with rounded corners, and built as one
    # surface; the land is then cut and filled to meet it. No road is laid over another.
    from shapely import LineString, contains_xy, distance, get_parts, points, unary_union
    from scipy.ndimage import distance_transform_edt
    def earth(poly, y, keep=1.0, drop=.3, out=0):
        """Land brought to a paved outline: level with its edge, then a bank down or up to what was there."""
        nonlocal h
        inside = contains_xy(poly.buffer(1.5 + out), X, Z); d, (a, b) = distance_transform_edt(~inside, return_indices=True); d = d * STEP; close = (d > 0) & (d < 60)
        d[close] = distance(poly.buffer(1.5 + out), points(X[close], Z[close]))
        t = np.zeros_like(h); t[inside] = y(X[inside], Z[inside]) - drop; t = t[a, b]; t = np.where(inside, t, gaussian_filter(t, 2.0))
        h = h * (1 - keep) + np.clip(h, t - np.maximum(d - 3, 0) / 1.7, t + np.maximum(d - 3, 0) / 1.3) * keep
        return d
    def verge(poly, y, colour, out=5.0, fall=2.4):
        """The shoulder a road slopes down by, all the way round it, on into the land: a step where they meet would stop who walks."""
        ring = poly.buffer(out) - poly - strip(river, 112)
        solid.sheet(ring, lambda x, z: y(x, z) - fall * np.minimum(distance(poly, points(x, z)), out) / out, 0, 1.6, colour)
    def paint(poly, y, colour): lines_on_roads.sheet(poly, y, .45, .2, colour)
    def dashes(line, width, long, gap): return unary_union([strip(line[i:i + long + 1], width) for i in range(0, len(line) - long - 1, long + gap)])
    deck, W = S['deck'] + 3, S['inter']; iy = np.full(len(inter), float(deck)); way_in = 0; ramps, upper, lower, open_ends = [], [], [], []
    high_parts, low_parts = [(inter, iy, W)], [(main, main_y, S['main']), (blocked, block_y, S['main'])]
    gap = [int(np.argmin(abs(inter[:, 0] - x))) for x in (270, 370)]
    if name == 'D':
        way_in = int(np.flatnonzero((ground(*inter.T) > deck + 16) & (inter[:, 0] < -600))[-1])
        def off(line, i, side, by):
            q = line[i + 1] - line[i - 1]; q = q / np.hypot(*q); return line[i] + np.array([-q[1], q[0]]) * side * by
        for leaves, side, bends, meets, hand in RAMPS:
            w = 15; a = [off(inter, int(np.argmin(abs(inter[:, 0] - x))), side, W / 2 - w / 2) for x in leaves]
            b = [off(main, int(np.argmin(abs(main[:, 1] - z))), hand, S['main'] / 2 - w / 2) for z in meets]
            line = curve([*a, *bends, *b]); at, mi = nearest(main, *line.T); clear = int(np.flatnonzero(nearest(inter, *line.T)[0] < W / 2 + w / 2 + 3)[-1])
            down = int(np.flatnonzero(at < S['main'] / 2 + w / 2 + 3)[0]); foot = main_y[mi]; k = np.arange(len(line)); t = np.clip((k - clear) / (down - clear), 0, 1); t = .6 * t + .4 * t * t * (3 - 2 * t)
            y = deck + (foot - deck) * t; part = int(np.flatnonzero(y - ground(*line.T) < 8)[0]); print('  ramp', len(line) * 4, 'm, steepest', round(float(np.max(abs(np.diff(y))) / 4 * 100), 1), '%')
            # On piers down to `part`, on a bank of earth from there.
            upper.append(strip(line[:part + 4], w) - across(line, part, 24, 60, 12)); lower.append((line, part, strip(line[max(part - 4, 0):], w) - across(line, part, 24, 60, -12)))
            open_ends.append(across(line, part, 6, w - R)); high_parts.append((line, y, w)); low_parts.append((line[part:], y[part:], w)); ramps.append(line)
            for i in range(clear + 2, part - 1, 9): solid.box(*line[i], 4, 9, -10, y[i] - 2, CONCRETE, np.arctan2(*(line[i + 1] - line[i - 1])[::-1]))
    high, on_road = heights(high_parts), heights(low_parts)
    roads = joined([strip(np.r_[[main[0] - (main[4] - main[0])], main, blocked[1:]], S['main']), *(l[2] for l in lower)])
    from shapely import Point
    roads = roads - Point(140, -590).buffer(48)
    earth(roads, on_road, ramp(44, 60, rd), 1.6, 3); paved = np.full_like(h, 99.0); track = None
    def finish_roads(streets=None, parts=()):
        """The whole network on the ground as one surface: with its shoulders, its kerb all the way round, and its lines."""
        nonlocal roads, on_road, paved, track
        if streets is not None:
            low_parts.extend(parts); on_road = heights(low_parts); all_of_it = joined([roads, streets], 3) - Point(140, -590).buffer(48)
            roads = max(getattr(all_of_it, 'geoms', [all_of_it]), key=lambda g: g.area) if name == 'D' else all_of_it
        from shapely import Polygon, get_parts
        roads = unary_union([Polygon(g.exterior, [q for q in g.interiors if Polygon(q).area > 160]) for g in get_parts(roads)])      # no islands too small to stand on
        paved = earth(roads, on_road, ramp(44, 60, rd), 1.6, 3)
        solid.sheet(roads, on_road, 0, 1.6, ROAD); verge(roads, on_road, (.40, .37, .32))
        paint(roads - roads.buffer(-.9), on_road, (.58, .56, .53))
        for side in (-.55, .55): paint(strip(np.array(LineString(main).offset_curve(side).coords), .45), on_road, (.72, .56, .20))
        # A ramp's walls follow the kerb, sink as they near the road and end in it.
        mouth = strip(main, S['main'] + 5); T = .5 * R
        for line, part, own in lower:
            wall = ((roads - roads.buffer(-T)) & own.buffer(4)) - across(line, part, 6, 15 - 2 * T) - mouth - across(line, part, 40, 60, -20)
            solid.sheet(wall, lambda x, z: on_road(x, z) + R * np.clip((distance(mouth, points(x, z)) - 3) / 46, 0, 1) ** .8, .06, R + .5, GREY)
        for line, part, own in lower: paint(dashes(line[part:-14], .5, 2, 2), on_road, WHITE)
        # The survivors' way: trodden earth, never the same width twice, with the ruts of carts.
        q = np.gradient(path, axis=0); q /= np.linalg.norm(q, axis=1)[:, None]; q = np.c_[-q[:, 1], q[:, 0]]; wob = np.random.default_rng(12).uniform(.75, 1.15, (2, len(path))) * S['path'] / 2
        wob = np.array([np.convolve(np.pad(k, 1, 'edge'), np.ones(3) / 3, 'valid') for k in wob])
        from shapely import Polygon
        track = Polygon(np.r_[path - q * wob[0][:, None], (path + q * wob[1][:, None])[::-1]]).buffer(0)
        # Where it uses a street it is dirt carried onto the paving, no road of its own beside it.
        spine = strip(np.r_[main, blocked[1:]], S['main']); kerb = contains_xy(roads.buffer(-1.5), *path.T); used = unary_union([strip(path[i:i + 2], 24) for i in range(len(path) - 1) if kerb[i] and kerb[i + 1]] or [Point(0, 0)])
        paint((track & roads.buffer(-1)) - spine, on_road, (.37, .32, .25)); track = track - roads.buffer(-.5) - used
        track = unary_union([g for g in get_parts(track) if g.area > 60])
        on_path = heights([(path, path_y, S['path']), *low_parts])
        earth(track, on_path, 1.0, 1.1, 2); solid.sheet(track, on_path, 0, 1, (.60, .47, .30)); verge(track, on_path, (.47, .40, .27), 4.0, 1.8)
        for side in (-1, 1): paint((strip(np.array(LineString(path).offset_curve(side * S['path'] * .2).coords), .9) & track), on_path, (.46, .35, .22))
    if name == 'D':
        # In the west the interstate meets the hill: the land rises to it, then walls it in, then a tunnel takes it.
        touch = way_in + int(np.flatnonzero(ground(*inter[way_in:].T) < deck - 7)[0]); before = h.copy()
        d = inter[way_in + 2] - inter[way_in]; a = np.arctan2(*d[::-1]); d = d / np.hypot(*d); q = np.array([-d[1], d[0]])
        earth(strip(inter[way_in - 4:touch], W), lambda x, z: np.full(np.shape(x), float(deck)))
        behind = (X - inter[way_in, 0]) * d[0] + (Z - inter[way_in, 1]) * d[1] < -11; h = np.where(behind, before, h)
        c = inter[way_in] - d * 5; solid.box(*c, 16, W + 28, deck + 17, deck + 27, CONCRETE, a); solid.box(*(c - d * 3), 6, W + 2, deck - 3, deck + 18, (.05, .05, .06), a)
        for side in (-1, 1):
            for k, top in enumerate((27, 27, 27, 27)): solid.box(*(c + q * side * (W / 2 + 7 + 13 * k) - d * k), 16, 14, -4, deck + top, CONCRETE, a)
        for x, wide in ((-500, 1), (-110, 0), (222, 1)):      # sign gantries
            i = int(np.argmin(abs(inter[:, 0] - x))); a = np.arctan2(*(inter[i + 1] - inter[i])[::-1]); q = np.array([-np.sin(a), np.cos(a)])
            for side in (-1, 1): solid.box(*(inter[i] + q * side * (W / 2 - 1)), 2.4, 2.4, deck - 1, deck + 21, GREY, a)
            solid.box(*inter[i], 2.4, W, deck + 18, deck + 21, GREY, a)
            for side in ((-.25, .25) if wide else (.22,)): solid.box(*(inter[i] + q * side * W), 3.4, 13, deck + 11, deck + 23, SIGN, a)
    # The interstate: a deck on piers, broken where the sea took it.
    decks = joined([strip(inter[way_in:gap[0] + 1], W), strip(inter[gap[1]:], W), *upper])
    open_ends += [across(inter, i, 6, W - R) for i in (way_in, *gap)]
    solid.sheet(decks, high, 0, 2 + R, CONCRETE)
    solid.sheet((decks - decks.buffer(-.5 * R)) - unary_union(open_ends), high, R + .06, .5, GREY)
    for run in (inter[way_in:gap[0] + 1], inter[gap[1]:]):
        for side in (-.7, .7): paint(strip(np.array(LineString(run).offset_curve(side).coords), .5), high, (.72, .56, .20))
        for side in (-1, 1): paint(dashes(curve(np.array(LineString(run).offset_curve(side * W / 4).coords)[::6]), .6, 2, 3), high, WHITE)
    for l in ramps:
        for line, part, own in lower:
            if line is l: paint(dashes(l[int(np.flatnonzero(nearest(inter, *l.T)[0] > W / 2 + 8)[0]):part], .5, 2, 2), high, WHITE)
    whole = (np.arange(len(inter)) >= way_in) & ((np.arange(len(inter)) < gap[0]) | (np.arange(len(inter)) > gap[1]))
    every = int(14 * (1 + R / 2))
    for i in range(6, len(inter), every):
        if whole[i] and main_d[int((inter[i, 1] + HALF) / STEP) % N, min(int((inter[i, 0] + HALF) / STEP), N - 1)] > S['main'] / 2 + S['inter'] * .25:
            a = np.arctan2(*(inter[min(i + 1, len(inter) - 1)] - inter[i - 1])[::-1])
            solid.box(*inter[i], 3 * R, S['inter'] * .6, -10, deck - 1, CONCRETE, a)
    for x, z, t in ((292, -12, .5), (330, 2, -.35)):
        solid.box(x, z, 42, S['inter'] * .8, -8, 3.0 + 3 * R, CONCRETE, .25, .8, (14 * t, 0))

    # Everything else keeps off the roads, and never hides who walks them from the camera behind (60 degrees down).
    marks = []
    def free(x, z, r, trail=True):
        if min(nearest(main, [x], [z])[0][0] - S['main'] / 2, nearest(blocked, [x], [z])[0][0] - S['main'] / 2, nearest(path, [x], [z])[0][0] - S['path'] / 2 if trail else 99) < r + 2: return False
        if nearest(inter, [x], [z])[0][0] < S['inter'] / 2 + r + 2: return False
        if any(nearest(l, [x], [z])[0][0] < 15 + r for l in ramps): return False
        return all(np.hypot(x - a, z - b) > r + c for a, b, c in marks)
    def low(x, z, r, y0, high):
        near = route[(abs(route[:, 0] - x) < r + 7) & (route[:, 1] < z - r)]
        return high if not len(near) else min(high, ((z - r - near[:, 1]).min() - 3) * slope)
    def stand(x, z): return float(ground(x, z))

    # Primary landmark: the great tower, broken at the top. Its size grows sideways, since the camera caps its height.
    w, t = S['tower']; x, z = TOWER; marks.append((x, z, w * .75))
    solid.box(x, z, w * 1.5, w * 1.5, -8, 10 + 3 * R, MARK)
    solid.box(x, z, w, w, 0, t * .55, MARK, 0, .92, (w * .04, 0))
    solid.box(x + w * .04, z, w * .8, w * .8, t * .55, t * .85, MARK, .06, .9, (w * .05, 0))
    solid.box(x - w * .12, z, w * .3, w * .62, t * .85, t, MARK, .06, .5, (w * .05, 0))
    # Secondary: water tower, domed hall (the way in), mast, pylons, the bridge's truss.
    H, r = S['water']; x, z = -330, 455; marks.append((x, z, r)); y = stand(x, z)
    for a in range(4): solid.box(x + r * .6 * np.cos(a * np.pi / 2 + .8), z + r * .6 * np.sin(a * np.pi / 2 + .8), r * .13, r * .13, y - 5, y + H * .65, GREY)
    solid.round(x, z, r, y + H * .62, y + H * .88, MARK, 12); solid.round(x, z, r, y + H * .88, y + H, MARK, 12, .1)
    w, H = S['hall']; x, z = HALL; marks.append((x, z, w * .8)); y = stand(x, z)
    solid.box(x, z, w * 1.5, w * .8, y - 4, y + H * .4, DOOR); solid.round(x, z, w * .36, y + H * .4, y + H * .55, DOOR, 14)
    solid.dome(x, z, w * .36, y + H * .55, H * .45, DOOR, 14); solid.box(x, z + w * .46, w * .5, w * .16, y - 4, y + H * .5, DOOR)
    H, w = S['mast']; x, z = MAST; marks.append((x, z, w * 2)); y = stand(x, z)
    solid.box(x, z, w * 3, w * 3, y - 4, y + 4 * R, GREY); solid.box(x, z, w, w, y, y + H, BLOCK, .78, .25)
    solid.box(x, z, w * 2.6, w * .5, y + H * .7, y + H * .7 + w * .5, BLOCK, .3)
    H, w, gap = S['pylon']
    for k in range(int(760 / gap) + 1):
        x, z = -760 + k * gap, -210 - k * gap * .16
        if x > -90 or not free(x, z, w * .6): continue
        y = stand(x, z); solid.box(x, z, w, w, y - 5, y + H, GREY, 0, .15); solid.box(x, z, w * .4, w * 2.6, y + H * .72, y + H * .78, GREY)
    H, w = S['truss']; on = main_over < 62
    d = np.gradient(main, axis=0); d /= np.linalg.norm(d, axis=1)[:, None]; side = np.c_[-d[:, 1], d[:, 0]]
    for s in (-1, 1):
        l = main + side * s * (S['main'] / 2 + w)
        solid.band(l, main_y + H, w, w, BLOCK, on); solid.band(l, main_y + w * .4, w, w * 2, BLOCK, on)
        for i in np.flatnonzero(on)[::max(int(3 * R), 4)]: solid.box(*l[i], w, w, main_y[i] - 1, main_y[i] + H, BLOCK)
    # Under each end of the bridge an abutment, from the river's bed to the road: the bank it stands in is lower than the road.
    ends = [k[np.argmin(abs(main_over[k] - 55))] for k in np.split(np.arange(len(main)), [int(np.argmin(main_over))])]
    for i in ends: solid.box(*main[i], 26, S['main'] + 14, -10, main_y[i - 3:i + 4].min() - .4, CONCRETE, np.arctan2(d[i, 1], d[i, 0]))
    for i in (np.flatnonzero(on)[0], np.flatnonzero(on)[-1]):
        for s in (-1, 1): solid.box(*(main[i] + side[i] * s * (S['main'] / 2 + w)), w * 2.4, w * 2.4, -9, main_y[i] + H * 1.5, BLOCK)

    if name == 'D':
        # The southern landmark: a freighter the flood carried in and left leaning.
        c, q = np.cos(SHIP_TURN), np.sin(SHIP_TURN)
        def on(u, v): return SHIP[0] + u * c - v * q, SHIP[1] + u * q + v * c
        hull = np.array([(-96, -15), (52, -17), (78, -12), (102, 0), (78, 12), (52, 17), (-96, 15)], float)
        lean = (-q * 5, c * 5)
        solid.prism(hull * (.95, .8), hull * (.97, .93), -8, 9, RUST, SHIP_TURN, SHIP, (0, 0)); solid.prism(hull * (.97, .93), hull, 9, 24, HULL, SHIP_TURN, SHIP, lean)
        def aboard(u, v, w, d, y0, y1, colour, **more):
            x, z = on(u, v + 5 + (y0 - 24) * .16); solid.box(x, z, w, d, y0, y1, colour, SHIP_TURN, lean=(-q * (y1 - y0) * .16, c * (y1 - y0) * .16), **more)
        aboard(-74, 0, 30, 28, 23, 46, WHITE); aboard(-72, 0, 20, 34, 46, 56, WHITE); aboard(-82, 0, 9, 9, 46, 70, RUST)
        for u in (-34, 8, 48): aboard(u, 0, 5, 5, 23, 66, MARK); aboard(u + 13, 0, 28, 3.4, 60, 63.5, MARK)
        for u, v, n in ((-46, -7, 2), (-46, 7, 1), (-20, -7, 1), (-20, 7, 2), (22, 7, 1), (22, -7, 2), (34, 0, 1)): aboard(u, v, 21, 11, 23, 23 + 9 * n, (RUST, SIGN, HOME)[(int(abs(u)) + n) % 3])
        for a, b, t in ((60, 48, .4), (-10, -52, 1.9), (-90, 46, 1.2)): x, z = on(a, b); solid.box(x, z, 21, 11, -4, 7, (RUST, HOME, SIGN)[int(t * 2) % 3], t, lean=(3, 2))
        marks.append((*on(-50, 0), 46)); marks.append((*on(45, 0), 58))

        # Between bridge and city, three things and no more: a line of cars that never got out, the post that stopped them,
        # and an aeroplane down in the field.
        def car(x, z, turn, y, long=11):
            k = rng.uniform(.75, 1.15); tone = np.array([(.55, .20, .16), (.62, .60, .55), (.25, .33, .42), (.34, .34, .33), (.66, .55, .30)][rng.integers(5)]) * k
            solid.box(x, z, 5, long, y - .4, y + 2.4, tone, turn); solid.box(x, z, 4.2, long * .5, y + 2.4, y + 4.2, tone * .6, turn, .85)
        way = np.gradient(main, axis=0); way /= np.linalg.norm(way, axis=1)[:, None]; aside = np.c_[-way[:, 1], way[:, 0]]
        i = int(np.argmin(abs(main[:, 1] - 66))); last = int(np.argmin(abs(main[:, 1] + 235))); k = i
        while k < last:
            share = (k - i) / (last - i)
            for lane in (-6.2, 6.2):
                if rng.random() < .93 - .75 * share ** 1.4 - (.35 if lane > 0 else 0):
                    x, z = main[k] + aside[k] * (lane + rng.uniform(-.5, .5))
                    if min(nearest(l, [x], [z])[0][0] for l in ramps) < 7: continue      # the ramps' mouths stay open
                    car(x, z, np.arctan2(way[k, 1], way[k, 0]) + np.pi / 2 + rng.uniform(-.1, .1), main_y[k], rng.choice([11, 11, 17]))
            k += 5
        for z, off, t in ((40, 24, .9), (-20, -26, 2.2), (-150, 27, .5)):
            k = int(np.argmin(abs(main[:, 1] - z))); x, z = main[k] + aside[k] * off; car(x, z, t, stand(x, z))
        k = int(np.argmin(abs(main[:, 1] - 88))); a = np.arctan2(way[k, 1], way[k, 0]) + np.pi / 2
        for off, more in ((-7.4, 0), (7.4, 3)): solid.box(*(main[k + more] + aside[k] * off), 8, 3, main_y[k] - 1, main_y[k] + 4, CONCRETE, a)
        for off in (-17, 17):
            x, z = main[k] + aside[k] * off; y = main_y[k]; solid.box(x, z, 8, 8, y - 6, y + 9, GREY, a); solid.box(x, z, 11, 11, y + 9, y + 15, RUST, a, .9)
        c, q = np.cos(PLANE_TURN), np.sin(PLANE_TURN); y = stand(*PLANE)
        def by(u, v): return PLANE[0] + u * c - v * q, PLANE[1] + u * q + v * c
        o = np.array([(-26, -5), (20, -5), (31, -3), (36, 0), (31, 3), (20, 5), (-26, 5)], float)
        solid.prism(o, o * (1, .9), y - 1, y + 6, WHITE, PLANE_TURN, PLANE); solid.prism(o * (1, .9), o * (.94, .35), y + 6, y + 10.5, WHITE, PLANE_TURN, PLANE)
        wing = np.array([(8, 0), (-6, 0), (-24, 40), (-16, 40)], float); solid.prism(wing, wing, y + 1.5, y + 3.5, GREY, PLANE_TURN, by(0, 3)); solid.box(*by(-8, 20), 12, 5, y - .5, y + 4, GREY, PLANE_TURN)
        torn = wing * (1, -.6); solid.prism(torn[::-1], torn[::-1], y + .5, y + 2.5, GREY, PLANE_TURN + .5, by(-48, -12))
        x, z = by(-66, 6); y = stand(x, z); solid.box(x, z, 30, 9, y - 1, y + 9, WHITE, PLANE_TURN + .35, .85); solid.box(*by(-78, 3), 11, 2, y + 6, y + 27, RUST, PLANE_TURN + .35, .7, (-4, -1)); solid.box(*by(-78, 3), 8, 30, y + 8, y + 10, GREY, PLANE_TURN + .35)
        marks.append((*PLANE, 46)); marks.append((*by(-68, 4), 24))

    # What bars the straight way north: a tower block lying across it, in a flooded breach.
    d = np.hypot(X - 140, Z + 590); k = ramp(62, 34, d); h = h * (1 - k) - 3 * k
    marks.append((140, -590, 60))
    solid.box(140, -588, 150, 16 + 9 * R, -8, 9 + 6 * R, BLOCK, .16, .93); solid.box(70, -610, 50, 20 + 9 * R, -8, 5 + 6 * R, BLOCK, -.5, .8)

    # Homes: the settlement within its wall, and a drowned neighbourhood.
    def homes(cx, cz, radius, sink, lone):
        w, d, H = S['house']; g = S['house_gap']; n = 0
        for a in np.arange(-radius, radius + .1, g):
            for b in np.arange(-radius, radius + .1, g):
                x, z = cx + a + rng.uniform(-.12, .12) * g, cz + b + rng.uniform(-.12, .12) * g
                if np.hypot(a, b) > radius or not free(x, z, max(w, d) * .5) or rng.random() < lone: continue
                if name == 'D' and sink is not None and (stand(x, z) > .8 or np.hypot(x - BREACH[0], z - BREACH[1]) < 62): continue
                y = stand(x, z) if sink is None else sink
                solid.house(x, z, w * rng.uniform(.85, 1.15), d, y, low(x, z, d * .5, y, H * rng.uniform(.85, 1.2)), HOME, rng.choice([0, np.pi / 2]) + rng.uniform(-.12, .12)); n += 1
        return n
    r = 82; gates = nearest(main, *(np.array(SETTLE)[:, None] + r * np.array([np.cos(np.linspace(0, 2 * np.pi, 41)), np.sin(np.linspace(0, 2 * np.pi, 41))])))[0]
    for i, a in enumerate(np.linspace(0, 2 * np.pi, 41)[:-1]):
        a2 = a + np.pi / 40; x, z = SETTLE[0] + r * np.cos(a2), SETTLE[1] + r * np.sin(a2)
        if min(gates[i], gates[i + 1]) < S['main'] / 2 + 6: continue
        y = stand(x, z); solid.box(x, z, 1.6 * R + 1, 14, y - 6, y + low(x, z, 7, y, S['wall']), GREY, a2)
    if name == 'C':
        # One town, not houses: a ring of roofs shoulder to shoulder round a keep.
        cx, cz = SETTLE; y = stand(cx, cz); n_home = 0
        for i, a in enumerate(np.arange(7) * 2 * np.pi / 8 - np.pi / 4 + .05):
            x, z = cx + 52 * np.cos(a), cz + 52 * np.sin(a)
            solid.house(x, z, 26, 34 + 5 * (i % 2), y, low(x, z, 16, y, 20 + 5 * (i % 3)), HOME, a); n_home += 1
        solid.box(cx, cz + 24, 26, 20, y - 4, y + 15, GREY); solid.box(cx, cz + 26, 13, 13, y + 15, y + 34, GREY); solid.prism(np.array([(-9, -9), (9, -9), (9, 9), (-9, 9)]), np.array([(-9, -9), (9, -9), (9, 9), (-9, 9)]) * .05, y + 34, y + 46, np.array(HOME) * .72, 0, (cx, cz + 26))
        n_home += homes(*SUNKEN, -2.2, 0)
    elif name == 'D':
        # The same town at B's size: two rings of houses, gable to the street, and the keep.
        cx, cz = SETTLE; y = stand(cx, cz); n_home = 0; w, d, H = S['house']
        for radius, count in ((63, 17), (37, 9)):
            for i in range(count):
                a = (i + .5) * 2 * np.pi / count - np.pi / 2; x, z = cx + radius * np.cos(a), cz + radius * np.sin(a)
                if not free(x, z, 9) or np.hypot(x - cx, z - cz - 26) < 26: continue
                solid.house(x, z, w * rng.uniform(.85, 1.05), d * .85, y, low(x, z, 10, y, H * rng.uniform(.85, 1.3)), HOME, a + rng.uniform(-.08, .08)); n_home += 1
        solid.box(cx, cz + 26, 24, 18, y - 4, y + 13, GREY); solid.box(cx, cz + 28, 11, 11, y + 13, y + 30, GREY)
        o = np.array([(-7.5, -7.5), (7.5, -7.5), (7.5, 7.5), (-7.5, 7.5)]); solid.prism(o, o * .05, y + 30, y + 42, np.array(HOME) * .72, 0, (cx, cz + 28))
        n_home += homes(*SUNKEN, -2.2, .06)
    else:
        n_home = homes(*SETTLE, 66 - S['house'][1] * .3, None, .12) + homes(*SUNKEN, -2.2, .15)

    # The city: the same ground and the same height towards the tower, in fewer and larger masses each time.
    n_city = 0
    def rise(x, z): return np.clip(1.15 - np.hypot(x - 230, z + 470) / 330, .2, 1)
    x0, z0, cw, cd = CITY
    if name == 'A':
        for bx in np.arange(x0 - cw + 25, x0 + cw, 48):
            for bz in np.arange(z0 - cd + 25, z0 + cd, 48):
                for a, b in ((-9.5, -9.5), (9.5, -9.5), (-9.5, 9.5), (9.5, 9.5)):
                    x, z = bx + a, bz + b; w, d = rng.uniform(13, 18, 2)
                    if rng.random() < .22 or not free(x, z, 9): continue
                    y = stand(x, z); H = low(x, z, 9, y, 9 + 62 * rise(x, z) * rng.uniform(.3, 1) ** 1.6)
                    if H < 4: continue
                    solid.box(x, z, w, d, y - 6, y + H, np.array(GREY) * rng.uniform(.85, 1.08)); n_city += 1
    elif name == 'B':
        for bx in np.arange(x0 - cw + 42, x0 + cw, 78):
            for bz in np.arange(z0 - cd + 42, z0 + cd, 78):
                if rng.random() < .1: continue
                for a, b in ((-15, -15), (15, 12), (-13, 16)):
                    x, z = bx + a, bz + b; w, d = rng.uniform(26, 34, 2)
                    if not free(x, z, 16): continue
                    y = stand(x, z); H = low(x, z, 16, y, 14 + 74 * rise(x, z) * rng.uniform(.35, 1))
                    if H < 6: continue
                    c = np.array(GREY) * rng.uniform(.85, 1.08); solid.box(x, z, w, d, y - 6, y + H * .7, c)
                    solid.box(x + rng.uniform(-3, 3), z, w * .6, d * .6, y + H * .7, y + H, c); n_city += 1
    else:
        # Each neighbourhood is one plinth with its own silhouette on it. `size` and `tall` shrink it about its own middle.
        built = []; plots = []; size, tall = (1, 1) if name == 'C' else (.68, .88)
        g = np.array(GREY); mid = (0, 0); taken = []
        def plinth(x, z, w, d):
            nonlocal n_city, mid
            mid = (x, z); w, d = w * size, d * size; y = max(stand(x, z), 0); taken.append((x, z, w, d))
            u, v = np.meshgrid(np.linspace(-w / 2, w / 2, 9), np.linspace(-d / 2, d / 2, 9)); u, v = u.ravel() + x, v.ravel() + z
            gap = min(min(nearest(l, u, v)[0].min() - S[k] / 2 for l, k in ((main, 'main'), (blocked, 'main'), (path, 'path'))), np.hypot(u - TOWER[0], v - TOWER[1]).min() - S['tower'][0] * .75)
            if gap < 0: print('   plinth', x, z, 'overlaps a road or the tower by', round(-gap))
            solid.box(x, z, w, d, y - 9, y + 5 * size, g * .78); n_city += 1
            return y + 5 * size
        def at(x, z): return mid[0] + (x - mid[0]) * size, mid[1] + (z - mid[1]) * size
        def block(x, z, w, d, y, H, c=1.0, up=0, lean=(0, 0), **more):
            x, z = at(x, z); w, d, y = w * size, d * size, y + up * tall
            solid.box(x, z, w, d, y, y + low(x, z, d / 2, y, H * tall), g * c, lean=(lean[0] * size, lean[1] * size), **more)
        def drum(x, z, r, y, up, H, c, n, taper):
            solid.round(*at(x, z), r * size, y + up * tall, y + (up + H) * tall, g * c, n, taper)
        y = plinth(-62, -262, 118, 76)       # the gate: twin blocks and the bridge between them
        block(-92, -262, 34, 50, y, 58); block(-32, -262, 34, 50, y, 58); block(-62, -262, 30, 16, y, 10, .9, up=34)
        y = plinth(-30, -360, 104, 62)       # a stepped block
        for k in range(3): block(-34, -362, 78 - 24 * k, 50 - 14 * k, y, 14, 1 - .06 * k, up=13 * k)
        y = plinth(188, -262, 104, 74)       # a slab, half of it gone
        block(168, -258, 48, 34, y, 52, .9); block(212, -258, 44, 34, y, 24, .9, taper=.8)
        y = plinth(196, -346, 88, 62)        # three towers of three heights
        for k, H in enumerate((40, 62, 84)): block(168 + 28 * k, -346 - 4 * k, 23, 34, y, H, 1.04)
        y = plinth(300, -390, 84, 84)        # a stepped spire in the water
        for k in range(4): block(300, -390, 66 - 15 * k, 66 - 15 * k, y, 22, 1, up=21 * k)
        y = plinth(300, -240, 84, 84)        # an arena
        drum(300, -240, 38, y, 0, 18, 1.05, 16, .94); drum(300, -240, 30, y, 18, 8, .9, 16, .8)
        y = plinth(-62, -540, 122, 92)       # works: a shed and its chimneys
        solid.house(*at(-78, -540), 60 * size, 76 * size, y, 34 * tall, g * .95, 0)
        for k in range(3): drum(-24, -568 + 28 * k, 9, y, 0, 72 - 8 * k, 1.08, 10, .72)
        y = plinth(48, -548, 74, 82)         # a tower block that leans
        block(48, -550, 40, 40, y, 74, .97, lean=(-9, 0))
        if name == 'D':
            # Ordinary buildings between them, on A's street grid. Each takes after the district it stands in and keeps below it.
            # Its streets, joined to the main road and to each other, kept off the districts' own ground and out of the water.
            from shapely import box, prepare
            off_limits = unary_union([box(a - c / 2 - 3, b - e / 2 - 3, a + c / 2 + 3, b + e / 2 + 3) for a, b, c, e in taken] + [u.buffer(4) for u in upper] + [l[2].buffer(7) - strip(main, S['main'] + 12) for l in lower] + [strip(inter, W + 6)])
            xs, zs = np.arange(x0 - cw + 3 - 44, x0 + cw + 30, 44), np.arange(z0 - cd + 3 - 44, z0 + cd + 50, 44); links = {}
            for i in range(len(xs)):
                for j in range(len(zs)):
                    for to in ((i + 1, j), (i, j + 1)):
                        if to[0] == len(xs) or to[1] == len(zs): continue
                        l = np.linspace((xs[i], zs[j]), (xs[to[0]], zs[to[1]]), 23); y = ground(*l.T); c = ((l + HALF) / STEP).astype(int).clip(0, N - 1)
                        if y.min() > 1.2 and out_of_town[c[:, 1], c[:, 0]].max() < 1.16 and not strip(l, 9).intersects(off_limits): links[(i, j), to] = l
            # A stub that leads nowhere is no street: ends are taken off until every street joins two others or the main road.
            spine = strip(np.r_[main, blocked[1:]], S['main'])
            while True:
                ends = {}
                for a, b in links: ends[a] = ends.get(a, 0) + 1; ends[b] = ends.get(b, 0) + 1
                stubs = [k for k, l in links.items() if min(ends[k[0]], ends[k[1]]) == 1 and not strip(l, 7).intersects(spine)]
                if not stubs: break
                for k in stubs: del links[k]
            streets = unary_union([strip(np.r_[[l[0] - (l[1] - l[0]) * 1.75], l, [l[-1] + (l[1] - l[0]) * 1.75]], 7) for l in links.values()])
            level = gaussian_filter(h, 5) + .7      # streets lie on the city's ground, evened out
            def on_level(l): c = ((l + HALF) / STEP).astype(int).clip(0, N - 1); return np.maximum(level[c[:, 1], c[:, 0]], 2.2)
            parts = [(l, on_level(l), 7) for l in links.values()]
            finish_roads(streets, parts); kept = roads.buffer(.5)
            # A building's whole outline, turned and with its eaves, stays off paving, trail, districts, wreck and its neighbours.
            # One that does not fit is moved a little before it is given up.
            keep_off = unary_union([roads.buffer(1.2), track.buffer(1.5), Point(WRECK).buffer(17), *(outline(*t).buffer(1) for t in taken)]); prepare(keep_off)
            shifts = [(0, 0)] + [(q * np.cos(a), q * np.sin(a)) for q in (1.5, 3, 4.5, 6) for a in np.arange(8) * np.pi / 4]
            def place(x, z, w, d, turn, eaves, r):
                for a, b in shifts:
                    p = outline(x + a, z + b, w * eaves, d * eaves, turn)
                    if not keep_off.intersects(p) and free(x + a, z + b, r, False) and not any(p.intersects(o) for o in plots): return x + a, z + b, p
                return None
            kinds = ['row', 'block', 'shed', 'block', 'block', 'shed', 'shed', 'row']
            for bx in np.arange(x0 - cw + 25 - 176, x0 + cw + 90, 44):
                for bz in np.arange(z0 - cd + 25 - 176, z0 + cd + 176, 44):
                    far = float(out_of_town[int(np.clip((bz + HALF) / STEP, 0, N - 1)), int(np.clip((bx + HALF) / STEP, 0, N - 1))]); left = float(ramp(1.4, .92, far))
                    near = int(np.argmin([np.hypot(bx - t[0], bz - t[1]) for t in taken])); kind = kinds[near] if far < 1.02 else 'home'
                    spots = {'home': ((-10, -10), (10, 10), (11, -9)), 'shed': ((-9.5, 0), (9.5, 0))}.get(kind, ((-9, -9), (9, -9), (-9, 9), (9, 9)))
                    for a, b in spots:
                        loose = 9 * ramp(.9, 1.4, far); x, z = bx + a + rng.uniform(-loose, loose), bz + b + rng.uniform(-loose, loose)
                        w, d = {'block': rng.uniform(14, 18, 2), 'row': (rng.uniform(13, 15), 17), 'shed': (16, rng.uniform(26, 36)), 'home': (12, 16)}[kind]
                        roll = rng.random()
                        turn = rng.uniform(-.25, .25) if kind == 'home' else 0.0
                        spot = place(x, z, w, d, turn, 1 if kind == 'block' else 1.08, 6 if kind != 'shed' else 9)
                        if spot is None: continue
                        x, z, plot = spot; y = stand(x, z)
                        if roll > left * .92:
                            # Where a building is gone its floor is left, for a while; further out not even that.
                            if roll < left * .92 + .16 and left > .12 and y > .5: solid.box(x, z, w, d, y - 3, y + .7, g * .7, turn)
                            continue
                        if kind == 'home' and y < .4: continue
                        H = low(x, z, d / 2, y, {'block': rng.uniform(12, 30) * (.7 + .5 * rise(x, z)), 'row': rng.uniform(9, 13), 'shed': rng.uniform(9, 14), 'home': rng.uniform(8, 11)}[kind])
                        if H < 4: continue
                        c = g * rng.uniform(.82, 1.0)
                        if kind == 'block': solid.box(x, z, w, d, y - 6, y + H, c)
                        elif kind == 'home': solid.house(x, z, w, d, y, H, HOME, turn)
                        else: solid.house(x, z, w, d, y, H, c, 0)
                        built.append((x, z)); plots.append(plot); n_city += 1
            # The fallen building across the street.
            x, z = WRECK; y = stand(x, z)
            for a, b, w, d, H, t, l in ((0, 0, 30, 11, 7, .5, 3), (-9, 5, 15, 9, 4, -.4, -2), (10, -6, 17, 8, 5, .2, 2), (3, 8, 9, 6, 9, 1.1, 4)): solid.box(x + a, z + b, w, d, y - 4, y + H, g * .86, t, .82, (l, 1))

    if name != 'D': finish_roads()
    # Forests: single trees, then clumps, then whole canopies.
    r, H, g = S['tree']; n_tree = 0
    for cx, cz, radius in FORESTS:
        for a in np.arange(-radius, radius, g):
            for b in np.arange(-radius, radius, g):
                x, z = cx + a + rng.uniform(-.3, .3) * g, cz + b + rng.uniform(-.3, .3) * g
                if not (-HALF < x < HALF and -HALF < z < HALF): continue
                edge = np.hypot(a, b) / radius + .55 * noise_at(x, z)
                if edge > 1 or stand(x, z) < 1 or (name == 'D' and off_bend[int((z + HALF) / STEP), int((x + HALF) / STEP)] < 44) or not free(x, z, r * .8): continue
                y = stand(x, z); k = rng.uniform(.8, 1.15); Hh = low(x, z, r, y, H * k)
                c = np.array(LEAF) * rng.uniform(.8, 1.2)
                if name == 'A': soft.round(x, z, r * k, y - 1, y + Hh, c, 6, .08)
                else: soft.dome(x, z, r * k, y - 2, Hh, c, 8, 3 if name == 'C' else 2)
                n_tree += 1

    if name == 'D':
        # Trees come into town as the houses go: thin at first, never where a house stands.
        for x in np.arange(-330, 390, 24):
            for z in np.arange(-800, -60, 24):
                x1, z1 = x + rng.uniform(-9, 9), z + rng.uniform(-9, 9); far = float(out_of_town[int((z1 + HALF) / STEP), int(np.clip((x1 + HALF) / STEP, 0, N - 1))]); y = stand(x1, z1)
                if rng.random() > .05 + .3 * ramp(.95, 1.3, far) * ramp(2.1, 1.5, far) or far > 2.1 or y < .6 or not free(x1, z1, 7) or kept.distance(Point(x1, z1)) < 4 or any(np.hypot(x1 - a, z1 - b) < 17 for a, b in built) or any(abs(x1 - t[0]) < t[2] / 2 + 6 and abs(z1 - t[1]) < t[3] / 2 + 6 for t in taken): continue
                k = rng.uniform(.45, .8); soft.dome(x1, z1, r * k, y - 2, low(x1, z1, r * k, y, H * k), np.array(LEAF) * rng.uniform(.8, 1.2), 8, 2); n_tree += 1

    if name == 'D':
        # What must never come back, looked for each time it is built.
        from shapely import STRtree
        P = np.array(plots); a, b = STRtree(P).query(P, predicate='intersects'); ways = unary_union([roads, track]); faults = []; here = contains_xy(roads.buffer(-.5), X, Z)
        edge = np.concatenate([np.array(q.coords)[:, :2] for p in get_parts(roads.buffer(5)) for q in (p.exterior, *p.interiors)])
        edge = edge[(abs(edge) < HALF - 9).all(1) & (nearest(river, *edge.T)[0] > 58)]
        for what, count in (('buildings on a road or the trail', sum(p.intersects(ways) for p in P)), ('buildings in one another', int((a < b).sum())),
                            ('pieces of road joined to nothing', len(get_parts(roads)) - 1),
                            ('places where the land breaks through a road', int((h[here] > on_road(X[here], Z[here])).sum())),
                            ('places where a shoulder hangs over the land', int((on_road(*edge.T) - 4 > ground(*edge.T)).sum()))):
            if count: faults.append(f'{count} {what}')
        town = (path[:, 0] < 140) & (path[:, 0] > -160) & (path[:, 1] > -500); print('  trail in town: %d of %d m on streets' % ((town & contains_xy(roads, *path.T)).sum() * 4, town.sum() * 4))
        print('  checks:', '; '.join(faults) or 'no faults')
    colour = np.empty((N, N, 3))
    colour[:] = (.36, .39, .28)
    def tint(k, c):
        colour[:] = colour * (1 - k[..., None]) + np.array(c) * k[..., None]
    tint(ramp(10 * R, 34 * R, h), (.50, .46, .38)); tint(wet * .8, (.29, .33, .24)); tint(city if name != 'D' else ramp(.35, .95, city + .35 * noise(40, 35) * (city < .97)) , (.42, .40, .37))
    steep = np.hypot(*np.gradient(gaussian_filter(h, 1), STEP)); tint(ramp(.7, 1.3, steep), (.40, .35, .30))
    tint(ramp(2.0, .6, h) * (1 - wet), (.52, .47, .36)); tint(ramp(0, -4, h), (.13, .17, .18))
    if soft_edge:
        tint(scar * .85, (.30, .24, .18)); tint(marsh * ramp(-.4, .2, h) * .85, (.33, .39, .23))
        tint(ramp(7, 3, abs(off_river - LEVEE)) * ramp(6, 8, crest) * (h > 6), (.55, .49, .35))
    tint(ramp(S['path'] / 2 + 5, S['path'] / 2 + 1, path_d) * .7, (.47, .40, .27))
    tint(ramp(S['main'] / 2 + 5, S['main'] / 2 + 2, paved + 2 + S['main'] / 2), (.34, .32, .29))
    d = os.path.join(out, name); os.makedirs(d, exist_ok=True)
    h.astype('<f4').tofile(d + '/height.bin'); np.dstack([colour * 255, np.full((N, N), 128)]).astype(np.uint8).tofile(d + '/color.bin')
    n = solid.save(d + '/solid.bin'), soft.save(d + '/soft.bin'), lines_on_roads.save(d + '/paint.bin')
    s = np.r_[0, np.cumsum(np.hypot(*np.diff(route, axis=0).T))]
    # Up one ramp, along the interstate and down the other, to be walked as a test.
    climb = np.r_[ramps[0][::-1], inter[(inter[:, 0] > -430) & (inter[:, 0] < 240)], ramps[1]] if ramps else route[:0]
    # The length of the northern levee, over the main road, to be walked as a test.
    bank = np.array(LineString(river).offset_curve(-LEVEE).simplify(1).coords); bank = bank[(bank[:, 0] > -500) & (bank[:, 0] < 235)] if name == 'D' else bank[:0]
    json.dump(dict(levee=bank.round(2).tolist(), route=route.round(2).tolist(), climb=climb.round(2).tolist(), cross=CROSS, length=s[-1], places=PLACES, marks=([('Freighter', *SHIP, 110, 60)] if name == 'D' else []) + [('Water tower', -330, 455, 2 * S['water'][1], S['water'][0]), ('River bridge', -150, 235, S['main'], S['truss'][0]), ('Great tower', *TOWER, S['tower'][0] * 1.5, S['tower'][1]), ('Domed hall', *HALL, S['hall'][0] * 1.5, S['hall'][1]), ('Radio mast', *MAST, S['mast'][1] * 3, S['mast'][0])]), open(d + '/route.json', 'w'))
    print(name, 'homes', n_home, 'city masses', n_city, 'trees', n_tree, 'triangles', n, 'route %.0f m' % s[-1], 'highest land %.0f' % h.max())


_edge = None
def noise_at(x, z):
    global _edge
    if _edge is None: _edge = noise(14, 9)
    return _edge[int((z + HALF) / STEP) % N, int((x + HALF) / STEP) % N]


if __name__ == '__main__':
    for style in (sys.argv[2] if len(sys.argv) > 2 else 'ABCD'): build(style, sys.argv[1], float(sys.argv[3]) if len(sys.argv) > 3 else None)
