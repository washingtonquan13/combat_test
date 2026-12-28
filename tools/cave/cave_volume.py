"""Builds the spider cave: its rock as a mesh, its floor as a height map.

The cave is a sinkhole. You come out of the entrance tunnel high on its
south side, on a balcony over the Well: a round chamber six metres deep,
with a hole in its roof and the fallen roof in a mound under it. The spiders'
nest is across from you at your own height. Four ways lead on:

    bridge   straight over to the nest: rock left standing, narrow, open to
             a shove on both sides, and near enough the mound to jump down
    shelf    down round the west wall to the floor
    passage  from the entrance tunnel, unseen, down to the grotto under the
             balcony
    ramp     from the floor's east side up to the nest

so every place has two ways in and the high ground can be taken from behind.

It is a signed distance field sampled on a grid: negative where there is
air, positive in rock. Air is a smooth union of a few shapes, cut off below
by a floor height field and broken up with noise, with the bridge and two
columns standing in it. Then the
rock is weathered: it breaks along tilted beds into blocks that stand out or
have fallen away (`weather`), and fallen blocks lie along the walls' feet
(`rubble`). Surface nets turns the field into a mesh: a vertex per grid cell
the surface passes through, placed at the mean of the cell's edge crossings,
and a quad for every grid edge the surface crosses.

The floor you walk on is Terrain3D's (`ground`): a height map with paint, on
Terrain3D's own 0.25 m grid. The rock goes on SINK below it, so the two meet
where they happen to cross, and the height map banks up against the walls.
Cliffs are rock; the height map steps up behind their faces. A height map has
one floor at each spot, so where one lies over another (the bridge, the
balcony over the grotto) the upper one is rock.

Faces point into the air. Seen from outside the cave (the CRPG camera sits
above the ceiling) every face is a back face: culled when drawn and, being
a one-sided trimesh, passed through by rays, so the camera looks straight
into the chamber. The floor has holes under the rock for the same reason.

Where air reaches the edge of the grid the surface stops, leaving a hole:
only the skylight shaft does, so it opens to the sky.

Writes little-endian binaries the Godot bake reads:
    verts.bin    float32 x,y,z per vertex
    normals.bin  float32 x,y,z per vertex (into the air)
    ao.bin       float32 per vertex: 1 open, 0 tucked into a crevice
    masks.bin    float32 x4 per vertex, the rock's shape for the shader to
                 paint by: hollow (above 0.5) or crest (below 0.5) against
                 the rock a stride away; runoff, how much seeping water
                 passes down through here, 0..1; how open the air is
                 several metres out, 1 open, 0 the back of an alcove; and
                 metres above the floor
    index.bin    int32, three per triangle, Godot's clockwise front faces
    height.bin, control.bin, color.bin
                 float32, uint32, 4 x uint8: GROUND_N squared, rows along
                 z, the first at GROUND_LO: Terrain3D's three maps
    webs.bin     float32 x3 per 0.25 m cell of web: key x, floor y, key z
    piece.bin    uint8 per triangle: 0 the walls, 1.. a column, 255 the
                 lids behind the columns (drawn, not solid)
    mouth.bin    float32 x2: the way out's outline at MOUTH_Z
    litter_<name>.bin
                 float32 x12 per loose stone: a Transform3D, rows first

    python -I tools/cave/cave_volume.py <out_dir> [--cell 0.2] [--seed 7]
"""

import argparse
import os
import time

import numpy as np
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components
from scipy import ndimage, sparse
from scipy.spatial import cKDTree

# Grid bounds in metres (the cave's own space; the area scene uses it as is).
LO = np.array([-24.0, -9.0, -40.0])
HI = np.array([24.0, 15.0, 34.0])

DEEP = -6.0   # the Well's floor; the balcony, the bridge and the nest are at 0

# Terrain3D's grid: 2 x 2 regions of 256 vertices, 0.25 m apart.
GROUND_LO = -64.0
GROUND_STEP = 0.25
GROUND_N = 512
SINK = 0.45  # how far the rock carries on below the floor
# Texture ids: the order of SLOTS in bake_spider_cave.gd.
ROCK, EARTH, GRAVEL, STONES, SCREE, MUD, PEBBLES = range(7)


def smin(a, b, k):
    h = np.clip(0.5 + 0.5 * (b - a) / k, 0.0, 1.0)
    return b * (1 - h) + a * h - k * h * (1 - h)


def ellipsoid(p, c, r):
    q = (p - c) / r
    return (np.sqrt((q * q).sum(-1)) - 1.0) * r.min()


def capsule(p, a, b, ra, rb):
    # A tube from a to b whose radius goes from ra to rb.
    ab = b - a
    t = np.clip(((p - a) * ab).sum(-1) / (ab @ ab), 0.0, 1.0)
    near = a + t[..., None] * ab
    return np.sqrt(((p - near) ** 2).sum(-1)) - (ra + (rb - ra) * t)


def noise(shape, cell, scale, rng):
    # Smooth value noise with features about `scale` metres across.
    n = np.maximum((np.array(shape) * cell / scale).astype(int) + 4, 4)
    coarse = rng.standard_normal(n)
    coords = [np.linspace(1, n[i] - 3, shape[i]) for i in range(3)]
    grid = np.meshgrid(*coords, indexing="ij")
    return ndimage.map_coordinates(coarse, grid, order=3, mode="nearest")


# The ways, as x, y, z of their floors.
TUNNEL = [(0.0, 0.0, 29.0), (0.0, 0.0, 22.0), (-3.0, 0.0, 15.0), (-1.0, 0.0, 7.0)]
SHELF = [(-7.0, 0.0, 4.5), (-11.5, -0.9, 0.5), (-13.2, -2.4, -6.0), (-11.8, -4.2, -12.5), (-7.0, DEEP, -17.0)]
PASSAGE = [(-1.5, 0.0, 18.0), (4.5, -0.6, 17.0), (9.5, -2.4, 13.0), (10.5, -4.6, 7.5), (7.0, DEEP, 3.0)]
RAMP = [(9.0, DEEP, -3.0), (12.6, -4.2, -8.0), (11.8, -2.0, -14.5), (7.0, 0.0, -20.5)]
BRIDGE = [(2.5, 0.0, 4.5), (3.6, -0.35, -2.0), (3.6, -0.45, -8.0), (2.2, -0.2, -14.0), (1.5, 0.0, -20.5)]
MOUND = (-3.5, -8.5)
# Rock from floor to roof, out in the Well: x, z, radius. Each is a piece of
# its own above STUMP, for the camera to fade when it hides someone.
COLUMNS = [(8.3, -9.0, 1.1), (-7.6, -1.5, 1.2)]
STUMP = 0.2
# Where the tunnel opens on the quarry: the rock is cut off here, and
# outside_view.gd fills the gap with what is out there.
MOUTH_Z = 29.6
GROTTO = np.array([3.5, DEEP + 1.2, 3.6]), np.array([6.5, 2.5, 4.6])


