"""Bake the drawing order of a summoning seal into "arrival time" maps.

For each layer PNG in assets/vfx/summon_seals/ (white on transparent), writes
<seal>_<layer>_time.png: red = the moment (0..1 of the draw) the pen reaches
that pixel, 255 = never. Also writes <seal>_pen.json, the pen tip's path
[[t, group, u, v], ...] in UV space, so the ground light can ride the pen.

Order: the three circles one after another (outer first), the band lettering
burning in behind the innermost circle's pen, the star as one unbroken line
vertex to vertex, each sigil as the star's pen passes it, then the centre.

usage: python -I tools/vfx/bake_seal_timemap.py assets/vfx/summon_seals mars_7
"""
import sys, json, numpy as np, cv2

d, seal = sys.argv[1], sys.argv[2]
g = json.load(open(f"{d}/{seal}_geom.json"))
N = 1024
S = N / 1000.0  # SVG viewBox 1000 -> PNG 1024
C = np.array([500 * S, 500 * S])
radii = sorted([r * g["SC"] * S for r, _ in g["rad"]], reverse=True)  # outer first
V = [np.array(p) * S for p in g["V"]]
n, k = g["n"], g["k"]
rng = np.random.default_rng(7)

# Smoothstep easing and its inverse (pen speeds up, then settles).
U = np.linspace(0, 1, 2001)
E = U * U * (3 - 2 * U)
def inv_ease(s):
    return np.interp(s, E, U)
def ease(u):
    return u * u * (3 - 2 * u)

# Timeline (fractions of the draw).
CIRC = [(0.00, 0.13), (0.14, 0.25), (0.26, 0.38)]
CIRC_START = [0.0, 0.33, 0.66]  # each circle starts a third further round
STAR = (0.42, 0.82)
CENTRE = (0.84, 0.97)

yy, xx = np.mgrid[:N, :N].astype(float)
dx, dy = xx - C[0], yy - C[1]
rr = np.hypot(dx, dy)
ang = np.mod(np.arctan2(dx, -dy) / (2 * np.pi), 1.0)  # 0 at top, clockwise


def circle_time(i, a):
    s = np.mod(a - CIRC_START[i], 1.0)
    t0, t1 = CIRC[i]
    return t0 + (t1 - t0) * inv_ease(s)


# Star: one unbroken line through the vertices.
order = [(i * k) % n for i in range(n + 1)]
seg_t = np.linspace(STAR[0], STAR[1], n + 1)


def star_time_at(px, py, maxd=None):
    """Earliest time the star pen passes (px, py); also distance to the line."""
    best_t = np.full(np.shape(px), 9.0)
    best_d = np.full(np.shape(px), 1e9)
    for j in range(n):
        p, q = V[order[j]], V[order[j + 1]]
        dv = q - p
        L2 = dv @ dv
        u = np.clip(((px - p[0]) * dv[0] + (py - p[1]) * dv[1]) / L2, 0, 1)
        dist = np.hypot(px - (p[0] + u * dv[0]), py - (p[1] + u * dv[1]))
        t = seg_t[j] + (seg_t[j + 1] - seg_t[j]) * inv_ease(u)
        near = dist < (maxd if maxd is not None else 1e9)
        take = near & ((t < best_t) & (dist < best_d + 6) | (dist < best_d - 6))
        best_t = np.where(take, t, best_t)
        best_d = np.where(take, dist, best_d)
    return best_t, best_d


def load(layer):
    im = cv2.imread(f"{d}/{seal}_{layer}.png", cv2.IMREAD_UNCHANGED)
    return im[..., 3] > 8


def save(layer, t):
    out = np.full((N, N), 255, np.uint8)
    m = t < 1.0
    out[m] = np.clip(np.round(t[m] * 254), 0, 254).astype(np.uint8)
    # Spread times a few pixels past the ink so filtering never reads 255 at an edge.
    grown = cv2.erode(out, np.ones((5, 5), np.uint8))
    out = np.where(out == 255, grown, out)
    cv2.imwrite(f"{d}/{seal}_{layer}_time.png", out)


def glyphs(mask, base_time_fn, spread=0.02):
    """Each glyph burns in from its own start time, spreading out from its first point."""
    t = np.full((N, N), 9.0)
    nl, lab, st, cen = cv2.connectedComponentsWithStats(mask.astype(np.uint8), 8)
    for i in range(1, nl):
        cm = lab == i
        t0 = base_time_fn(cen[i][0], cen[i][1])
        ys, xs = np.nonzero(cm)
        dd = np.hypot(xs - cen[i][0], ys - cen[i][1])
        dd = dd / max(dd.max(), 1)
        t[ys, xs] = t0 + spread * dd + rng.uniform(0, 0.006, len(xs))
    return t


# Border: each pixel belongs to its nearest circle.
m = load("border")
ring = np.argmin(np.stack([np.abs(rr - r) for r in radii]), 0)
t = np.full((N, N), 9.0)
for i in range(3):
    sel = m & (ring == i)
    t[sel] = circle_time(i, ang[sel])
save("border", t)

# Band lettering: burns in just behind the innermost circle's pen.
def band_t(x, y):
    a = np.mod(np.arctan2(x - C[0], -(y - C[1])) / (2 * np.pi), 1.0)
    return float(circle_time(2, a)) + 0.02
save("band", glyphs(load("band"), band_t))

# Star.
m = load("star")
t = np.full((N, N), 9.0)
st_t, _ = star_time_at(xx[m], yy[m], maxd=25)
t[m] = np.where(st_t < 9, st_t, STAR[1])
save("star", t)

# Sigils: as the star's pen passes nearest them.
def sigil_t(x, y):
    tt, _ = star_time_at(np.array([x]), np.array([y]))
    return float(tt[0]) + 0.03
save("sigils", glyphs(load("sigils"), sigil_t))

# Centre: one glyph after another, clockwise.
def centre_t(x, y):
    a = np.mod(np.arctan2(x - C[0], -(y - C[1])) / (2 * np.pi), 1.0)
    return CENTRE[0] + (CENTRE[1] - CENTRE[0] - 0.03) * a
save("centre", glyphs(load("centre"), centre_t, 0.03))

# Pen path for the light.
pen = []
for tt in np.linspace(0, 1, 201):
    pos, grp = None, ""
    for i, (t0, t1) in enumerate(CIRC):
        if t0 <= tt <= t1:
            s = ease((tt - t0) / (t1 - t0))
            a = (CIRC_START[i] + s) * 2 * np.pi
            pos, grp = C + radii[i] * np.array([np.sin(a), -np.cos(a)]), "outer"
    if STAR[0] <= tt <= STAR[1]:
        j = min(int((tt - STAR[0]) / (STAR[1] - STAR[0]) * n), n - 1)
        u = ease((tt - seg_t[j]) / (seg_t[j + 1] - seg_t[j]))
        pos, grp = V[order[j]] + u * (V[order[j + 1]] - V[order[j]]), "inner"
    if pos is not None:
        pen.append([round(float(tt), 4), grp, round(float(pos[0] / N), 4), round(float(pos[1] / N), 4)])
json.dump({"pen": pen}, open(f"{d}/{seal}_pen.json", "w"))
print("ok", seal, len(pen))
