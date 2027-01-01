"""Where the quarry's loose stones, slabs, rubble and twigs lie.

    python tools/quarry/scatter_native.py <work dir> [seed=n]

Reads the ground repaint_native.py and reshape_native.py left in the work dir
(new_height_*, new_control_*, shapes.json, bend.bin) and writes litter_<name>.bin
for scatter_native.gd: sixteen floats a piece, a 3x4 transform by rows and a
colour. What lies where follows what the ground is painted as, so the two agree.

Nothing here has a collider. On ground people walk, a piece stands out
WALK_OVER metres at most; anything taller goes where nobody can stand.
"""
import json, os, sys
import numpy as np
from scipy import ndimage as ndi

XS, ZS, R, S = range(-1, 2), range(-2, 2), 256, 0.25
WALK_OVER = 0.16
LOOSE = 0.1  # of the chips and stones the rates below ask for: the ground's own texture has the rest
CLIFF, PALE, DARK, CUT, EARTH, CLAY, GRAVEL, STONES, SCREE, SOIL, DRY, TURF, MOSS, MUD, BED = range(15)

# Local bottom and top of each mesh (native_ground.gd LITTER has the files).
MESHES = {"chip": (0.0, 0.03), "stone": (0.0, 0.14), "slab_a": (-0.01, 0.51), "slab_b": (-0.03, 0.57), "slab_c": (-0.03, 0.74),
          "lump_a": (-0.57, 0.64), "lump_b": (-0.41, 0.69), "twig": (-0.06, 0.08), "bark": (-0.02, 0.05),
          "apron": (-0.03, 0.34), "shoulder": (-0.03, 0.16), "spill": (-0.03, 0.22)}
MACRO = np.array([0.93, 0.905, 0.86])  # what the ground's macro variation darkens it by, on average