def way(x, z, pts):
    """Distance in xz to a way, and its floor's height at the nearest point."""
    pts = np.asarray(pts, float)
    best, high = np.full(x.shape, np.inf), np.zeros(x.shape)
    for a, b in zip(pts[:-1], pts[1:]):
        ab = b - a
        t = np.clip(((x - a[0]) * ab[0] + (z - a[2]) * ab[2]) / (ab[0] ** 2 + ab[2] ** 2), 0, 1)
        d = np.hypot(x - a[0] - t * ab[0], z - a[2] - t * ab[2])
        high = np.where(d < best, a[1] + t * ab[1], high)
        best = np.minimum(best, d)
    return best, high


def floor_height(x, z, mound=True):
    """The highest floor at each spot, without the bridge."""
    # The Well, dished, with the fallen roof in the middle of it.
    r = np.hypot(x - MOUND[0], (z - MOUND[1]) * 1.1)
    r = r * (1 + 0.10 * np.sin(np.arctan2(z - MOUND[1], x - MOUND[0]) * 3 + 0.7))
    h = DEEP + 3.4 * smooth(7.6, 0.8, r) * mound
    # Broad ledges with a cliff on their open side.
    wobble = 0.5 * np.sin(z * 0.9) + 0.35 * np.sin(z * 0.37 + 2.0)
    for pts, half in ((SHELF, 1.9), (RAMP, 2.0)):
        d, y = way(x, z, pts)
        outer = np.sign(x) * x > np.sign(x) * np.interp(z, *zip(*sorted((p[2], p[0]) for p in pts)))
        edge = np.where(outer, 6.0, half + wobble * 0.5)
        h = np.maximum(h, DEEP + (y - DEEP) * smooth(edge + 0.5, edge, d))
    # The south side with the balcony, and the nest's side.
    lip = 2.6 + 0.7 * np.sin(x * 0.55) + 0.35 * np.sin(x * 1.7 + 1.0)
    h = np.maximum(h, DEEP - DEEP * smooth(lip - 0.5, lip, z))
    sill = -20.4 + 0.6 * np.sin(x * 0.6 + 2.0) + 0.3 * np.sin(x * 1.5)
    h = np.maximum(h, DEEP - DEEP * smooth(sill + 0.5, sill, z) * smooth(12.5, 11.5, np.abs(x - 2.0)))
    # The passage is cut down into the south side.
    d, y = way(x, z, PASSAGE)
    return np.where((d < 3.2) & (z > 2.6) & (y < -0.02), np.minimum(h, y), h)


def column_radius(r, y):
    return r * (0.8 + 0.55 * ((y - 1.0) / 7.5) ** 2)


