"""Reshapes the quarry's ground: the heights only, off the protected places.

    python tools/quarry/reshape_native.py <work dir> <masks.png> [key=value ...]

Reads height_*.bin from <work dir> (repaint_native.gd --export) and the
protection from the red channel of <masks.png> (sculpt_terrain3d.gd --dry
protect_floors=0 --masks <png>, windowed so it knows the dressing too).
Writes new_height_*.bin there, and reshape.png, a before and after hillshade.

In order:
  1. Hills: the land around the basin is rebuilt as ridges and worn into
     valleys by running water (stream power on a priority-flood network), out
     to the edge of the map. The rim stays shut: nothing is cut through it.
  2. Outline: walls, banks and floors are pushed about sideways, so nothing is
     a circle, a ribbon or a rectangle.
  3. Joints: the rock is cut into blocks, and each block's piece of the face
     stands forward or back, so cliffs get buttresses, recesses and corners.
  4. Ledges: worked benches, each block's at its own height.
  5. Gullies: water's paths cut into the open slopes.
  6. Rubble banked against the feet of the cliffs.
  7. Swells and uneven ground.
  8. Small shape, 8 cm at most and on the protected paths and camp too: trodden
     hollows with a bank each side, wheel troughs, bumps.
"""
import heapq
import os
import sys

import numpy as np
from PIL import Image
from scipy import ndimage as ndi
from scipy.spatial import cKDTree

R, S = 256, 0.25                      # texels a region side, metres a texel
XS, ZS = range(-1, 2), range(-2, 2)   # region locations
SHAPE = (len(ZS) * R, len(XS) * R)

P = dict(
    ridge=3.2, ridge_m=30.0, swell_hill=3.5,   # the hills' ridges, and their skyline
    cut=1.1, ages=14, rim=5.0,        # how much water cut, in how many steps; metres of rim kept
    warp=3.2, warp_m=22.0,            # sideways push, and its size
    face0=0.50, face1=0.95,           # slope where ground counts as rock face
    block=6.5, push=2.4,              # big joints: spacing, how far blocks stand out
    chip=2.2, chip_push=0.6,          # small joints
    ledge=0.9, bed0=2.0, bed1=3.6, riser=0.45,
    gully=0.6, rubble=1.5, rubble_m=5.0,
    small=1.0, roots=0.25, swell=0.55, swell_m=16.0, uneven=0.2, rough=0.04,
    soft=0.22,                        # metres of smoothing, so edges aren't saw teeth
    crown=1.1,                        # metres a block on a cliff's top stands proud or has dropped
    bank=1.35,                        # gentlest rise of the stream's slumped banks (53 deg: not walkable)
    ease=5.0,                         # metres over which changes fade in off a protected place
    max_delta=8.0, seed=11)           # max_delta is for the basin; the hills are free


FLOOR = -6.0  # the pit's
# The town path and the camp road, as the bake lays them.
PATHS = [[(66, 9), (65, 18), (62, 27), (52, 34), (40, 36), (30, 34), (22, 33)],
         [(66, -20), (66.6, -28), (64.6, -38), (67, -48), (69, -61), (70.5, -78)]]
# Blocks quarried out of the pit's wall: middle x, z, size, turn, floor height.
CUTS = [(-16.5, -41.0, 9.0, 7.0, 0.25, FLOOR), (-10.5, -62.0, 10.0, 8.0, -0.2, FLOOR), (-15.0, -66.5, 8.0, 7.0, -0.2, FLOOR + 2.4),
        (9.5, -64.0, 9.0, 6.0, 0.12, FLOOR + 2.4)]
FILLS = [(-6.0, -59.2, 8.5, 7.0, 0.08, -3.0), (5.6, -59.6, 6.0, 5.6, -0.12, -4.4), (-5.8, -35.6, 10.0, 7.4, -0.08, -3.5),
         (0.6, -35.8, 5.0, 4.6, 0.15, -4.7)]
# As bake_goblin_quarry.gd has them.
STREAM = [(-40, -17), (-28, -22), (-14, -25.5), (0, -26), (10, -24.5), (17.5, -23.4)]
GULLY_HW = 2.6
CAMP_O, CAMP_HALF = (66, -6), 15
# The paths' middles, as the bake has them.
ELDERS = [(80.35, -35.92), (57.99, -68.86), (73.35, 24.42), (-14.22, -10.99), (-26.86, 32.67)]  # the Trunk colliders
WALKED = [[(2, 22), (8, 0), (13, -20), (15.5, -33.5)],
         [(9.5, -50), (5, -48.5), (0, -46.5), (-7, -48), (-12.5, -50)],
         [(15.5, -31), (24, -32.5), (34, -31.5), (46, -32), (57, -33), (64.9, -36)],
         [(66, -20), (66.6, -28), (64.6, -38), (67, -48), (69, -61), (70.5, -78)],
         [(66, 9), (65, 18), (62, 27), (52, 34), (40, 36), (30, 34), (22, 33)]]


