"""The rules that paint the quarry's ground for Terrain3D's own shader.

    python tools/quarry/repaint_native.py <work dir> [key=value ...]

Reads what repaint_native.gd --export wrote to <work dir> (heights, the old
paint, the bake's shapes) and the runoff map, and writes new_color_*.bin and
new_control_*.bin there for --write. Each rule lays one texture over what's
already there by a 0..1 mask; a texel keeps its two strongest, as Terrain3D's
control map holds a base, an overlay and a blend. Where only cliff rock and
forest soil are left, the auto bit is set and Terrain3D mixes them by slope.

Colour map: RGB tints the albedo (white = untouched, only darkens), A is the
roughness change (0.5 = none, lower = wetter).
"""
import json
import os
import sys

import numpy as np
from PIL import Image
from scipy import ndimage as ndi

# Texture ids: SLOTS in native_ground.gd.
(CLIFF, PALE, DARK, CUT, EARTH, CLAY, GRAVEL, STONES, SCREE, SOIL, DRY, TURF,
 MOSS, MUD, BED) = range(15)
R, S = 256, 0.25                      # texels a region side, metres a texel
XS, ZS = range(-1, 2), range(-2, 2)   # region locations

P = dict(
    rock0=0.62, rock1=0.90,           # slope where ground turns to rock
    foot_m=4.5,                       # how far debris reaches from a cliff
    turf=1.0, moss=1.0, dry=1.0, clay=1.0, pale=1.0, seep=1.0,
    damp_dark=0.30, damp_wet=0.07,    # albedo and roughness lost where soaked
    hollow=0.6,                       # shade baked from the fine relief, as the old shader had
    puddle=1.0,                       # dark wet patches in the low spots
    strata=1.0,                       # rock layers
    drift=0.10,                       # slow light and dark across the valley
    auto=1.0, seed=7)

# Where grass belongs: (x, z, radius x, radius z). Plus the cliff tops.
GRASS_SPOTS = [(-2.0, -6.0, 15.0, 11.0), (50.0, -22.0, 7.0, 7.0), (-16.0, -33.0, 14.0, 4.0),
               (40.0, 24.0, 11.0, 8.0), (84.0, -38.0, 8.0, 14.0)]