def build_field(cell, seed):
    rng = np.random.default_rng(seed)
    axes = [np.arange(LO[i], HI[i] + 1e-6, cell) for i in range(3)]
    shape = tuple(len(a) for a in axes)
    X, Y, Z = np.meshgrid(*axes, indexing="ij")
    P = np.stack([X, Y, Z], -1)
    print("grid", shape, "%.1fM cells" % (np.prod(shape) / 1e6))

    def tube(d, pts, r, up, k):
        for a, b in zip(pts[:-1], pts[1:]):
            d = smin(d, capsule(P, np.array(a) + [0, up, 0], np.array(b) + [0, up, 0], r, r), k)
        return d

    d = ellipsoid(P, np.array([0.0, -1.0, -8.0]), np.array([16.0, 10.5, 14.0]))
    d = smin(d, ellipsoid(P, np.array([2.0, 0.8, -26.5]), np.array([8.5, 5.0, 7.0])), 2.0)
    d = tube(d, TUNNEL, 2.9, 1.2, 1.5)
    # The balcony's own air: wider than the tunnel, lower than the Well.
    d = smin(d, ellipsoid(P, np.array([-1.5, 1.0, 5.0]), np.array([9.0, 4.6, 5.5])), 2.0)
    d = tube(d, SHELF[1:], 2.6, 1.6, 1.5)
    d = tube(d, RAMP, 2.6, 1.6, 1.5)
    d = tube(d, PASSAGE, 2.2, 1.6, 0.8)
    # The hole in the roof.
    d = smin(d, capsule(P, np.array([-3.0, 7.0, -9.0]), np.array([-1.5, 18.0, -10.5]), 3.6, 2.5), 1.5)

    # Columns: waisted, wide at foot and roof.
    for cx, cz, r in COLUMNS:
        rad = column_radius(r, Y)
        d = -smin(-d, np.hypot(X - cx - 0.12 * (Y - 1), Z - cz) - rad, 1.2)

    # Noise on walls and roof, kept off the floor so it stays walkable.
    n = noise(shape, cell, 6.0, rng) * 0.7 + noise(shape, cell, 2.5, rng) * 0.3 + noise(shape, cell, 1.0, rng) * 0.12
    floor_bump = (noise((shape[0], 1, shape[2]), cell, 4.0, rng) * 0.12)[:, 0, :]
    # The floor is sampled at a jittered spot per voxel, so the cliffs are
    # broken rock rather than straight walls, while flat floor stays flat.
    jx = noise(shape, cell, 1.8, rng) * 0.5
    jz = noise(shape, cell, 1.8, rng) * 0.5
    gx, gz = X[:, 0, :], Z[:, 0, :]
    flat = floor_height(gx, gz)
    tops = floor_height(gx, gz, False)  # the mound is a slope, not a cliff
    reach = 2 * int(round(2.3 / cell)) + 1
    # The rock's own floor is SINK under the one that is walked on, except
    # along the top of a cliff and over the grotto: there it is walked on.
    over = ((gx - GROTTO[0][0]) / (GROTTO[1][0] + 1.4)) ** 2 + ((gz - GROTTO[0][2]) / (GROTTO[1][2] + 1.4)) ** 2 < 1
    rim = (tops - ndimage.minimum_filter(tops, reach) > 0.9) | (over & (flat > -0.5))
    rim = np.clip(ndimage.gaussian_filter(rim.astype(float), 0.25 / cell) * 1.6, 0, 1)
    at = [(X + jx - LO[0]) / cell, (Z + jz - LO[2]) / cell]
    fh = ndimage.map_coordinates(flat + floor_bump, at, order=1, mode="nearest")
    sink = SINK * (1 - ndimage.map_coordinates(rim, at, order=1, mode="nearest"))
    del jx, jz, at
    above = Y - fh
    d = (d + n * np.clip((above - 0.4) / 1.6, 0.0, 1.0)).astype(np.float32)
    # Roofs break less: seen from above, past their back faces, every lip that
    # looks up hangs in the air as a shard.
    roof = smooth(-0.35, 0.25, np.gradient(d, cell, axis=1)) * smooth(1.6, 3.0, above)
    d -= weather(d, axes, cell, rng) * (1 - 0.95 * roof).astype(np.float32)
    del roof
    cut = above + sink
    steep = (tops - ndimage.minimum_filter(tops, reach) > 0.9)[:, None, :]
    cliff = weather(-cut.astype(np.float32), axes, cell, rng) * smooth(0.45, 1.1, -above) * steep
    d = np.maximum(d, -cut - cliff)
    # The grotto, under the balcony.
    hollow = np.maximum(ellipsoid(P, *GROTTO) + n * 0.5, DEEP - SINK - Y)
    hollow = np.where(Y > -1.5, 1.0, hollow)  # leaves a roof the balcony can stand on
    d = np.minimum(d, hollow)
    # The bridge: flat-topped, thin and narrow in the middle, thick at its ends.
    off, top = way(X, Z, BRIDGE)
    # Its ends go down under the ground they lead to.
    top = top + floor_bump[:, None, :] - 0.55 * (smooth(-20.4, -21.4, Z) + smooth(3.2, 4.6, Z))
    along = np.clip((Z + 20.0) / 24.0, 0, 1)
    ends = (2 * along - 1) ** 2
    half = 1.15 + 1.5 * ends ** 2 + 0.25 * n
    # Thinner where it meets the balcony: the grotto is right under there.
    thick = 1.1 + np.where(along > 0.5, 1.0, 2.6) * ends ** 2
    y = Y - top
    under = np.sqrt((off / half) ** 2 + (np.minimum(y, 0) / thick) ** 2) - 1
    span = np.maximum(under * np.minimum(half, thick), y - 0.06 * n)
    span = np.maximum(span, np.maximum(Z - 5.0, -21.5 - Z))
    span = span.astype(np.float32)
    span += weather(span, axes, cell, rng) * 0.6 * smooth(-0.45, -1.0, y)
    d = np.maximum(d, -span)
    return d.astype(np.float32), axes, floor_bump


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def weather(d, axes, cell, rng):
    """How much rock has fallen away, in metres, near the surface of `d`.
    The rock is split into blocks along beds that dip a few degrees; each
    block's face sits at its own depth and leans its own way, with a crack
    where two meet. Big blocks, then small ones across them."""
    near = np.nonzero(np.abs(d) < 1.4)
    p = np.stack([axes[i][near[i]] for i in range(3)], 1)
    dip = np.radians(9.0)
    p = np.stack([p[:, 0] * np.cos(dip) + p[:, 1] * np.sin(dip),
                  -p[:, 0] * np.sin(dip) + p[:, 1] * np.cos(dip) + p[:, 2] * 0.06, p[:, 2]], 1)
    gone = np.zeros(len(p))
    for size, depth, lean, crack in [((2.6, 1.15, 2.2), 0.42, 0.16, 0.16), ((0.95, 0.5, 0.85), 0.17, 0.14, 0.07)]:
        q = p / np.array(size)
        lo, hi = np.floor(q.min(0)) - 1, np.ceil(q.max(0)) + 1
        n = (hi - lo).astype(int)
        seeds = np.stack(np.meshgrid(*[np.arange(k) for k in n], indexing="ij"), -1).reshape(-1, 3) + lo
        # Beds stay level: seeds wander along them more than across.
        seeds = seeds + rng.random(seeds.shape) * [0.9, 0.35, 0.9]
        far, at = cKDTree(seeds).query(q, k=2, workers=-1)
        mine = at[:, 0]
        step = rng.random(len(seeds)) ** 1.5
        way = rng.standard_normal((len(seeds), 3)) * lean
        block = step[mine] * depth + ((q - seeds[mine]) * way[mine]).sum(1)
        split = smooth(0.16, 0.0, far[:, 1] - far[:, 0]) * crack
        gone += np.clip(block, 0.0, depth * 1.3) + split
    out = np.zeros(d.shape, np.float32)
    out[near] = gone * smooth(1.4, 0.7, np.abs(d[near]))
    return out


