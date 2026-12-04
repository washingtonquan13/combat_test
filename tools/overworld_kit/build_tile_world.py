"""The overworld, built from a painted map of 400 m tiles.

Tiles are the logic, curves are the geometry. world_tiles.txt says what each
tile is (open country, hills, forest, city, town, landmark) and what runs
through it (highway, road, river). The rules below join tiles into routes,
every route becomes one continuous curve through the shared tile edges, and
each landmark is built to meet the routes that reach it. Land and trees come
from blurred tile fields, so no tile edge shows.

Order of work, each step reading what the one before left:
  1. tile fields; the river and the highway as curves
  2. land: plains, hills, the river valley, level ground for each site
  3. the city's streets: two grids bent by the land, one diagonal avenue
  4. country roads, joined to sites, the city and the highway
  5. the land gives way to the roads; blasts dig into both
  6. road meshes, sites, buildings, wrecks, trees, ground, the far horizon

Run: blender -b --factory-startup --python tools/overworld_kit/build_tile_world.py
Then import and tools/kits/make_pieces.gd (docs/systems/overworld_kit.md).
"""
import json
import math
import os
import random
import sys

import bpy
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from build_proof import COL, lin, material  # noqa: E402

OUT_DIR = os.path.join("assets", "level", "overworld_kit", "tile_world")
TILE = 400.0


def read_tiles():
    rows = []
    for line in open(os.path.join(HERE, "world_tiles.txt"), encoding="utf-8"):
        line = line.strip()
        if line and not line.startswith("#"):
            rows.append(line.split())
    return rows


TILES = read_tiles()
NT = len(TILES)
HALF = NT * TILE / 2
CELL = 6.4
GN = int(round(2 * HALF / CELL)) + 1
_g = np.linspace(-HALF, HALF, GN)
GX, GY = np.meshgrid(_g, _g)  # [row = y, column = x]
NOUV = (-10.0, 0.0)
RIVER_W = 44.0
WATER = -7.0
TOWN_R = 70.0
BLASTS = []  # x, y, radius of ruin
ROAD_D = None  # metres to the nearest road's sidewalk edge (flatten_and_dig)
ON_ROAD = [0]
TREES = []  # x, y, z of every live tree, for dressing.bin
CUTS = []  # x, y, radius: a road is gone here
# The world plan (world_plan.py) routes the roads and says what the fall did;
# when its build.json is there the build takes roads, craters, the fault and
# decay tiers from it instead of growing its own.
PLAN_DIR = os.environ.get("TILE_PLAN", os.path.join(HERE, "plan_out"))
PLAN = None  # build.npz grids once loaded: street_th, tier, flood, chasm
PLAN_PC = 12.8
TIER_HARM = {1: 0.05, 2: 0.3, 3: 0.6, 4: 0.9}


def C(h):
    return np.array(lin(h)[:3])


# ------------------------------------------------------------------ helpers

def vnoise(x, y, scale, seed=0.0):
    x = np.asarray(x, float) / scale + seed * 17.13
    y = np.asarray(y, float) / scale + seed * 9.71
    xi, yi = np.floor(x), np.floor(y)
    u, v = x - xi, y - yi
    u, v = u * u * (3 - 2 * u), v * v * (3 - 2 * v)

    def h(i, j):
        n = np.sin(i * 127.1 + j * 311.7) * 43758.5453
        return n - np.floor(n)
    return (h(xi, yi) * (1 - u) + h(xi + 1, yi) * u) * (1 - v) + (h(xi, yi + 1) * (1 - u) + h(xi + 1, yi + 1) * u) * v


def fbm(x, y, scale, seed=0.0):
    return vnoise(x, y, scale, seed) * 0.55 + vnoise(x, y, scale / 2.1, seed + 3) * 0.3 + vnoise(x, y, scale / 4.3, seed + 7) * 0.15


def spline(pts, step=4.0, closed=False):
    """Catmull-Rom through pts, resampled to even steps."""
    P = np.array(pts, float)
    P = np.vstack([P[-1], P, P[0], P[1]]) if closed else np.vstack([2 * P[0] - P[1], P, 2 * P[-1] - P[-2]])
    out = []
    for k in range(1, len(P) - 2):
        p0, p1, p2, p3 = P[k - 1], P[k], P[k + 1], P[k + 2]
        t = np.linspace(0, 1, max(2, int(np.linalg.norm(p2 - p1))), endpoint=False)[:, None]
        out.append(0.5 * (2 * p1 + (p2 - p0) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (3 * p1 - p0 - 3 * p2 + p3) * t ** 3))
    out.append(P[-2][None])
    D = np.vstack(out)
    s = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(D, axis=0), axis=1))])
    t = np.linspace(0, s[-1], max(2, int(s[-1] / step) + 1))
    return np.stack([np.interp(t, s, D[:, 0]), np.interp(t, s, D[:, 1])], 1)


def tang(p):
    t = np.gradient(p, axis=0)
    return t / np.maximum(np.linalg.norm(t, axis=1, keepdims=True), 1e-6)


def nearest(P, S, chunk=500):
    P = np.atleast_2d(np.asarray(P, float))
    d = np.empty(len(P))
    k = np.empty(len(P), int)
    for a in range(0, len(P), chunk):
        D = ((P[a:a + chunk, None, :] - S[None, :, :]) ** 2).sum(-1)
        k[a:a + chunk] = D.argmin(1)
        d[a:a + chunk] = np.sqrt(D.min(1))
    return d, k


def samp(F, x, y):
    fx = np.clip((np.asarray(x, float) + HALF) / CELL, 0, GN - 1.001)
    fy = np.clip((np.asarray(y, float) + HALF) / CELL, 0, GN - 1.001)
    j, i = fx.astype(int), fy.astype(int)
    u, v = fx - j, fy - i
    return (F[i, j] * (1 - u) + F[i, j + 1] * u) * (1 - v) + (F[i + 1, j] * (1 - u) + F[i + 1, j + 1] * u) * v


def blur(F, sigma):
    r = int(sigma * 3)
    k = np.exp(-np.arange(-r, r + 1) ** 2 / (2 * sigma ** 2))
    k /= k.sum()
    P = np.pad(F, r, mode="edge")
    P = np.apply_along_axis(lambda m: np.convolve(m, k, "valid"), 0, P)
    return np.apply_along_axis(lambda m: np.convolve(m, k, "valid"), 1, P)


