"""Builds the bombed-city look slice: one crossroads and its four blocks,
192 m square, for world/look_test/city_look.tscn.
  blender -b --factory-startup --python tools/overworld_kit/build_city_slice.py
writes assets/level/overworld_kit/city_slice/city_slice.glb (ground,
sidewalks, street, rubble, one object per building, all with their origin
at the slice's centre) and the ground's three paint maps beside it. Then:
  godot --headless --path . --import
  godot --headless --path . --script res://tools/kits/make_pieces.gd -- \
      res://assets/level/overworld_kit/city_slice/city_slice.glb \
      res://assets/level/overworld_kit/city_slice 1.0 res://assets/level/overworld_kit/city_materials

How a building is ruined: every 4 m bay column keeps a number of storeys
that falls with its distance to the nearest blast (plus noise), and
everything above that is gone. So nothing floats, and a hit reads as a bite
out of the block with floors and room walls left open to the street. What
was removed becomes the rubble heap at its foot.

Blender X east, Y north, Z up; Godot's Z is -Y. The camera looks north.
"""
import math
import os
import random
import struct
import sys
import zlib

import bpy
import numpy as np
from mathutils import Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from build_proof import COL, I, Piece, R, T, lin, material  # noqa: E402

OUT_DIR = os.path.join("assets", "level", "overworld_kit", "city_slice")
HALF = 96.0
ROAD = 7.0        # half-width of a carriageway
WALK = 4.0        # sidewalk width
EDGE = ROAD + WALK
BAY = 4.0
ST = 3.6
WT = 0.4
# Blasts: x, y, crater radius. A blast's reach on buildings scales with it.
BLASTS = [(15.0, 3.0, 9.0), (-38.0, 27.0, 6.0), (31.0, -47.0, 7.0), (-62.0, -22.0, 5.0), (58.0, 60.0, 6.0)]

CONCRETE = lin("a39f95")
STONE = lin("c2b8a4")
ROOF = lin("4a4947")
RUSTY = lin("4a3022")
WOODC = lin("6e563c")
GLASSC = lin("1c2530")
BARK = lin("3a3128")
ROOMS = [lin(h) for h in ("b9c4a8", "c9b79a", "a9b8c4", "d2c7b0", "c7a79c", "9fae9a", "d8d3c6")]
# Wall style: material, tints to pick from.
STYLES = {
    "brick": ("brick", [lin(h) for h in ("ffffff", "e8d8d0", "d9c2b8")]),
    "brick_dark": ("brick_dark", [lin(h) for h in ("ffffff", "e0d6cc")]),
    "plaster": ("plaster", [lin(h) for h in ("e8dcc0", "d9c9a8", "c9cfd2", "d8b89a", "bfc8b4")]),
    "beige": ("beige", [lin(h) for h in ("ffffff", "e6ddd0")]),
    "concrete": ("concrete", [lin(h) for h in ("b8b5ad", "a8aaa8", "c4bcae")]),
}


# ------------------------------------------------------------------ noise
def vnoise(x, y, scale, seed=0.0):
    """Value noise 0..1 on numpy arrays (or scalars), one cell per `scale` m."""
    x = np.asarray(x, dtype=np.float64) / scale
    y = np.asarray(y, dtype=np.float64) / scale
    xi, yi = np.floor(x), np.floor(y)
    fx, fy = x - xi, y - yi
    fx, fy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)

    def h(i, j):
        v = np.sin(i * 127.1 + j * 311.7 + seed * 74.7) * 43758.5453
        return v - np.floor(v)

    return (h(xi, yi) * (1 - fx) + h(xi + 1, yi) * fx) * (1 - fy) + (h(xi, yi + 1) * (1 - fx) + h(xi + 1, yi + 1) * fx) * fy


def fbm(x, y, scale, seed=0.0):
    return vnoise(x, y, scale, seed) * 0.55 + vnoise(x, y, scale / 2.1, seed + 3.0) * 0.3 + vnoise(x, y, scale / 4.3, seed + 7.0) * 0.15


def blast_nd(x, y, blasts=BLASTS):
    """Distance to the nearest blast in crater radii (1 = the crater's lip)."""
    d = None
    for bx, by, r in blasts:
        v = np.hypot(x - bx, y - by) / r
        d = v if d is None else np.minimum(d, v)
    return d


# ----------------------------------------------------------------- ground
GN = int(HALF * 2) + 1     # ground grid, 1 m
GX, GY = np.meshgrid(np.linspace(-HALF, HALF, GN), np.linspace(-HALF, HALF, GN))