def rubble(d, axes, cell, rng, floor_y):
    """Fallen blocks along the walls' feet, as part of the rock: they stop
    feet and arrows. None in the narrow ways, or out where the party walks."""
    x, z = axes[0], axes[2]
    gx, gz = np.meshgrid(x, z, indexing="ij")
    air = flat3(d, gx, floor_y + 0.5, gz, cell) < 0
    off = ndimage.distance_transform_edt(air) * cell
    narrow = np.minimum.reduce([way(gx, gz, w)[0] - r for w, r in ((TUNNEL, 1.7), (SHELF, 2.3), (PASSAGE, 2.6), (RAMP, 2.3), (BRIDGE, 1.0))]) < 0
    spots = np.argwhere((off > 0.1) & (off < 0.7) & ~narrow)
    spots = spots[rng.permutation(len(spots))]
    # Falls gather: a few places have most of it.
    crowd = ndimage.gaussian_filter(rng.standard_normal(air.shape), 2.5 / cell)
    crowd = crowd / crowd.std()
    taken = []
    for i, k in spots:
        if len(taken) >= 90:
            break
        here = np.array([x[i], z[k]])
        if crowd[i, k] < 0.1 or any(np.hypot(*(here - t)) < 0.75 for t in taken):
            continue
        taken.append(here)
        half = rng.uniform(0.18, 0.5) * np.array([rng.uniform(0.8, 1.5), rng.uniform(0.5, 0.9), rng.uniform(0.7, 1.2)])
        turn = np.linalg.qr(np.eye(3) + rng.standard_normal((3, 3)) * 0.45)[0]
        c = np.array([here[0], floor_y[i, k] + half[1] * 0.35, here[1]])
        r = half.max() * 1.8 + 0.3
        lo = np.maximum(((c - r - LO) / cell).astype(int), 0)
        hi = np.minimum(((c + r - LO) / cell).astype(int) + 2, d.shape)
        box = tuple(slice(a, b) for a, b in zip(lo, hi))
        g = np.stack(np.meshgrid(*[axes[a][box[a]] for a in range(3)], indexing="ij"), -1) - c
        q = np.abs(g @ turn) - half * 0.8
        block = np.sqrt((np.maximum(q, 0) ** 2).sum(-1)) + np.minimum(q.max(-1), 0) - half.min() * 0.25
        d[box] = np.maximum(d[box], -block)
    print("rubble: %d blocks" % len(taken))
    return d


def open_mouth(d, axes):
    """The tunnel's end, broken through to the outside: it widens a little
    on its way out, with a ragged edge."""
    X, Y, Z = np.meshgrid(*axes, indexing="ij")
    out = smooth(25.5, MOUTH_Z, Z)
    round_ = np.arctan2(Y - 1.4, X)
    ragged = 0.16 * np.sin(5 * round_ + 0.8 * Z) + 0.1 * np.sin(11 * round_ + 1.7 * Z + 2.0) + 0.06 * np.sin(23 * round_)
    gap = np.hypot(X * 0.86, np.maximum(Y - 1.3, (1.3 - Y) * 0.8)) - (2.55 + 0.55 * out + ragged)
    gap = np.maximum(gap, 26.0 - Z)
    return np.minimum(d, np.maximum(gap, -(Y + SINK))).astype(np.float32)


def no_floaters(d):
    """Rock hanging in the air, joined to nothing, is taken away."""
    lumps, count = ndimage.label(d > 0)
    size = np.bincount(lumps.ravel())
    size[0] = 0
    loose = (lumps > 0) & (lumps != size.argmax())
    # The voxels round a lump hold how near it is: they go back to open air too.
    near = ndimage.binary_dilation(loose, iterations=2) & (lumps != size.argmax())
    d[near] = np.minimum(d[near], -0.3)
    print("floaters: %d lumps, %d voxels" % (count - 1, loose.sum()))
    return d