def smooth(a, n):
    k = np.ones(n) / n
    return np.convolve(np.pad(a, n // 2, mode="edge"), k, "valid")[:len(a)]


def sstep(t):
    t = np.clip(t, 0, 1)
    return t * t * (3 - 2 * t)


def stamp_dist(D, P, R, w=None, Zg=None, z=None):
    """D keeps, per height-grid cell, the least (distance - w) to the samples
    P within reach R; Zg carries the z of the sample that won."""
    rc = int(R / CELL) + 1
    for k in range(len(P)):
        x, y = P[k]
        j, i = int(round((x + HALF) / CELL)), int(round((y + HALF) / CELL))
        i0, i1, j0, j1 = max(0, i - rc), min(GN, i + rc + 1), max(0, j - rc), min(GN, j + rc + 1)
        if i0 >= i1 or j0 >= j1:
            continue
        d = np.hypot(GX[i0:i1, j0:j1] - x, GY[i0:i1, j0:j1] - y) - (0.0 if w is None else w[k])
        sub = D[i0:i1, j0:j1]
        m = d < sub
        sub[m] = d[m]
        if Zg is not None:
            Zg[i0:i1, j0:j1][m] = z[k]


# 2 m rasters over the whole map.
RN = int(2 * HALF / 2)
ID1 = np.full((RN, RN), -1, np.int32)
ID2 = np.full((RN, RN), -1, np.int32)


def disc(x, y, R):
    r = int(R / 2) + 1
    j, i = int((x + HALF) / 2), int((y + HALF) / 2)
    i0, i1, j0, j1 = max(0, i - r), min(RN, i + r + 1), max(0, j - r), min(RN, j + r + 1)
    if i0 >= i1 or j0 >= j1:
        return None
    yy = (np.arange(i0, i1) * 2.0 - HALF + 1 - y)[:, None]
    xx = (np.arange(j0, j1) * 2.0 - HALF + 1 - x)[None, :]
    return (slice(i0, i1), slice(j0, j1)), xx * xx + yy * yy < R * R


def stamp_id(rid, x, y, R):
    q = disc(x, y, R)
    if q is None:
        return
    sl, m = q
    a, b = ID1[sl], ID2[sl]
    free = m & (a < 0)
    second = m & (a >= 0) & (a != rid) & (b < 0)
    a[free] = rid
    b[second] = rid


def other_at(P, rid):
    """Is a road other than rid lying here?"""
    j = np.clip(((P[:, 0] + HALF) / 2).astype(int), 0, RN - 1)
    i = np.clip(((P[:, 1] + HALF) / 2).astype(int), 0, RN - 1)
    a, b = ID1[i, j], ID2[i, j]
    return ((a >= 0) & (a != rid)) | ((b >= 0) & (b != rid))


class Mesh:
    """Loose faces with a colour each; walls carry UVs in metres (u along the
    wall, v up from the building's foot) for the window shader."""

    def __init__(self, name):
        self.name, self.v, self.f, self.c, self.uv, self.m, self.mats = name, [], [], [], [], [], []

    def quad(self, pts, col, mat, uvs=None):
        i = len(self.v)
        self.v.extend(pts)
        self.f.append(tuple(range(i, i + len(pts))))
        self.c.append(col)
        self.uv.append(uvs or [NOUV] * len(pts))
        if mat not in self.mats:
            self.mats.append(mat)
        self.m.append(self.mats.index(mat))

    def finish(self):
        if not self.f:
            return
        mesh = bpy.data.meshes.new(self.name)
        mesh.from_pydata([tuple(map(float, p)) for p in self.v], [], self.f)
        for name in self.mats:
            mesh.materials.append(material(name))
        mesh.polygons.foreach_set("material_index", self.m)
        attr = mesh.color_attributes.new(COL, "FLOAT_COLOR", "CORNER")
        cols, uvs = [], []
        for face, c, uv in zip(self.f, self.c, self.uv):
            cols.extend((float(c[0]), float(c[1]), float(c[2]), 1.0) * len(face))
            for p in uv:
                uvs.extend(p)
        attr.data.foreach_set("color", cols)
        mesh.uv_layers.new(name="UVMap").data.foreach_set("uv", uvs)
        mesh.update()
        bpy.context.scene.collection.objects.link(bpy.data.objects.new(self.name, mesh))
        print("mesh", self.name, len(self.f), "faces")


def grid_mesh(name, V, faces, cols, mat):
    """A smooth-shaded mesh with one colour per vertex."""
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(V.tolist(), [], faces.tolist())
    mesh.shade_smooth()
    vi = np.empty(len(mesh.loops), int)
    mesh.loops.foreach_get("vertex_index", vi)
    rgba = np.concatenate([cols[vi], np.ones((len(vi), 1))], 1)
    mesh.color_attributes.new(COL, "FLOAT_COLOR", "CORNER").data.foreach_set("color", rgba.ravel())
    mesh.materials.append(material(mat))
    bpy.context.scene.collection.objects.link(bpy.data.objects.new(name, mesh))
    print("mesh", name, len(faces), "faces")


def mound(M, x, y, z, r, h, rng, col):
    """A spill of rubble: three uneven rings and an off-centre crown, low
    enough to read as a heap and not a tent."""
    n, h = 10, min(h, 1.5)
    a0 = rng.uniform(0, math.tau)
    ox, oy = rng.uniform(-0.3, 0.3) * r, rng.uniform(-0.3, 0.3) * r
    rings = []
    for f, zf, off in ((1.0, -1.5, 0.0), (0.68, 0.38, 0.45), (0.36, 0.78, 0.9)):
        ring = []
        for k in range(n):
            a = a0 + (k + rng.uniform(-0.3, 0.3)) * math.tau / n
            rr = r * f * rng.uniform(0.7, 1.3)
            zz = z + (zf if zf < 0 else h * zf * rng.uniform(0.55, 1.2))
            ring.append((x + ox * off + rr * math.cos(a), y + oy * off + rr * math.sin(a), zz))
        rings.append(ring)
    apex = (x + ox, y + oy, z + h * 0.9)
    for a, b in zip(rings, rings[1:]):
        for k in range(n):
            j = (k + 1) % n
            M.quad([a[k], a[j], b[j], b[k]], col * rng.uniform(0.88, 1.06), "ow_rubble")
    for k in range(n):
        M.quad([rings[-1][k], rings[-1][(k + 1) % n], apex], col * rng.uniform(0.95, 1.1), "ow_rubble")


def box(M, W, lx, ly, w, d, z0, z1, zb, col, roof, mat):
    """An upright box in a building's own frame (W maps local to world)."""
    ring = [W(lx - w / 2, ly - d / 2), W(lx + w / 2, ly - d / 2), W(lx + w / 2, ly + d / 2), W(lx - w / 2, ly + d / 2)]
    u = 0.0
    for k in range(4):
        a, b = ring[k], ring[(k + 1) % 4]
        L = w if k % 2 == 0 else d
        M.quad([(a[0], a[1], z0), (b[0], b[1], z0), (b[0], b[1], z1), (a[0], a[1], z1)], col * (0.92 + 0.04 * k), mat,
               [(u, z0 - zb), (u + L, z0 - zb), (u + L, z1 - zb), (u, z1 - zb)])
        u += L
    M.quad([(p[0], p[1], z1) for p in ring], roof, mat)


def gable(M, W, w, d, z, rise, col, mat):
    """A pitched roof over a w by d footprint, ridge along the long side."""
    o = 0.6
    if w >= d:
        e = [W(-w / 2 - o, -d / 2 - o), W(w / 2 + o, -d / 2 - o), W(w / 2 + o, d / 2 + o), W(-w / 2 - o, d / 2 + o)]
        r = [W(-w / 2 - o, 0), W(w / 2 + o, 0)]
    else:
        e = [W(w / 2 + o, -d / 2 - o), W(w / 2 + o, d / 2 + o), W(-w / 2 - o, d / 2 + o), W(-w / 2 - o, -d / 2 - o)]
        r = [W(0, -d / 2 - o), W(0, d / 2 + o)]
    E = [(p[0], p[1], z) for p in e]
    R = [(p[0], p[1], z + rise) for p in r]
    M.quad([E[0], E[1], R[1], R[0]], col * 0.8, mat)
    M.quad([E[2], E[3], R[0], R[1]], col * 1.1, mat)
    M.quad([E[1], E[2], R[1]], col * 0.6, mat)
    M.quad([E[3], E[0], R[0]], col * 0.6, mat)


def slab(RB, x, y, z, L, Wd, yaw, tilt, col):
    """A fallen floor: one edge in the dirt, the other propped up."""
    W = frame(x, y, yaw)
    rise = L * math.tan(tilt)
    a, b, c, d = W(-L / 2, -Wd / 2), W(L / 2, -Wd / 2), W(L / 2, Wd / 2), W(-L / 2, Wd / 2)
    top = [(a[0], a[1], z - 0.3), (b[0], b[1], z + rise), (c[0], c[1], z + rise), (d[0], d[1], z - 0.3)]
    RB.quad(top, col, "ow_rubble")
    RB.quad(top[::-1], col * 0.45, "ow_rubble")
    RB.quad([(b[0], b[1], z - 1), (c[0], c[1], z - 1), (c[0], c[1], z + rise), (b[0], b[1], z + rise)], col * 0.6, "ow_rubble")
    RB.quad([(c[0], c[1], z - 1), (b[0], b[1], z - 1), (b[0], b[1], z + rise), (c[0], c[1], z + rise)], col * 0.6, "ow_rubble")


def shell(M, W, w, d, h, zb, col, rng, mat, keep=0.6):
    """What a blast leaves of a building: broken lengths of its outer wall."""
    for side in range(4):
        L = w if side % 2 == 0 else d
        nb = max(1, round(L / 4.5))
        for b in range(nb):
            if rng.random() > keep:
                continue
            t = (b + 0.5) / nb * L - L / 2
            hh = min(h, rng.choice((1, 1, 2, 2, 3)) * 3.5 - rng.uniform(0.0, 1.6))
            lx, ly = ((t, -d / 2), (w / 2, t), (t, d / 2), (-w / 2, t))[side]
            bw, bd = (L / nb, 0.8) if side % 2 == 0 else (0.8, L / nb)
            box(M, W, lx, ly, bw, bd, zb - 3, zb + hh, zb, col * rng.uniform(0.8, 1.05), col * 0.4, mat)


def fields(x, y):
    """Old farmland on the section lines: which field a point is in, how
    strongly there is a field there at all, and how near its boundary."""
    x, y = x + (fbm(x, y, 520, 63) - 0.5) * 300, y + (fbm(x, y, 520, 67) - 0.5) * 300
    x, y = x * 0.94 - y * 0.34, x * 0.34 + y * 0.94
    fx, fy = (x + 37.0) / (196.0 * (0.8 + 0.5 * vnoise(x, y, 900, 69))), (y + 71.0) / 148.0
    ix, iy = np.floor(fx), np.floor(fy)
    h = np.sin(ix * 127.1 + iy * 311.7) * 43758.5453
    h = h - np.floor(h)
    edge = np.minimum(np.minimum(fx - ix, 1 - (fx - ix)) * 196.0, np.minimum(fy - iy, 1 - (fy - iy)) * 148.0)
    there = np.clip((fbm(x, y, 700, 61) - 0.4) * 6, 0, 1) * (h > 0.18)
    return h, there, edge


def frame(cx, cy, yaw):
    ca, sa = math.cos(yaw), math.sin(yaw)
    return lambda lx, ly: (cx + lx * ca - ly * sa, cy + lx * sa + ly * ca)


def loft(M, rings, col, mat):
    """Skin between rings of points, seen from both sides."""
    for i in range(len(rings) - 1):
        a, b = rings[i], rings[i + 1]
        n = len(a)
        c = col * (0.86 + 0.14 * ((i * 3) % 4) / 3)
        for k in range(n):
            j = (k + 1) % n
            if abs(a[k][2] - b[k][2]) + abs(a[j][2] - b[j][2]) < 0.05:
                continue
            M.quad([a[k], a[j], b[j], b[k]], c * (0.9 + 0.1 * math.cos(k * math.tau / n)), mat)
            M.quad([b[k], b[j], a[j], a[k]], c * 0.45, mat)


def debris(RB, x, y, z, reach, n, rng, col):
    for _ in range(n):
        a, rr, yaw = rng.uniform(0, math.tau), reach * rng.uniform(0.3, 1.0), rng.uniform(0, math.tau)
        W = frame(x + rr * math.cos(a), y + rr * math.sin(a), yaw)
        c = col * rng.uniform(0.7, 1.15)
        box(RB, W, 0, 0, rng.uniform(1.5, 5.0), rng.uniform(1.0, 3.5), z - 1.5, z + rng.uniform(0.3, 1.6), z + 99, c, c * 1.1, "ow_rubble")


# -------------------------------------------------------------------- tiles

DIRS = ((1, 0), (-1, 0), (0, 1), (0, -1))  # column, row steps; row 0 is north
RUNS = {"h": "=#", "v": "~#+", "r": "-+"}
JITTER = {"h": 0.12, "v": 0.3, "r": 0.25}


def inside(c, r):
    return 0 <= c < NT and 0 <= r < NT


def ground(c, r):
    return TILES[r][c][0] if inside(c, r) else " "


def has(c, r, cls):
    return inside(c, r) and ground(c, r) != "L" and TILES[r][c][1] in RUNS[cls]


def centre(c, r):
    return np.array(((c + 0.5) * TILE - HALF, HALF - (r + 0.5) * TILE))


def edge_point(c, r, dc, dr, cls):
    """Where a route crosses the edge between two tiles: the same point
    whichever tile asks."""
    rr = random.Random(f"{cls}{sorted(((c, r), (c + dc, r + dr)))}")
    mid = centre(c, r) + np.array((dc, -dr)) * TILE / 2
    return mid + np.array((abs(dr), abs(dc))) * rr.uniform(-1, 1) * JITTER[cls] * TILE


def tile_field(pred, sigma_m):
    col = np.clip(((GX + HALF) / TILE).astype(int), 0, NT - 1)
    row = np.clip(((HALF - GY) / TILE).astype(int), 0, NT - 1)
    T = np.array([[1.0 if pred(TILES[r][c]) else 0.0 for c in range(NT)] for r in range(NT)])
    return blur(T[row, col], sigma_m / CELL)


class Graph:
    """Tiles that carry one kind of route, and what each is joined to."""

    def __init__(self, cls):
        self.cls, self.adj, self.pos = cls, {}, {}
        for r in range(NT):
            for c in range(NT):
                if not has(c, r, cls):
                    continue
                rr = random.Random(f"hub{cls}{c},{r}")
                self.pos[("t", c, r)] = centre(c, r) + np.array((rr.uniform(-60, 60), rr.uniform(-60, 60)))
                self.adj.setdefault(("t", c, r), [])
                for dc, dr in ((1, 0), (0, 1)):
                    if has(c + dc, r + dr, cls):
                        self.link(("t", c, r), ("t", c + dc, r + dr), edge_point(c, r, dc, dr, cls))

    def link(self, a, b, x):
        self.adj.setdefault(a, []).append((b, x))
        self.adj.setdefault(b, []).append((a, x))

    def deg(self, a):
        return len(self.adj.get(a, []))

    def tiles(self):
        return [n for n in list(self.adj) if n[0] == "t"]

    def run_off(self, reach):
        """A route that reaches the edge of the map runs off it."""
        for node in self.tiles():
            _, c, r = node
            outs = [d for d in DIRS if not inside(c + d[0], r + d[1])]
            if self.deg(node) >= 2 or not outs:
                continue
            linked = [(b[1] - c, b[2] - r) for b, _ in self.adj[node] if b[0] == "t"]
            dc, dr = next((o for o in outs if (-o[0], -o[1]) in linked), outs[0])
            x = edge_point(c, r, dc, dr, self.cls)
            self.pos[("o", c, r)] = x + np.array((dc, -dr)) * reach
            self.link(node, ("o", c, r), x)

    def walk(self):
        """Every route as its control points, end to end."""
        used, out = set(), []
        for a in list(self.adj):
            if self.deg(a) == 2:
                continue
            for b, x in self.adj[a]:
                if frozenset((a, b)) in used:
                    continue
                used.add(frozenset((a, b)))
                pts, prev, cur = [self.pos[a], x], a, b
                while self.deg(cur) == 2:
                    nxt, xx = [e for e in self.adj[cur] if e[0] != prev][0]
                    used.add(frozenset((cur, nxt)))
                    pts.append(xx)
                    prev, cur = cur, nxt
                pts.append(self.pos[cur])
                out.append(pts)
        return out


def thin(pts, gap=50.0):
    out = [pts[0]]
    for p in pts[1:-1]:
        if np.linalg.norm(p - out[-1]) >= gap:
            out.append(p)
    if len(out) > 1 and np.linalg.norm(pts[-1] - out[-1]) < gap:
        out.pop()
    return out + [pts[-1]]


def meander(pts, amp, seed, calm=None):
    """Long straight legs wander a little, the way a surveyed line does not."""
    out = [pts[0]]
    for a, b in zip(pts[:-1], pts[1:]):
        d = np.linalg.norm(b - a)
        if amp > 0 and d > 150:
            n = int(d // 130)
            nrm = np.array((-(b - a)[1], (b - a)[0])) / d
            for i in range(1, n + 1):
                m = a + (b - a) * i / (n + 1)
                out.append(m + nrm * (float(vnoise(m[0], m[1], 300, seed)) - 0.5) * 2 * amp * (calm(m) if calm else 1.0))
        out.append(b)
    return out


def find_sites():
    sites = []
    for r in range(NT):
        for c in range(NT):
            g, k = TILES[r][c]
            if g in "TL":
                sites.append({"tile": (c, r), "kind": "T" if g == "T" else k, "c": centre(c, r), "gate": 0.0, "road": False})
    return sites


SITE_CLEAR = {"T": TOWN_R + 62, "1": 30.0, "2": 135.0, "3": 40.0}
SITE_REACH = {"T": TOWN_R + 12, "1": 18.0, "2": 10.0, "3": 30.0}


# --------------------------------------------------------------------- land

def land(Ub, K, river_d, sites, park):
    h = (fbm(GX, GY, 420, 1) - 0.5) * 40 + (fbm(GX, GY, 130, 2) - 0.5) * 10
    h = h * (1 - 0.7 * Ub) + 6.0
    ridge = 1 - np.abs(2 * fbm(GX, GY, 500, 5) - 1)
    h += K * (15 + 60 * ridge ** 2)
    h += 26 * np.exp(-((GX - park[0]) ** 2 + (GY - park[1]) ** 2) / (2 * 85 ** 2))
    h -= 9 * np.exp(-(river_d / 220) ** 2)
    for s in sites:
        d2 = (GX - s["c"][0]) ** 2 + (GY - s["c"][1]) ** 2
        if s["kind"] == "1":
            h += 35 * np.exp(-d2 / (2 * 110 ** 2))
        elif s["kind"] == "3":
            h += 14 * np.exp(-d2 / (2 * 60 ** 2))
    for s in sites:
        r0, fade = {"T": (TOWN_R + 45, 60), "1": (22, 30), "2": (130, 60), "3": (30, 25)}[s["kind"]]
        w = sstep(1.0 - (np.hypot(GX - s["c"][0], GY - s["c"][1]) - r0) / fade)
        h = h * (1 - w) + float(samp(h, s["c"][0], s["c"][1])) * w
    h = np.maximum(h, WATER + 2.5 + (fbm(GX, GY, 80, 6) - 0.5) * 1.5)
    width = RIVER_W / 2 * (0.8 + 0.5 * vnoise(GX, GY, 150, 8))
    k = sstep((river_d - width) / 45.0)
    return (WATER - 3.5) * (1 - k) + h * k


# --------------------------------------------------------------------- city

def city_roads(Ub, river_d, cc, park, Q, a1, a2):
    """Two American grids, bent by one slow warp. The second meets the first
    along its own first line, which runs the whole city as a diagonal avenue."""
    d2 = np.array((math.cos(a2), math.sin(a2)))
    roads, bridges = [], []
    for g, (O, a) in enumerate(((cc, a1), (Q, a2))):
        u, v = np.array((math.cos(a), math.sin(a))), np.array((-math.sin(a), math.cos(a)))
        for f, (along, across, step, every) in enumerate(((u, v, 72.0, 4), (v, u, 116.0, 3))):
            for k in range(-16, 17):
                s = np.arange(-1150, 1150.1, 4.0)
                P0 = O + across * k * step + s[:, None] * along
                side = d2[0] * (P0[:, 1] - Q[1]) - d2[1] * (P0[:, 0] - Q[0])
                diagonal = g == 1 and f == 0 and k == 0
                keep = np.ones(len(s), bool) if diagonal else (side < 2 if g == 0 else side > -2)
                P = P0 + np.stack([(fbm(P0[:, 0], P0[:, 1], 400, 91) - 0.5) * 48, (fbm(P0[:, 0], P0[:, 1], 400, 95) - 0.5) * 48], 1)
                x, y = P[:, 0], P[:, 1]
                ave = diagonal or k % every == 0
                base = keep & (samp(Ub, x, y) > (0.5 if ave else 0.5 + 0.25 * vnoise(O[0] + k * 37.0, O[1] + f * 11.0, 1.0, 5)))
                base &= (np.abs(x) < HALF - 10) & (np.abs(y) < HALF - 10) & (np.hypot(x - park[0], y - park[1]) > 110)
                wet = samp(river_d, x, y) < RIVER_W / 2 + 14
                ok = base & ~wet
                if ave:  # avenues bridge the river where they have road on both banks
                    i, n = 0, len(s)
                    while i < n:
                        if base[i] and wet[i]:
                            j = i
                            while j < n and base[j] and wet[j]:
                                j += 1
                            if i >= 6 and j + 6 <= n and ok[i - 6:i].all() and ok[j:j + 6].all() and j - i < 40:
                                ok[i:j] = True
                                bridges.append(P[(i + j) // 2])
                            i = j
                        else:
                            i += 1
                edges = np.flatnonzero(np.diff(np.concatenate([[False], ok, [False]]).astype(int)))
                for i, j in zip(edges[::2], edges[1::2]):
                    if j - i >= 12:
                        roads.append({"p": P[i:j], "hw": 7.0 if ave else 4.5, "sw": 3.0 if ave else 2.0,
                                      "kind": "ave" if ave else "street", "fam": g * 2 + f})
    return roads, bridges


# -------------------------------------------------------------------- roads

def gone(x, y, far=False, pad=0.0):
    if not far and (abs(x) > HALF - 2 or abs(y) > HALF - 2):
        return True
    if any(math.hypot(x - cx, y - cy) < cr for cx, cy, cr in CUTS):
        return True
    return any(math.hypot(x - bx, y - by) < br * 0.24 + pad for bx, by, br in BLASTS)


def dig(x, y):
    """What the blasts did to the ground: a pit and a thrown-up rim."""
    out = np.zeros(np.shape(x))
    for bx, by, br in BLASTS:
        rc = br * 0.3
        dd = np.hypot(x - bx, y - by)
        out = out + (-rc * 0.45 * np.exp(-(dd / (rc * 0.6)) ** 2) + rc * 0.12 * np.exp(-((dd - rc) / (rc * 0.25)) ** 2)) * (0.8 + 0.4 * vnoise(x, y, 14, 71))
    return out


def build_roads(roads, H, rng):
    M = Mesh("roads")
    walk, dash, edge = C("7d786e"), C("a9a48f"), C("8d8a82")
    surface = {"ave": C("3a3b40"), "street": C("3a3b40"), "rural": C("4a463f"), "lane": C("4e4a42"), "hwy": C("46474b"), "ramp": C("46474b")}
    for rid, r in enumerate(roads):
        p, hw, sw, z, up, kind = r["p"], r["hw"], r["sw"], r["z"] + r["dz"], r["up"], r["kind"]
        n = np.stack([-tang(p)[:, 1], tang(p)[:, 0]], 1)
        skip = np.array([gone(x, y, kind == "hwy", 32.0 if kind == "ramp" else 0.0) for x, y in p])
        skip0 = skip
        if kind not in ("hwy", "ramp"):  # painted on the land (paint_roads); a strip only where it has left it
            inner = r["paint"].copy()
            inner[1:] &= r["paint"][:-1]
            inner[:-1] &= r["paint"][1:]
            skip = skip | inner
        tone = 0.82 + 0.3 * vnoise(p[:, 0], p[:, 1], 22, 3)
        worn = vnoise(p[:, 0], p[:, 1], 9, 5)

        def strip(o_l, o_r, col, lift, cut_other, every=1, on=2, wear=0.0, low=False, painted=False):
            L, R = p + n * o_l, p + n * o_r
            dead = (skip0 if painted else skip).copy()
            if painted:  # a marking stops short of a junction and of broken road
                gi, gj = np.clip((p[:, 1] + HALF).astype(int), 0, PAVED2.shape[0] - 1), np.clip((p[:, 0] + HALF).astype(int), 0, PAVED2.shape[1] - 1)
                dead |= (PAVED2[gi, gj] < hw + 2.0) | (BROKEN[gi, gj] > 0.02) | ~r["paint"]
            if cut_other:
                if low:  # a shoulder stops where painted pavement meets it
                    mid = (L + R) / 2
                    dead |= (PAVED[np.clip((mid[:, 1] + HALF).astype(int), 0, PAVED.shape[0] - 1), np.clip((mid[:, 0] + HALF).astype(int), 0, PAVED.shape[1] - 1)] < 1.0) & (up < 2.0)
                else:
                    dead |= other_at((L + R) / 2, rid)
            if wear:
                dead |= worn < wear
            zz = z + lift
            for i in range(len(p) - 1):
                if dead[i] or dead[i + 1] or i % every >= on:
                    continue
                M.quad([(R[i, 0], R[i, 1], zz[i]), (R[i + 1, 0], R[i + 1, 1], zz[i + 1]),
                        (L[i + 1, 0], L[i + 1, 1], zz[i + 1]), (L[i, 0], L[i, 1], zz[i])], col * tone[i], "ow_road")

        strip(hw, -hw, surface[kind], 0.0, False)
        if kind in ("ave", "street"):
            strip(hw + sw, hw, walk, 0.12, True)
            strip(-hw, -hw - sw, walk, 0.12, True)
        if kind == "ave":
            strip(0.25, -0.25, dash, 0.12, True, every=3, on=1, wear=0.3, painted=True)
        if kind == "hwy":
            strip(hw + sw, hw, surface[kind] * 1.35, 0.02, True, low=True)
            strip(-hw, -hw - sw, surface[kind] * 1.35, 0.02, True, low=True)
            strip(0.5, -0.5, edge * 0.85, 0.3, False)
            for o in (-4.7, 4.7):
                strip(o + 0.2, o - 0.2, dash, 0.05, False, every=4, on=2)
        # Decks: sides and piers where the road has left the ground.
        full = hw + sw
        t_ = tang(p)
        for i in range(1, len(p) - 1):
            if skip0[i] or up[i] < 3.0:
                continue
            for k in (i - 1, i + 1):
                if not skip0[k]:
                    continue
                d = t_[i] * (k - i)
                reach = min(float(up[i]) * 1.3 + 3.0, 16.0)
                far = p[i] + d * reach
                gz = max(float(samp(H, far[0], far[1])), WATER - 2.0) + 0.3
                turn = (rid % 3 - 1) * 2.0
                q = [(p[i, 0] + n[i, 0] * full, p[i, 1] + n[i, 1] * full, z[i]), (p[i, 0] - n[i, 0] * full, p[i, 1] - n[i, 1] * full, z[i]),
                     (far[0] - n[i, 0] * full * 0.9 + d[0] * turn, far[1] - n[i, 1] * full * 0.9 + d[1] * turn, gz),
                     (far[0] + n[i, 0] * full * 0.8 - d[0] * turn, far[1] + n[i, 1] * full * 0.8 - d[1] * turn, gz + 0.6)]
                M.quad(q, surface[kind] * 0.78, "ow_road")
                M.quad(q[::-1], edge * 0.6, "ow_road")
        for i in range(len(p) - 1):
            if up[i] <= 1.0 or skip[i] or skip[i + 1]:
                continue
            for sgn in (1, -1):
                a, b = p[i] + n[i] * full * sgn, p[i + 1] + n[i + 1] * full * sgn
                q = [(a[0], a[1], z[i] - 1.7), (b[0], b[1], z[i + 1] - 1.7), (b[0], b[1], z[i + 1] + 0.95), (a[0], a[1], z[i] + 0.95)]
                M.quad(q, edge * (0.9 if sgn < 0 else 0.7), "ow_road")
                M.quad(q[::-1], edge * (0.7 if sgn < 0 else 0.9), "ow_road")
            if kind == "hwy":
                if i % 9 == 4 and up[i] > 2.5 and not other_at(np.array([p[i], p[i] + n[i] * 5, p[i] - n[i] * 5]), rid).any():
                    g = float(samp(H, p[i, 0], p[i, 1]))
                    W = frame(p[i, 0], p[i, 1], math.atan2(n[i, 1], n[i, 0]))
                    box(M, W, 0, 0, 14, 3, g - 3, z[i] - 1.7, g, edge * 0.8, edge * 0.8, "ow_road")
                    box(M, W, 0, 0, 20, 3.6, z[i] - 3.2, z[i] - 1.7, g, edge * 0.75, edge * 0.75, "ow_road")
            elif i % 7 == 3 and up[i] > 2.5:
                W = frame(p[i, 0], p[i, 1], 0.0)
                box(M, W, 0, 0, 3, 3, WATER - 4, z[i] - 0.2, 0, edge * 0.7, edge * 0.7, "ow_road")
    M.finish()


def write_png(path, rgb):
    import struct
    import zlib
    h, w, _ = rgb.shape
    raw = np.concatenate([np.zeros((h, 1), np.uint8), rgb.reshape(h, w * 3)], 1).tobytes()

    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    with open(path, "wb") as fh:
        fh.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
                 + chunk(b"IDAT", zlib.compress(raw, 6)) + chunk(b"IEND", b""))


def paint_roads(roads):
    """Every road that lies on the land, as one painted layer for the ground
    shader (map_ground.gdshader), a metre a pixel: red the distance to the
    nearest pavement edge (-8..8 m), green that road's sidewalk width over 4,
    blue how broken the pavement is (0..1). The pavement is the
    union of all the roads, so every junction is joined by construction."""
    N = int(2 * HALF)
    sd, sd2 = np.full((N, N), 8.0, np.float32), np.full((N, N), 8.0, np.float32)
    own = np.full((N, N), -1, np.int32)
    walk = np.zeros((N, N), np.float32)
    for rid, r in enumerate(roads):
        p, hw, paint = r["p"], r["hwv"], r["paint"]
        for i in range(len(p) - 1):
            if not (paint[i] and paint[i + 1]):
                continue
            a, b = p[i], p[i + 1]
            R = max(hw[i], hw[i + 1]) + 8.5
            j0, j1 = max(0, int(min(a[0], b[0]) - R + HALF)), min(N, int(max(a[0], b[0]) + R + HALF) + 1)
            i0, i1 = max(0, int(min(a[1], b[1]) - R + HALF)), min(N, int(max(a[1], b[1]) + R + HALF) + 1)
            if i0 >= i1 or j0 >= j1:
                continue
            X, Y = np.arange(j0, j1) + 0.5 - HALF, (np.arange(i0, i1) + 0.5 - HALF)[:, None]
            ab = b - a
            t_ = ((X - a[0]) * ab[0] + (Y - a[1]) * ab[1]) / (ab @ ab + 1e-9)
            t = np.clip(t_, 0, 1)
            d = np.hypot(X - a[0] - t * ab[0], Y - a[1] - t * ab[1])
            e = (d - (hw[i] + (hw[i + 1] - hw[i]) * t)).astype(np.float32)
            torn = r.get("torn", (False, False))
            if i == 0 and torn[0]:  # cut square: nothing past the torn end
                e = np.where(t_ < 0, np.float32(8.0), e)
            if i == len(p) - 2 and torn[1]:
                e = np.where(t_ > 1, np.float32(8.0), e)
            s1, s2, o, w_ = sd[i0:i1, j0:j1], sd2[i0:i1, j0:j1], own[i0:i1, j0:j1], walk[i0:i1, j0:j1]
            same = o == rid
            win = (e < s1) & ~same
            lose = ~win & ~same
            s2[win] = s1[win]
            s2[lose] = np.minimum(s2[lose], e[lose])
            s1[win | same] = np.minimum(s1, e)[win | same]
            o[win] = rid
            w_[win] = r["sw"]
    # Where a road stops with nothing to join, its last metres are broken up.
    dmg = np.zeros((N, N), np.float32)
    allp = np.vstack([r["p"] for r in roads])  # the highway too: a road that meets it has not stopped
    allr = np.concatenate([np.full(len(r["p"]), rid) for rid, r in enumerate(roads)])
    for rid, r in enumerate(roads):
        p, paint = r["p"], r["paint"]
        for i in np.flatnonzero(paint):
            ends = [k for k in (i - 1, i + 1) if k < 0 or k >= len(p) or not paint[k]]
            if not ends:
                continue
            k = ends[0]
            if 0 <= k < len(p) and not gone(p[k, 0], p[k, 1]):
                continue  # it carries on as a deck
            other = allp[allr != rid]
            if len(other) and np.hypot(other[:, 0] - p[i, 0], other[:, 1] - p[i, 1]).min() < r["hw"] + 12.0:
                continue  # a junction
            R = 18.0
            j0, j1 = max(0, int(p[i, 0] - R + HALF)), min(N, int(p[i, 0] + R + HALF) + 1)
            i0, i1 = max(0, int(p[i, 1] - R + HALF)), min(N, int(p[i, 1] + R + HALF) + 1)
            X, Y = np.arange(j0, j1) + 0.5 - HALF, (np.arange(i0, i1) + 0.5 - HALF)[:, None]
            blob = np.clip(1.0 - np.hypot(X - p[i, 0], Y - p[i, 1]) / R, 0, 1).astype(np.float32)
            np.maximum(dmg[i0:i1, j0:j1], blob, out=dmg[i0:i1, j0:j1])
    # The fall's wear (plan roads): cracked in patches, a ghost road mostly gone.
    for r in roads:
        if "wear" not in r:
            continue
        p, wv, paint = r["p"], r["wear"], r["paint"]
        R = r["hw"] + r["sw"] + 2.0
        for i in np.flatnonzero(paint & (wv > 0.01)):
            j0, j1 = max(0, int(p[i, 0] - R + HALF)), min(N, int(p[i, 0] + R + HALF) + 1)
            i0, i1 = max(0, int(p[i, 1] - R + HALF)), min(N, int(p[i, 1] + R + HALF) + 1)
            if i0 >= i1 or j0 >= j1:
                continue
            X, Y = np.arange(j0, j1) + 0.5 - HALF, (np.arange(i0, i1) + 0.5 - HALF)[:, None]
            blob = (wv[i] * np.clip(1.6 - 1.2 * np.hypot(X - p[i, 0], Y - p[i, 1]) / R, 0, 1)).astype(np.float32)
            np.maximum(dmg[i0:i1, j0:j1], blob, out=dmg[i0:i1, j0:j1])
    img = np.stack([np.clip((sd + 8.0) / 16.0, 0, 1), np.clip(walk / 4.0, 0, 1), dmg], -1)[::-1]
    path = os.path.join(OUT_DIR, "road_map.png")
    write_png(path, np.ascontiguousarray((img * 255.0 + 0.5).astype(np.uint8)))
    if not os.path.exists(path + ".import"):  # data, not a picture: no lossy compression
        with open(path + ".import", "w", newline="\n") as fh:
            fh.write('[remap]\n\nimporter="texture"\ntype="CompressedTexture2D"\n\n[params]\n\ncompress/mode=0\nmipmaps/generate=true\ndetect_3d/compress_to=0\n')
    print("road map", N, "px, painted", int((sd < 0).sum()), "m2")
    return sd, sd2, dmg


# ---------------------------------------------------------------- buildings

class Lots:
    """Who stands where: a 2 m raster, so no two footprints overlap."""

    def __init__(self):
        self.n = RN
        self.occ = np.zeros((RN, RN), bool)

    def take(self, cx, cy, yaw, w, d, pad=1.5, test=False):
        r = 0.5 * math.hypot(w, d) + pad
        i0, i1 = max(0, int((cy - r + HALF) / 2)), min(self.n, int((cy + r + HALF) / 2) + 2)
        j0, j1 = max(0, int((cx - r + HALF) / 2)), min(self.n, int((cx + r + HALF) / 2) + 2)
        if i0 >= i1 or j0 >= j1:
            return False
        ys, xs = np.meshgrid(np.arange(i0, i1) * 2.0 - HALF + 1, np.arange(j0, j1) * 2.0 - HALF + 1, indexing="ij")
        ca, sa = math.cos(yaw), math.sin(yaw)
        lx, ly = (xs - cx) * ca + (ys - cy) * sa, -(xs - cx) * sa + (ys - cy) * ca
        m = (np.abs(lx) < w / 2 + pad) & (np.abs(ly) < d / 2 + pad)
        sub = self.occ[i0:i1, j0:j1]
        if (sub & m).any():
            return False
        if not test:
            sub |= m
        return True

    def stamp(self, x, y, R):
        q = disc(x, y, R)
        if q is not None:
            self.occ[q[0]] |= q[1]


def plan_at(name, x, y):
    """A plan grid's value at world x, y (nearest plan cell)."""
    g = PLAN[name]
    n = g.shape[0]
    j = np.clip(((np.asarray(x) + HALF) / PLAN_PC).astype(int), 0, n - 1)
    i = np.clip(((np.asarray(y) + HALF) / PLAN_PC).astype(int), 0, n - 1)
    return g[i, j]


def plan_roads(sites, river_d):
    """The plan's roads in this build's road form. A severed stretch is not
    built at all, and a piece left with water at both ends (a bridge whose
    approaches were both cut) is not either: nothing could reach it; cracked and ghost stretches carry a wear the road map
    paints as broken pavement. Returns roads, the highway points, the
    craters (x, y, radius) and the dead-end caps."""
    global PLAN
    plan = json.load(open(os.path.join(PLAN_DIR, "build.json"), encoding="utf-8"))
    PLAN = dict(np.load(os.path.join(PLAN_DIR, "build.npz")))
    roads, hws = [], []
    for k, r in enumerate(plan["roads"]):
        P, st = np.array(r["line"], float), np.array(r["st"], int)
        if len(P) < 2:
            continue
        cls = r["cls"]
        if cls == "highway":
            kind, hw, sw, fam = "ave", 8.0, 2.0, 0
        elif cls == "arterial":
            kind, hw, sw, fam = "ave", 6.5, 3.0, 1
        elif cls == "road" and r["city"]:
            kind, hw, sw, fam = "street", 4.5, 2.5, 2
        elif cls == "road":
            kind, hw, sw, fam = "rural", 3.5, 0.0, 3
        else:
            kind, hw, sw, fam = "lane", 2.5, 0.0, 5
        # A site's own ground takes over near its middle: the town has lanes.
        keep = st != 3
        for s in sites:
            keep &= np.hypot(P[:, 0] - s["c"][0], P[:, 1] - s["c"][1]) > SITE_REACH[s["kind"]]
        cut = np.flatnonzero(np.diff(np.r_[0, keep.astype(int), 0]))
        for a, b in zip(cut[::2], cut[1::2]):
            if b - a < 3:
                continue
            p, s_ = P[a:b], st[a:b]
            if (samp(river_d, p[[0, -1], 0], p[[0, -1], 1]) < RIVER_W / 2 + 6).all():
                continue
            patch = np.clip((vnoise(p[:, 0], p[:, 1], 60, 91 + k % 7) - 0.4) * 1.6, 0, 1)
            wear = np.where(s_ == 2, 0.6, np.where(s_ == 1, 0.12 + 0.3 * patch, 0.0))
            roads.append({"p": p, "hw": hw, "sw": sw, "kind": kind, "fam": fam, "wear": wear.astype(np.float32)})
            if cls == "highway":
                hws.append(p)
    # A road the fall cut off ends square, torn across, not in a rounded
    # turning head: the paint stops dead at the end it was cut at.
    for r in roads:
        r["torn"] = [False, False]
    for cap in plan.get("caps", []):
        if cap["kind"] != "severance" or not roads:
            continue
        best = min(((math.hypot(r["p"][e][0] - cap["p"][0], r["p"][e][1] - cap["p"][1]), r, k)
                    for r in roads for k, e in ((0, 0), (1, -1))), key=lambda q: q[0])
        if best[0] < 30:
            best[1]["torn"][best[2]] = True
    # Every site's gate faces the plan road nearest it.
    allp = np.vstack([r["p"] for r in roads])
    for s in sites:
        q = allp[np.argmin(np.hypot(allp[:, 0] - s["c"][0], allp[:, 1] - s["c"][1]))]
        s["gate"], s["road"] = math.atan2(q[1] - s["c"][1], q[0] - s["c"][0]), True
    print("plan roads", len(roads), "from", len(plan["roads"]), "lines")
    return roads, np.vstack(hws) if hws else allp[:2], [tuple(c) for c in plan["craters"]], plan.get("caps", [])


def build_caps(M, caps, roads, H, rng):
    """What closes the roads the plan stopped. A severance is the torn edge
    where a road broke away: slabs of it tipped up across the end, rubble
    strewn past them; it sits on the built road end nearest it, square to
    that road. A barricade is the gate where a road enters a held core: a
    wall of concrete blocks and junk across the road with a gap left in the
    middle to pass, at the road point nearest it. A ghost road needs nothing
    here: its wear is already painted."""
    ends, pts = [], []
    for r in roads:
        p = r["p"]
        for i, j in ((0, 1), (-1, -2)):
            t = p[i] - p[j]
            ends.append((p[i], math.atan2(t[1], t[0]), r["hw"]))
        for i in range(len(p)):
            t = p[min(i + 1, len(p) - 1)] - p[max(i - 1, 0)]
            pts.append((p[i], math.atan2(t[1], t[0]), r["hw"]))
    if not ends:
        return
    E = np.array([e[0] for e in ends])
    A = np.array([e[0] for e in pts])
    grey, rust = C("8a857c"), C("6e4a36")
    made = 0
    for cap in caps:
        kind = cap["kind"]
        if kind not in ("barricade", "severance"):
            continue
        S, src = (A, pts) if kind == "barricade" else (E, ends)
        d = np.hypot(S[:, 0] - cap["p"][0], S[:, 1] - cap["p"][1])
        k = int(d.argmin())
        if d[k] > 30:
            continue
        (x, y), yaw, hw = src[k]
        W = frame(x, y, yaw)  # local +x runs along the road (off its end)
        z = float(samp(H, x, y))
        if kind == "barricade":
            # Read from the map camera: a wall of containers and concrete,
            # head high and more, across the road and its verges, with a
            # gate gap in the middle and a wreck dragged up behind it.
            reach = hw + 12.0
            for side in (-1, 1):
                ly = 1.6  # a 3 m gate, one vehicle wide
                while ly < reach:
                    cont = rng.random() < 0.45
                    w = rng.uniform(5.5, 6.5) if cont else rng.uniform(2.0, 2.6)
                    c = (rng.choice((rust, C("3f5a5a"), C("6a5a3a"))) if cont else grey) * rng.uniform(0.85, 1.1)
                    px, py = W(rng.uniform(-0.4, 0.4), side * (ly + w / 2))
                    zz = float(samp(H, px, py))
                    top = zz + (rng.uniform(2.5, 2.9) if cont else rng.uniform(1.6, 2.2))
                    box(M, frame(px, py, yaw + rng.uniform(-0.12, 0.12)), 0, 0, 2.5 if cont else 1.6, w - 0.15, zz - 0.3, top, zz, c, c * 1.08, "ow_rubble")
                    ly += w
            for side in (-1, 1):  # gate posts either side of the gap
                px, py = W(0, side * 2.1)
                zz = float(samp(H, px, py))
                box(M, frame(px, py, yaw), 0, 0, 1.0, 1.0, zz - 0.3, zz + 4.2, zz, C("4a4038"), C("4a4038"), "ow_rubble")
            for _ in range(2):  # burnt-out wrecks pushed up behind the wall
                c = rust * rng.uniform(0.6, 1.0)
                side = rng.choice((-1, 1))
                cx, cy = W(-rng.uniform(4.0, 7.0), side * rng.uniform(hw * 0.5 + 3, hw + 6))
                Wc = frame(cx, cy, yaw + math.pi / 2 + rng.uniform(-0.5, 0.5))
                zz = float(samp(H, cx, cy))
                box(M, Wc, 0, 0, 4.4, 1.9, zz - 0.1, zz + 0.9, zz, c, c, "ow_rubble")
                box(M, Wc, -0.2, 0, 2.4, 1.7, zz + 0.9, zz + 1.5, zz, c * 0.8, c * 0.7, "ow_rubble")
        else:
            # The torn edge. The road (painted to stop square here) breaks
            # off into a dark drop the width of the road and its verges,
            # its slabs tipped up along the lip, broken pieces past it.
            half = hw + 4.0
            n = 9
            lip = [W(0.3 + rng.uniform(0, 1.2), -half + 2 * half * k / (n - 1)) for k in range(n)]
            far = [W(7.0 + rng.uniform(-1.5, 1.5), half - 2 * half * k / (n - 1)) for k in range(n)]
            ring = (lip + far)[::-1]  # counter-clockwise from above, so it faces up
            M.quad([(px, py, float(samp(H, px, py)) + 0.12) for px, py in ring], C("231f1b"), "ow_rubble")
            nslab = max(3, int(2 * half / 3.2))
            for b_ in range(nslab):
                ly = -half + (b_ + 0.5) * 2 * half / nslab + rng.uniform(-0.5, 0.5)
                px, py = W(rng.uniform(-2.5, -0.5), ly)
                slab(M, px, py, float(samp(H, px, py)), rng.uniform(4.5, 7.0), rng.uniform(2.6, 3.4),
                     yaw + rng.uniform(-0.3, 0.3), rng.uniform(0.45, 0.8), C("77736b") * rng.uniform(0.85, 1.1))
            for _ in range(int(half * 1.5)):
                px, py = W(rng.uniform(8.0, 18.0), rng.uniform(-half, half))
                zz = float(samp(H, px, py))
                s_ = rng.uniform(1.0, 2.2)
                c = grey * rng.uniform(0.6, 0.95)
                box(M, frame(px, py, rng.uniform(0, math.tau)), 0, 0, s_ * 1.5, s_, zz - 0.3, zz + s_ * 0.5, zz, c, c, "ow_rubble")
        made += 1
    print("caps", made, "of", len(caps))


def damage_at(x, y, rng):
    best, toward = 0.0, (1.0, 0.0)
    for bx, by, br in BLASTS:
        d = math.hypot(x - bx, y - by)
        v = min(1.2, max(0.0, 1.35 - d / (br * 1.3)))
        if v > best:
            best, toward = v, ((bx - x) / max(d, 1e-3), (by - y) / max(d, 1e-3))
    if PLAN is not None:  # the decay tier sets how ruined the block is
        base = min(0.95, TIER_HARM[int(plan_at("tier", x, y))] + (float(vnoise(x, y, 70, 13)) - 0.5) * 0.3 + rng.uniform(-0.12, 0.12))
    else:
        base = min(0.8, (float(vnoise(x, y, 70, 13)) - 0.25) * 1.1 + rng.uniform(-0.15, 0.15))
    if base > best:
        a = rng.uniform(0, math.tau)
        best, toward = base, (math.cos(a), math.sin(a))
    return best, toward


BODY = [C(h) for h in ("8d8a82", "a39c8c", "7c8288", "9a8f7f", "6f6a66", "b0a898", "80786c", "94807a")]
GLASSY = [C(h) for h in ("5f6e78", "4e5a63", "72808a", "64707a")]
ASH = C("77726a")


def building(M, RB, cx, cy, yaw, w, d, h, zb, col, rng, mat="ow_building", green=0.0, harm=True):
    ca, sa = math.cos(yaw), math.sin(yaw)
    W = frame(cx, cy, yaw)
    dmg, toward = damage_at(cx, cy, rng) if harm else (0.0, (1.0, 0.0))
    col = col * (1.0 - 0.45 * min(dmg, 1.0))
    roof = C("5b6a3a") * rng.uniform(0.8, 1.1) if rng.random() < green else col * 0.55
    if dmg >= 0.85:
        mound(RB, cx, cy, zb, max(w, d) * 0.65, 1.4, rng, ASH * 0.8)
        debris(RB, cx, cy, zb, max(w, d), rng.randint(5, 10), rng, ASH * 0.85)
        shell(M, W, w, d, h, zb, col, rng, mat, keep=max(0.15, 0.6 - (dmg - 0.85) * 1.6))
        if rng.random() < 0.6:
            slab(RB, cx + rng.uniform(-0.2, 0.2) * w, cy + rng.uniform(-0.2, 0.2) * d, zb, min(w, 14.0), min(d, 10.0) * 0.8,
                 rng.uniform(0, math.tau), math.radians(rng.uniform(12, 28)), ASH * 0.95)
        return
    if dmg < 0.2:
        if h > 40:
            z, ww, dd = zb - 4.0, w, d
            cuts = sorted(rng.uniform(0.45, 0.9) for _ in range(rng.randint(1, 2))) + [1.0]
            ox = oy = 0.0
            for c in cuts:
                box(M, W, ox, oy, ww, dd, z, zb + h * c, zb, col, roof, mat)
                z = zb + h * c
                ox, oy = ox + rng.uniform(-0.1, 0.1) * ww, oy + rng.uniform(-0.1, 0.1) * dd
                ww, dd = ww * rng.uniform(0.6, 0.8), dd * rng.uniform(0.6, 0.8)
            box(M, W, ox, oy, 1.2, 1.2, z, z + h * 0.12, zb, col * 0.5, col * 0.5, "ow_road")
        else:
            box(M, W, 0, 0, w, d, zb - 4.0, zb + h, zb, col, roof, mat)
            if w > 12 and rng.random() < 0.6:
                box(M, W, rng.uniform(-0.25, 0.25) * w, rng.uniform(-0.25, 0.25) * d, w * rng.uniform(0.2, 0.4), d * rng.uniform(0.2, 0.4),
                    zb + h, zb + h + rng.uniform(1.5, 3.5), zb + h + 20, col * 0.7, col * 0.5, "ow_road")
        return
    # Broken: the footprint in bays, each standing as tall as it was left.
    nx, ny = max(1, round(w / 8)), max(1, round(d / 8))
    tx, ty = toward[0] * ca + toward[1] * sa, -toward[0] * sa + toward[1] * ca
    start = len(M.v)
    for i in range(nx):
        for j in range(ny):
            lx, ly = (i + 0.5) * w / nx - w / 2, (j + 0.5) * d / ny - d / 2
            t = (lx * tx + ly * ty) / (0.25 * (w + d))
            keep = 1.0 - dmg * (0.8 + 0.7 * t) + rng.uniform(-0.25, 0.25)
            hc = math.floor(h * min(max(keep, 0.0), 1.0) / 3.5) * 3.5
            if hc <= 0:
                continue
            box(M, W, lx, ly, w / nx, d / ny, zb - 4.0, zb + hc, zb, col * rng.uniform(0.9, 1.05), col * (0.4 if hc < h else 0.55), mat)
    if h > 55 and 0.25 < dmg < 0.75 and rng.random() < 0.6 and len(M.v) > start:
        # A tower knocked off true, leaning away from what hit it.
        a = math.radians(rng.uniform(5, 11))
        ax = np.array((toward[1], -toward[0], 0.0))
        V = np.array(M.v[start:], float) - (cx, cy, zb - 4.0)
        V = V * math.cos(a) + np.cross(ax, V) * math.sin(a) + ax * (V @ ax)[:, None] * (1 - math.cos(a))
        M.v[start:] = [tuple(q) for q in V + (cx, cy, zb - 4.0)]
    debris(RB, cx, cy, zb, 0.9 * max(w, d), rng.randint(3, 8), rng, ASH)
    wx, wy = W(tx * w * 0.35, ty * d * 0.35)
    mound(RB, wx, wy, zb, 0.6 * max(w, d), 1.5, rng, ASH * (1.0 - 0.3 * dmg))
    if dmg > 0.45:
        slab(RB, wx, wy, zb, min(w, 14.0), min(d, 10.0) * 0.8, rng.uniform(0, math.tau), math.radians(rng.uniform(14, 30)), ASH)


def build_city(roads, urb, grid_yaw, downtown, river, H, river_d, sites, lots, cc, rng):
    M, RB = Mesh("buildings"), Mesh("rubble")
    paving = C("5a564f")

    def place(cx, cy, yaw, w, d, h, col):
        if abs(cx) > HALF - 15 or abs(cy) > HALF - 15:
            return False
        if any(math.hypot(cx - s["c"][0], cy - s["c"][1]) < SITE_CLEAR[s["kind"]] for s in sites):
            return False
        W = frame(cx, cy, yaw)
        probe = np.array([W(a * w / 2, b * d / 2) for a in (-1, 0, 1) for b in (-1, 0, 1)])
        if (samp(river_d, probe[:, 0], probe[:, 1]) < RIVER_W / 2 + 10).any():
            return False
        if (samp(ROAD_D, probe[:, 0], probe[:, 1]) < 0.25).any():
            ON_ROAD[0] += 1
            return False
        if not lots.take(cx, cy, yaw, w, d):
            return False
        zb = float(samp(H, cx, cy))
        pad = [W(a * (w / 2 + 2.5), b * (d / 2 + 2.5)) for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
        scorch = max([0.0] + [1.25 - math.hypot(cx - bx, cy - by) / br for bx, by, br in BLASTS])
        if scorch < 0.5:  # near a blast the lot is gone with the building
            M.quad([(x, y, float(samp(H, x, y)) + 0.22) for x, y in pad], paving * rng.uniform(0.8, 1.1), "ow_road")
        growth = 0.1 + 0.5 * min(1.0, max(0.0, math.hypot(cx - downtown[0], cy - downtown[1]) - 250) / 350)
        building(M, RB, cx, cy, yaw, w, d, h, zb, col, rng, green=growth)
        return True

    def spec(x, y, front, rural=False):
        r = math.hypot(x - downtown[0], y - downtown[1]) * (0.8 + 0.4 * float(vnoise(x, y, 200, 9)))
        east = x > river[np.abs(river[:, 1] - y).argmin(), 0]
        kind = "edge" if rural else (("mid" if r < 260 else "works") if east else ("core" if r < 230 else ("mid" if r < 470 else "edge")))
        if kind == "core":
            w, d, h = rng.uniform(20, 34), rng.uniform(18, 30), rng.uniform(30, 90) * (1.6 if rng.random() < 0.12 else 1.0)
            col, empty = rng.choice(GLASSY if rng.random() < 0.55 else BODY), 0.06
        elif kind == "mid":
            w, d, h = rng.uniform(13, 24), rng.uniform(13, 20), rng.uniform(9, 30)
            col, empty = rng.choice(BODY), 0.1
        elif kind == "works":
            w, d, h = rng.uniform(26, 55), rng.uniform(22, 38), rng.uniform(7, 14)
            col, empty = rng.choice(BODY) * np.array((1.05, 0.95, 0.88)), 0.35
        else:
            w, d, h = rng.uniform(9, 15), rng.uniform(8, 13), rng.uniform(4, 9)
            col, empty = rng.choice(BODY) * np.array((1.08, 1.0, 0.9)), 0.35
        if not front:
            h *= 0.7
        empty += 0.5 * max(0.0, float(vnoise(x, y, 110, 17)) - 0.6) / 0.4
        return kind, w, d, h, col, (0.86 if rural else empty)

    count, seg = 0, 4.0
    for r in roads:
        if r["kind"] not in ("ave", "street", "rural"):
            continue
        p, t = r["p"], tang(r["p"])
        for side in (1, -1):
            s = rng.uniform(4, 14)
            while s < (len(p) - 1) * seg - 6:
                i = int(s / seg)
                kind, w, d, h, col, empty = spec(p[i, 0], p[i, 1], True, r["kind"] == "rural")
                s0 = s
                s += w + rng.uniform(1, 5) + (rng.uniform(8, 30) if rng.random() < 0.1 else 0)
                if r.get("strip"):  # strip development: thick at the city end, gone by the last field
                    empty = 0.25 + 0.7 * i / len(p)
                if rng.random() < empty or r["up"][i] > 1.0:
                    continue
                for k in (1.0, 0.62, 0.4):
                    ww, dd = w * k, d * k
                    j = min(len(p) - 1, int((s0 + ww / 2) / seg))
                    back = r["hw"] + r["sw"] + 2.0 + dd / 2
                    cx, cy = p[j, 0] - t[j, 1] * side * back, p[j, 1] + t[j, 0] * side * back
                    if place(cx, cy, math.atan2(t[j, 1], t[j, 0]), ww, dd, h * (0.6 + 0.4 * k), col):
                        count += 1
                        break
    front = count
    # Behind the street fronts: whatever room the block has left.
    for _ in range(17000):
        x, y = cc[0] + rng.uniform(-640, 640), cc[1] + rng.uniform(-640, 640)
        if not urb(x, y):
            continue
        kind, w, d, h, col, empty = spec(x, y, False)
        if rng.random() < empty + (0.5 if kind == "edge" else 0.15):
            continue
        k = rng.uniform(0.5, 0.9)
        if place(x, y, grid_yaw(x, y), w * k, d * k, h, col):
            count += 1
    print("buildings", count, "fronting", front, "refused on a road", ON_ROAD[0])

    # What was left in the streets: wrecks, not traffic.
    paint = [C(h) for h in ("5a3226", "4a3a2c", "6a5a4a", "3d3a36", "2e2e30", "6a4a30", "50544f")]
    cars = 0
    for r in roads:
        p, t, z = r["p"], tang(r["p"]), r["z"] + r["dz"]
        base = {"ave": 0.02, "street": 0.02, "rural": 0.005, "hwy": 0.03, "lane": 0.0, "ramp": 0.0}[r["kind"]]
        for i in range(2, len(p) - 2):
            x, y = p[i]
            core = max(0.0, 1.0 - math.hypot(x - downtown[0], y - downtown[1]) / 420)
            if rng.random() > base + (0.04 * core if base else 0.0) or gone(x, y):
                continue
            off = rng.uniform(-1, 1) * (r["hw"] - 1.3)
            if r["kind"] == "hwy":  # never on the median
                off = rng.choice((-1, 1)) * rng.uniform(2.2, r["hw"] - 1.5)
            yaw = math.atan2(t[i, 1], t[i, 0]) + (rng.uniform(-0.5, 0.5) if rng.random() < 0.6 else rng.uniform(0, math.pi))
            W = frame(x - t[i, 1] * off, y + t[i, 0] * off, yaw)
            c = rng.choice(paint) * rng.uniform(0.6, 1.0)
            big = rng.random() < 0.12
            L, Wd = (9.5, 2.5) if big else (4.4, 1.9)
            box(RB, W, 0, 0, L, Wd, z[i], z[i] + (2.7 if big else 0.9), z[i] + 99, c, c * 1.15, "ow_rubble")
            if not big:
                box(RB, W, -0.3, 0, 2.2, 1.7, z[i] + 0.9, z[i] + 1.45, z[i] + 99, c * 0.55, c * 1.1, "ow_rubble")
            cars += 1
    print("cars", cars)
    # Thrown out of the pits: debris lying along the blast, and rain in the big one.
    for bx, by, br in BLASTS:
        rc = br * 0.3
        for _ in range(int(br * 0.55)):
            a, rr = rng.uniform(0, math.tau), rc * rng.uniform(1.0, 2.6)
            x, y = bx + rr * math.cos(a), by + rr * math.sin(a)
            if float(samp(river_d, x, y)) < RIVER_W / 2 + 6 or abs(x) > HALF - 6 or abs(y) > HALF - 6:
                continue
            z, c = float(samp(H, x, y)), ASH * rng.uniform(0.55, 1.0)
            box(RB, frame(x, y, a + rng.uniform(-0.3, 0.3)), 0, 0, rng.uniform(2.0, 7.5), rng.uniform(1.0, 2.6), z - 1.5,
                z + rng.uniform(0.3, 1.5), z + 99, c, c * 1.1, "ow_rubble")
        if br >= 150:
            zc = float(samp(H, bx, by)) + rc * 0.45 * 0.3
            RB.quad([(bx + rc * 0.42 * math.cos(k * math.tau / 18), by + rc * 0.42 * math.sin(k * math.tau / 18), zc) for k in range(18)],
                    C("1f4a55") * 0.8, "ow_water")
    M.finish()
    RB.finish()


# -------------------------------------------------------------------- sites

def town_lanes(site):
    """The town's own streets: the gate road runs on through the middle,
    one lane crosses it."""
    c, a = site["c"], site["gate"]
    g, s = np.array((math.cos(a), math.sin(a))), np.array((-math.sin(a), math.cos(a)))
    main = spline([c + g * (TOWN_R + 12), c + g * 20, c - g * (TOWN_R - 14)], 4.0)
    cross = spline([c + s * (TOWN_R - 14), c - g * 6, c - s * (TOWN_R - 14)], 4.0)
    return [{"p": main, "hw": 3.0, "sw": 0.0, "kind": "lane", "fam": 4}, {"p": cross, "hw": 3.0, "sw": 0.0, "kind": "lane", "fam": 5}]


def build_town(site, lanes, lots, H, rng):
    """The rebuilt place: a patched wall with a gate on the road, lit houses
    along two lanes, a beacon at the crossing, tilled plots outside."""
    G = Mesh("town")
    (tx, ty), tr, gate_a = site["c"], TOWN_R, site["gate"]
    zb = float(samp(H, tx, ty))
    loop = spline([(tx + tr * rng.uniform(0.92, 1.08) * math.cos(a), ty + tr * rng.uniform(0.92, 1.08) * math.sin(a))
                   for a in np.linspace(0, math.tau, 9, endpoint=False)], 6.0, closed=True)
    patch = [C(h) for h in ("7a4a32", "5a6a6a", "8a7a4a", "6b3a26", "4f5f52")]
    roofs = [C(h) for h in ("5a3626", "3f4a4c", "6a5a3a", "4a2c22", "55504a")]
    for i in range(len(loop) - 1):
        a, b = loop[i], loop[i + 1]
        mid = (a + b) / 2
        da = (math.atan2(mid[1] - ty, mid[0] - tx) - gate_a + math.pi) % math.tau - math.pi
        if abs(da) < 0.1:
            continue
        yaw = math.atan2(b[1] - a[1], b[0] - a[0])
        tower = i % 7 == 0 or abs(da) < 0.22
        hgt = 11.0 if tower else rng.uniform(6.0, 8.0)
        c = patch[(i // 2) % len(patch)] * rng.uniform(0.85, 1.1)
        box(G, frame(mid[0], mid[1], yaw), 0, 0, np.linalg.norm(b - a) + 0.4, 5.0 if tower else 2.4, zb - 3, zb + hgt, zb + 99, c, c * 0.7, "ow_road")
        lots.take(mid[0], mid[1], yaw, 7, 4, pad=0.5)
    W = frame(tx, ty, gate_a)
    for ly in (-5.5, 5.5):  # the gate: two towers with lamps, a beam between
        box(G, W, tr, ly, 4.5, 4.5, zb - 3, zb + 13, zb + 99, patch[1], patch[1] * 0.7, "ow_road")
        box(G, W, tr, ly, 2.0, 2.0, zb + 13, zb + 14.6, zb + 99, C("ffb060"), C("ffb060"), "ow_glow")
    box(G, W, tr, 0, 2.6, 11.0, zb + 8.5, zb + 10.5, zb + 99, patch[0], patch[0] * 0.7, "ow_road")
    bx, by = W(7, 7)
    Wb = frame(bx, by, gate_a)
    box(G, Wb, 0, 0, 4, 4, zb - 2, zb + 26, zb + 99, C("6a6a6a"), C("444444"), "ow_road")
    box(G, Wb, 0, 0, 3, 3, zb + 26, zb + 29, zb + 99, C("ffb060"), C("ffb060"), "ow_glow")
    lots.take(bx, by, gate_a, 6, 6)
    houses = 0
    for lane in lanes:
        p, t = lane["p"], tang(lane["p"])
        for side in (1, -1):
            s = rng.uniform(2, 8)
            while s < (len(p) - 1) * 4.0 - 4:
                w, d = rng.uniform(8, 14), rng.uniform(7, 11)
                j = min(len(p) - 1, int((s + w / 2) / 4.0))
                back = lane["hw"] + 1.5 + d / 2
                x, y = p[j, 0] - t[j, 1] * side * back, p[j, 1] + t[j, 0] * side * back
                s += w + rng.uniform(1.5, 4)
                if math.hypot(x - tx, y - ty) < tr - 12 and lots.take(x, y, math.atan2(t[j, 1], t[j, 0]), w, d, pad=1.0):
                    hh, yw = rng.uniform(4, 8), math.atan2(t[j, 1], t[j, 0])
                    building(G, G, x, y, yw, w, d, hh, zb, rng.choice(patch) * 1.25, rng, mat="ow_lit", harm=False)
                    gable(G, frame(x, y, yw), w, d, zb + hh, rng.uniform(2.2, 3.6), rng.choice(roofs), "ow_road")
                    houses += 1
    for _ in range(120):  # back rows
        a, rr = rng.uniform(0, math.tau), rng.uniform(18, tr - 16)
        x, y = tx + rr * math.cos(a), ty + rr * math.sin(a)
        w, d = rng.uniform(7, 11), rng.uniform(6, 9)
        yaw = gate_a + (math.pi / 2 if rng.random() < 0.5 else 0.0)
        if lots.take(x, y, yaw, w, d, pad=1.5):
            hh = rng.uniform(4, 7)
            building(G, G, x, y, yaw, w, d, hh, zb, rng.choice(patch) * 1.15, rng, mat="ow_lit", harm=False)
            gable(G, frame(x, y, yaw), w, d, zb + hh, rng.uniform(2.0, 3.2), rng.choice(roofs), "ow_road")
            houses += 1
    print("town houses", houses)
    # Plots, laid out square to the town: either side and behind, clear of the road.
    crops = [C(h) for h in ("6f7f3a", "8a8a44", "5a6a34", "7a6a3c")]
    blocks = [(lx, sy * (tr + 34)) for sy in (1, -1) for lx in (-52, -8, 36)] + [(-(tr + 40), ly) for ly in (-46, 0, 46)]
    for n, (lx, ly) in enumerate(blocks):
        back = lx < -tr
        x, y = W(lx, ly)
        yaw = gate_a + (math.pi / 2 if back else 0.0)
        lots.take(x, y, yaw, 38, 28, pad=1.0)
        Wp = frame(x, y, yaw)
        for k in range(7):
            sx, sy = Wp(0, -11.4 + k * 3.8)
            z = float(samp(H, sx, sy))
            box(G, Wp, 0, -11.4 + k * 3.8, 38, 3.0, z - 3, z + 0.45, z + 99, crops[(k + n) % 4], crops[(k + n) % 4] * 1.1, "ow_veg")
    G.finish()


def build_mast(M, site, lots, H, rng):
    """L1: a radio mast on its hill, a hut, a ring of fence."""
    (x, y), a = site["c"], site["gate"]
    z = float(samp(H, x, y))
    W = frame(x, y, a)
    steel, zz, w = C("6a6f72"), z - 2, 5.0
    for k in range(7):
        top = z + 95 * (k + 1) / 7
        box(M, W, 0, 0, w, w, zz, top, z + 999, steel * (1.0 if k % 2 else 0.7), steel * 0.6, "ow_road")
        zz, w = top, w * 0.8
    for hz, arm in ((52, 9), (68, 7), (80, 5)):
        box(M, W, 0, 0, arm, 0.8, z + hz, z + hz + 0.8, z + 999, steel * 0.8, steel * 0.8, "ow_road")
        box(M, W, 0, 0, 0.8, arm, z + hz + 3, z + hz + 3.8, z + 999, steel * 0.8, steel * 0.8, "ow_road")
    box(M, W, 3.5, 0, 2.4, 3.2, z + 60, z + 63.2, z + 999, C("b8b4a8"), C("9a968a"), "ow_road")
    box(M, W, 0, 0, 2.2, 2.2, z + 95, z + 97.5, z + 999, C("ff3020"), C("ff3020"), "ow_glow")
    box(M, W, -2, 10, 8, 6, z - 2, z + 4, z + 999, C("8d8a82"), C("5d5a55"), "ow_road")
    for k in range(18):
        t = k * math.tau / 18
        if abs((t + math.pi) % math.tau - math.pi) < 0.3:
            continue
        fx, fy = W(17 * math.cos(t), 17 * math.sin(t))
        fz = float(samp(H, fx, fy))
        box(M, frame(fx, fy, a + t + math.pi / 2), 0, 0, 5.6, 0.4, fz - 1, fz + 2.6, fz + 99, steel * 0.75, steel * 0.75, "ow_road")
    lots.stamp(x, y, 20)


def build_power(M, RB, site, lots, H, rng):
    """L2: a dead power station. Two cooling towers, one broken open; a
    turbine hall the road runs up to; stacks; a yard of switchgear."""
    (x, y), a = site["c"], site["gate"]
    z = float(samp(H, x, y))
    W = frame(x, y, a)
    conc = C("a9a59b")
    M.quad([(*W(lx, ly), z + 0.2) for lx, ly in ((-100, -85), (70, -85), (70, 85), (-100, 85))], C("5f5b54"), "ow_road")
    for sgn, broken in ((1, False), (-1, True)):
        cx, cy = W(-62, 44 * sgn)
        hgt, zt, sides = 52.0, 37.0, 24
        cc_ = zt / math.sqrt((30.0 / 18.0) ** 2 - 1)
        jag = [hgt * (0.5 + 0.38 * float(vnoise(k * 3.1, 7.7, 2.6, 5))) for k in range(sides)] if broken else [hgt] * sides
        rings = []
        for i in range(13):
            ring = []
            for k in range(sides):
                zz = min(hgt * i / 12, jag[k])
                rad = 13.0 * math.sqrt(1 + ((zz - zt) / cc_) ** 2)
                t = k * math.tau / sides
                ring.append((cx + rad * math.cos(t), cy + rad * math.sin(t), z - 2 + zz * (1 + 2 / hgt)))
            rings.append(ring)
        loft(M, rings, conc * (0.8 if broken else 1.0), "ow_building")
        if broken:
            mound(RB, cx + 26, cy, z, 16, 6, rng, ASH * 0.9)
            debris(RB, cx + 20, cy, z, 28, 14, rng, ASH)
    box(M, W, -5, 0, 24, 70, z - 2, z + 18, z + 999, C("7c8288") * 0.9, C("4a4d50"), "ow_road")
    box(M, W, -5, 0, 12, 60, z + 18, z + 21, z + 999, C("6a6f72"), C("44474a"), "ow_road")
    for sgn in (1, -1):
        sx, sy = W(-8, 46 * sgn)
        rings = [[(sx + r * math.cos(k * math.tau / 10), sy + r * math.sin(k * math.tau / 10), z + hz) for k in range(10)]
                 for hz, r in ((-2, 4.2), (20, 3.6), (40, 3.1), (62, 2.8))]
        loft(M, rings, C("8a5a48") if sgn > 0 else conc * 0.9, "ow_building")
    for i in range(4):
        for j in range(3):
            box(M, W, 30 + i * 9, -62 + j * 9, 3, 3, z, z + rng.uniform(4, 7), z + 999, C("6a6f72"), C("50555a"), "ow_road")
    for lx, ly in ((48, -30), (48, 30)):
        box(M, W, lx, ly, 2.2, 2.2, z, z + 32, z + 999, C("6a6f72") * 0.8, C("50555a"), "ow_road")
        box(M, W, lx, ly, 2.0, 22, z + 27, z + 28, z + 999, C("6a6f72") * 0.8, C("50555a"), "ow_road")
    lots.stamp(x, y, 118)


def build_stones(M, site, lots, H, rng):
    """L3: a ring of standing stones in a forest clearing. A track ends here."""
    x, y = site["c"]
    stone = C("85857f")
    for k in range(11):
        t = k * math.tau / 11 + 0.1
        sx, sy = x + 24 * math.cos(t), y + 24 * math.sin(t)
        sz = float(samp(H, sx, sy))
        c = stone * rng.uniform(0.75, 1.1)
        if k in (3, 8):
            box(M, frame(sx + 3, sy + 2, t + 0.5), 0, 0, 7.5, 2.6, sz - 0.5, sz + 1.5, sz + 99, c, c * 1.1, "ow_rubble")
        else:
            box(M, frame(sx, sy, t + math.pi / 2 + rng.uniform(-0.2, 0.2)), 0, 0, rng.uniform(2.2, 3.2), rng.uniform(1.2, 1.8),
                sz - 2, sz + rng.uniform(6, 9.5), sz + 99, c, c * 1.1, "ow_rubble")
    z = float(samp(H, x, y))
    box(M, frame(x, y, 0.4), 0, 0, 5.5, 3.2, z - 1, z + 1.1, z + 99, stone * 0.9, stone, "ow_rubble")
    lots.stamp(x, y, 30)


# ------------------------------------------------------------------- growth

def cones(x, y, z, r, h, col, n, a0):
    """n-sided cones as shared-vertex triangles: vertices, faces, colours."""
    m = len(x)
    ang = a0[:, None] + np.arange(n)[None, :] * math.tau / n
    ring = np.stack([x[:, None] + r[:, None] * np.cos(ang), y[:, None] + r[:, None] * np.sin(ang), np.repeat(z[:, None], n, 1)], -1)
    apex = np.stack([x, y, z + h], -1)[:, None, :]
    V = np.concatenate([ring, apex], 1)
    shade = 0.78 + 0.3 * ((np.arange(n) * 3) % n) / n
    cv = np.concatenate([col[:, None, :] * shade[None, :, None], col[:, None, :] * 1.12], 1)
    k = np.arange(n)
    T = np.stack([k, (k + 1) % n, np.full(n, n)], 1)[None] + (np.arange(m) * (n + 1))[:, None, None]
    return V.reshape(-1, 3), T.reshape(-1, 3), cv.reshape(-1, 3)


def build_growth(F, K, Ub, H, road_d, river_d, lots, sites, park, nrng):
    N = 520000
    x, y = nrng.uniform(-HALF + 4, HALF - 4, N), nrng.uniform(-HALF + 4, HALF - 4, N)
    f, k, u = samp(F, x, y), samp(K, x, y), samp(Ub, x, y)
    clump = np.maximum(0.0, 2.6 * fbm(x, y, 140, 23) - 0.8) ** 1.5
    want = (0.27 * f * (0.6 + 0.8 * fbm(x, y, 60, 29)) + 0.1 * k * clump + 0.06 * clump) * (1 - 0.75 * u)
    fh, there, edge = fields(x, y)
    want += 0.5 * there * (edge < 5.0) * (fh > 0.45) * np.clip(1 - 3 * u, 0, 1) * np.clip(1 - 2.5 * k, 0, 1)
    want += 0.07 * u * clump + 0.3 * np.exp(-((x - park[0]) ** 2 + (y - park[1]) ** 2) / (2 * 80 ** 2))
    ok = nrng.random(N) < want
    # The river's banks wander wider than RIVER_W, so dry land is read from the
    # height, not from the distance to the river's line.
    ok &= (samp(road_d, x, y) > 4.0) & (samp(river_d, x, y) > RIVER_W / 2 + 8) & (samp(H, x, y) > WATER + 1.2)
    ok &= ~lots.occ[np.clip(((y + HALF) / 2).astype(int), 0, RN - 1), np.clip(((x + HALF) / 2).astype(int), 0, RN - 1)]
    for s in sites:
        ok &= np.hypot(x - s["c"][0], y - s["c"][1]) > {"T": TOWN_R + 14, "1": 21.0, "2": 120.0, "3": 33.0}[s["kind"]]
    x, y = x[ok], y[ok]
    dmg = np.zeros(len(x))
    for bx, by, br in BLASTS:
        dmg = np.maximum(dmg, 1.1 - np.hypot(x - bx, y - by) / br)
    burnt = dmg > 0.15
    live = ~burnt
    stub = burnt & (nrng.random(len(x)) < 0.5)
    z = samp(H, x, y) - 0.3
    m = int(live.sum())
    # The live trees are the quarry's tree models, placed by the dressing
    # bake (tools/overworld_kit/make_tile_dressing.gd).
    TREES.append(np.stack([x[live], y[live], z[live] + 0.3], 1))
    parts = []
    s = int(stub.sum())
    dead = C("3a332c")[None, :] * nrng.uniform(0.8, 1.2, s)[:, None]
    parts.append(cones(x[stub], y[stub], z[stub], nrng.uniform(0.5, 0.9, s), nrng.uniform(5, 10, s), dead, 4, nrng.uniform(0, math.tau, s)))
    V, T, Cv, base = [], [], [], 0
    for v, t, c in parts:
        V.append(v)
        T.append(t + base)
        Cv.append(c)
        base += len(v)
    print("trees", m, "stubs", s)
    grid_mesh("growth", np.concatenate(V), np.concatenate(T), np.concatenate(Cv), "ow_veg")


# ------------------------------------------------------------------- ground

def ground_colours(H, F, K, Ub, road_d, river_d, sites, park):
    def tone(a, b, f):
        return C(a)[None, None] * (1 - f)[..., None] + C(b)[None, None] * f[..., None]

    col = tone("555a3c", "77704c", fbm(GX, GY, 90, 31) * 0.6 + fbm(GX, GY, 420, 35) * 0.4)

    def mix(c, w):
        nonlocal col
        w = np.clip(w, 0, 1)[..., None]
        col = col * (1 - w) + c * w

    fh, there, edge = fields(GX, GY)
    tilled = np.array([C(h) for h in ("7d7146", "5b5338", "62693a", "8a7d52", "4f5a33", "6e6040")])[(fh * 6).astype(int) % 6]
    open_land = there * np.clip(1 - 2.5 * F, 0, 1) * np.clip(1 - 2.5 * K, 0, 1) * np.clip(1 - 3 * Ub, 0, 1)
    mix(tilled * (0.9 + 0.2 * fbm(GX, GY, 30, 37))[..., None], open_land * 0.6)
    mix(C("39432a"), open_land * (1.0 - edge / 9.0))
    mix(C("6a6850"), K * 0.6)
    mix(C("3a4428")[None, None] * (0.8 + 0.5 * fbm(GX, GY, 40, 41))[..., None], F * (0.5 + 0.9 * fbm(GX, GY, 110, 43)))
    gy, gx = np.gradient(H, CELL)
    mix(C("6e6860"), (np.hypot(gx, gy) - 0.32) / 0.3)
    mix(tone("4f4b45", "6c655a", fbm(GX, GY, 70, 33)), Ub * 1.7 - 0.25)
    reclaim = np.clip(fbm(GX, GY, 150, 23) * 2.2 - 0.75, 0, 1) * np.clip(Ub * 3, 0, 1) * 0.8
    mix(C("46512f")[None, None] * (0.8 + 0.5 * fbm(GX, GY, 40, 41))[..., None], reclaim)
    mix(C("4d5a30"), np.exp(-((GX - park[0]) ** 2 + (GY - park[1]) ** 2) / (2 * 90 ** 2)) * 1.2)
    dust = C("7a6f58")[None, None] * (1 - np.clip(Ub * 2, 0, 1))[..., None] + C("595752")[None, None] * np.clip(Ub * 2, 0, 1)[..., None]
    mix(dust, np.clip(1.0 - road_d / 26.0, 0, 1) * 0.7)
    mix(C("4a4336"), 1.0 - (river_d - RIVER_W / 2) / 28.0)
    mix(C("8f866c"), (1.0 - np.abs(river_d - RIVER_W / 2 - 5.0) / 7.0) * (fbm(GX, GY, 120, 57) * 2.4 - 0.7))
    for bx, by, br in BLASTS:
        d = np.hypot(GX - bx, GY - by)
        mix(C("2b2825"), np.exp(-(d / (br * 0.55)) ** 2) * (0.6 + 0.6 * fbm(GX, GY, 25, 51)))
        mix(C("857d6c"), np.exp(-((d - br * 0.3) / (br * 0.07)) ** 2) * (0.5 + 0.6 * fbm(GX, GY, 12, 53)))
    for s in sites:
        d = np.hypot(GX - s["c"][0], GY - s["c"][1])
        if s["kind"] == "T":
            mix(C("8f7f60"), (1.0 - (d - TOWN_R) / 14.0) * 0.9)
        elif s["kind"] == "2":
            mix(C("5f5b54"), (1.0 - (d - 105) / 30.0) * 0.8)
        elif s["kind"] == "3":
            mix(C("66703c"), 1.0 - (d - 26) / 16.0)
        else:
            mix(C("6e6860"), (1.0 - (d - 16) / 14.0) * 0.8)
    return col


def write_dressing(H, F, K, Ub, road_d, river_d, river_all, sites, park):
    """The land as raw numbers for tools/overworld_kit/make_tile_dressing.gd,
    which dresses it with the goblin quarry's ground, water and trees:
    a grid of height, paint (rock, soil, grass, dirt), wet (bed, damp), flow
    (x, y, speed) and scorch; the live trees; the river past the map's edge."""
    gy, gx = np.gradient(H, CELL)
    slope = np.hypot(gx, gy)
    bank = np.clip(1.0 - (river_d - RIVER_W / 2) / 16.0, 0, 1)
    fh, there, edge = fields(GX, GY)
    open_land = there * np.clip(1 - 2.5 * F, 0, 1) * np.clip(1 - 2.5 * K, 0, 1) * np.clip(1 - 3 * Ub, 0, 1)
    # Each old field is ploughed soil, dry dirt or grass; its edge a grass hedge.
    crop = (fh * 6).astype(int) % 3
    field = open_land * 0.8 * np.clip(edge / 6.0 - 0.3, 0, 1)
    # The city's ground: dirt, with broken slabs of concrete showing through.
    slabs = Ub * np.clip(fbm(GX, GY, 30, 97) * 2.4 - 0.9, 0, 1)
    rock = np.clip((slope - 0.4) / 0.3, 0, 1) + 0.3 * K * fbm(GX, GY, 40, 91) + 0.9 * slabs
    soil = F * (0.5 + 0.9 * fbm(GX, GY, 60, 43)) + field * (crop == 0)
    dirt = np.maximum(bank * (0.5 + fbm(GX, GY, 25, 93)), np.clip(1.0 - road_d / 8.0, 0, 1))
    dirt += 0.5 * np.clip(fbm(GX, GY, 35, 95) * 2.6 - 1.5, 0, 1) + field * (crop == 1) + np.clip(Ub * 1.6 - 0.3, 0, 1)
    grass_bias = field * (crop == 2) + 1.2 * np.exp(-((GX - park[0]) ** 2 + (GY - park[1]) ** 2) / (2 * 90 ** 2))
    scorch = np.zeros_like(H)
    for bx, by, br in BLASTS:
        d = np.hypot(GX - bx, GY - by)
        scorch = np.maximum(scorch, np.exp(-(d / (br * 0.55)) ** 2) * (0.6 + 0.6 * fbm(GX, GY, 25, 51)))
        dirt += np.exp(-(d / (br * 0.7)) ** 2) * 1.2
        rock += np.exp(-((d - br * 0.3) / (br * 0.07)) ** 2) * (0.5 + 0.6 * fbm(GX, GY, 12, 53))
    for s in sites:
        d = np.hypot(GX - s["c"][0], GY - s["c"][1])
        if s["kind"] == "T":
            dirt += np.clip(1.0 - (d - TOWN_R) / 14.0, 0, 1) * 1.5
        elif s["kind"] == "2":
            pad = np.clip(1.0 - (d - 105) / 30.0, 0, 1)
            dirt += pad * 1.2
            rock += pad * 0.6 * fbm(GX, GY, 20, 99)
        elif s["kind"] == "3":
            grass_bias += np.clip(1.0 - (d - 26) / 16.0, 0, 1)
        else:
            dirt += np.clip(1.0 - (d - 16) / 14.0, 0, 1)
    grass = np.clip(1.0 - rock - soil - dirt, 0, 1) + grass_bias
    paint = np.stack([rock, soil, grass, dirt], -1)
    paint /= np.maximum(paint.sum(-1, keepdims=True), 1e-6)
    bed = np.clip((WATER + 0.3 - H) / 0.5, 0, 1)
    damp = np.clip((WATER + 1.6 - H) / 1.4, 0, 1)
    _, k = nearest(np.stack([GX.ravel(), GY.ravel()], 1), river_all)
    t = tang(river_all)[k].reshape(GX.shape + (2,))
    speed = np.clip(1.0 - river_d / (RIVER_W / 2 + 6), 0, 1) * 0.8
    # Godot axes: x, -y. Flow in the shader is along world x, z.
    grid = np.concatenate([H[..., None], paint, bed[..., None], damp[..., None], t[..., :1], -t[..., 1:], speed[..., None],
                           np.clip(scorch, 0, 1)[..., None]], -1)
    trees = np.concatenate(TREES)
    # The river past the edge: segments with at least one end outside the
    # map, the inside end moved onto the edge so the two waters meet there.
    p = river_all
    tg = tang(p)
    out = np.hypot(p[:, 0] - np.clip(p[:, 0], -HALF, HALF), p[:, 1] - np.clip(p[:, 1], -HALF, HALF))
    segs = []
    for i in range(len(p) - 1):
        a, b = p[i].copy(), p[i + 1].copy()
        if out[i] <= 0 and out[i + 1] <= 0:
            continue
        if out[i] <= 0 or out[i + 1] <= 0:
            inner, outer = (a, b) if out[i] <= 0 else (b, a)
            lo, hi = 0.0, 1.0
            for _ in range(24):
                mid = (lo + hi) / 2
                q = inner + (outer - inner) * mid
                lo, hi = (mid, hi) if max(abs(q[0]), abs(q[1])) < HALF else (lo, mid)
            q = inner + (outer - inner) * hi
            if out[i] <= 0:
                a = q
            else:
                b = q
        row = []
        for q, j in ((a, i), (b, i + 1)):
            o = float(np.hypot(q[0] - np.clip(q[0], -HALF, HALF), q[1] - np.clip(q[1], -HALF, HALF)))
            row += [q[0], q[1], RIVER_W / 2 + 34 + 94 * float(sstep(np.array(o / 240.0))), tg[j, 0], tg[j, 1]]
        segs.append(row)
    segs = np.array(segs, float).reshape(-1, 10)
    head = np.array([GN, GN, _g[0], _g[0], CELL, WATER, len(trees), len(segs)], "<f4")
    with open(os.path.join(OUT_DIR, "dressing.bin"), "wb") as f:
        f.write(head.tobytes())
        f.write(grid.astype("<f4").tobytes())
        f.write(trees.astype("<f4").tobytes())
        f.write(segs.astype("<f4").tobytes())
    print("dressing", grid.shape, "trees", len(trees), "river segments outside", len(segs))


def build_apron(H, col, river_all, HS):
    """The land past the map's edge: the edge carried out into far hills, so
    the map never ends in a slab."""
    step, far = 80.0, 4000.0
    g = np.arange(-far, far + 1, step)
    AX, AY = np.meshgrid(g, g)
    cx, cy = np.clip(AX, -HALF, HALF), np.clip(AY, -HALF, HALF)
    out = np.hypot(AX - cx, AY - cy)
    hills = np.maximum(2.0, (fbm(AX, AY, 1500, 9) - 0.34) * 240 + (fbm(AX, AY, 420, 3) - 0.5) * 46)
    t = sstep(out / 600.0)
    h = samp(H, cx, cy) * (1 - t) + hills * t
    rd = nearest(np.stack([AX.ravel(), AY.ravel()], 1), river_all[::3])[0].reshape(AX.shape)
    s = sstep(out / 240.0)
    k = sstep((rd - (22 + 48 * s)) / (45 + 95 * s))
    h = (WATER - 3.5) * (1 - k) + h * k
    # The highway carries on out of the map on a low causeway.
    hd = nearest(np.stack([AX.ravel(), AY.ravel()], 1), HS[::4])[0].reshape(AX.shape)
    kk = sstep((hd - 60.0) / 260.0)
    h = (samp(H, cx, cy) - 0.6) * (1 - kk) + h * kk
    h = np.where(out <= 0, samp(H, cx, cy) - 1.5, h)
    j = np.clip(np.round((cx + HALF) / CELL).astype(int), 0, GN - 1)
    i = np.clip(np.round((cy + HALF) / CELL).astype(int), 0, GN - 1)
    far_tone = C("626242")[None, None] * (0.8 + 0.4 * fbm(AX, AY, 600, 13))[..., None]
    tc = sstep(out / 160.0)[..., None]
    c = col[i, j] * (1 - tc) + far_tone * tc
    n = len(g)
    idx = np.arange(n * n).reshape(n, n)
    faces = np.stack([idx[:-1, :-1], idx[:-1, 1:], idx[1:, 1:], idx[1:, :-1]], -1).reshape(-1, 4)
    mx, my = (AX[:-1, :-1] + AX[1:, 1:]) / 2, (AY[:-1, :-1] + AY[1:, 1:]) / 2
    keep = (np.maximum(np.abs(mx), np.abs(my)) > HALF - step).ravel()
    grid_mesh("apron", np.stack([AX, AY, h], -1).reshape(-1, 3), faces[keep], c.reshape(-1, 3), "ow_ground")


# --------------------------------------------------------------- road setup

def grown_roads(Ub, river_d, cc, park, Q, a1, a2, highways, HS, sites, site_at, town):
    """The old road growth, kept for a build with no world plan: warped city
    grids, a viaduct highway with slip ramps, country roads tile to tile."""
    roads, bridges = city_roads(Ub, river_d, cc, park, Q, a1, a2)
    if len(bridges) > 2:
        b = sorted(bridges, key=lambda q: -q[1])[1]
        CUTS.append((b[0], b[1], 16.0))
    AVE = np.vstack([r["p"] for r in roads if r["kind"] == "ave"])
    STR = np.vstack([r["p"] for r in roads])
    for hp in highways:
        roads.append({"p": hp, "hw": 9.0, "sw": 2.0, "kind": "hwy", "fam": 6})
    # Ramps: where an avenue passes under the viaduct, four slips come down to it.
    ramps = 0
    for hp in highways:
        ub = samp(Ub, hp[:, 0], hp[:, 1])
        tt = tang(hp)
        hn = np.stack([-tt[:, 1], tt[:, 0]], 1)
        last = -999
        for c in range(60, len(hp) - 60):
            if ub[c] < 0.6 or c - last < 110 or nearest(hp[c:c + 1], AVE)[0][0] > 4.0:
                continue
            if (samp(river_d, hp[c - 50:c + 50, 0], hp[c - 50:c + 50, 1]) < RIVER_W / 2 + 30).any():
                continue
            last = c
            for along_ in (1, -1):
                for side in (1, -1):
                    kk = np.arange(1, 58)
                    t = sstep((kk - 8) / 46.0)  # 0 on the avenue, 1 where it meets the deck
                    off = 11.0 + 17.0 * np.sin(np.clip((kk - 1) / 56.0, 0, 1) * math.pi) ** 0.7 * (1 - t) + 15.0 * (1 - t)
                    q = hp[c + along_ * kk] + hn[c + along_ * kk] * (side * off)[:, None]
                    roads.append({"p": q, "hw": 3.4, "sw": 0.0, "kind": "ramp", "fam": 7, "rup": 11.0 * t})
                    ramps += 1
    print("ramps", ramps)

    # Country roads: tile to tile, to every site beside them, and a loose end
    # joins the city or the highway next to it.
    G = Graph("r")
    tees = []
    for node in G.tiles():
        _, c, r = node
        for dc, dr in DIRS:
            s = site_at.get((c + dc, r + dr))
            if s is not None:
                x = edge_point(c, r, dc, dr, "r")
                u = (x - s["c"]) / np.linalg.norm(x - s["c"])
                s["gate"], s["road"] = math.atan2(u[1], u[0]), True
                G.pos[("s", c, r, dc, dr)] = s["c"] + u * SITE_REACH[s["kind"]]
                G.link(node, ("s", c, r, dc, dr), x)
    for node in G.tiles():
        _, c, r = node
        if G.deg(node) >= 2:
            continue
        for want in ("C", "h"):
            hit = next(((dc, dr) for dc, dr in DIRS if (ground(c + dc, r + dr) == "C" if want == "C" else has(c + dc, r + dr, "h"))), None)
            if hit is None:
                continue
            x = edge_point(c, r, hit[0], hit[1], "r")
            if want == "C":
                d, k = nearest(x, AVE)
                end, half = (AVE[k[0]], 7.0) if d[0] < 320 else (STR[nearest(x, STR)[1][0]], 4.5)
            else:
                end, half = HS[nearest(x, HS)[1][0]], 11.0
            u = (x - end) / max(np.linalg.norm(x - end), 1e-6)
            end = end + u * half
            tees.append((end, end + u * 70.0))
            G.pos[("d", c, r)] = end
            G.link(node, ("d", c, r), x)
            break
    rural = []
    for i, pts in enumerate(G.walk()):
        tee = [False, False]
        pts = thin(pts)
        for end, lead in tees:  # the last stretch runs straight at the road it joins
            if np.linalg.norm(pts[-1] - end) < 0.01:
                tee[1] = True
                pts = [q for q in pts[:-1] if np.linalg.norm(q - end) > 130] + [lead, end]
            elif np.linalg.norm(pts[0] - end) < 0.01:
                tee[0] = True
                pts = [end, lead] + [q for q in pts[1:] if np.linalg.norm(q - end) > 130]
        p = spline(meander(pts, 35.0, 17 + i), 4.0)
        rural.append(p)
        roads.append({"p": p, "hw": 3.5, "sw": 0.0, "kind": "rural", "fam": 4, "tee": tee})
    print("tees", len(tees), [r["tee"] for r in roads if "tee" in r])
    lanes = town_lanes(town) if town else []
    roads.extend(lanes)
    print("roads", len(roads), "rural", len(rural), "bridges", len(bridges))

    # A road nothing joins to the network is dropped.
    live = [r["p"][np.array([not gone(x, y, r["kind"] == "hwy") for x, y in r["p"]])][::2] for r in roads]
    par = list(range(len(roads)))

    def find(a):
        while par[a] != a:
            par[a] = par[par[a]]
            a = par[a]
        return a

    for a in range(len(roads)):
        for b in range(a + 1, len(roads)):
            A, B = live[a], live[b]
            reach = roads[a]["hw"] + roads[b]["hw"] + 5.0
            if not len(A) or not len(B) or (A.min(0) > B.max(0) + reach).any() or (B.min(0) > A.max(0) + reach).any():
                continue
            if np.sqrt(((A[:, None, :] - B[None, :, :]) ** 2).sum(-1)).min() < reach:
                par[find(a)] = find(b)
    root = find(next(i for i, r in enumerate(roads) if r["kind"] == "hwy"))
    count = len(roads)
    roads[:] = [r for i, r in enumerate(roads) if find(i) == root]
    print("orphan roads dropped", count - len(roads))
    return roads, bridges, rural, lanes


def finish_roads(roads, H, Ub, river_d, planned):
    # Heights: every road rides the smoothed land, lifts over the river, and
    # the highway rides a viaduct through the city.
    TS = blur(H, 4.0)
    for rid, r in enumerate(roads):
        p = r["p"]
        zc = samp(TS, p[:, 0], p[:, 1])
        up = np.where(samp(river_d, p[:, 0], p[:, 1]) < RIVER_W / 2 + 22, np.maximum(0, WATER + 5.5 - zc), 0.0)
        up = smooth(smooth(up, 9), 9)
        if r["kind"] == "hwy" and not planned:
            up = up + smooth(smooth(11.0 * np.clip((samp(Ub, p[:, 0], p[:, 1]) - 0.08) / 0.1, 0, 1), 41), 41)
        if "rup" in r:
            up = r["rup"]
        r["up"], r["z"], r["dz"] = up, zc + up, 0.3 + 0.06 * r["fam"] + 0.012 * (rid % 4)


def flatten_and_dig(roads, H, river_d):
    """Returns the land and road_d, the distance to the nearest road edge."""
    # The land gives way to the roads; then the blasts dig into both.
    road_d = np.full((GN, GN), 200.0)
    conf_d, conf_z = np.full((GN, GN), 1000.0), np.zeros((GN, GN))
    for r in roads:
        p, w = r["p"], np.full(len(r["p"]), r["hw"] + r["sw"])
        stamp_dist(road_d, p, 44.0, w)
        m = (r["up"] < 4.0) & (samp(river_d, p[:, 0], p[:, 1]) > RIVER_W / 2 + 6)
        stamp_dist(conf_d, p[m], 44.0, w[m], conf_z, (r["z"] + r["dz"] - 0.25)[m])
    road_d = np.maximum(road_d, 0.0)
    w = sstep(1.0 - (conf_d - 3.0) / 16.0)
    H = H * (1 - w) + conf_z * w

    H = H + dig(GX, GY)
    for r in roads:
        r["z"] = r["z"] + dig(r["p"][:, 0], r["p"][:, 1]) * np.clip(1.0 - r["up"] / 4.0, 0, 1)

    for r in roads:
        p = r["p"]
        r["hwv"] = np.full(len(p), r["hw"])
        for e, on in enumerate(r.get("tee", ())):  # a bellmouth where a country road joins another
            if on:
                for k in range(min(10, len(p))):
                    r["hwv"][k if e == 0 else -1 - k] += 10.0 * (1 - k / 10) ** 2
        on_land = (r["up"] < 4.0) & (samp(river_d, p[:, 0], p[:, 1]) > RIVER_W / 2 + 6)
        r["paint"] = on_land & ~np.array([gone(x, y) for x, y in p]) & (r["kind"] not in ("hwy", "ramp"))
    return H, road_d


# --------------------------------------------------------------------- main

def main():
    for ob in list(bpy.data.objects):
        bpy.data.objects.remove(ob)
    os.makedirs(OUT_DIR, exist_ok=True)
    rng = random.Random(1999)
    nrng = np.random.default_rng(1999)
    sites = find_sites()
    site_at = {s["tile"]: s for s in sites}

    # The city's outline wanders off its tiles' square: noise pushes the edge
    # in and out by a couple of blocks, and leaves the middle alone.
    Ub = tile_field(lambda t: t[0] == "C", 120)
    Ub = np.clip(Ub + 4 * Ub * (1 - Ub) * ((fbm(GX, GY, 480, 77) - 0.5) * 1.3 + (fbm(GX, GY, 150, 78) - 0.5) * 0.5), 0, 1)
    K =tile_field(lambda t: t[0] == "^" or t == "L1", 130)
    F = tile_field(lambda t: t[0] == "f" or t == "L3", 90)
    F = sstep((F + (fbm(GX, GY, 130, 81) - 0.5) * 0.55 - 0.38) / 0.16)  # a wood has an edge

    # The river and the highway: one curve each, through the tile edges.
    G = Graph("v")
    G.run_off(2700.0)
    river_all = spline(meander(thin(max(G.walk(), key=len)), 70.0, 11), 6.0)
    river = river_all[(np.abs(river_all[:, 0]) <= HALF + 12) & (np.abs(river_all[:, 1]) <= HALF + 12)]
    river_d = np.full((GN, GN), 300.0)
    stamp_dist(river_d, river, 260.0)
    planned = os.path.exists(os.path.join(PLAN_DIR, "build.json"))
    if not planned:
        G = Graph("h")
        G.run_off(2600.0)
        # A highway sweeps across open country and runs straight through the city.
        highways = [spline(meander(thin(pts, 240.0), 50.0, 23 + i, lambda m: 1.0 - float(np.clip(samp(Ub, m[0], m[1]) * 2.5, 0, 1))), 4.0)
                    for i, pts in enumerate(G.walk())]
        HS = np.vstack(highways)

    ctiles = np.array([centre(c, r) for r in range(NT) for c in range(NT) if ground(c, r) == "C"])
    cc = ctiles.mean(0)
    downtown = cc + np.array((-150.0, 20.0))
    park = cc + np.array((-340.0, -360.0))
    Q, a1, a2 = cc + np.array((-260.0, 140.0)), math.radians(7), math.radians(41)
    d2 = (math.cos(a2), math.sin(a2))

    def urb(x, y):
        return float(samp(Ub, x, y)) > 0.5

    def grid_yaw(x, y):
        if planned:  # the plan's street grid, so back lots square up to it
            return float(plan_at("street_th", x, y))
        return a2 if d2[0] * (y - Q[1]) - d2[1] * (x - Q[0]) > 0 else a1

    H = land(Ub, K, river_d, sites, park)

    town = next((s for s in sites if s["kind"] == "T"), None)
    if planned:
        roads, HS, craters, caps = plan_roads(sites, river_d)
        highways = [max((r["p"] for r in roads if r["fam"] == 0), key=len)]
        bridges, rural = [], []
        lanes = town_lanes(town) if town else []
        roads.extend(lanes)
    else:
        roads, bridges, rural, lanes = grown_roads(Ub, river_d, cc, park, Q, a1, a2, highways, HS, sites, site_at, town)
    finish_roads(roads, H, Ub, river_d, planned)
    if planned:
        BLASTS.extend(craters)
        # The fault: an open chasm where the plan says the ground split.
        H = H - 16.0 * np.clip(blur(plan_at("chasm", GX, GY).astype(float), 1.5) * 1.6, 0, 1)
    else:
        for bx, by, br in ((-230, 80, 200), (330, -330, 120), (-400, -40, 100), (-120, 420, 110), (-420, 330, 90), (430, 120, 100)):
            x, y = cc[0] + bx, cc[1] + by
            for _ in range(20):  # keep the pits off the river
                if float(samp(river_d, x, y)) > br * 0.3 + RIVER_W / 2 + 25:
                    break
                x += 20 if float(samp(river_d, x + 20, y)) > float(samp(river_d, x - 20, y)) else -20
            BLASTS.append((x, y, br))
    H, road_d = flatten_and_dig(roads, H, river_d)
    global ROAD_D
    ROAD_D = road_d
    os.makedirs(OUT_DIR, exist_ok=True)
    global PAVED, PAVED2, BROKEN
    PAVED, PAVED2, BROKEN = paint_roads(roads)

    lots = Lots()
    for rid, r in enumerate(roads):
        hwy = r["kind"] == "hwy"
        for i, (x, y) in enumerate(r["p"]):
            lots.stamp(x, y, r["hw"] + r["sw"] + (3.0 if hwy else -0.5))
            if not (hwy and r["up"][i] > 4.0):
                stamp_id(rid, x, y, r["hw"] + 1.0)
    for cap in (caps if planned else []):  # keep the ground a cap is built on clear of buildings
        if cap["kind"] in ("barricade", "severance"):
            lots.stamp(cap["p"][0], cap["p"][1], 24.0)
    build_roads(roads, H, rng)

    S = Mesh("sites")
    SR = Mesh("site_rubble")
    for s in sites:
        if s["kind"] == "T":
            build_town(s, lanes, lots, H, rng)
        elif s["kind"] == "1":
            build_mast(S, s, lots, H, rng)
        elif s["kind"] == "2":
            build_power(S, SR, s, lots, H, rng)
        else:
            build_stones(S, s, lots, H, rng)
    if planned:  # the dead ends' caps go in with the site rubble
        build_caps(SR, caps, roads, H, rng)
    S.finish()
    SR.finish()
    build_city(roads, urb, grid_yaw, downtown, river, H, river_d, sites, lots, cc, rng)
    build_growth(F, K, Ub, H, road_d, river_d, lots, sites, park, nrng)
    col = ground_colours(H, F, K, Ub, road_d, river_d, sites, park)
    if planned:  # where the river broke its banks: silt and standing wet
        wet = np.clip(blur(plan_at("flood", GX, GY).astype(float), 2.0) * 1.3, 0, 1)[..., None]
        mud = C("4a4436")[None, None] * (0.75 + 0.4 * fbm(GX, GY, 25, 61))[..., None]
        col = col * (1 - 0.8 * wet) + mud * 0.8 * wet
    build_apron(H, col, river_all, HS)
    write_dressing(H, F, K, Ub, road_d, river_d, river_all, sites, park)

    # Where to look: name, Godot x y z, camera distance, pitch (0 = top-down).
    def view(name, x, y, dist, pitch):
        return [name, round(float(x), 1), round(float(samp(H, x, y)), 1), round(float(-y), 1), dist, pitch]

    hwp = highways[0]
    by_kind = {s["kind"]: s["c"] for s in sites}
    views = [["overview", 0.0, 0.0, 100.0, 3100.0, 42.0], ["top", 0.0, 0.0, 0.0, 3400.0, 0.0],
             ["city_overview", float(cc[0]), 0.0, float(-cc[1]) + 60, 1350.0, 42.0], ["city_top", float(cc[0]), 0.0, float(-cc[1]), 1500.0, 0.0],
             view("downtown_80m", downtown[0], downtown[1], 80.0, 60.0), view("downtown_160m", downtown[0], downtown[1], 160.0, 60.0),
             view("diagonal_160m", Q[0] + d2[0] * 150, Q[1] + d2[1] * 150, 160.0, 60.0),
             view("crater_160m", BLASTS[0][0], BLASTS[0][1] - 40, 160.0, 60.0),
             view("city_edge_160m", cc[0] + 520, cc[1] - 480, 160.0, 60.0)]
    if bridges:
        b = min(bridges, key=lambda q: abs(q[1] - cc[1]))
        views.append(view("bridge_160m", b[0], b[1], 160.0, 60.0))
    for name, x in (("highway_city_160m", cc[0] - 330), ("highway_wild_160m", cc[0] - 1300)):
        q = hwp[np.abs(hwp[:, 0] - x).argmin()]
        views.append(view(name, q[0], q[1], 160.0, 60.0))
    if rural:
        long = max(rural, key=len)
        views.append(view("rural_120m", *long[len(long) // 3], 120.0, 60.0))
        views.append(view("junction_120m", *long[-1], 120.0, 60.0))
        views.append(view("highway_join_120m", *min(rural, key=lambda p: nearest(p[-1], HS)[0][0])[-1], 120.0, 60.0))
    for s_ in sites:
        if s_["kind"] == "2":  # look at the hall and the yard, not down a cooling tower
            by_kind["2"] = s_["c"] + np.array((math.cos(s_["gate"]), math.sin(s_["gate"]))) * 18
        if s_["kind"] == "T":  # the gate in frame
            by_kind["G"] = s_["c"] + np.array((math.cos(s_["gate"]), math.sin(s_["gate"]))) * 40
    for kind, name, dist in (("G", "town_120m", 120.0), ("T", "town_60m", 60.0), ("1", "mast_160m", 160.0), ("2", "power_160m", 160.0), ("3", "stones_80m", 80.0)):
        if kind in by_kind:
            views.append(view(name, by_kind[kind][0], by_kind[kind][1], dist, 60.0))
    lamps = []
    if town:
        lamps.append([float(town["c"][0]), float(samp(H, *town["c"])) + 14, float(-town["c"][1]), 1.0, 0.66, 0.32, 5.0, 100.0])
    json.dump({"views": views, "lamps": lamps}, open(os.path.join(OUT_DIR, "views.json"), "w"), indent=1)

    out = os.path.join(OUT_DIR, "tile_world.glb")
    bpy.ops.export_scene.gltf(filepath=os.path.abspath(out), export_format="GLB", export_yup=True,
                              export_vertex_color="MATERIAL", export_all_vertex_colors=False,
                              export_active_vertex_color_when_no_material=True, export_texcoords=True,
                              export_normals=True, export_apply=True)
    print("wrote", out)


if __name__ == "__main__":
    main()
