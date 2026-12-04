"""The ruined-city overworld, authored as curves and rules (no lot grid).

Order of work, each step reading what the one before left:
  1. land: hills, a river valley, the bleed's upheaval
  2. drawn curves: river, arterials, an elevated highway
  3. streets grown off the arterials until they meet another road
  4. buildings fronting whatever road they stand on, sized by district
  5. destruction: blast sites break buildings, roads and the highway
  6. growth, a walled settlement, the bleed's spires

Run: blender -b --factory-startup --python tools/overworld_kit/build_ruin_city.py
Then import and tools/kits/make_pieces.gd (docs/systems/overworld_kit.md).
"""
import math
import os
import random
import sys

import bpy
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from build_proof import COL, lin, material  # noqa: E402

OUT_DIR = os.path.join("assets", "level", "overworld_kit", "ruin_city")
HALF = 600.0
CELL = 6.0
GN = int(2 * HALF / CELL) + 1
_g = np.linspace(-HALF, HALF, GN)
GX, GY = np.meshgrid(_g, _g)  # [row = y, column = x]
NOUV = (-10.0, 0.0)

RIVER = [(-640, -120), (-420, -200), (-250, -110), (-60, -230), (120, -200), (260, -320), (430, -280), (640, -400)]
RIVER_W = 40.0
WATER = -7.0
# x, y, radius of ruin.
BLASTS = [(70, -30, 120), (-170, 110, 85), (300, -240, 80), (-380, -300, 60), (150, 330, 60)]
BLEED = (430.0, 330.0, 150.0)
TOWN = (-430.0, -50.0, 62.0)
# name, half-width, sidewalk, control points.
ARTERIALS = [
    ("grand", 7.0, 3.0, [(-600, 60), (-380, 90), (-180, 20), (0, 40), (190, 110), (380, 90), (600, 160)]),
    ("cross", 7.0, 3.0, [(-90, 600), (-40, 380), (40, 200), (0, 40), (-50, -120), (-30, -330), (60, -600)]),
    ("crescent", 6.0, 2.5, [(-270, -60), (-240, 170), (-80, 300), (120, 290), (290, 170), (330, -20), (250, -150)]),
    ("diagonal", 6.0, 2.5, [(-600, 480), (-420, 330), (-240, 170), (-110, 90), (0, 40)]),
    ("torn", 6.0, 2.5, [(120, 290), (260, 330), (400, 340)]),
]
HIGHWAY = [(-600, -480), (-380, -400), (-200, -250), (-140, -60), (-200, 140), (-150, 330), (20, 450), (260, 470), (600, 560)]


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


def cone(M, x, y, z, r, h, col, mat, rng, n=6):
    a0 = rng.uniform(0, math.tau)
    ring = [(x + r * math.cos(a0 + k * math.tau / n), y + r * math.sin(a0 + k * math.tau / n), z) for k in range(n)]
    apex = (x + rng.uniform(-0.2, 0.2) * r, y + rng.uniform(-0.2, 0.2) * r, z + h)
    for k in range(n):
        M.quad([ring[k], ring[(k + 1) % n], apex], col * (0.8 + 0.3 * ((k * 5) % n) / n), mat)


def mound(M, x, y, z, r, h, rng, col):
    n = 8
    a0 = rng.uniform(0, math.tau)
    base, mid = [], []
    for k in range(n):
        a = a0 + k * math.tau / n
        rb, rm = r * rng.uniform(0.75, 1.3), r * rng.uniform(0.3, 0.6)
        base.append((x + rb * math.cos(a), y + rb * math.sin(a), z - 1.5))
        mid.append((x + rm * math.cos(a), y + rm * math.sin(a), z + h * rng.uniform(0.45, 0.8)))
    apex = (x + rng.uniform(-0.2, 0.2) * r, y + rng.uniform(-0.2, 0.2) * r, z + h)
    for k in range(n):
        j = (k + 1) % n
        M.quad([base[k], base[j], mid[j], mid[k]], col * rng.uniform(0.75, 1.1), "ow_rubble")
        M.quad([mid[k], mid[j], apex], col * rng.uniform(0.85, 1.2), "ow_rubble")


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


# --------------------------------------------------------------------- land