def ground(d, axes, cell, bump, rng):
    """Terrain3D's maps of the floor, from the finished rock."""
    n = GROUND_N
    g = GROUND_LO + np.arange(n) * GROUND_STEP
    X, Z = np.meshgrid(g, g)  # rows along z
    inside = (X >= LO[0]) & (X <= HI[0]) & (Z >= LO[2]) & (Z <= HI[2])
    at = [(X - LO[0]) / cell, (Z - LO[2]) / cell]
    flat = lambda f, order=1: ndimage.map_coordinates(f, at, order=order, mode="nearest")
    metres = lambda mask: ndimage.distance_transform_edt(mask) * GROUND_STEP

    def grain(scale):
        k = int(n * GROUND_STEP / scale) + 3
        f = ndimage.zoom(rng.standard_normal((k, k)), n / (k - 2.0), order=3)[:n, :n]
        return f / f.std()
    n9, n4, n2, n1, nh = grain(9.0), grain(4.0), grain(2.0), grain(1.0), grain(0.5)

    b = flat(bump.astype(np.float64), 3)
    want = floor_height(X, Z)
    k = 2 * int(round(1.2 / GROUND_STEP)) + 1
    tops = floor_height(X, Z, False)
    drop = tops - ndimage.minimum_filter(tops, k)
    below = np.where(drop > 0.9, ndimage.minimum_filter(want, k), want)
    under = ((X - GROTTO[0][0]) / GROTTO[1][0]) ** 2 + ((Z - GROTTO[0][2]) / GROTTO[1][2]) ** 2 < 1.15
    below = np.where(under, DEEP, below)
    # The passage comes out into the grotto on its own floor.
    lane = (way(X, Z, PASSAGE)[0] < 2.4) & (Z > 2.6)
    below = np.where(lane, want, below)
    # The top of a cliff: only well behind its face, where the rock under it
    # is whole. In front of that, the floor below, on under the rock.
    whole = np.stack([flat3(d, X, below + (want - below) * t, Z, cell) for t in (0.15, 0.35, 0.55, 0.75)]).min(0) > 0
    behind = metres(whole) > 0.45
    cliff = (want - below > 0.9)
    want = np.where(cliff, np.where(behind, want - 0.06, below), want)
    walk = want + b + nh * 0.008

    # Air above the floor, a little over it: what is inside the cave.
    y = np.stack([flat3(d, X, walk + up, Z, cell) for up in (0.15, 0.5, 0.9)])
    open_ = (y < 0).any(0) & inside
    into_rock = metres(~open_)      # how far under the rock
    to_wall = metres(open_)         # how far from it
    # Spoil banked against the walls, thickest where the falls are.
    spoil = np.clip(0.5 + 0.35 * n4 + 0.2 * n1, 0.1, 1.2)
    reach = 0.7 + 0.7 * np.clip(0.5 + 0.4 * n4, 0, 1)
    bank = smooth(0.0, 1.0, 1.0 - to_wall / reach) * 0.30 * spoil
    # In the narrow ways and the tunnel, less: the feet have to get past.
    tight = smooth(3.4, 2.0, np.minimum(way(X, Z, PASSAGE)[0], way(X, Z, SHELF)[0] + 0.6))
    # Nothing banks up along the top of a drop.
    brink = ndimage.gaussian_filter((tops - ndimage.minimum_filter(tops, 2 * k) > 0.9).astype(float), 1.0)
    tight = np.maximum(tight, brink)
    bank = np.where(open_, bank * (1 - 0.8 * tight), 0.30 * spoil * (1 - 0.8 * tight))
    bank = ndimage.gaussian_filter(bank, 0.8)
    high = walk + bank * (1 + 0.25 * nh)
    # Down the middle of the ways: trodden, a touch lower.
    trod = np.minimum.reduce([way(X, Z, w)[0] for w in (TUNNEL, SHELF, RAMP, PASSAGE)])
    trod = smooth(1.6, 0.4, trod + 0.4 * n2) * open_
    high -= 0.03 * trod

    slope = np.hypot(*np.gradient(high, GROUND_STEP))
    hollow = np.tanh((ndimage.gaussian_filter(b, 6) - b) * 14)
    wet = smooth(0.45, 1.4, hollow * 0.8 + 0.7 * n9 + 0.25 * n2 - 0.8 * trod) * (slope < 0.5)

    w = np.zeros((7, n, n))
    w[EARTH] = 1.0
    def lay(i, m):
        m = np.clip(m, 0, 1)
        w[:] *= 1 - m
        w[i] += m
    lay(GRAVEL, smooth(0.0, 1.3, n4 + 0.5 * n1 + 0.25) * 0.9 * (1 - 0.6 * trod))
    lay(PEBBLES, smooth(0.9, 1.9, n2 + 0.6 * n9 + 0.4 * nh) * 0.8)
    lay(MUD, wet * 0.95)
    lay(STONES, smooth(1.9, 0.5, to_wall + 0.45 * n2 + 0.2 * nh) * 0.95)
    lay(SCREE, smooth(0.95, 0.2, to_wall + 0.3 * n1 - 0.25 * spoil))
    heap = smooth(6.8, 3.5, np.hypot(X - MOUND[0], Z - MOUND[1]) + 0.8 * n2)
    lay(STONES, heap * 0.9)
    lay(SCREE, heap * smooth(-0.4, 0.8, n1 + 0.5 * nh))
    lay(ROCK, smooth(0.9, 1.5, slope))
    order = np.argsort(-w, 0)
    first, second = order[0], order[1]
    a, c = np.take_along_axis(w, order[:1], 0)[0], np.take_along_axis(w, order[1:2], 0)[0]
    # The lower id is always the base, so neighbours blend the same pair the
    # same way round.
    swap = second < first
    base, over = np.where(swap, second, first), np.where(swap, first, second)
    share = np.where(swap, a, c) / np.maximum(a + c, 1e-6)
    hole = (into_rock > 0.55) | ~inside | (Z > MOUTH_Z + 0.2)
    control = (base.astype(np.uint32) << 27) | (over.astype(np.uint32) << 22) \
        | (np.round(share * 255).astype(np.uint32) << 14) | (hole.astype(np.uint32) << 2)

    shade = (1 + 0.07 * n9 + 0.05 * n2) * (1 - 0.12 * wet) * (1 - 0.35 * smooth(0.5, 0.0, to_wall)) * (1 + 0.06 * trod)
    shade *= smooth(0.4, 0.12, into_rock)  # under the rock, black: seen from above, past the walls
    alpha = 0.5 - 0.22 * wet
    warm = 0.03 * n4
    rgb = np.stack([shade * (0.84 + warm), shade * 0.84, shade * (0.84 - warm)], -1)
    color = np.round(np.clip(np.dstack([rgb, alpha]), 0, 1) * 255).astype(np.uint8)
    names = ["rock", "earth", "gravel", "stones", "scree", "mud", "pebbles"]
    print("floor %.0f m2:" % (open_.sum() * GROUND_STEP ** 2),
          ", ".join("%s %.0f%%" % (names[i], 100 * w[i][open_].mean()) for i in range(7)))
    return high, control, color, dict(X=X, Z=Z, open=open_, to_wall=to_wall, high=high, spoil=spoil, n1=n1, tight=tight, slope=slope)


def flat3(d, x, y, z, cell):
    return ndimage.map_coordinates(d, [(x - LO[0]) / cell, (y - LO[1]) / cell, (z - LO[2]) / cell], order=1, mode="nearest")


def mouth(d, axes, cell):
    """The opening's outline at MOUTH_Z, in order round it: x, y."""
    mid = np.array([0.0, 1.2])
    out = []
    for a in np.linspace(0, 2 * np.pi, 48, endpoint=False):
        t = np.arange(0.2, 6.0, 0.05)
        x, y = mid[0] + np.cos(a) * t, mid[1] + np.sin(a) * t
        rock = (flat3(d, x, y, np.full(len(t), MOUTH_Z), cell) > 0) | (y < -0.1)
        out.append((x[rock.argmax()], y[rock.argmax()]))
    out = np.array(out, "<f4")
    print("mouth: %.1f m wide, %.1f m high" % (np.ptp(out[:, 0]), np.ptp(out[:, 1])))
    return out


# Old webs on the floor: x, z, radius. One across each way but the passage,
# and the nest's own.
WEBS = [(3.6, -7.5, 1.9), (-10.8, -14.2, 2.1), (9.4, -17.6, 2.2), (1.4, -22.4, 2.0), (5.5, -27.5, 2.6), (-2.6, -27.0, 1.7)]


def webs(d, high, cell, rng):
    """The webs' cells: SurfaceGrid keys (0.25 m) and the floor there."""
    out = []
    for cx, cz, r in WEBS:
        # A ragged ring: a few long points, like the threads they hang by.
        a = rng.random(3) * 2 * np.pi
        for i in range(int((cx - r * 1.4) * 4), int((cx + r * 1.4) * 4) + 1):
            for k in range(int((cz - r * 1.4) * 4), int((cz + r * 1.4) * 4) + 1):
                x, z = i / 4 + 0.125, k / 4 + 0.125
                t = np.arctan2(z - cz, x - cx)
                if np.hypot(x - cx, z - cz) > r * (1 + 0.16 * np.sin(5 * t + a[0]) + 0.12 * np.sin(8 * t + a[1])):
                    continue
                y = np.arange(1.2, DEEP - 1, -0.05)
                rock = flat3(d, np.full(len(y), x), y, np.full(len(y), z), cell)
                soil = ndimage.map_coordinates(high, [[(z - GROUND_LO) / GROUND_STEP], [(x - GROUND_LO) / GROUND_STEP]], order=1)[0]
                stop = np.argmax((rock > 0) | (y < soil))
                if stop > 0:
                    out.append((i, y[stop], k))
    out = np.array(out, "<f4")
    print("webs: %d cells" % len(out))
    return out