def ss(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def noise(rng, metres, octaves=3):
    """0..1 noise, flat histogram, with features about `metres` across."""
    out = np.zeros((len(ZS) * R, len(XS) * R))
    for o in range(octaves):
        n = ndi.gaussian_filter(rng.standard_normal(out.shape), max(metres / 2 ** o / S / 4, 0.4))
        out += n / n.std() * 0.55 ** o
    order = np.empty(out.size)
    order[np.argsort(out, axis=None)] = np.linspace(0, 1, out.size)
    return order.reshape(out.shape)


def read(d, name, dtype, ch):
    out = np.zeros((len(ZS) * R, len(XS) * R, ch), dtype)
    for x in XS:
        for z in ZS:
            part = np.fromfile(os.path.join(d, f"{name}_{x}_{z}.bin"), dtype).reshape(R, R, ch)
            out[(z - ZS[0]) * R:(z - ZS[0] + 1) * R, (x - XS[0]) * R:(x - XS[0] + 1) * R] = part
    return out


def write(d, name, a):
    for x in XS:
        for z in ZS:
            a[(z - ZS[0]) * R:(z - ZS[0] + 1) * R, (x - XS[0]) * R:(x - XS[0] + 1) * R].tofile(
                os.path.join(d, f"{name}_{x}_{z}.bin"))


def main():
    d = sys.argv[1]
    for a in sys.argv[2:]:
        k, v = a.split("=")
        P[k] = type(P[k])(float(v))
    rng = np.random.default_rng(P["seed"])
    k = json.load(open(os.path.join(d, "shapes.json")))
    h = read(d, "height", "<f4", 1)[..., 0].astype(float)
    old = read(d, "color", "u1", 4) / 255.0
    ctl = read(d, "control", "<u4", 1)[..., 0]
    wz, wx = np.mgrid[0:h.shape[0], 0:h.shape[1]] * S
    wx, wz = wx + XS[0] * R * S, wz + ZS[0] * R * S

    here = os.path.dirname(os.path.abspath(__file__))
    masks = np.asarray(Image.open(os.path.join(here, "../../world/goblin_quarry/terrain_masks.png")).convert("RGB")) / 255.0
    at = [(wz - k["Z0"]) / (k["Z1"] - k["Z0"]) * masks.shape[0] - 0.5,
          (wx - k["X0"]) / (k["X1"] - k["X0"]) * masks.shape[1] - 0.5]
    relief = np.asarray(Image.open(os.path.join(here, "../../world/goblin_quarry/terrain_relief.png")).convert("RGB")) / 255.0
    sky = ndi.map_coordinates(relief[..., 2], at, order=1, mode="nearest")
    runoff, hollow, dip = (ndi.map_coordinates(masks[..., i], at, order=1, mode="nearest") for i in range(3))

    def blur(a, m):
        return ndi.gaussian_filter(a, m / S)

    def near(x, z, rx, rz):
        return np.hypot((wx - x) / rx, (wz - z) / rz)

    def line(pts):
        best = np.full(h.shape, 1e9)
        for (ax, az), (bx, bz) in zip(pts, pts[1:]):
            vx, vz = bx - ax, bz - az
            t = np.clip(((wx - ax) * vx + (wz - az) * vz) / (vx * vx + vz * vz), 0, 1)
            best = np.minimum(best, np.hypot(wx - ax - vx * t, wz - az - vz * t))
        return best

    n1, n2, n4, n9, n25 = (noise(rng, m) for m in (0.8, 2.0, 4.0, 9.0, 25.0))

    # The land.
    gz, gx = np.gradient(blur(h, 0.2), S)
    slope = np.hypot(gx, gz)
    rock = ss(P["rock0"], P["rock1"], slope + (n2 - 0.5) * 0.22)
    cliff = blur((slope > 1.0).astype(float), 0.4) > 0.5
    rim = h > blur(h, 9.0) + 0.8                      # stands over what's round it
    top = ss(8.0, 10.0, blur(h, 3.0))                 # the land outside the valley
    above = ndi.maximum_filter(h, int(5.0 / S)) - h
    to_cliff = ndi.distance_transform_edt(~cliff) * S

    core = old[..., 3]
    # The old paint has hard texel steps; its wet edges have to fade.
    stream, damp = blur(old[..., 1], 0.5), blur(old[..., 2], 1.2)
    worn = np.where((ctl >> 22 & 31) == 3, (ctl >> 14 & 255) / 255.0, 0.0)
    dirt_base = (ctl >> 27) == 3
    path_d = np.minimum.reduce([line(k[n]) for n in ("ROAD", "FLOOR_PATH", "SADDLE_ROAD", "CAMP_ROAD", "TOWN_PATH")])
    ox, oz = np.abs(wx - k["CAMP_O"][0]) - k["CAMP_HALF"], np.abs(wz - k["CAMP_O"][1]) - k["CAMP_HALF"]
    camp_d = np.hypot(np.maximum(ox, 0), np.maximum(oz, 0)) + np.minimum(np.maximum(ox, oz), 0)
    water_d = np.minimum(line(k["STREAM"]) - k["GULLY_HW"],
                         (near(*k["POND"], *k["POND_R"]) - 1) * min(k["POND_R"]))
    cave_d = np.hypot(wx - k["CAVE_MOUTH"][0], np.maximum(wz - k["CAVE_MOUTH"][1], 0))
    pit_d = near(*k["CAMP"], 1, 1)
    wet = np.clip(np.maximum(damp, ss(3.0, 0.0, water_d + (n2 - 0.5) * 1.5)), 0, 1)
    cave = ss(9.0, 4.0, cave_d)

    w = np.zeros((15,) + h.shape, np.float32)
    w[SOIL] = 1

    def lay(i, m):
        m = np.clip(m, 0, 1).astype(np.float32)
        w[:] *= 1 - m
        w[i] += m

    # Flat ground: dry where water runs off and where the valley lies open,
    # soil where it gathers.
    lay(DRY, P["dry"] * ss(0.42, 0.92, n9 * 0.55 + n25 * 0.45 + (0.5 - dip) * 0.5 - runoff * 0.25 + (n1 - 0.5) * 0.35))
    lay(GRAVEL, 0.6 * ss(0.55, 1.0, n4 * 0.6 + n1 * 0.4) * (1 - wet))
    # Grass, only in its spots.
    spot = np.maximum.reduce([ss(1.3, 0.45, near(*g) + (n4 - 0.5) * 0.6 + (n1 - 0.5) * 0.5) for g in GRASS_SPOTS])
    spot = np.maximum(spot, top * ss(0.45, 0.6, n9 * 0.7 + n2 * 0.3))
    lay(TURF, P["turf"] * spot * ss(0.62, 0.42, slope) * ss(0.0, 1.1, n2 * 0.6 + n1 * 0.4 + spot - 0.7) * (0.5 + 0.5 * ss(0.2, 0.8, n1)) * (1 - cave))
    # What falls off a cliff lies at its foot, big pieces nearest.
    foot = P["foot_m"] * (0.35 + 0.9 * n9)
    fallen = ss(0.8, 1.8, above) * (1 - ss(0.6, 0.85, slope)) * ss(0.5, 0.1, h - blur(h, 2.5))
    f = to_cliff + (n1 - 0.5) * 1.2
    lay(GRAVEL, fallen * ss(1.0, 0.7, f / foot))
    lay(STONES, fallen * ss(0.72, 0.5, f / foot))
    lay(SCREE, fallen * ss(0.42, 0.28, f / foot))
    for (x, z), r, _ in k["SPOIL"]:
        heap = ss(1.15, 0.85, near(x, z, r, r) + (n2 - 0.5) * 0.3)
        lay(SCREE, heap)
        lay(STONES, heap * ss(0.5, 0.6, n2))
    # Rock, by where it stands.
    lay(CLIFF, rock)
    lay(PALE, rock * P["pale"] * np.maximum(ss(0.45, 0.65, n9) * rim, 0.8 * top * ss(0.5, 0.65, n4)))
    lay(CUT, rock * ss(24.0, 20.0, pit_d) * ss(2.6, 1.4, blur(h, 0.5) * 1.0))
    lay(DARK, rock * np.maximum(ss(3.5, 1.0, water_d), cave))
    # Trodden ground.
    edge = ss(4.0, 1.4, path_d + (n1 - 0.5) * 1.6)
    trod = np.maximum.reduce([edge * (path_d < 4), ss(0.1, 0.65, core + (n1 - 0.5) * 0.35), worn, dirt_base * 0.8])
    ring = ss(7.0, 0.5, camp_d + (n4 - 0.5) * 5)
    flat = 1 - ss(0.6, 0.8, slope)
    lay(GRAVEL, flat * np.maximum(ss(4.6, 2.6, path_d + (n2 - 0.5) * 2.4) * ss(0.35, 0.55, n4), ring * 0.8 * ss(0.4, 0.6, n2)))
    # A vertex holds two textures. Only soil may meet the worn earth, or a third one
    # takes turns with them along the edge and cuts it into steps.
    trod = blur(trod, 0.6)
    lay(SOIL, flat * ss(0.02, 0.2, blur(trod, 1.2)) * (1 - trod) * (1 - wet))
    lay(EARTH, flat * np.maximum(trod, ring * ss(0.35, 0.6, n4)))
    lay(CLAY, flat * P["clay"] * np.maximum(trod, ring) * 0.85 * ss(0.66, 1.0, n9 * 0.75 + n4 * 0.25 + (n1 - 0.5) * 0.15) * (1 - wet))
    lay(GRAVEL, flat * trod * 0.45 * ss(0.7, 1.0, n2 * 0.5 + n1 * 0.5))
    # The pit floor: chippings and looser dirt over the worn rock.
    floor = flat * ss(22.0, 19.0, pit_d)
    lay(DRY, 0.8 * floor * ss(0.55, 0.75, n9 * 0.7 + n2 * 0.3))
    lay(GRAVEL, 0.85 * floor * ss(0.55, 0.8, n4 * 0.6 + n1 * 0.4))
    # Water's edge.
    lay(SOIL, (1 - rock) * 0.75 * ss(3.0, 0.0, np.abs(water_d - 2.5) + (n2 - 0.5) * 2))
    lay(MUD, flat * ss(0.45, 0.8, wet + (n2 - 0.5) * 0.4) * ss(0.0, 1.0, water_d + (n1 - 0.5)))
    lay(MUD, flat * 0.9 * ss(0.62, 0.8, runoff + (n4 - 0.5) * 0.3) * (1 - top) * ss(0.6, 0.45, dip))
    shore = 1 - ss(0.7, 1.1, slope)  # the gully walls stay rock
    lay(BED, shore * np.maximum(ss(0.02, 0.4, stream), ss(0.8, -0.2, water_d + (n1 - 0.5))))
    lay(STONES, 0.85 * shore * ss(0.5, 0.8, n2) * ss(1.2, 0.2, np.abs(water_d)) * (stream < 0.95))
    lay(MOSS, 0.75 * P["moss"] * ss(0.5, 0.95, n4 * 0.6 + n1 * 0.4) * np.maximum(ss(4.0, 1.0, water_d), cave)
        * (1 - ss(0.3, 0.7, stream)) * (1 - ss(1.6, 2.4, slope)))

    # Two strongest. The lower id is the base, so neighbours with the same
    # pair agree on which is which and blend cleanly.
    # Both give up the third's weight: where second and third change places
    # both blends reach 0, so the pair changes without a step.
    order = np.argsort(-w, axis=0)[:3]
    third = np.take_along_axis(w, order[2:], 0)[0]
    order = order[:2]
    lo, hi = order.min(0), order.max(0)
    a, b = (np.take_along_axis(w, i[None], 0)[0] - third for i in (lo, hi))
    blend = np.where(b + a > 0, b / np.maximum(a + b, 1e-6), 0)
    auto = (P["auto"] > 0) & (w[CLIFF] + w[SOIL] > 0.97)
    out = (lo.astype("<u4") << 27) | (hi.astype("<u4") << 22) | (np.round(blend * 255).astype("<u4") << 14) | auto.astype("<u4")
    out |= ctl & 0b110  # holes and navigation stay

    # Tint: water's dark, seeps down the cliffs, slow drift over the valley.
    seep = P["seep"] * rock * ss(0.45, 0.85, runoff) * ss(0.35, 0.7, n2 * 0.4 + n9 * 0.6)
    # Rock layers: the old shader's bands and dip. Each layer has its own tone
    # and a dark seam under it.
    band = 1.5 + 1.5 * n25
    layer = (h + 0.041 * wx + 0.028 * wz + (n9 - 0.5) * 0.6) / band
    tone = rng.random(256)[np.floor(layer).astype(int) & 255]
    seam = ss(0.18, 0.0, layer - np.floor(layer)) * (1 - 0.5 * n1)
    strata = 1 - P["strata"] * ss(0.25, 0.55, slope - 0.5) * (0.22 * tone + 0.30 * seam)
    soak = np.clip(np.maximum(wet, 0.75 * cave), 0, 1)
    # Standing water: the low spots of damp ground.
    puddle = P["puddle"] * flat * (1 - top) * ss(0.62, 0.74, dip * 0.5 + n4 * 0.35 + n1 * 0.15) * ss(0.25, 0.6, wet) * (1 - ss(0.05, 0.4, stream))
    shade = (1 - 0.45 * puddle) * (1 - P["damp_dark"] * soak) * (1 - 0.38 * seep) * (1 - 0.22 * ss(0.5, 0.9, hollow) * (1 - rock)) * strata * (1 - P["hollow"] * (1 - sky))
    # Wheel ruts, and the pale crown between them.
    ruts = ss(0.35, 0.1, np.abs(path_d - 0.75 + (n4 - 0.5) * 0.3)) * ss(0.3, 0.7, n4) * trod * flat
    for n in ("ROAD", "FLOOR_PATH", "SADDLE_ROAD", "CAMP_ROAD", "TOWN_PATH"):
        for x, z in (k[n][0], k[n][-1]):
            ruts = ruts * ss(2.0, 6.0, near(x, z, 1, 1))  # they fade before the path ends
    shade = shade * (1 - 0.16 * ruts) * (1 - 0.14 * (1 - trod) * flat * ss(7, 3, path_d))
    drift = P["drift"] * (n25 * 0.65 + n9 * 0.35)
    warm = (n25 - 0.5) * 0.05
    rgb = np.stack([shade * (1 - drift - np.maximum(warm, 0)), shade * (1 - drift), shade * (1 - drift + np.minimum(warm, 0) * 1.5)], -1)
    alpha = 0.5 - P["damp_wet"] * np.clip(soak + 0.5 * seep, 0, 1) - 0.08 * puddle
    col = np.round(np.clip(np.dstack([rgb, alpha]), 0, 1) * 255).astype("u1")

    write(d, "new_control", out)
    write(d, "new_color", col)
    names = "cliff pale dark cut earth clay gravel stones scree soil dry turf moss mud bed".split()
    inside = (top < 0.5)
    print("in the valley:", ", ".join(f"{n} {100 * w[i][inside].mean():.0f}%" for i, n in enumerate(names)),
          f"; puddles {100 * (puddle[inside] > 0.5).mean():.1f}%; auto {100 * auto.mean():.0f}% of all")


main()