def ground_field():
    z = (fbm(GX, GY, 40.0, 1.0) - 0.5) * 0.5
    road = (np.abs(GX) < EDGE) | (np.abs(GY) < EDGE)
    z = np.where(road, z * 0.3, z)
    for bx, by, r in BLASTS:
        d = np.hypot(GX - bx, GY - by) / r
        wob = 1.0 + (vnoise(GX, GY, 3.0, bx) - 0.5) * 0.25
        d = d * wob
        z = z - np.where(d < 1.0, 0.32 * r * (1.0 - d * d), 0.0) + 0.09 * r * np.exp(-((d - 1.08) / 0.22) ** 2)
    return z


GROUND = ground_field()


def gz(x, y):
    i = int(round(min(max(y + HALF, 0), GN - 1)))
    j = int(round(min(max(x + HALF, 0), GN - 1)))
    return float(GROUND[i, j])


def smooth_mesh(name, xs, ys, zs, mat):
    """A smooth-shaded grid mesh from 2D coordinate arrays."""
    n, m = zs.shape
    verts = np.stack([xs, ys, zs], axis=-1).reshape(-1, 3)
    idx = np.arange(n * m).reshape(n, m)
    faces = np.stack([idx[:-1, :-1], idx[:-1, 1:], idx[1:, 1:], idx[1:, :-1]], axis=-1).reshape(-1, 4)
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts.tolist(), [], faces.tolist())
    mesh.shade_smooth()
    attr = mesh.color_attributes.new(COL, "FLOAT_COLOR", "CORNER")
    attr.data.foreach_set("color", [1.0] * (len(attr.data) * 4))
    mesh.materials.append(material(mat))
    ob = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(ob)
    print("mesh", name, len(faces), "faces")


# -------------------------------------------------------------- buildings
def sooted(color, x, y, extra=0.0, rng=None):
    s = float(np.clip(1.0 - (blast_nd(x, y) - 0.8) / 2.6, 0.0, 1.0)) * 0.6 + extra
    k = (1.0 - min(s, 0.8)) * (rng.uniform(0.9, 1.06) if rng else 1.0)
    return (color[0] * k, color[1] * k, color[2] * k)


def panel(P, M, wall, trim, mat, win, rng, ragged=False, fill=None):
    """One bay of outer wall in M's frame: x along the wall (centred), z up.
    win = (width, height, sill). ragged: only stumps are left."""
    ww, wh, sill = win
    pw = (BAY - ww) / 2
    if ragged:
        for sx in (-1, 1):
            if rng.random() < 0.75:
                h = rng.uniform(0.3, ST * 0.85)
                P.box((pw, WT, h), (sx * (BAY - pw) / 2, 0, h / 2), wall, 0, mat, M)
        if sill > 0 and rng.random() < 0.6:
            h = sill * rng.uniform(0.4, 1.0)
            P.box((ww, WT, h), (0, 0, h / 2), wall, 0, mat, M)
        return
    for sx in (-1, 1):
        P.box((pw, WT, ST), (sx * (BAY - pw) / 2, 0, ST / 2), wall, 0, mat, M)
    if sill > 0:
        P.box((ww, WT, sill), (0, 0, sill / 2), wall, 0, mat, M)
    top = sill + wh
    P.box((ww, WT, ST - top), (0, 0, (ST + top) / 2), wall, 0, mat, M)
    P.box((BAY, WT + 0.3, 0.25), (0, 0, ST - 0.12), trim, 0, "stone", M)
    if fill == "board":
        P.box((ww, 0.1, wh), (0, 0, sill + wh / 2), tuple(c * rng.uniform(0.7, 1.0) for c in WOODC), 0, "wood", M)
    elif fill == "glass":
        P.box((ww, 0.06, wh), (0, 0, sill + wh / 2), GLASSC, 0, "glass", M)