def land():
    h = (fbm(GX, GY, 420, 1) - 0.5) * 46 + (fbm(GX, GY, 130, 2) - 0.5) * 12
    h += 16 * np.exp(-((GX + 380) ** 2 + (GY - 330) ** 2) / (2 * 220 ** 2))
    # The bleed: a pit, a thrown-up ring, ridges radiating from it.
    bx, by, br = BLEED
    r = np.hypot(GX - bx, GY - by)
    th = np.arctan2(GY - by, GX - bx)
    h += 12 * np.exp(-((r - 95) / 30) ** 2) - 26 * np.exp(-(r / 48) ** 2)
    h += 7 * np.sin(th * 9 + vnoise(GX, GY, 60, 4) * 5) * np.exp(-((r - 80) / 55) ** 2)
    # The town's ground is level.
    tx, ty, tr = TOWN
    w = np.clip(1.0 - (np.hypot(GX - tx, GY - ty) - tr) / 40.0, 0, 1)
    h = h * (1 - w) + float(samp(h, tx, ty)) * w
    h = np.maximum(h, WATER + 2.0 + (fbm(GX, GY, 80, 6) - 0.5) * 1.5)
    river = spline(RIVER, 6.0)
    rd = nearest(np.stack([GX.ravel(), GY.ravel()], 1), river)[0].reshape(GX.shape)
    width = RIVER_W / 2 * (0.8 + 0.5 * vnoise(GX, GY, 150, 8))
    k = np.clip((rd - width) / 45.0, 0, 1)
    k = k * k * (3 - 2 * k)
    h = (WATER - 3.5) * (1 - k) + h * k
    return h, river, rd


# -------------------------------------------------------------------- roads

def blocked(x, y, rd_at):
    if abs(x) > 590 or abs(y) > 590:
        return True
    if math.hypot(x - BLEED[0], y - BLEED[1]) < 58:
        return True
    if math.hypot(x - TOWN[0], y - TOWN[1]) < TOWN[2] + 18:
        return True
    return rd_at(x, y) < RIVER_W / 2 + 16


def grow_streets(roads, rng, rd_at):
    """Streets leave a road roughly square to it, wander with the land's
    noise, and stop when they meet another road, the river or the map edge."""
    def walk(start, ang, maxlen):
        S = np.vstack([r["p"] for r in roads])
        pts = [tuple(start)]
        x, y = start
        for n in range(int(maxlen / 8)):
            ang += (float(vnoise(x, y, 140, 5)) - 0.5) * 0.2 + rng.uniform(-0.03, 0.03)
            x, y = x + math.cos(ang) * 8, y + math.sin(ang) * 8
            if blocked(x, y, rd_at):
                break
            pts.append((x, y))
            if n >= 3:
                d, k = nearest((x, y), S)
                if d[0] < 17:
                    pts.append(tuple(S[k[0]]))
                    break
        return spline(pts, 4.0) if len(pts) >= 6 else None

    for gen, parent in enumerate(("art", "street")):
        for r in [r for r in roads if r["kind"] == parent]:
            p, t = r["p"], tang(r["p"])
            side = rng.choice((-1, 1))
            i = rng.randint(5, 14)
            while i < len(p) - 4:
                x, y = p[i]
                want = min(1.0, max(0.25, 1.3 - math.hypot(x, y) / 480)) * (1.0 if gen == 0 else 0.45)
                if rng.random() < want and not blocked(x, y, rd_at):
                    for sd in ((side,) if rng.random() < 0.5 else (1, -1)):
                        ang = math.atan2(t[i, 0] * sd, -t[i, 1] * sd) + rng.uniform(-0.35, 0.35)
                        st = walk(p[i], ang, rng.uniform(140, 420) if gen == 0 else rng.uniform(80, 220))
                        if st is not None:
                            roads.append({"p": st, "hw": 4.0, "sw": 2.0, "kind": "street"})
                    side = -side
                i += rng.randint(19, 32)