# Loose stones for Terrain3D's instancer: name -> how many, size, how far
# from the wall they reach (m), whether they may lie in the narrow ways.
LITTER = {
    "chip": (2600, (0.5, 1.5), 1.5, True),
    "stone": (620, (0.5, 1.3), 1.1, True),
    "slab_a": (110, (0.35, 0.8), 0.6, False),
    "slab_b": (70, (0.35, 0.7), 0.5, False),
    "lump_a": (60, (0.35, 0.7), 0.5, False),
}


def litter(g, rng, out):
    for name, (count, size, reach, narrow) in LITTER.items():
        chance = g["open"] * np.exp(-(g["to_wall"] / reach) ** 1.5) * (0.25 + g["spoil"] ** 2) * (g["slope"] < 0.9)
        chance += g["open"] * 0.012 * (g["n1"] > 0.6) * (reach > 1.0)
        if not narrow:
            chance *= 1 - g["tight"]
        chance = chance.ravel() / chance.sum()
        pick = rng.choice(len(chance), count, p=chance)
        jig = (rng.random((2, count)) - 0.5) * GROUND_STEP
        x, z = g["X"].ravel()[pick] + jig[0], g["Z"].ravel()[pick] + jig[1]
        y = ndimage.map_coordinates(g["high"], [(z - GROUND_LO) / GROUND_STEP, (x - GROUND_LO) / GROUND_STEP], order=1)
        s = size[0] + (size[1] - size[0]) * rng.random(count) ** 2
        rows = np.zeros((count, 12), "<f4")
        for i in range(count):
            t = rng.uniform(0, 2 * np.pi)
            tip = rng.standard_normal(2) * 0.22
            yaw = np.array([[np.cos(t), 0, np.sin(t)], [0, 1, 0], [-np.sin(t), 0, np.cos(t)]])
            pitch = np.array([[1, 0, 0], [0, np.cos(tip[0]), -np.sin(tip[0])], [0, np.sin(tip[0]), np.cos(tip[0])]])
            roll = np.array([[np.cos(tip[1]), -np.sin(tip[1]), 0], [np.sin(tip[1]), np.cos(tip[1]), 0], [0, 0, 1]])
            m = yaw @ pitch @ roll * s[i]
            rows[i] = np.concatenate([np.append(m[r], v) for r, v in enumerate((x[i], y[i] - 0.02 * s[i], z[i]))])
        rows.tofile(os.path.join(out, "litter_%s.bin" % name))


# Points with room for a body, all in one air. Whether they can be walked
# between is tests/world/test_spider_cave_routes.gd's to say.
CHECKS = {
    "arrival": (0.0, 1.0, 24.0),
    "balcony": (-3.0, 1.0, 5.5),
    "bridge": (3.6, 0.8, -6.0),
    "nest": (2.0, 1.0, -26.0),
    "shelf": (-13.2, -1.2, -6.0),
    "floor": (2.0, DEEP + 1.0, -13.0),
    "ramp": (11.8, -1.0, -14.5),
    "passage": (9.5, -1.4, 13.0),
    "grotto": (3.5, DEEP + 1.0, 3.0),
}


def check_routes(F, axes, cell, clearance=0.55):
    # Air with room for a unit's body (clearance from rock on every side)
    # as connected regions; every check point must sit in the arrival's.
    lo = np.array([a[0] for a in axes])
    room = ndimage.distance_transform_edt(F < 0) * cell > clearance
    labels, _ = ndimage.label(room)
    def label_at(p):
        i = tuple(np.round((np.array(p) - lo) / cell).astype(int))
        return labels[i]
    home = label_at(CHECKS["arrival"])
    ok = True
    for name, p in CHECKS.items():
        good = home != 0 and label_at(p) == home
        ok &= good
        print("route %-14s %s" % (name, "ok" if good else "BLOCKED"))
    return ok


def surface_nets(F, axes, cell):
    lo = np.array([a[0] for a in axes])
    inside = F < 0
    nx, ny, nz = F.shape
    # Corner values of each cell.
    c = [F[i:nx - 1 + i, j:ny - 1 + j, k:nz - 1 + k]
         for i in (0, 1) for j in (0, 1) for k in (0, 1)]
    corner = np.array([(i, j, k) for i in (0, 1) for j in (0, 1) for k in (0, 1)], float)
    edges = [(a, b) for a in range(8) for b in range(a + 1, 8) if np.abs(corner[a] - corner[b]).sum() == 1]
    s = [ci < 0 for ci in c]
    any_in = np.logical_or.reduce(s)
    all_in = np.logical_and.reduce(s)
    active = any_in & ~all_in
    idx = np.nonzero(active)
    print("active cells", len(idx[0]))
    acc = np.zeros((len(idx[0]), 3))
    cnt = np.zeros(len(idx[0]))
    cv = [ci[idx] for ci in c]
    for a, b in edges:
        va, vb = cv[a], cv[b]
        cross = (va < 0) != (vb < 0)
        t = np.where(cross, va / np.where(cross, va - vb, 1.0), 0.0)
        pos = corner[a] + t[:, None] * (corner[b] - corner[a])
        acc += pos * cross[:, None]
        cnt += cross
    local = acc / cnt[:, None]
    verts = lo + (np.stack(idx, 1) + local) * cell
    vid = np.full(active.shape, -1, np.int64)
    vid[idx] = np.arange(len(idx[0]))

    quads = []
    # A grid edge along `axis` from point p to p+1 whose ends differ in sign
    # is crossed by the surface; the four cells around it make a quad.
    for axis in range(3):
        o = [1, 2] if axis == 0 else ([2, 0] if axis == 1 else [0, 1])
        sl_a = [slice(None)] * 3
        sl_b = [slice(None)] * 3
        sl_a[axis] = slice(0, F.shape[axis] - 1)
        sl_b[axis] = slice(1, F.shape[axis])
        ia, ib = inside[tuple(sl_a)], inside[tuple(sl_b)]
        e = [np.asarray(v) for v in np.nonzero(ia != ib)]
        # An edge on the grid's boundary has cells on one side only: no quad.
        keep = np.ones(len(e[0]), bool)
        for ax2 in o:
            keep &= e[ax2] < F.shape[ax2] - 1
            keep &= e[ax2] >= 1
        e = [v[keep] for v in e]
        flip = inside[tuple(e)]  # air at the low end
        def cellid(du, dv):
            q = [v.copy() for v in e]
            q[o[0]] -= du
            q[o[1]] -= dv
            return vid[tuple(q)]
        q0, q1, q2, q3 = cellid(1, 1), cellid(0, 1), cellid(0, 0), cellid(1, 0)
        quad = np.stack([q0, q1, q2, q3], 1)
        quad[flip] = quad[flip][:, ::-1]
        quads.append(quad)
    quads = np.concatenate(quads)
    assert (quads >= 0).all()
    return verts, quads