def building(idx, x0, y0, nx, ny, storeys, style, rng, heap_cells):
    P = Piece("bld_%02d" % idx, 500 + idx)
    mat, tints = STYLES[style]
    tint = rng.choice(tints)
    trim = tuple(c * rng.uniform(0.8, 1.0) for c in STONE)
    win = (rng.choice((1.5, 1.8, 2.2)), rng.choice((1.7, 1.9)), 0.95)
    shop = (3.0, 2.8, 0.0) if rng.random() < 0.7 else win
    hits = list(BLASTS)
    if rng.random() < 0.5:
        # A hit of its own (a shell, a fire): no crater in the street.
        hits.append((x0 + rng.uniform(0, nx) * BAY, y0 + rng.uniform(0, ny) * BAY, rng.uniform(2.5, 4.5)))

    S = [[storeys] * ny for _ in range(nx)]
    for i in range(nx):
        for j in range(ny):
            cx, cy = x0 + (i + 0.5) * BAY, y0 + (j + 0.5) * BAY
            f = (float(blast_nd(cx, cy, hits)) - 1.15) / 2.6
            if f < 1.0:
                h = storeys * max(f, 0.0) + (float(fbm(cx, cy, 9.0, idx)) - 0.5) * 3.0 * min(1.0, f + 0.6)
                S[i][j] = int(max(0, min(storeys, math.floor(h))))
            if S[i][j] < storeys:
                heap_cells.append((cx, cy, storeys - S[i][j], mat, tint))

    def s(i, j):
        return S[i][j] if 0 <= i < nx and 0 <= j < ny else -1

    hurt = any(S[i][j] < storeys for i in range(nx) for j in range(ny))
    floor_z = 0.15

    # Foundation, floors, the roof.
    for i in range(nx):
        for j in range(ny):
            cx, cy = x0 + (i + 0.5) * BAY, y0 + (j + 0.5) * BAY
            if float(blast_nd(cx, cy)) > 1.05:
                P.box((BAY, BAY, 1.4), (cx, cy, floor_z - 0.7), sooted(CONCRETE, cx, cy, 0.1, rng), 0, "concrete")
            for k in range(1, storeys + 1):
                z = floor_z + k * ST
                if S[i][j] >= k:
                    top = k == storeys
                    P.box((BAY, BAY, 0.3), (cx, cy, z - 0.15), sooted(ROOF if top else CONCRETE, cx, cy, 0.0, rng), 0,
                          "roof" if top else "concrete")
                elif S[i][j] == k - 1:
                    # A slab left hanging from a neighbour that still stands.
                    for dx, dy, rot in ((1, 0, (0, -1, 0)), (-1, 0, (0, 1, 0)), (0, 1, (1, 0, 0)), (0, -1, (-1, 0, 0))):
                        if s(i + dx, j + dy) >= k and rng.random() < 0.45:
                            a = rng.uniform(25, 60)
                            L = BAY * rng.uniform(0.45, 0.8)
                            ca, sa = math.cos(math.radians(a)), math.sin(math.radians(a))
                            ex, ey = cx + dx * BAY / 2, cy + dy * BAY / 2
                            P.box((L if dx else BAY * 0.9, L if dy else BAY * 0.9, 0.28),
                                  (ex - dx * L / 2 * ca, ey - dy * L / 2 * ca, z - 0.15 - L / 2 * sa),
                                  sooted(CONCRETE, cx, cy, 0.15, rng), 0, "concrete", rot=(rot[0] * a, rot[1] * a, 0))
                            break

    # Columns at every bay corner.
    for i in range(nx + 1):
        for j in range(ny + 1):
            x, y = x0 + i * BAY, y0 + j * BAY
            top = max(s(i, j), s(i - 1, j), s(i, j - 1), s(i - 1, j - 1))
            for k in range(top):
                P.box((0.55, 0.55, ST), (x, y, floor_z + (k + 0.5) * ST), sooted(CONCRETE, x, y, 0.05, rng), 0, "concrete")
            if hurt and top < storeys and rng.random() < 0.6:
                h = rng.uniform(0.5, 2.6)
                P.box((0.5, 0.5, h), (x, y, floor_z + top * ST + h / 2), sooted(CONCRETE, x, y, 0.25, rng), 0, "concrete",
                      rot=(rng.uniform(-6, 6), rng.uniform(-6, 6), 0))

    # Outer walls: side = (cells, panel centre, yaw).
    sides = []
    for i in range(nx):
        sides.append((i, 0, x0 + (i + 0.5) * BAY, y0 + WT / 2, 0.0))
        sides.append((i, ny - 1, x0 + (i + 0.5) * BAY, y0 + ny * BAY - WT / 2, 180.0))
    for j in range(ny):
        sides.append((0, j, x0 + WT / 2, y0 + (j + 0.5) * BAY, -90.0))
        sides.append((nx - 1, j, x0 + nx * BAY - WT / 2, y0 + (j + 0.5) * BAY, 90.0))
    for i, j, px, py, yaw in sides:
        calm = float(blast_nd(px, py, hits)) > 3.2
        for k in range(storeys):
            M = T(px, py, floor_z + k * ST) @ R(0, 0, yaw)
            wall = sooted(tint, px, py, 0.0, rng)
            if S[i][j] > k:
                r = rng.random()
                fill = "board" if r < 0.1 else ("glass" if calm and r < 0.45 else None)
                panel(P, M, wall, trim, mat, shop if k == 0 else win, rng, fill=fill)
            elif S[i][j] == k:
                panel(P, M, sooted(tint, px, py, 0.3, rng), trim, mat, win, rng, ragged=True)
        if S[i][j] == storeys:
            P.box((BAY, 0.3, 0.9), (0, 0, 0.45), sooted(tint, px, py, 0.05, rng), 0, mat, T(px, py, floor_z + storeys * ST) @ R(0, 0, yaw))

    # Room walls, each room its own faded paint.
    for k in range(storeys):
        z = floor_z + (k + 0.5) * ST - 0.15
        for i in range(nx):
            for j in range(ny):
                cx, cy = x0 + (i + 0.5) * BAY, y0 + (j + 0.5) * BAY
                room = sooted(rng.choice(ROOMS), cx, cy, 0.0, rng)
                if i + 1 < nx and max(S[i][j], S[i + 1][j]) > k and rng.random() < 0.5:
                    P.box((0.16, BAY, ST - 0.3), (cx + BAY / 2, cy, z), room, 0, "interior")
                if j + 1 < ny and max(S[i][j], S[i][j + 1]) > k and rng.random() < 0.5:
                    P.box((BAY, 0.16, ST - 0.3), (cx, cy + BAY / 2, z), room, 0, "interior")

    # Roof clutter where the roof survives.
    zr = floor_z + storeys * ST
    tank = storeys >= 4
    for i in range(nx):
        for j in range(ny):
            if S[i][j] < storeys:
                continue
            cx, cy = x0 + (i + 0.5) * BAY, y0 + (j + 0.5) * BAY
            r = rng.random()
            if r < 0.07:
                P.box((3.0, 3.0, 2.6), (cx, cy, zr + 1.3), sooted(tint, cx, cy, 0.1, rng), 0, mat)
                P.box((3.4, 3.4, 0.2), (cx, cy, zr + 2.7), sooted(ROOF, cx, cy, 0, rng), 0, "roof")
            elif r < 0.2:
                P.box((rng.uniform(1.2, 2.2), rng.uniform(0.9, 1.4), 0.9), (cx + rng.uniform(-1, 1), cy + rng.uniform(-1, 1), zr + 0.45),
                      sooted(lin("7d7f7c"), cx, cy, 0, rng), 0, "metal", rot=(0, 0, rng.choice((0, 90))))
            elif tank and r < 0.3:
                tank = False
                for sx in (-0.8, 0.8):
                    for sy in (-0.8, 0.8):
                        P.box((0.15, 0.15, 2.0), (cx + sx, cy + sy, zr + 1.0), RUSTY, 0, "metal")
                P.cyl(1.25, 2.2, (cx, cy, zr + 3.1), sooted(WOODC, cx, cy, 0, rng), 0, "wood", n=12)
                P.cyl(1.35, 0.5, (cx, cy, zr + 4.4), RUSTY, 0, "metal", n=12, r_top=0.1)
    P.finish()
    return (x0, y0, x0 + nx * BAY, y0 + ny * BAY)