def build_roads(roads, TS, river_d, skip_at, rng):
    M = Mesh("roads")
    S = np.vstack([r["p"] for r in roads])
    SW = np.concatenate([np.full(len(r["p"]), r["hw"]) for r in roads])
    SID = np.concatenate([np.full(len(r["p"]), i) for i, r in enumerate(roads)])
    asphalt, walk, dash = C("3a3b40"), C("8a857a"), C("c9c1a4")
    for rid, r in enumerate(roads):
        p, hw, sw = r["p"], r["hw"], r["sw"]
        n = np.stack([-tang(p)[:, 1], tang(p)[:, 0]], 1)
        zc = samp(TS, p[:, 0], p[:, 1])
        lift = np.where(samp(river_d, p[:, 0], p[:, 1]) < RIVER_W / 2 + 22, np.maximum(0, WATER + 5.5 - zc), 0.0)
        lift = smooth(smooth(lift, 9), 9)
        r["z"] = zc + lift
        skip = np.array([skip_at(x, y) for x, y in p])
        other = S[SID != rid]
        other_w = SW[SID != rid]
        dz = 0.3 + 0.006 * (rid % 9)

        def strip(o_l, o_r, col, up, cut_other):
            L, R = p + n * o_l, p + n * o_r
            zl = samp(TS, L[:, 0], L[:, 1]) + lift + up
            zr = samp(TS, R[:, 0], R[:, 1]) + lift + up
            dead = skip.copy()
            if cut_other:
                d, k = nearest((L + R) / 2, other)
                dead |= d < other_w[k] + 1.0
            for i in range(len(p) - 1):
                if dead[i] or dead[i + 1]:
                    continue
                tone = 0.82 + 0.3 * float(vnoise(p[i, 0], p[i, 1], 22, 3))
                M.quad([(R[i, 0], R[i, 1], zr[i]), (R[i + 1, 0], R[i + 1, 1], zr[i + 1]),
                        (L[i + 1, 0], L[i + 1, 1], zl[i + 1]), (L[i, 0], L[i, 1], zl[i])], col * tone, "ow_road")
            return L, R, zl, zr

        L, R, zl, zr = strip(hw, -hw, asphalt, dz, False)
        strip(hw + sw, hw, walk, dz + 0.12, True)
        strip(-hw, -hw - sw, walk, dz + 0.12, True)
        if r["kind"] == "art":
            for i in range(0, len(p) - 1, 3):
                if not (skip[i] or skip[i + 1]):
                    a, b = p[i], p[i + 1]
                    w = n[i] * 0.3
                    M.quad([(a[0] - w[0], a[1] - w[1], r["z"][i] + dz + 0.05), (b[0] - w[0], b[1] - w[1], r["z"][i + 1] + dz + 0.05),
                            (b[0] + w[0], b[1] + w[1], r["z"][i + 1] + dz + 0.05), (a[0] + w[0], a[1] + w[1], r["z"][i] + dz + 0.05)],
                           dash, "ow_road")
        # Bridge decks: sides and piers where the road has left the ground.
        for i in range(len(p) - 1):
            if lift[i] > 1.0 and not (skip[i] or skip[i + 1]):
                for E, ze, flip in ((L + n * sw, zl, False), (R - n * sw, zr, True)):
                    q = [(E[i, 0], E[i, 1], ze[i] - 1.6), (E[i + 1, 0], E[i + 1, 1], ze[i + 1] - 1.6),
                         (E[i + 1, 0], E[i + 1, 1], ze[i + 1] + 0.9), (E[i, 0], E[i, 1], ze[i] + 0.9)]
                    M.quad(q if flip else q[::-1], walk * 0.8, "ow_road")
                if i % 7 == 3 and lift[i] > 2.5:
                    box(M, lambda a, b, c=p[i]: (c[0] + a, c[1] + b), 0, 0, 3, 3, WATER - 4, r["z"][i], 0, walk * 0.7, walk * 0.7, "ow_road")
    M.finish()
    return S, SW


def build_highway(TS, H, rng):
    """An elevated deck on piers, cut where the blast took it."""
    M = Mesh("highway")
    p = spline(HIGHWAY, 4.0)
    n = np.stack([-tang(p)[:, 1], tang(p)[:, 0]], 1)
    deck = smooth(smooth(samp(TS, p[:, 0], p[:, 1]), 41), 41) + 11.0
    hw = 11.0
    bx, by, br = BLASTS[1]
    gap = np.hypot(p[:, 0] - bx, p[:, 1] - by) < br * 0.6
    # The cut ends hang down.
    droop = np.clip(1.0 - (np.hypot(p[:, 0] - bx, p[:, 1] - by) - br * 0.6) / 30.0, 0, 1) ** 2 * 7.0
    z = deck - droop
    slab, edge, line = C("5d5e61"), C("8d8a82"), C("c9c1a4")
    L, R = p + n * hw, p - n * hw
    for i in range(len(p) - 1):
        if gap[i] or gap[i + 1]:
            continue
        tone = 0.85 + 0.25 * float(vnoise(p[i, 0], p[i, 1], 30, 2))
        M.quad([(R[i, 0], R[i, 1], z[i]), (R[i + 1, 0], R[i + 1, 1], z[i + 1]), (L[i + 1, 0], L[i + 1, 1], z[i + 1]), (L[i, 0], L[i, 1], z[i])],
               slab * tone, "ow_road")
        for E, flip in ((L, False), (R, True)):
            q = [(E[i, 0], E[i, 1], z[i] - 1.8), (E[i + 1, 0], E[i + 1, 1], z[i + 1] - 1.8), (E[i + 1, 0], E[i + 1, 1], z[i + 1] + 1.0), (E[i, 0], E[i, 1], z[i] + 1.0)]
            M.quad(q if flip else q[::-1], edge, "ow_road")
            q = [(a, b, c) for a, b, c in q]
            M.quad(q[::-1] if flip else q, edge * 0.7, "ow_road")
        if i % 4 < 2:
            w = n[i] * 0.3
            M.quad([(p[i, 0] - w[0], p[i, 1] - w[1], z[i] + 0.06), (p[i + 1, 0] - w[0], p[i + 1, 1] - w[1], z[i + 1] + 0.06),
                    (p[i + 1, 0] + w[0], p[i + 1, 1] + w[1], z[i + 1] + 0.06), (p[i, 0] + w[0], p[i, 1] + w[1], z[i] + 0.06)], line, "ow_road")
        if i % 9 == 4 and droop[i] < 2.0:
            g = float(samp(H, p[i, 0], p[i, 1]))
            ca, sa = n[i, 0], n[i, 1]
            box(M, lambda a, b, c=p[i], ca=ca, sa=sa: (c[0] + a * ca - b * sa, c[1] + a * sa + b * ca), 0, 0, 14, 3, g - 3, z[i] - 1.8, g,
                edge * 0.8, edge * 0.8, "ow_road")
    M.finish()
    return p, hw