def ss(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def blur(a, m):
    return ndi.gaussian_filter(a, m / S, mode="nearest")


def slope(h):
    gz, gx = np.gradient(h, S)
    return np.hypot(gx, gz)


def noise(rng, metres, octaves=3):
    """About -1..1, features about `metres` across."""
    out = np.zeros(SHAPE)
    for o in range(octaves):
        n = ndi.gaussian_filter(rng.standard_normal(SHAPE), max(metres / 2 ** o / S / 4, 0.4))
        out += n / n.std() * 0.5 ** o
    return np.clip(out / out.std() / 2, -1.2, 1.2)


def cells(rng, size, stretch, angle, wobble):
    """Voronoi blocks: an index per texel, and the block count."""
    zz, xx = np.mgrid[0:SHAPE[0], 0:SHAPE[1]] * S
    xx, zz = xx + wobble * noise(rng, size * 1.5, 2), zz + wobble * noise(rng, size * 1.5, 2)
    c, s = np.cos(angle), np.sin(angle)
    u, v = (c * xx + s * zz) / stretch, -s * xx + c * zz
    n = int((np.ptp(u) / size + 2) * (np.ptp(v) / size + 2))
    pts = np.column_stack([rng.uniform(u.min(), u.max(), n), rng.uniform(v.min(), v.max(), n)])
    return cKDTree(pts).query(np.column_stack([u.ravel(), v.ravel()]))[1].reshape(SHAPE), n


def runoff(h):
    """How much ground drains through each texel (steepest of eight)."""
    nz, nx = h.shape
    pad = np.pad(h, 1, constant_values=1e9)
    best, to = np.zeros(h.shape), np.full(h.shape, -1, np.int64)
    idx = np.pad(np.arange(h.size).reshape(h.shape), 1)
    for dz in (-1, 0, 1):
        for dx in (-1, 0, 1):
            if dz or dx:
                sl = (slice(1 + dz, 1 + dz + nz), slice(1 + dx, 1 + dx + nx))
                drop = (h - pad[sl]) / np.hypot(dz, dx)
                m = drop > best
                best[m], to[m] = drop[m], idx[sl][m]
    acc, to = [1.0] * h.size, to.ravel().tolist()
    for i in np.argsort(-h, axis=None).tolist():
        if to[i] >= 0:
            acc[to[i]] += acc[i]
    return np.array(acc).reshape(h.shape)


def basin(h):
    """The quarry's floors and the walls between them: everything inside the rim."""
    low = slope(blur(h, 1.0)) < 0.45
    lab, _ = ndi.label(low & (h < 6.0))
    at = lambda x, z: lab[int((z + 128) / S), int((x + 64) / S)]
    inside = np.isin(lab, [i for i in {at(66, -6), at(0, 10), at(-20, -66), at(0, -47)} if i])
    inside = ndi.binary_closing(np.pad(inside, 40), iterations=36)[40:-40, 40:-40]
    return ndi.binary_fill_holes(inside)


def wear(h, fixed, cut, ages):
    """Running water: each texel drains to its lowest neighbour nearer the way
    out and is cut towards it, the faster the more ground drains through it."""
    nz, nx = h.shape
    cell, dt = S * 2, cut / ages
    around = [(dz * nx + dx, cell * np.hypot(dz, dx)) for dz in (-1, 0, 1) for dx in (-1, 0, 1) if dz or dx]
    edge = np.zeros(h.shape, bool)
    edge[0], edge[-1], edge[:, 0], edge[:, -1] = True, True, True, True
    out = (fixed | edge).ravel().tolist()
    side = edge.ravel().tolist()
    for _ in range(ages):
        v = h.ravel().tolist()
        seen, done = out[:], [False] * len(v)
        heap = [(v[i], i) for i in range(len(v)) if out[i]]
        heapq.heapify(heap)
        order, to, far = [], [-1] * len(v), [1.0] * len(v)
        while heap:
            f, i = heapq.heappop(heap)
            done[i] = True
            if not out[i]:
                best = None
                for d, m in around:
                    if done[i + d]:
                        g = (v[i] - v[i + d]) / m
                        if best is None or g > best:
                            best, to[i], far[i] = g, i + d, m
                order.append(i)
            if side[i]:
                continue
            for d, _m in around:
                if not seen[i + d]:
                    seen[i + d] = True
                    heapq.heappush(heap, (max(f, v[i + d]), i + d))
        acc = [cell * cell] * len(v)
        for i in reversed(order):
            acc[to[i]] += acc[i]
        for i in order:
            r = to[i]
            if v[i] > v[r]:
                k = dt * acc[i] ** 0.45 / far[i]
                v[i] = (v[i] + k * v[r]) / (1 + k)
        n = np.array(v).reshape(h.shape)
        h = np.where(fixed, h, ndi.gaussian_filter(n, 0.45))
    return h


def shade(h):
    gz, gx = np.gradient(h, S)
    n = np.sqrt(gx * gx + gz * gz + 1)
    return np.clip((gx * 0.55 + gz * 0.45 + 0.7) / n, 0, 1) * 255


def along(xx, zz, line):
    """Distance to a line of points."""
    sd = np.full(xx.shape, 1e9)
    for (ax, az), (bx, bz) in zip(line, line[1:]):
        vx, vz = bx - ax, bz - az
        t = np.clip(((xx - ax) * vx + (zz - az) * vz) / (vx * vx + vz * vz), 0, 1)
        sd = np.minimum(sd, np.hypot(xx - ax - vx * t, zz - az - vz * t))
    return sd


def main():
    d, mask = sys.argv[1], sys.argv[2]
    for a in sys.argv[3:]:
        k, v = a.split("=")
        assert k in P, k
        P[k] = float(v)
    rng = np.random.default_rng(int(P["seed"]))
    H = np.zeros(SHAPE)
    for x in XS:
        for z in ZS:
            H[(z - ZS[0]) * R:(z - ZS[0] + 1) * R, (x - XS[0]) * R:(x - XS[0] + 1) * R] = \
                np.fromfile(os.path.join(d, f"height_{x}_{z}.bin"), "<f4").reshape(R, R)
    prot = np.asarray(Image.open(mask))[..., 0] / 255.0
    assert prot.shape == SHAPE, prot.shape
    free = 1 - prot
    ease = ss(0, P["ease"], ndi.distance_transform_edt(prot < 0.02) * S)
    old = H

    # 1. Hills.
    inside = basin(H)
    out_m = ndi.distance_transform_edt(~inside) * S
    hill = ss(P["rim"], P["rim"] + 7, out_m) * ease
    # Beyond the old mesh the region data is its edge row dragged out: cut loose.
    zz, xx = np.mgrid[0:SHAPE[0], 0:SHAPE[1]] * S + np.array([-128.0, -64.0])[:, None, None]
    beyond = np.maximum(np.maximum(-108 - zz, zz - 80), 0)
    far = ss(8, 40, out_m)
    land = blur(H, 5) * (1 - ss(0, 10, beyond)) + 14.0 * ss(0, 10, beyond)
    ridged = 1 - 2 * np.abs(noise(rng, P["ridge_m"], 2))
    land = land + P["ridge"] * (0.4 + 0.6 * far) * ridged + P["swell_hill"] * far * noise(rng, 70, 1)
    start = H + (land - H) * hill
    worn = wear(start[::2, ::2], (hill[::2, ::2] < 0.02), P["cut"], int(P["ages"]))
    worn = ndi.zoom(worn, 2, order=1, mode="nearest", grid_mode=True)
    H = H + (worn + 0.18 * noise(rng, 3, 3) - H) * hill

    # 2. Outline.
    # A low bank with a path running down it is earth, not rock: it stays where
    # the path is (moved, it left the path standing as a strip), and gets no ledges.
    form = blur(H, 0.5)
    low = 1 - ss(2.8, 4.5, ndi.maximum_filter(form, int(10 / S)) - ndi.minimum_filter(form, int(10 / S)))
    earth = blur(low * ss(15, 8, np.minimum.reduce([along(xx, zz, path) for path in PATHS])), 1.5)
    wx, wz = (P["warp"] * noise(rng, P["warp_m"], 3) * ease * (1 - earth) for _ in "xz")
    iz, ix = np.mgrid[0:SHAPE[0], 0:SHAPE[1]].astype(float)
    H = ndi.map_coordinates(H, [iz + wz / S, ix + wx / S], order=1, mode="nearest")

    # 2b. Cuts: where stone was taken out in blocks, squared off and stepped.
    for x0, z0, w, deep, turn, floor in CUTS:
        c, s = np.cos(turn), np.sin(turn)
        dx = xx - x0 + 0.5 * noise(rng, 5, 2)
        dz = zz - z0 + 0.5 * noise(rng, 5, 2)
        side = np.maximum(np.abs(dx * c + dz * s) - w / 2, np.abs(dz * c - dx * s) - deep / 2)
        H = H + (np.minimum(H, floor + 0.15 * noise(rng, 3, 2)) - H) * ss(0.5, -0.3, side)

    # 2c. The stream's banks, slumped: the foot stays, the top lies back. Never
    # gentler than `bank`, so the gully still stops whoever it stopped.
    sd = along(xx, zz, STREAM)
    bed = ndi.minimum_filter(blur(H, 0.4), int(7 / S))
    lie = P["bank"] + 2.6 * ss(-0.6, 1.0, noise(rng, 8, 2))
    slump = bed + (sd - GULLY_HW + 0.3 * noise(rng, 2, 2)) * lie
    H = np.where((sd > GULLY_HW) & (sd < 8), np.minimum(H, np.maximum(slump, bed)), H)

    # The face, and the strip above and below it that moves with it.
    form = blur(H, 0.5)
    g = slope(form)
    face = ss(P["face0"], P["face1"], g)
    relief = ndi.maximum_filter(form, int(5 / S)) - ndi.minimum_filter(form, int(5 / S))
    tall = ss(1.2, 2.8, relief)
    face = face * (1 - earth)
    zone = np.clip(blur(face * tall, 1.2) * 2.2, 0, 1)

    # 3. Joints: each block reads the ground a step up or down the fall line.
    smooth = blur(H, 1.5)
    gz, gx = np.gradient(smooth, S)
    gl = np.hypot(gx, gz) + 1e-6
    big, nb = cells(rng, P["block"], 1.6, 0.6, 0.8)
    small, ns = cells(rng, P["chip"], 1.4, -0.5, 0.3)
    step = P["push"] * rng.uniform(-1, 1, nb)[big] + P["chip_push"] * rng.uniform(-1, 1, ns)[small]
    step *= zone * ease
    h = ndi.map_coordinates(H, [iz + step * gz / gl / S, ix + step * gx / gl / S], order=1, mode="nearest")

    # Blocks along a cliff's top stand or have dropped, each as a piece.
    crown = np.clip(blur(zone, 1.5) * 1.6, 0, 1) * ss(0.3, 1.2, form - blur(H, 5))
    h = h + P["crown"] * blur(rng.uniform(-1, 0.5, nb)[big] + 0.4 * rng.uniform(-1, 1, ns)[small], 0.2) * crown * ease

    # 4. Ledges, where a bed is at least about four texels deep in plan.
    hs = blur(h, 0.4)
    bed = P["bed0"] + (P["bed1"] - P["bed0"]) * (0.5 + 0.5 * np.clip(noise(rng, 45, 1), -1, 1))
    off = 0.05 * (np.arange(SHAPE[1])[None, :] * S * 0.8 + np.arange(SHAPE[0])[:, None] * S * 0.6)
    off = off + 0.5 * noise(rng, 14, 2) + 0.35 * rng.uniform(-1, 1, nb)[big]
    x = (hs + off) / bed
    c = np.floor(x)
    stepped = (c + ss(1 - P["riser"], 1, x - c)) * bed - off + (h - hs) * 0.5
    fits = ss(0.8, 1.4, bed / np.maximum(slope(blur(h, 1.0)), 0.3))
    h = h + (stepped - h) * P["ledge"] * zone * fits

    # 5. Gullies.
    acc = runoff(H + 0.15 * noise(rng, 2.5, 2))
    wash = blur(ss(np.log(60), np.log(2500), np.log(acc)), 0.35)
    h = h - P["gully"] * np.clip(wash * 1.6, 0, 1) * ss(0.10, 0.30, g) * (1 - 0.5 * face)

    # 6. Rubble: banked highest against the rock, gone rubble_m out.
    rock = (face * tall) > 0.6
    away = ndi.distance_transform_edt(~rock) * S
    below = ss(0.3, 1.6, ndi.maximum_filter(form, int(3 / S)) - form) * ss(1.6, 0.3, form - ndi.minimum_filter(form, int(3 / S)))
    fans = ss(-0.2, 0.7, noise(rng, 7, 2))
    h = h + P["rubble"] * np.clip(1 - away / P["rubble_m"], 0, 1) ** 1.6 * below * fans * (0.85 + 0.15 * noise(rng, 0.9, 1))

    # 7. Swells and uneven ground.
    h = h + P["swell"] * noise(rng, P["swell_m"], 2) * (1 - 0.7 * face) * ease
    h = h + (P["uneven"] * noise(rng, 6, 3) + P["rough"] * noise(rng, 1.1, 2)) * (1 - 0.6 * face)

    h = blur(h, P["soft"])
    delta = h - old
    delta = np.where(inside, np.clip(delta, -P["max_delta"], P["max_delta"]), delta) * free
    # Stone left standing around the two ledges, so each is a step of the face
    # and not a drum beside it. It only ever adds, up to the ledge's own top, so
    # it goes on past the protection: that was what kept the drums.
    solid = old + delta
    for x0, z0, w, deep, turn, top in FILLS:
        c, s_ = np.cos(turn), np.sin(turn)
        dx = xx - x0 + 0.7 * noise(rng, 4, 3)
        dz = zz - z0 + 0.7 * noise(rng, 4, 3)
        side = np.maximum(np.abs(dx * c + dz * s_) - w / 2, np.abs(dz * c - dx * s_) - deep / 2)
        # A sharp edge: softer than this, the route from the town to the camp runs past the pathfinder's search limit.
        solid = solid + (np.maximum(solid, top + 0.12 * noise(rng, 3, 2)) - solid) * ss(0.15, -0.15, side)
    # 8. Small shape. Kept off whatever stands on the rest of the protected ground.
    rng = np.random.default_rng(int(P["seed"]) + 8)
    bend = np.stack([noise(rng, 8, 2), noise(rng, 8, 2)]) * 1.2
    bend.astype("<f4").tofile(os.path.join(d, "bend.bin"))  # the paint follows the same bends
    path = np.minimum.reduce([along(xx + bend[0], zz + bend[1], n) for n in WALKED])
    camp = np.maximum(np.abs(xx - CAMP_O[0]), np.abs(zz - CAMP_O[1])) - CAMP_HALF
    where = np.maximum.reduce([free, ss(3.2, 2.0, path), ss(0.5, -0.5, camp)]) * ss(0.7, 0.4, slope(blur(solid, 0.6)))
    onpath = ss(0.2, 0.8, 0.5 + 0.5 * noise(rng, 9, 2)) * 0.6 + 0.4
    small = onpath * (-0.07 * ss(1.5, 0.5, path) + 0.07 * ss(0.5, 0.0, np.abs(path - 1.9)) * (0.5 + 0.5 * noise(rng, 2.5, 2)))
    small = small - 0.05 * ss(0.28, 0.08, np.abs(path - 0.75)) * ss(-0.3, 0.5, noise(rng, 6, 2))
    small = small + (0.05 * noise(rng, 5, 2) + 0.02 * noise(rng, 1.4, 1)) * (1 - 0.5 * ss(2.0, 1.0, path)) * (1 + 0.8 * free)
    lim = 0.08 + 0.10 * free
    tree = np.minimum.reduce([np.hypot(xx - x, zz - z) for x, z in ELDERS])
    where = where * ss(5.5, 8.0, tree)
    solid = solid + P["small"] * np.clip(small, -lim, lim) * where
    # Soil banked round the big trees' roots, whose undersides are open. Level at
    # the trunk, which sits by the height there.
    solid = solid + P["roots"] * ss(1.2, 2.4, tree) * ss(7.5, 5.0, tree)
    delta = solid - old
    out, H = old + delta, old
    for x in XS:
        for z in ZS:
            out[(z - ZS[0]) * R:(z - ZS[0] + 1) * R, (x - XS[0]) * R:(x - XS[0] + 1) * R].astype("<f4").tofile(
                os.path.join(d, f"new_height_{x}_{z}.bin"))
    Image.fromarray(np.hstack([shade(H), shade(out), np.maximum(prot, inside * 0.4) * 255]).astype(np.uint8)).save(os.path.join(d, "reshape.png"))
    print(f"reshape: {np.mean(np.abs(delta) > 0.01):.0%} of the ground moved, most {np.abs(delta).max():.2f} m, "
          f"{np.mean(prot >= 0.999):.0%} protected, over 45 deg {np.mean(slope(H) > 1):.1%} -> {np.mean(slope(out) > 1):.1%}")


main()