def lots(rng):
    """Buildings along both streets, in all four blocks."""
    out = []
    for qx in (1, -1):
        for qy in (1, -1):
            # The row along the east-west street, from the corner out.
            a = EDGE
            corner_depth = None
            while a < HALF - 14:
                nx, ny = rng.randint(4, 6), rng.randint(3, 5)
                if a + nx * BAY > HALF - 2:
                    break
                out.append((a, EDGE, nx, ny, qx, qy))
                if corner_depth is None:
                    corner_depth = ny * BAY
                a += nx * BAY + rng.choice((0.0, 0.0, 2.0, 6.0))
            # The row along the north-south street, past the corner building.
            b = EDGE + corner_depth + rng.choice((0.0, 2.0))
            while b < HALF - 14:
                nx, ny = rng.randint(3, 5), rng.randint(4, 6)
                if b + ny * BAY > HALF - 2:
                    break
                out.append((EDGE, b, nx, ny, qx, qy))
                b += ny * BAY + rng.choice((0.0, 0.0, 2.0, 6.0))
    res = []
    for a, b, nx, ny, qx, qy in out:
        x0 = a if qx > 0 else -a - nx * BAY
        y0 = b if qy > 0 else -b - ny * BAY
        # The camera is south of the crossroads: keep the near side lower.
        storeys = rng.choice((2, 3, 3, 4)) if qy < 0 else rng.choice((3, 4, 5, 5, 6, 7))
        res.append((x0, y0, nx, ny, storeys, rng.choice(list(STYLES))))
    return res