def runoff(verts, normals, tris, cell, steps=300):
    """Water seeps out of the rock evenly and runs down the surface, split
    between a vertex's lower neighbours by steepness. Under a roof it drips
    off rather than running on, so roof vertices pass nothing down. Returns
    the surface draining through each vertex, in square metres."""
    e = np.concatenate([tris[:, [0, 1]], tris[:, [1, 2]], tris[:, [2, 0]]])
    e = np.unique(np.sort(e, axis=1), axis=0)
    e = np.concatenate([e, e[:, ::-1]])              # both directions
    src, dst = e[:, 0], e[:, 1]
    # Over the lie of the wall, not its every ledge: water spills off those,
    # it doesn't stop there.
    link = sparse.csr_matrix((np.ones(len(src)), (dst, src)), shape=(len(verts), len(verts)))
    count = np.asarray(link.sum(1)).ravel() + 1.0
    lie = verts.copy()
    for _ in range(14):
        lie = (lie + link @ lie) / count[:, None]
    d = lie[dst] - lie[src]
    drop = -d[:, 1] / np.maximum(np.linalg.norm(d, axis=1), 1e-6)
    w = np.maximum(drop, 0.0) ** 2
    w[normals[src, 1] < -0.25] = 0.0
    n = len(verts)
    total = np.maximum(np.bincount(src, w, n), 1e-12)
    # flow[j, i]: the share of vertex i's water that goes to j.
    flow = sparse.csr_matrix((w / total[src], (dst, src)), shape=(n, n))
    acc = np.ones(n)
    for _ in range(steps):
        acc = 1.0 + flow @ acc
    # Averaged with the neighbours, twice: one-vertex threads would crawl.
    for _ in range(2):
        acc = (acc + link @ acc) / count
    return acc * cell * cell


def shape_masks(F, verts, normals, tris, sample, cell):
    # Against the rock within a stride: the field blurred is positive where
    # rock crowds in (a hollow) and negative on a spur. tanh so deep cracks
    # don't swamp it.
    hollow = sample(ndimage.gaussian_filter(F, 0.8 / cell), verts)
    hollow = 0.5 + 0.5 * np.tanh(hollow / 0.2)
    acc = runoff(verts, normals, tris, cell)
    run = np.clip((np.log2(np.maximum(acc, 1e-6)) + 0.5) / 4.5, 0.0, 1.0)   # 1 at ~16 m2
    far = sum(np.clip(-sample(F, verts + normals * r) / r, 0.0, 1.0) for r in (2.0, 3.5, 5.0)) / 3.0
    print("masks: hollow %.2f..%.2f, runoff mean %.2f (%.0f%% above 0.5), far openness mean %.2f" % (
        hollow.min(), hollow.max(), run.mean(), 100.0 * (run > 0.5).mean(), far.mean()))
    return np.stack([hollow, run, far], 1)