def gone(x, y):
    if abs(x) > 598 or abs(y) > 598 or math.hypot(x - BLEED[0], y - BLEED[1]) < 52:
        return True
    return any(math.hypot(x - bx, y - by) < br * 0.3 * 0.8 for bx, by, br in BLASTS)


def debris(RB, x, y, z, reach, n, rng, col):
    for _ in range(n):
        a, rr, yaw = rng.uniform(0, math.tau), reach * rng.uniform(0.3, 1.0), rng.uniform(0, math.tau)
        px, py = x + rr * math.cos(a), y + rr * math.sin(a)
        ca, sa = math.cos(yaw), math.sin(yaw)
        W = lambda lx, ly, px=px, py=py, ca=ca, sa=sa: (px + lx * ca - ly * sa, py + lx * sa + ly * ca)  # noqa: E731
        c = col * rng.uniform(0.7, 1.15)
        box(RB, W, 0, 0, rng.uniform(1.5, 5.0), rng.uniform(1.0, 3.5), z - 1.5, z + rng.uniform(0.3, 1.6), z + 99, c, c * 1.1, "ow_rubble")


# ---------------------------------------------------------------- buildings

class Lots:
    """Who stands where: a 2 m raster, so no two footprints overlap."""

    def __init__(self):
        self.n = int(2 * HALF / 2)
        self.occ = np.zeros((self.n, self.n), bool)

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

    def at(self, x, y):
        i, j = int((y + HALF) / 2), int((x + HALF) / 2)
        return not (0 <= i < self.n and 0 <= j < self.n) or self.occ[i, j]


def damage_at(x, y, rng):
    best, toward = 0.0, (1.0, 0.0)
    for bx, by, br in BLASTS + [(BLEED[0], BLEED[1], BLEED[2] * 1.2)]:
        d = math.hypot(x - bx, y - by)
        v = min(1.2, max(0.0, 1.35 - d / (br * 1.3)))
        if v > best:
            best, toward = v, ((bx - x) / max(d, 1e-3), (by - y) / max(d, 1e-3))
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

    def W(lx, ly):
        return (cx + lx * ca - ly * sa, cy + lx * sa + ly * ca)

    dmg, toward = damage_at(cx, cy, rng) if harm else (0.0, (1.0, 0.0))
    col = col * (1.0 - 0.45 * min(dmg, 1.0))
    roof = C("5b6a3a") * rng.uniform(0.8, 1.1) if rng.random() < green else col * 0.55
    if dmg >= 0.85:
        mound(RB, cx, cy, zb, max(w, d) * 0.6, min(h * 0.1 + 2.0, 9.0), rng, ASH * 0.8)
        debris(RB, cx, cy, zb, max(w, d), rng.randint(4, 9), rng, ASH * 0.85)
        for _ in range(rng.randint(0, 2)):
            box(M, W, rng.uniform(-w, w) * 0.35, rng.uniform(-d, d) * 0.35, rng.uniform(3, 8), rng.uniform(1, 2), zb - 3,
                zb + rng.uniform(4, 11), zb, col, col * 0.6, mat)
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
    mound(RB, wx, wy, zb, 0.5 * max(w, d), min(2.0 + dmg * h * 0.08, 9.0), rng, ASH * (1.0 - 0.3 * dmg))


def district(x, y, south):
    r = math.hypot(x * 0.9, y * 1.1) * (0.8 + 0.4 * float(vnoise(x, y, 200, 9)))
    if south:
        return "works"
    return "core" if r < 190 else ("mid" if r < 400 else "edge")