# ----------------------------------------------------------------- rubble
def rubble(heap_cells, boxes, rng):
    """The heaps: a mound mesh from what each bay lost, and the chunks on it.
    Returns the heap height (1 m grid) and a wide dust field."""
    H = np.zeros_like(GX)
    dust = np.zeros_like(GX)
    for cx, cy, missing, _, _ in heap_cells:
        d2 = (GX - cx) ** 2 + (GY - cy) ** 2
        H += 0.16 * missing * np.exp(-d2 / (2 * 3.4 ** 2))
        dust += 0.1 * missing * np.exp(-d2 / (2 * 7.5 ** 2))
    H = np.minimum(H, 7.0) * (0.55 + 0.75 * fbm(GX, GY, 5.0, 11.0)) * (0.8 + 0.4 * vnoise(GX, GY, 1.7, 5.0)) - 0.15
    H = np.maximum(H, 0.0)

    P = Piece("rubble", 77)
    grey = np.array(lin("8f8a80"))
    tone = fbm(GX, GY, 2.5, 21.0)
    red = fbm(GX, GY, 7.0, 31.0)
    Z = GROUND + H
    for i in range(GN - 1):
        for j in range(GN - 1):
            if max(H[i, j], H[i + 1, j], H[i, j + 1], H[i + 1, j + 1]) <= 0.0:
                continue
            c = grey * (0.6 + 0.6 * tone[i, j])
            if red[i, j] > 0.56:
                c = c * np.array((1.12, 0.9, 0.82))
            P.face([(GX[i, j], GY[i, j], Z[i, j]), (GX[i, j + 1], GY[i, j + 1], Z[i, j + 1]),
                    (GX[i + 1, j + 1], GY[i + 1, j + 1], Z[i + 1, j + 1]), (GX[i + 1, j], GY[i + 1, j], Z[i + 1, j])],
                   tuple(c), 0, "rubble")

    def inside(x, y, pad=0.0):
        return any(a - pad < x < c + pad and b - pad < y < d + pad for a, b, c, d in boxes)

    # Chunks: slabs of floor and wall, biggest on the deep parts.
    ii, jj = np.nonzero(H > 0.25)
    wall_of = {}
    for cx, cy, _, mat, tint in heap_cells:
        wall_of[(int(round(cx / 8)), int(round(cy / 8)))] = (mat, tint)
    for _ in range(min(3200, len(ii) * 2)):
        n = rng.randrange(len(ii))
        x, y = GX[ii[n], jj[n]] + rng.uniform(-0.5, 0.5), GY[ii[n], jj[n]] + rng.uniform(-0.5, 0.5)
        h = H[ii[n], jj[n]]
        big = min(1.0, h / 2.5)
        size = (rng.uniform(0.5, 1.2 + 2.2 * big), rng.uniform(0.4, 1.0 + 1.4 * big), rng.uniform(0.18, 0.45))
        mat, col = "concrete", tuple(c * rng.uniform(0.6, 1.05) for c in CONCRETE)
        near = wall_of.get((int(round(x / 8)), int(round(y / 8))))
        r = rng.random()
        if near and r < 0.4:
            mat, col = near[0], tuple(c * rng.uniform(0.5, 0.85) for c in near[1])
        elif r < 0.46:
            mat, col = "interior", tuple(c * rng.uniform(0.4, 0.65) for c in rng.choice(ROOMS))
        P.box(size, (x, y, gz(x, y) + h + size[2] * 0.3), sooted(col, x, y), 0, mat,
              rot=(rng.uniform(-38, 38), rng.uniform(-38, 38), rng.uniform(0, 180)))
    # Small stuff thrown out past the heap's foot, into the street.
    ii2, jj2 = np.nonzero((dust > 0.45) & (H < 0.3))
    for _ in range(min(650, len(ii2))):
        n = rng.randrange(len(ii2))
        x, y = GX[ii2[n], jj2[n]] + rng.uniform(-0.5, 0.5), GY[ii2[n], jj2[n]] + rng.uniform(-0.5, 0.5)
        if inside(x, y, -0.5) and rng.random() < 0.7:
            continue
        size = (rng.uniform(0.2, 0.7), rng.uniform(0.2, 0.5), rng.uniform(0.1, 0.25))
        col = tuple(c * rng.uniform(0.55, 1.0) for c in (CONCRETE if rng.random() < 0.85 else lin("6e5348")))
        P.box(size, (x, y, gz(x, y) + H[ii2[n], jj2[n]] + 0.08), col, 0, "concrete",
              rot=(rng.uniform(-15, 15), rng.uniform(-15, 15), rng.uniform(0, 180)))
    # Steel: beams and bent bars sticking out of the deep heaps.
    ii3, jj3 = np.nonzero(H > 1.0)
    for _ in range(min(260, len(ii3))):
        n = rng.randrange(len(ii3))
        x, y = GX[ii3[n], jj3[n]], GY[ii3[n], jj3[n]]
        z = gz(x, y) + H[ii3[n], jj3[n]]
        a = rng.uniform(0, math.tau)
        L = rng.uniform(3.0, 7.0)
        P.beam((x, y, z - 0.3), (x + math.cos(a) * L, y + math.sin(a) * L, z + rng.uniform(0.2, 3.2)), rng.choice((0.16, 0.22, 0.3)),
               tuple(c * rng.uniform(0.7, 1.2) for c in RUSTY), 0, "metal")
    # Whole wall bays lying where they fell.
    for cx, cy, missing, mat, tint in heap_cells:
        if missing >= 2 and rng.random() < 0.16:
            x, y = cx + rng.uniform(-5, 5), cy + rng.uniform(-5, 5)
            i, j = int(round(y + HALF)), int(round(x + HALF))
            if 0 <= i < GN and 0 <= j < GN and H[i, j] > 0.3:
                M = T(x, y, gz(x, y) + H[i, j] + 0.5) @ R(rng.uniform(60, 88), rng.uniform(-12, 12), rng.uniform(0, 360))
                panel(P, M, sooted(tint, x, y, 0.1, rng), STONE, mat, (1.8, 1.9, 0.95), rng)
    P.finish()
    return H, dust