def columns(verts, normals, tris, high):
    """Which piece each triangle belongs to, 0 for the walls or a column's
    number, and the lids that close the rock where a column comes away (its
    stump, the roof, a ledge it leans on): vertices, faces, normal of each."""
    piece = np.zeros(len(tris), np.uint8)
    mid = verts[tris].mean(1)
    lids = []
    for n, (cx, cz, r) in enumerate(COLUMNS, 1):
        off = np.hypot(mid[:, 0] - cx, mid[:, 2] - cz)
        soil = high[int(round((cz - GROUND_LO) / GROUND_STEP)), int(round((cx + r * 1.8 - GROUND_LO) / GROUND_STEP))]
        # Its bulges reach further out than its radius: there, what faces away
        # from its middle is the column and what faces it is the wall behind.
        away = (normals[tris].mean(1)[:, [0, 2]] * (mid[:, [0, 2]] - [cx, cz])).sum(1) > 0.0
        reach = off - column_radius(r, mid[:, 1])
        mine = ((reach < 0.4) | (reach < 1.8) & away) & (mid[:, 1] > soil + STUMP) & (mid[:, 1] < 6.0)
        # Only what hangs together: no slivers of the wall behind.
        own = tris[mine]
        _, part = connected_components(coo_matrix((np.ones(len(own) * 2), (own[:, [0, 1]].ravel(), own[:, [1, 2]].ravel())), (len(verts),) * 2), False)
        mine[mine] = part[own[:, 0]] == np.bincount(part[own[:, 0]]).argmax()
        # Nor scraps of the column left standing by themselves.
        rest = tris[~mine]
        _, part = connected_components(coo_matrix((np.ones(len(rest) * 2), (rest[:, [0, 1]].ravel(), rest[:, [1, 2]].ravel())), (len(verts),) * 2), False)
        scrap = np.bincount(part[rest[:, 0]])[part[rest[:, 0]]] < 400
        mine[np.flatnonzero(~mine)[scrap & (reach[~mine] < 2.5) & (mid[~mine, 1] > soil + STUMP)]] = True
        piece[mine] = n
        # A lid takes the place of the triangles that go, so its edges run the
        # way theirs did.
        own = tris[mine]
        edge = np.concatenate([own[:, e] for e in ([0, 1], [1, 2], [2, 0])]).astype(np.int64)
        edge = edge[~np.isin(edge[:, 0] * len(verts) + edge[:, 1], edge[:, 1] * len(verts) + edge[:, 0])]
        _, loop = connected_components(coo_matrix((np.ones(len(edge)), (edge[:, 0], edge[:, 1])), (len(verts),) * 2), False)
        out = np.cross(verts[own[:, 1]] - verts[own[:, 0]], verts[own[:, 2]] - verts[own[:, 0]])
        side = np.sign((out * normals[own[:, 0]]).sum())
        for k in np.unique(loop[edge[:, 0]]):
            ring = edge[loop[edge[:, 0]] == k]
            lid = np.concatenate([verts[ring].reshape(-1, 3), verts[ring].reshape(-1, 3).mean(0)[None]])
            m = len(ring)
            face = np.stack([np.arange(m) * 2, np.arange(m) * 2 + 1, np.full(m, 2 * m)], 1)
            up = side * np.cross(lid[face[:, 1]] - lid[face[:, 0]], lid[face[:, 2]] - lid[face[:, 0]]).sum(0)
            up /= max(np.linalg.norm(up), 1e-9)
            lids.append((lid, face, up))
            print("column %d: lid of %d at %s facing %s" % (n, m, lid[-1].round(1), up.round(1)))
        print("column %d: %d triangles" % (n, mine.sum()))
    return piece, lids


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("out")
    ap.add_argument("--cell", type=float, default=0.2)
    ap.add_argument("--seed", type=int, default=7)
    args = ap.parse_args()
    t0 = time.time()
    F, axes, bump = build_field(args.cell, args.seed)
    print("field %.1fs" % (time.time() - t0))
    rng = np.random.default_rng(args.seed + 100)
    gx, gz = np.meshgrid(axes[0], axes[2], indexing="ij")
    F = rubble(F, axes, args.cell, rng, floor_height(gx, gz) + bump)
    F = no_floaters(open_mouth(F, axes))
    high, control, color, laid = ground(F, axes, args.cell, bump, rng)
    # What a body can be in: air above both the rock and the floor.
    over = ndimage.map_coordinates(high, [(gz - GROUND_LO) / GROUND_STEP, (gx - GROUND_LO) / GROUND_STEP], order=1)
    room = np.maximum(F, (over[:, None, :] - axes[1][None, :, None]).astype(np.float32))
    if not check_routes(room, axes, args.cell):
        raise SystemExit("a route is blocked")
    del room
    print("floor %.1fs" % (time.time() - t0))
    verts, quads = surface_nets(F, axes, args.cell)
    print("nets %.1fs, %d verts, %d quads" % (time.time() - t0, len(verts), len(quads)))

    lo = np.array([a[0] for a in axes])
    gx, gy, gz = np.gradient(F, args.cell)
    def sample(field, pts):
        g = ((pts - lo) / args.cell).T
        return ndimage.map_coordinates(field, g, order=1, mode="nearest")
    grad = np.stack([sample(gx, verts), sample(gy, verts), sample(gz, verts)], 1)
    normals = -grad / np.maximum(np.linalg.norm(grad, axis=1, keepdims=True), 1e-6)
    # How open the air is a metre out from the surface.
    ao = np.clip(-sample(F, verts + normals * 1.2) / 1.2, 0.0, 1.0)

    # Split quads along the shorter diagonal, then wind every triangle so
    # it is a front face from the air side.
    a, b, c, d = (verts[quads[:, i]] for i in range(4))
    short = np.linalg.norm(a - c, axis=1) < np.linalg.norm(b - d, axis=1)
    t1 = np.where(short[:, None], quads[:, [0, 1, 2]], quads[:, [0, 1, 3]])
    t2 = np.where(short[:, None], quads[:, [0, 2, 3]], quads[:, [1, 2, 3]])
    tris = np.concatenate([t1, t2])
    pa, pb, pc = (verts[tris[:, i]] for i in range(3))
    geo = np.cross(pb - pa, pc - pa)
    want = normals[tris].sum(1)
    # Godot's front faces are clockwise seen from the front, so their
    # right-hand normal points away from the viewer.
    wrong = (geo * want).sum(1) > 0
    tris[wrong] = tris[wrong][:, ::-1]
    # Rock well under the floor is never seen or touched.
    lift = verts[:, 1] - ndimage.map_coordinates(high, [(verts[:, 2] - GROUND_LO) / GROUND_STEP, (verts[:, 0] - GROUND_LO) / GROUND_STEP], order=1)
    tris = tris[(lift[tris] > -0.2).any(1) & (verts[tris][:, :, 2] < MOUTH_Z + 0.2).all(1)]
    used, tris = np.unique(tris, return_inverse=True)
    tris = tris.reshape(-1, 3)
    verts, normals, ao, lift = verts[used], normals[used], ao[used], lift[used]
    print("tris %d, flipped %d" % (len(tris), wrong.sum()))

    piece, lids = columns(verts, normals, tris, high)
    masks = np.concatenate([shape_masks(F, verts, normals, tris, sample, args.cell), lift[:, None]], 1)

    # The lids: seen only while a column is faded, and nothing to stand on.
    for lid, face, up in lids:
        at = len(verts)
        verts = np.concatenate([verts, lid.astype(verts.dtype)])
        normals = np.concatenate([normals, np.tile(up, (len(lid), 1))])
        ao = np.concatenate([ao, np.full(len(lid), 0.5)])
        masks = np.concatenate([masks, np.tile([0.5, 0.0, 0.5, STUMP], (len(lid), 1))])
        tris = np.concatenate([tris, face + at])
        piece = np.concatenate([piece, np.full(len(face), 255, np.uint8)])

    os.makedirs(args.out, exist_ok=True)
    piece.tofile(os.path.join(args.out, "piece.bin"))
    verts.astype("<f4").tofile(os.path.join(args.out, "verts.bin"))
    normals.astype("<f4").tofile(os.path.join(args.out, "normals.bin"))
    ao.astype("<f4").tofile(os.path.join(args.out, "ao.bin"))
    masks.astype("<f4").tofile(os.path.join(args.out, "masks.bin"))
    tris.astype("<i4").tofile(os.path.join(args.out, "index.bin"))
    high.astype("<f4").tofile(os.path.join(args.out, "height.bin"))
    control.astype("<u4").tofile(os.path.join(args.out, "control.bin"))
    color.tofile(os.path.join(args.out, "color.bin"))
    litter(laid, rng, args.out)
    mouth(F, axes, args.cell).tofile(os.path.join(args.out, "mouth.bin"))
    webs(F, high, args.cell, rng).tofile(os.path.join(args.out, "webs.bin"))
    print("done %.1fs -> %s" % (time.time() - t0, args.out))


if __name__ == "__main__":
    main()