def build_city(roads, S, SW, ST, H, river_d, lots, rng):
    M, RB = Mesh("buildings"), Mesh("rubble")
    river = spline(RIVER, 6.0)
    paving = C("67625b")

    def place(cx, cy, yaw, w, d, h, col):
        if abs(cx) > 585 or abs(cy) > 585:
            return False
        ca, sa = math.cos(yaw), math.sin(yaw)
        probe = np.array([(cx + a * w / 2 * ca - b * d / 2 * sa, cy + a * w / 2 * sa + b * d / 2 * ca)
                          for a in (-1, 0, 1) for b in (-1, 0, 1)])
        dd, kk = nearest(probe, S)
        if (dd < SW[kk] + 0.8).any() or (samp(river_d, probe[:, 0], probe[:, 1]) < RIVER_W / 2 + 10).any():
            return False
        if math.hypot(cx - BLEED[0], cy - BLEED[1]) < 70 or math.hypot(cx - TOWN[0], cy - TOWN[1]) < TOWN[2] + 22:
            return False
        if not lots.take(cx, cy, yaw, w, d):
            return False
        zb = float(samp(H, cx, cy))
        # The paving of the lot.
        pad = [(cx + a * (w / 2 + 2.5) * ca - b * (d / 2 + 2.5) * sa, cy + a * (w / 2 + 2.5) * sa + b * (d / 2 + 2.5) * ca)
               for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
        M.quad([(x, y, float(samp(H, x, y)) + 0.22) for x, y in pad], paving * rng.uniform(0.8, 1.1), "ow_road")
        growth = 0.1 + 0.5 * max(0.0, math.hypot(cx, cy) - 250) / 350
        building(M, RB, cx, cy, yaw, w, d, h, zb, col, rng, green=growth)
        return True

    def spec(x, y, front):
        south = y < river[np.abs(river[:, 0] - x).argmin(), 1]
        kind = district(x, y, south)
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
        return kind, w, d, h, col, empty

    count = 0
    seg = 4.0
    for r in [r for r in roads if r["kind"] != "highway"]:
        p, t = r["p"], tang(r["p"])
        for side in (1, -1):
            s = rng.uniform(4, 14)
            while s < (len(p) - 1) * seg - 6:
                i = int(s / seg)
                kind, w, d, h, col, empty = spec(p[i, 0], p[i, 1], True)
                s0 = s
                s += w + rng.uniform(1, 5) + (rng.uniform(8, 30) if rng.random() < 0.1 else 0)
                if rng.random() < empty:
                    continue
                for k in (1.0, 0.62, 0.4):
                    ww, dd = w * k, d * k
                    j = min(len(p) - 1, int((s0 + ww / 2) / seg))
                    back = r["hw"] + r["sw"] + 1.5 + dd / 2
                    cx, cy = p[j, 0] - t[j, 1] * side * back, p[j, 1] + t[j, 0] * side * back
                    if place(cx, cy, math.atan2(t[j, 1], t[j, 0]), ww, dd, h * (0.6 + 0.4 * k), col):
                        count += 1
                        break
    front = count
    # Behind the street fronts: whatever room the block has left.
    for _ in range(9000):
        x, y = rng.uniform(-585, 585), rng.uniform(-585, 585)
        dd, kk = nearest((x, y), S)
        if dd[0] > 95:
            continue
        kind, w, d, h, col, empty = spec(x, y, False)
        if rng.random() < empty + (0.5 if kind == "edge" else 0.15):
            continue
        k = rng.uniform(0.5, 0.9)
        if place(x, y, math.atan2(ST[kk[0], 1], ST[kk[0], 0]), w * k, d * k, h, col):
            count += 1
    print("buildings", count, "fronting", front)

    # What was left in the streets.
    paint = [C(h) for h in ("7a3b30", "39506a", "8c8a80", "5d6048", "2e2e30", "8a7440", "6a6f72")]
    cars = 0
    for r in roads:
        p, t, z = r["p"], tang(r["p"]), r["z"]
        for i in range(2, len(p) - 2):
            x, y = p[i]
            if rng.random() > 0.05 + 0.1 * max(0.0, 1.0 - math.hypot(x, y) / 420) or gone(x, y):
                continue
            off = rng.uniform(-1, 1) * (r["hw"] - 1.3)
            yaw = math.atan2(t[i, 1], t[i, 0]) + (rng.uniform(-0.25, 0.25) if rng.random() < 0.75 else rng.uniform(0, math.pi))
            cx, cy = x - t[i, 1] * off, y + t[i, 0] * off
            ca, sa = math.cos(yaw), math.sin(yaw)
            W = lambda lx, ly, cx=cx, cy=cy, ca=ca, sa=sa: (cx + lx * ca - ly * sa, cy + lx * sa + ly * ca)  # noqa: E731
            c = rng.choice(paint) * rng.uniform(0.6, 1.0)
            big = rng.random() < 0.12
            L, Wd = (9.5, 2.5) if big else (4.4, 1.9)
            box(RB, W, 0, 0, L, Wd, z[i] + 0.2, z[i] + (2.9 if big else 1.0), z[i] + 99, c, c * 1.15, "ow_rubble")
            if not big:
                box(RB, W, -0.3, 0, 2.2, 1.7, z[i] + 1.0, z[i] + 1.6, z[i] + 99, c * 0.55, c * 1.1, "ow_rubble")
            cars += 1
    print("cars", cars)
    return M, RB


def build_town(M, lots, H, rng):
    """The rebuilt place: a patched wall on a drawn loop, lit houses, a
    beacon, tilled plots outside."""
    G = Mesh("town")
    tx, ty, tr = TOWN
    zb = float(samp(H, tx, ty))
    gate_a = math.atan2(90 - ty, -380 - tx)
    loop = spline([(tx + tr * rng.uniform(0.86, 1.14) * math.cos(a), ty + tr * rng.uniform(0.86, 1.14) * math.sin(a))
                   for a in np.linspace(0, math.tau, 9, endpoint=False)], 6.0, closed=True)
    patch = [C(h) for h in ("7a4a32", "5a6a6a", "8a7a4a", "6b3a26", "4f5f52")]
    for i in range(len(loop) - 1):
        a, b = loop[i], loop[i + 1]
        mid = (a + b) / 2
        da = (math.atan2(mid[1] - ty, mid[0] - tx) - gate_a + math.pi) % math.tau - math.pi
        if abs(da) < 0.16:
            continue
        yaw = math.atan2(b[1] - a[1], b[0] - a[0])
        ca, sa = math.cos(yaw), math.sin(yaw)
        W = lambda lx, ly, m=mid, ca=ca, sa=sa: (m[0] + lx * ca - ly * sa, m[1] + lx * sa + ly * ca)  # noqa: E731
        tower = i % 7 == 0 or abs(da) < 0.3
        hgt = 11.0 if tower else rng.uniform(6.0, 8.0)
        c = patch[(i // 2) % len(patch)] * rng.uniform(0.85, 1.1)
        box(G, W, 0, 0, np.linalg.norm(b - a) + 0.4, 5.0 if tower else 2.4, zb - 3, zb + hgt, zb + 99, c, c * 0.7, "ow_road")
        lots.take(mid[0], mid[1], yaw, 7, 4, pad=0.5)
    placed = 0
    for _ in range(200):
        a, rr = rng.uniform(0, math.tau), rng.uniform(14, tr - 16)
        x, y = tx + rr * math.cos(a), ty + rr * math.sin(a)
        w, d = rng.uniform(8, 14), rng.uniform(7, 11)
        yaw = a + math.pi / 2 + rng.uniform(-0.2, 0.2)
        if lots.take(x, y, yaw, w, d, pad=2.0):
            building(G, G, x, y, yaw, w, d, rng.uniform(4, 9), zb, rng.choice(patch) * 1.25, rng, mat="ow_lit", harm=False)
            placed += 1
        if placed >= 16:
            break
    W = lambda lx, ly: (tx + lx, ty + ly)  # noqa: E731
    box(G, W, 0, 0, 4, 4, zb - 2, zb + 26, zb + 99, C("6a6a6a"), C("444444"), "ow_road")
    box(G, W, 0, 0, 3, 3, zb + 26, zb + 29, zb + 99, C("ffb060"), C("ffb060"), "ow_glow")
    lots.take(tx, ty, 0, 6, 6)
    crops = [C(h) for h in ("6f7f3a", "8a8a44", "5a6a34", "7a6a3c")]
    for _ in range(60):
        a = rng.uniform(0, math.tau)
        rr = rng.uniform(tr + 20, tr + 75)
        x, y = tx + rr * math.cos(a), ty + rr * math.sin(a)
        if lots.take(x, y, a, 30, 13, pad=1.0):
            z = float(samp(H, x, y))
            ca, sa = math.cos(a), math.sin(a)
            Wp = lambda lx, ly, x=x, y=y, ca=ca, sa=sa: (x + lx * ca - ly * sa, y + lx * sa + ly * ca)  # noqa: E731
            for k in range(4):
                box(G, Wp, 0, -4.9 + k * 3.25, 30, 2.6, z - 3, z + 0.5, z + 99, crops[(k + _) % 4], crops[(k + _) % 4], "ow_veg")
    G.finish()
    return loop, gate_a


def build_growth(lots, H, road_clear, river_d, rng):
    M = Mesh("growth")
    greens = [C(h) for h in ("2f3b24", "3d4a28", "34452a", "4d5230")]
    dead = C("3a332c")
    n = 0
    for _ in range(26000):
        x, y = rng.uniform(-595, 595), rng.uniform(-595, 595)
        r = math.hypot(x, y)
        want = (0.12 + 0.88 * min(1.0, max(0.0, (r - 240) / 260))) * max(0.0, 2.6 * float(fbm(x, y, 140, 23)) - 0.8) ** 1.5
        if rng.random() > want * 0.55:
            continue
        if float(samp(road_clear, x, y)) < 3.0 or float(samp(river_d, x, y)) < RIVER_W / 2 + 8 or lots.at(x, y):
            continue
        if math.hypot(x - BLEED[0], y - BLEED[1]) < BLEED[2] * 0.9:
            continue
        z = float(samp(H, x, y)) - 0.3
        dmg = max(0.0, max(1.1 - math.hypot(x - bx, y - by) / br for bx, by, br in BLASTS))
        if dmg > 0.15:
            if rng.random() < 0.5:
                cone(M, x, y, z, rng.uniform(0.5, 0.9), rng.uniform(5, 10), dead * rng.uniform(0.8, 1.2), "ow_veg", rng, n=4)
            continue
        hgt, rad = rng.uniform(6, 13), rng.uniform(2.6, 4.6)
        col = rng.choice(greens) * rng.uniform(0.8, 1.15)
        cone(M, x, y, z, rad, hgt * 0.7, col, "ow_veg", rng)
        cone(M, x, y, z + hgt * 0.42, rad * 0.66, hgt * 0.62, col * 1.12, "ow_veg", rng)
        n += 1
    print("trees", n)
    M.finish()


def build_bleed(H, rng):
    """Where the other world comes through: claws of dark stone leaning in
    over a lit pit, shards hanging above it."""
    M = Mesh("bleed")
    bx, by, br = BLEED
    dark = C("241a2a")

    def spire(c, axis, r, h, n=5):
        axis = axis / np.linalg.norm(axis)
        e1 = np.cross(axis, (0.0, 0.0, 1.0))
        e1 = e1 / max(np.linalg.norm(e1), 1e-6) if np.linalg.norm(e1) > 1e-3 else np.array((1.0, 0.0, 0.0))
        e2 = np.cross(axis, e1)
        a0 = rng.uniform(0, math.tau)
        ring = [c + r * rng.uniform(0.7, 1.2) * (math.cos(a0 + k * math.tau / n) * e1 + math.sin(a0 + k * math.tau / n) * e2) for k in range(n)]
        tip = c + axis * h
        base = c - axis * min(h * 0.4, r * 1.2)
        for k in range(n):
            M.quad([tuple(ring[k]), tuple(ring[(k + 1) % n]), tuple(tip)], dark * rng.uniform(0.7, 1.4), "ow_bleed")
            M.quad([tuple(ring[(k + 1) % n]), tuple(ring[k]), tuple(base)], dark * rng.uniform(0.7, 1.4), "ow_bleed")

    for _ in range(34):
        a, rr = rng.uniform(0, math.tau), rng.uniform(38, 135)
        x, y = bx + rr * math.cos(a), by + rr * math.sin(a)
        lean = rng.uniform(0.15, 0.6)
        axis = np.array((-math.cos(a) * lean, -math.sin(a) * lean, 1.0))
        h = rng.uniform(14, 34) + 46 * max(0.0, 1.0 - abs(rr - 80) / 45) * rng.uniform(0.4, 1.0)
        spire(np.array((x, y, float(samp(H, x, y)) - 2.0)), axis, h * rng.uniform(0.1, 0.17), h)
    pit = float(samp(H, bx, by))
    for _ in range(16):
        a, rr = rng.uniform(0, math.tau), rng.uniform(0, 34)
        c = np.array((bx + rr * math.cos(a), by + rr * math.sin(a), pit + rng.uniform(22, 78)))
        axis = np.array((rng.uniform(-0.5, 0.5), rng.uniform(-0.5, 0.5), 1.0))
        spire(c, axis, rng.uniform(1.5, 4.0), rng.uniform(5, 13), n=4)
    ring = [(bx + 30 * math.cos(k * math.tau / 14), by + 30 * math.sin(k * math.tau / 14), pit + 2.5) for k in range(14)]
    M.quad(ring, C("ff2a8a"), "ow_bleed_glow")
    M.finish()


# ------------------------------------------------------------------- ground

def build_ground(H, river_d, road_d, rng):
    r = np.hypot(GX, GY)
    ash = C("4f4b45")[None, None] * (1 - fbm(GX, GY, 70, 31))[..., None] + C("6c655a")[None, None] * fbm(GX, GY, 70, 31)[..., None]
    col = ash

    def mix(c, w):
        nonlocal col
        w = np.clip(w, 0, 1)[..., None]
        col = col * (1 - w) + c * w

    growth = np.clip((r - 230) / 230, 0, 1) * np.clip(fbm(GX, GY, 150, 23) * 2.2 - 0.5, 0, 1)
    mix(C("46512f")[None, None] * (0.8 + 0.5 * fbm(GX, GY, 40, 41))[..., None], growth)
    mix(C("595752"), np.clip(1.0 - road_d / 34.0, 0, 1) * np.clip(1.2 - r / 420, 0, 1) * 0.85)
    mix(C("4a4336"), np.clip(1.0 - (river_d - RIVER_W / 2) / 28.0, 0, 1))
    for bx, by, br in BLASTS:
        d = np.hypot(GX - bx, GY - by)
        mix(C("2b2825"), np.exp(-(d / (br * 0.55)) ** 2) * (0.6 + 0.6 * fbm(GX, GY, 25, 51)))
    bd = np.hypot(GX - BLEED[0], GY - BLEED[1])
    mix(C("36182e"), np.clip(1.25 - bd / BLEED[2], 0, 1) ** 1.5)
    vein = np.abs(fbm(GX, GY, 45, 61) - 0.5) < 0.02
    mix(C("b0307a"), vein * np.clip(1.4 - bd / BLEED[2], 0, 1))
    td = np.hypot(GX - TOWN[0], GY - TOWN[1])
    mix(C("8f7f60"), np.clip(1.0 - (td - TOWN[2]) / 14.0, 0, 1) * 0.9)

    verts = np.stack([GX, GY, H], -1).reshape(-1, 3)
    idx = np.arange(GN * GN).reshape(GN, GN)
    faces = np.stack([idx[:-1, :-1], idx[:-1, 1:], idx[1:, 1:], idx[1:, :-1]], -1).reshape(-1, 4)
    mesh = bpy.data.meshes.new("ground")
    mesh.from_pydata(verts.tolist(), [], faces.tolist())
    mesh.shade_smooth()
    vi = np.empty(len(mesh.loops), int)
    mesh.loops.foreach_get("vertex_index", vi)
    rgba = np.concatenate([col.reshape(-1, 3)[vi], np.ones((len(vi), 1))], 1)
    mesh.color_attributes.new(COL, "FLOAT_COLOR", "CORNER").data.foreach_set("color", rgba.ravel())
    mesh.materials.append(material("ow_ground"))
    bpy.context.scene.collection.objects.link(bpy.data.objects.new("ground", mesh))

    W = Mesh("water")
    p = spline(RIVER, 6.0)
    n = np.stack([-tang(p)[:, 1], tang(p)[:, 0]], 1)
    L, R = p + n * (RIVER_W / 2 + 34), p - n * (RIVER_W / 2 + 34)
    for i in range(len(p) - 1):
        W.quad([(R[i, 0], R[i, 1], WATER), (R[i + 1, 0], R[i + 1, 1], WATER), (L[i + 1, 0], L[i + 1, 1], WATER), (L[i, 0], L[i, 1], WATER)],
               C("1f4a55"), "ow_water")
    W.finish()


def main():
    for ob in list(bpy.data.objects):
        bpy.data.objects.remove(ob)
    os.makedirs(OUT_DIR, exist_ok=True)
    rng = random.Random(1999)
    H, river, river_d = land()
    TS = blur(H, 4.0)

    def rd_at(x, y):
        return float(samp(river_d, x, y))

    roads = [{"p": spline(pts, 4.0), "hw": hw, "sw": sw, "kind": "art"} for _, hw, sw, pts in ARTERIALS]
    # The town's lane out to the avenue.
    gate_a = math.atan2(90 - TOWN[1], -380 - TOWN[0])
    gate = (TOWN[0] + (TOWN[2] - 8) * math.cos(gate_a), TOWN[1] + (TOWN[2] - 8) * math.sin(gate_a))
    d, k = nearest(gate, roads[0]["p"])
    join = roads[0]["p"][k[0]]
    roads.append({"p": spline([gate, ((gate[0] + join[0]) / 2 + 6, (gate[1] + join[1]) / 2), tuple(join)], 4.0), "hw": 4.0, "sw": 1.5, "kind": "lane"})
    grow_streets(roads, rng, rd_at)
    print("roads", len(roads))

    # The land gives way to the roads; then the blasts dig into both.
    S = np.vstack([r["p"] for r in roads])
    SW = np.concatenate([np.full(len(r["p"]), r["hw"] + r["sw"]) for r in roads])
    d, k = nearest(np.stack([GX.ravel(), GY.ravel()], 1), S)
    road_d = np.maximum(d - SW[k], 0.0).reshape(GX.shape)
    w = np.clip(1.0 - (road_d - 8.0) / 26.0, 0, 1)
    H = H * (1 - w) + TS * w
    for bx, by, br in BLASTS:
        rc = br * 0.3
        dd = np.hypot(GX - bx, GY - by)
        dig = -rc * 0.3 * np.exp(-(dd / (rc * 0.6)) ** 2) + rc * 0.07 * np.exp(-((dd - rc) / (rc * 0.25)) ** 2)
        dig = dig * (0.8 + 0.4 * vnoise(GX, GY, 14, 71))
        H, TS = H + dig, TS + dig

    S, SWr = build_roads(roads, TS, river_d, gone, rng)
    hp, hhw = build_highway(TS, H, rng)
    lots = Lots()
    S2 = np.vstack([S, hp])
    SW2 = np.concatenate([np.concatenate([np.full(len(r["p"]), r["hw"] + r["sw"]) for r in roads]), np.full(len(hp), hhw)])
    town_mesh_host = None
    build_town(town_mesh_host, lots, H, rng)
    ST = np.vstack([tang(r["p"]) for r in roads] + [tang(hp)])
    M, RB = build_city(roads, S2, SW2, ST, H, river_d, lots, rng)
    M.finish()
    RB.finish()
    build_growth(lots, H, road_d, river_d, rng)
    build_bleed(H, rng)
    build_ground(H, river_d, road_d, rng)
    for name, (x, y) in (("plaza", (0, 40)), ("town", (TOWN[0], TOWN[1])), ("bleed", (BLEED[0] - 110, BLEED[1] - 60)), ("gap", (-190, 90))):
        print("focus", name, "godot", round(x, 1), round(float(samp(H, x, y)), 1), round(-y, 1))
    out = os.path.join(OUT_DIR, "ruin_city.glb")
    bpy.ops.export_scene.gltf(filepath=os.path.abspath(out), export_format="GLB", export_yup=True,
                              export_vertex_color="MATERIAL", export_all_vertex_colors=False,
                              export_active_vertex_color_when_no_material=True, export_texcoords=True,
                              export_normals=True, export_apply=True)
    print("wrote", out)


if __name__ == "__main__":
    main()