# ----------------------------------------------------------------- street
def sidewalks(rng):
    P = Piece("sidewalks", 31)
    seg = 4.0

    def slab(x, y, along_x):
        nd = float(blast_nd(x, y))
        if nd < 1.2 or rng.random() < 0.04:
            return
        tilt = (rng.uniform(-9, 9), rng.uniform(-9, 9)) if nd < 1.9 or rng.random() < 0.08 else (0.0, 0.0)
        z = gz(x, y)
        c = tuple(v * rng.uniform(0.82, 1.05) for v in CONCRETE)
        size = (seg - 0.06, WALK - 0.4, 0.3) if along_x else (WALK - 0.4, seg - 0.06, 0.3)
        P.box(size, (x, y, z + 0.06), sooted(c, x, y), 0, "pavement", rot=(tilt[0], tilt[1], 0))

    def kerb(x, y, along_x):
        if float(blast_nd(x, y)) < 1.25 or rng.random() < 0.05:
            return
        size = (seg - 0.04, 0.4, 0.36) if along_x else (0.4, seg - 0.04, 0.36)
        P.box(size, (x, y, gz(x, y) + 0.06), sooted(tuple(v * 1.12 for v in CONCRETE), x, y, 0, rng), 0, "pavement",
              rot=(rng.uniform(-2, 2), rng.uniform(-2, 2), 0))

    n = int((HALF - EDGE) // seg)
    for sgn in (1, -1):
        for side in (1, -1):
            for k in range(n + 1):
                t = sgn * (EDGE + (k + 0.5) * seg) if k < n else None
                if t is None:
                    continue
                # Along the east-west street, then the north-south one.
                slab(t, side * (ROAD + 0.4 + (WALK - 0.4) / 2), True)
                kerb(t, side * (ROAD + 0.2), True)
                slab(side * (ROAD + 0.4 + (WALK - 0.4) / 2), t, False)
                kerb(side * (ROAD + 0.2), t, False)
            # The corner square.
            cx, cy = sgn * (ROAD + WALK / 2), side * (ROAD + WALK / 2)
            if float(blast_nd(cx, cy)) > 1.2:
                P.box((WALK, WALK, 0.3), (cx, cy, gz(cx, cy) + 0.06), sooted(CONCRETE, cx, cy, 0, rng), 0, "pavement")
    P.finish()


def dead_tree(P, x, y, rng):
    z = gz(x, y)
    h = rng.uniform(4.5, 7.5)
    c = tuple(v * rng.uniform(0.7, 1.2) for v in BARK)
    lean = R(rng.uniform(-8, 8), rng.uniform(-8, 8), rng.uniform(0, 360))
    M = T(x, y, z) @ lean
    P.cyl(0.32, h, (0, 0, h / 2), c, 0, "bark", M, n=7, r_top=0.16)

    def branch(M0, length, r, depth):
        P.cyl(r, length, (0, 0, length / 2), c, 0, "bark", M0, n=5, r_top=r * 0.5)
        if depth:
            for _ in range(rng.randint(2, 3)):
                M1 = M0 @ T(0, 0, length * rng.uniform(0.5, 1.0)) @ R(rng.uniform(25, 60), 0, rng.uniform(0, 360))
                branch(M1, length * rng.uniform(0.55, 0.75), r * 0.55, depth - 1)

    for _ in range(rng.randint(3, 5)):
        branch(M @ T(0, 0, h * rng.uniform(0.5, 1.0)) @ R(rng.uniform(30, 65), 0, rng.uniform(0, 360)), h * rng.uniform(0.35, 0.55), 0.14, 2)


def street(boxes, rng):
    P = Piece("street", 41)
    # Lamp posts on the kerb line: standing, leaning or down by the blasts.
    for sgn in (1, -1):
        for t in np.arange(EDGE + 8, HALF - 4, 26.0):
            for side in (1, -1):
                for x, y in ((sgn * t, side * (ROAD + 0.9)), (side * (ROAD + 0.9), sgn * t)):
                    nd = float(blast_nd(x, y))
                    if nd < 1.3:
                        continue
                    tilt = (rng.uniform(70, 88) if nd < 2.2 else (rng.uniform(6, 22) if nd < 3.2 or rng.random() < 0.2 else rng.uniform(0, 2)))
                    M = T(x, y, gz(x, y)) @ R(0, 0, rng.uniform(0, 360)) @ R(tilt, 0, 0)
                    c = tuple(v * rng.uniform(0.8, 1.1) for v in lin("4c5052"))
                    P.cyl(0.14, 8.0, (0, 0, 4.0), c, 0, "metal", M, n=6, r_top=0.09)
                    P.box((0.14, 1.8, 0.14), (0, 0.8, 7.9), c, 0, "metal", M)
                    P.box((0.34, 0.7, 0.18), (0, 1.6, 7.82), c, 0, "metal", M)
    # Slabs of road thrown up round each crater, and water standing in the big ones.
    for bx, by, r in BLASTS:
        for _ in range(int(r * 7)):
            a = rng.uniform(0, math.tau)
            d = r * rng.uniform(0.95, 1.5)
            x, y = bx + math.cos(a) * d, by + math.sin(a) * d
            on_road = abs(x) < ROAD or abs(y) < ROAD
            col = tuple(v * rng.uniform(0.7, 1.1) for v in (lin("38383a") if on_road else lin("6a6258")))
            P.box((rng.uniform(0.8, 2.6), rng.uniform(0.6, 1.8), rng.uniform(0.2, 0.4)), (x, y, gz(x, y) + 0.15), col, 0,
                  "roof" if on_road else "concrete", rot=(rng.uniform(-30, 30), rng.uniform(-30, 30), math.degrees(a)))
        if r >= 6.0:
            P.cyl(r * 0.62, 0.05, (bx, by, -0.32 * r * 0.68), lin("20261f"), 0, "water", n=24)
    # Dead trees in the yards behind the buildings and along the street.
    placed = 0
    while placed < 46:
        x, y = rng.uniform(-HALF + 4, HALF - 4), rng.uniform(-HALF + 4, HALF - 4)
        if abs(x) < ROAD + 1 or abs(y) < ROAD + 1 or float(blast_nd(x, y)) < 1.4:
            continue
        if any(a - 1.5 < x < c + 1.5 and b - 1.5 < y < d + 1.5 for a, b, c, d in boxes):
            continue
        dead_tree(P, x, y, rng)
        placed += 1
    P.finish()


# ------------------------------------------------------------------ paint
def write_png(path, rgb):
    """rgb: float array (h, w, 3) 0..1, row 0 at the top."""
    data = (np.clip(rgb, 0, 1) * 255 + 0.5).astype(np.uint8)
    h, w, _ = data.shape
    raw = b"".join(b"\x00" + data[i].tobytes() for i in range(h))

    def chunk(tag, body):
        return struct.pack(">I", len(body)) + tag + body + struct.pack(">I", zlib.crc32(tag + body) & 0xFFFFFFFF)

    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) +
                chunk(b"IDAT", zlib.compress(raw, 6)) + chunk(b"IEND", b""))