def ss(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def read(d, name, kind):
    out = np.zeros((len(ZS) * R, len(XS) * R), kind)
    for x in XS:
        for z in ZS:
            out[(z - ZS[0]) * R:(z - ZS[0] + 1) * R, (x - XS[0]) * R:(x - XS[0] + 1) * R] = \
                np.fromfile(os.path.join(d, f"{name}_{x}_{z}.bin"), kind).reshape(R, R)
    return out


def noise(rng, shape, m):
    """0..1, features about m metres across."""
    n = ndi.gaussian_filter(rng.standard_normal(shape), m / S / 3)
    return np.clip(0.5 + 0.22 * n / n.std(), 0, 1)


def main():
    d = sys.argv[1]
    seed = next((int(a[5:]) for a in sys.argv[2:] if a.startswith("seed=")), 3)
    rng = np.random.default_rng(seed)
    h, ctl = read(d, "new_height", "<f4").astype(float), read(d, "new_control", "<u4")
    tint = read(d, "new_color", "<u4")
    tint = np.stack([(tint >> s & 255) / 255.0 for s in (0, 8, 16)])
    tint = np.where(tint <= 0.04045, tint / 12.92, ((tint + 0.055) / 1.055) ** 2.4)
    k = json.load(open(os.path.join(d, "shapes.json")))
    blend = (ctl >> 14 & 255) / 255.0
    w = np.zeros((15,) + h.shape)
    for i in range(15):
        w[i] = ((ctl >> 27) == i) * (1 - blend) + ((ctl >> 22 & 31) == i) * blend
    gz, gx = np.gradient(ndi.gaussian_filter(h, 1), S)
    slope = np.hypot(gx, gz)
    cliff = ndi.gaussian_filter((slope > 1.0).astype(float), 1.6) > 0.5
    to_cliff = ndi.distance_transform_edt(~cliff) * S
    above = ndi.maximum_filter(h, 21) - h
    foot = ss(0.6, 1.6, above) * (slope < 0.9)
    wz, wx = np.mgrid[0:h.shape[0], 0:h.shape[1]] * S
    wx, wz = wx + XS[0] * R * S, wz + ZS[0] * R * S
    bend = np.fromfile(os.path.join(d, "bend.bin"), "<f4").reshape(2, *h.shape)
    path = np.full(h.shape, 1e9)
    for n in ("ROAD", "FLOOR_PATH", "SADDLE_ROAD", "CAMP_ROAD", "TOWN_PATH"):
        for (ax, az), (bx, bz) in zip(k[n], k[n][1:]):
            vx, vz = bx - ax, bz - az
            px, pz = wx + bend[0] - ax, wz + bend[1] - az
            t = np.clip((px * vx + pz * vz) / (vx * vx + vz * vz), 0, 1)
            path = np.minimum(path, np.hypot(px - vx * t, pz - vz * t))
    # Feet and wheels push stones aside: few on the path, a drift along its edge.
    trodden = ss(1.6, 2.4, path)
    verge = ss(1.2, 2.0, path) * ss(4.0, 2.6, path)
    n1, n3, n8 = noise(rng, h.shape, 0.9), noise(rng, h.shape, 3.0), noise(rng, h.shape, 8.0)
    clumps = ss(0.45, 0.8, n3 * 0.6 + n1 * 0.4)
    rare = ss(0.62, 0.8, n8 * 0.5 + n3 * 0.5)
    stony = w[GRAVEL] + w[STONES] + 1.3 * w[SCREE] + 0.6 * w[BED]
    bare = w[EARTH] + w[CLAY] + w[DRY] + w[SOIL]
    edge = 4 * blend * (1 - blend) * np.maximum(w[GRAVEL] + w[STONES] + w[SCREE] > 0.05, w[EARTH] > 0.05)  # where two grounds meet
    lie = slope < 0.95
    rows = {n: [] for n in MESHES}

    def put(names, per_m2, size, squash=(1, 1), sink=(0.1, 0.3), lean=1.0, tip=0.15, cap=None, ground=lie, painted=False):
        """Pieces at per_m2; size from a lognormal between its two numbers."""
        rate = np.clip(per_m2, 0, None) * ground * S * S * (LOOSE if names[0] in ("chip", "stone") else 1)
        count = rng.poisson(rate)
        r, c = np.nonzero(count)
        r, c = np.repeat(r, count[r, c]), np.repeat(c, count[r, c])
        r, c = np.clip(r + rng.uniform(-.5, .5, r.size), 1, h.shape[0] - 2), np.clip(c + rng.uniform(-.5, .5, c.size), 1, h.shape[1] - 2)
        n = r.size
        at = lambda a: ndi.map_coordinates(a, [r, c], order=1)
        scale = np.clip(np.exp(rng.normal(np.log((size[0] * size[1]) ** 0.5), np.log(size[1] / size[0]) / 4, n)), size[0], size[1])
        up = np.stack([-at(gx) * lean + rng.normal(0, tip, n), np.ones(n), -at(gz) * lean + rng.normal(0, tip, n)], -1)
        up /= np.linalg.norm(up, axis=1)[:, None]
        yaw = rng.uniform(0, 2 * np.pi, n)
        fwd = np.stack([np.cos(yaw), np.zeros(n), np.sin(yaw)], -1)
        fwd -= up * (fwd * up).sum(1)[:, None]
        fwd /= np.linalg.norm(fwd, axis=1)[:, None]
        side = np.cross(up, fwd)
        flat, deep = rng.uniform(*squash, n), rng.uniform(*sink, n)
        which = rng.integers(0, len(names), n)
        ground_y = at(h)
        for i, name in enumerate(names):
            m = which == i
            lo, hi = MESHES[name]
            y = scale[m] * flat[m]
            base = -(lo + (hi - lo) * deep[m]) * y  # how far up its own axis the piece is set
            if cap is not None:
                base -= np.maximum(hi * y + base - cap, 0)
            o = np.stack([c[m] * S + XS[0] * R * S, ground_y[m], r[m] * S + ZS[0] * R * S], -1) + up[m] * base[:, None]
            tone = rng.uniform(0.82, 1.08, m.sum())[:, None].clip(0, 1)
            rgb = np.hstack([tone, tone, tone])
            if painted:  # wears the ground's own texture: take the colour painted where it lies
                rgb = (0.94 + 0.12 * rng.random((m.sum(), 1))) * MACRO * np.stack([at(t)[m] for t in tint], -1)
            x_, y_, z_ = side[m] * scale[m, None], up[m] * y[:, None], fwd[m] * scale[m, None]
            rows[name].append(np.hstack([np.stack([x_, y_, z_, o], -1).reshape(-1, 12), rgb, np.ones((m.sum(), 1))]))

    # Small chips, thick where the paint is stony and along every edge between two grounds.
    put(["chip"], (2.6 * stony + 0.35 * bare * rare + 1.6 * edge * clumps + 1.2 * verge * clumps) * (0.25 + clumps) * (0.12 + 0.88 * trodden), (0.6, 2.6), sink=(0.1, 0.5))
    put(["stone"], (0.8 * stony + 0.07 * bare * rare + 0.35 * edge * clumps + 0.3 * verge * clumps * rare) * (0.2 + clumps) * trodden, (0.3, 1.3), sink=(0.15, 0.5), cap=WALK_OVER)
    # Slabs lie flat and mostly buried, in families.
    put(["slab_a", "slab_b", "slab_c"], (0.10 * stony + 0.035 * bare * rare) * clumps * trodden, (0.3, 1.0), squash=(0.35, 0.7), sink=(0.35, 0.6), tip=0.06, cap=WALK_OVER)
    # Rubble hard against the cliffs' feet, where nobody stands.
    tight = foot * ss(1.1, 0.3, to_cliff)
    broken = ss(0.4, 0.62, n8 * 0.4 + n3 * 0.6)
    put(["lump_a", "lump_b", "slab_b", "slab_c"], 0.9 * tight * broken, (0.18, 0.6), sink=(0.3, 0.55), tip=0.3)
    put(["stone"], 5.0 * foot * ss(2.2, 0.4, to_cliff) * broken, (0.5, 2.0), sink=(0.15, 0.45), cap=WALK_OVER * 1.5, tip=0.3)
    put(["chip"], 9.0 * foot * ss(3.0, 0.4, to_cliff) * (0.3 + broken), (0.8, 3.0), sink=(0.1, 0.5), tip=0.3)
    # Broken slabs breaking up the steep middle slopes, set into them.
    put(["slab_c", "lump_a", "slab_b"], 0.16 * ss(0.5, 0.7, n3) * (w[CLIFF] + w[PALE] + w[CUT] > 0.5), (0.3, 0.9), squash=(0.5, 0.9), sink=(0.45, 0.7), tip=0.2,
        ground=(slope > 0.85) & (slope < 1.5))
    # Twigs and bark on soft ground, in drifts.
    soft = w[SOIL] + 0.6 * w[TURF] + w[MOSS]
    put(["twig"], 0.12 * soft * rare * trodden, (0.35, 0.9), sink=(0.2, 0.4), cap=WALK_OVER)
    put(["bark"], 0.25 * soft * rare * trodden, (0.35, 1.0), sink=(0.2, 0.4))
    # Banks whose edges melt into the ground: scree against the cliffs' feet, gravel
    # pushed up along the paths, stones spilled where two grounds meet.
    dry = w[BED] + w[MUD] < 0.2
    put(["apron"], 1.1 * foot * ss(1.8, 0.2, to_cliff) * (0.25 + broken) * dry, (0.7, 1.9), squash=(0.6, 1.3), sink=(0.05, 0.25), tip=0.05, painted=True)
    put(["shoulder"], 0.45 * ss(1.3, 1.9, path) * ss(3.0, 2.2, path) * (0.15 + clumps) * dry, (0.6, 1.5), squash=(0.3, 0.6), sink=(0.1, 0.3), tip=0.02, cap=0.06, painted=True)
    put(["spill"], 0.30 * edge * clumps * trodden * dry, (0.5, 1.3), squash=(0.2, 0.45), sink=(0.1, 0.3), tip=0.02, cap=0.06, painted=True)
    for name, parts in rows.items():
        a = np.vstack(parts).astype("<f4")
        a.tofile(os.path.join(d, f"litter_{name}.bin"))
        print(f"{name} {len(a)}", end="; ")
    print()


main()