def paint(H, dust, boxes):
    """The ground's maps at 0.25 m: nature (R soil, G rock, B dirt), town
    (R asphalt, G paving, B cobble), damage (R scorch, G road paint, B dust)."""
    n = int(HALF * 2 * 4)
    c = -HALF + 0.125 + 0.25 * np.arange(n)
    X, Y = np.meshgrid(c, c)

    def up(field):
        """A 1 m ground-grid field sampled (bilinear) at the map's texels."""
        fx, fy = X + HALF, Y + HALF
        j0 = np.clip(np.floor(fx).astype(int), 0, GN - 2)
        i0 = np.clip(np.floor(fy).astype(int), 0, GN - 2)
        tx, ty = fx - j0, fy - i0
        return (field[i0, j0] * (1 - tx) + field[i0, j0 + 1] * tx) * (1 - ty) + (field[i0 + 1, j0] * (1 - tx) + field[i0 + 1, j0 + 1] * tx) * ty

    nd = blast_nd(X, Y)
    n_fine, n_mid, n_big = fbm(X, Y, 2.5, 2.0), fbm(X, Y, 9.0, 4.0), fbm(X, Y, 30.0, 6.0)
    ax, ay = np.abs(X), np.abs(Y)
    road = (ax < ROAD) | (ay < ROAD)
    walk = ((ax < EDGE) | (ay < EDGE)) & ~road
    heap, dst = up(H), up(dust)

    crater = np.clip((1.12 + (n_fine - 0.5) * 0.3 - nd) * 6.0, 0, 1)
    pothole = np.clip((n_mid * 0.6 + n_fine * 0.4 - 0.66) * 14.0, 0, 1)
    # The road's edge gives way where the kerb is gone.
    asphalt = road * (1 - crater) * (1 - pothole)

    yard = ~road & ~walk
    soil = yard * np.clip((n_mid - 0.42) * 5.0, 0, 1)
    dirt = np.clip(walk * 1.0 + yard * np.clip((0.5 - n_big) * 6.0, 0, 1) + crater + road * pothole + np.clip(heap * 2.0, 0, 1), 0, 1)
    rock = crater * np.clip((n_fine - 0.55) * 5.0, 0, 1)
    in_box = np.zeros_like(X, dtype=bool)
    for a, b, cc, d in boxes:
        in_box |= (X > a) & (X < cc) & (Y > b) & (Y < d)
    dirt = np.where(in_box, 1.0, dirt)

    scorch = np.clip(np.exp(-((nd - 1.0) / 0.75) ** 2) * (0.55 + 0.9 * n_fine) + (nd < 1.0) * 0.45, 0, 1)
    streak = vnoise(np.arctan2(Y - 3.0, X - 15.0) * 9.0, nd * 0.5, 1.0, 9.0)
    scorch = np.clip(scorch * (0.6 + 0.8 * streak), 0, 1)

    worn = np.clip((n_fine * 0.6 + n_mid * 0.4 - 0.36) * 5.0, 0, 1)
    lines = ((ax < 0.2) & (ay > EDGE + 1) & (np.mod(Y, 7.0) < 3.5)) | ((ay < 0.2) & (ax > EDGE + 1) & (np.mod(X, 7.0) < 3.5))
    lines |= ((np.abs(ax - (ROAD - 0.7)) < 0.14) & (ay > EDGE)) | ((np.abs(ay - (ROAD - 0.7)) < 0.14) & (ax > EDGE))
    cross = ((ay > ROAD + 0.8) & (ay < ROAD + 3.6) & (ax < ROAD - 0.6) & (np.mod(X, 1.5) < 0.75))
    cross |= ((ax > ROAD + 0.8) & (ax < ROAD + 3.6) & (ay < ROAD - 0.6) & (np.mod(Y, 1.5) < 0.75))
    paint_g = (lines | cross) * worn * asphalt
    dustm = np.clip(dst * 1.3 + heap, 0, 1) * (0.5 + 0.7 * n_fine)

    def save(name, r, g, b):
        img = np.stack([r, g, b], axis=-1).astype(np.float64)[::-1]   # row 0 = north... flipped below
        write_png(os.path.join(OUT_DIR, name), img)

    # Godot's z is -y: the map's top row (z = -HALF) is y = +HALF.
    save("ground_nature.png", soil, rock, dirt)
    save("ground_town.png", asphalt, np.zeros_like(X), np.zeros_like(X))
    save("ground_damage.png", scorch, paint_g, dustm)


def main():
    for ob in list(bpy.data.objects):
        bpy.data.objects.remove(ob)
    os.makedirs(OUT_DIR, exist_ok=True)
    rng = random.Random(1999)
    smooth_mesh("ground", GX, GY, GROUND, "ground")
    heap_cells, boxes = [], []
    for idx, (x0, y0, nx, ny, storeys, style) in enumerate(lots(rng)):
        boxes.append(building(idx, x0, y0, nx, ny, storeys, style, rng, heap_cells))
    H, dust = rubble(heap_cells, boxes, rng)
    sidewalks(rng)
    street(boxes, rng)
    paint(H, dust, boxes)
    out = os.path.join(OUT_DIR, "city_slice.glb")
    bpy.ops.export_scene.gltf(filepath=os.path.abspath(out), export_format="GLB", export_yup=True,
                              export_vertex_color="MATERIAL", export_all_vertex_colors=False,
                              export_active_vertex_color_when_no_material=True, export_texcoords=True,
                              export_normals=True, export_apply=True)
    print("wrote", out)


if __name__ == "__main__":
    main()
