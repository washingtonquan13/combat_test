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
from scipy.spatial import cKDTree

# Texture ids: SLOTS in native_ground.gd.
(CLIFF, PALE, DARK, CUT, EARTH, CLAY, GRAVEL, STONES, SCREE, SOIL, DRY, TURF,
 MOSS, MUD, BED) = range(15)
R, S = 256, 0.25                      # texels a region side, metres a texel
XS, ZS = range(-1, 2), range(-2, 2)   # region locations

P = dict(
    rock0=0.62, rock1=0.90,           # slope where ground turns to rock
    foot_m=4.5,                       # how far debris reaches from a cliff
    rock_min=3.0,                     # square metres a steep spot needs before it's painted as rock
    chips=0.85,                       # gravel over the open ground and along the crown of a path
    turf=1.0, moss=1.0, dry=1.0, clay=1.0, pale=1.0, seep=1.0,
    damp_dark=0.30, damp_wet=0.07,    # albedo and roughness lost where soaked
    hollow=0.35,                      # shade baked from the fine relief, as the old shader had
    rust=0.7, drips=0.8, soot=1.0,    # stains in the colour map
    puddle=1.0,                       # dark wet patches in the low spots
    strata=1.0,                       # rock layers
    wander=5.0,                       # metres paths and the camp's square stray off their ruled lines
    pad_break=0.75,                   # how far worn ground away from the paths breaks up
    drift=0.16,                       # slow light and dark across the valley
    margin=0.30,                      # how much darker ground is at a wall's foot than out in the open
    soft_m=1.1,                       # metres one ground takes to become the next
    crisp=0.36,                       # half the blend kept between two textures; the rest is one or the other
    turn=1.0, resize=1.0,             # patches of loose ground turned and scaled, against visible tiling
    auto=1.0, seed=7)

# Where grass belongs: (x, z, radius x, radius z). Plus the cliff tops.
FIRES = [(0.0, -48.0, 2.6), (66.0, -7.0, 2.8)]  # x, z, reach of the soot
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
    # A bump of a few texels gets too little of the rock texture to read as rock.
    lumps, count = ndi.label(rock > 0.35)
    area = ndi.sum_labels(np.ones_like(rock), lumps, np.arange(count + 1)) * S * S
    area[0] = 0
    rock = rock * ss(0.0, 0.6, blur((area[lumps] > P["rock_min"]).astype(float), 0.5))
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
    # Paths and the camp's square wander off their ruled lines: the same
    # shapes, read from a point pushed sideways.
    ux, uz = wx, wz
    n6, m6 = noise(rng, 7.0), noise(rng, 7.0)
    wx, wz = ux + (n6 - 0.5) * P["wander"], uz + (m6 - 0.5) * P["wander"]
    # A path bends as reshape_native.py sank it.
    bend = np.fromfile(os.path.join(d, "bend.bin"), "<f4").reshape(2, *h.shape)
    at_camp = wx, wz
    wx, wz = ux + bend[0], uz + bend[1]
    path_d = np.minimum.reduce([line(k[n]) for n in ("ROAD", "FLOOR_PATH", "SADDLE_ROAD", "CAMP_ROAD", "TOWN_PATH")])
    wx, wz = at_camp
    ox, oz = np.abs(wx - k["CAMP_O"][0]) - k["CAMP_HALF"], np.abs(wz - k["CAMP_O"][1]) - k["CAMP_HALF"]
    camp_d = np.hypot(np.maximum(ox, 0), np.maximum(oz, 0)) + np.minimum(np.maximum(ox, oz), 0)
    half = k["CAMP_HALF"]
    camp_d = (np.abs(wx - k["CAMP_O"][0]) ** 3 + np.abs(wz - k["CAMP_O"][1]) ** 3) ** (1 / 3) - half * 1.05 + (n9 - 0.5) * 9
    # The old paint's square, which the rounder one replaces, faded so its outline never shows.
    yard = ss(15.0, 8.0, np.maximum(ox, oz) + (n4 - 0.5) * 7 + (n9 - 0.5) * 5)
    push = [np.mgrid[0:h.shape[0], 0:h.shape[1]][i] + (m - 0.5) * P["wander"] / S for i, m in enumerate((m6, n6))]
    core, worn, dirt_base = (ndi.map_coordinates(blur(a.astype(float), 0.8), push, order=1, mode="nearest") for a in (core, worn, dirt_base))
    # Outside the pit the old paint only leaves slabs with straight sides; the paths are drawn below.
    kept = ss(24.0, 20.0, np.hypot(ux - k["CAMP"][0], uz - k["CAMP"][1]))
    core, worn, dirt_base = core * kept, worn * kept, dirt_base * kept
    wx, wz = ux, uz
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
    lay(DRY, P["dry"] * ss(0.35, 1.05, n25 * 0.45 + n9 * 0.3 + n2 * 0.25 + (0.5 - dip) * 0.6 - runoff * 0.3 + (n1 - 0.5) * 0.45))
    # The dry texture is smooth, so its widest stretches carry chippings.
    lay(GRAVEL, P["chips"] * (1 - ss(0.6, 0.8, slope)) * ss(0.2, 0.6, w[DRY]) * ss(0.42, 0.62, n4 * 0.5 + n2 * 0.3 + n1 * 0.2))
    # Grass, only in its spots.
    spot = np.maximum.reduce([ss(1.3, 0.45, near(*g) + (n4 - 0.5) * 0.6 + (n1 - 0.5) * 0.5) for g in GRASS_SPOTS])
    spot = np.maximum(spot, top * ss(0.45, 0.6, n9 * 0.7 + n2 * 0.3))
    lay(TURF, P["turf"] * spot * ss(0.48, 0.28, slope) * ss(0.0, 1.1, n2 * 0.6 + n1 * 0.4 + spot - 0.7) * (0.5 + 0.5 * ss(0.2, 0.8, n1)) * ss(9.0, 14.0, cave_d + (n4 - 0.5) * 4))
    # What falls off a cliff lies at its foot, big pieces nearest.
    # It comes down in places: a wide apron here, bare rock into soil there.
    foot = P["foot_m"] * (0.15 + 1.5 * ss(0.3, 0.95, n9 * 0.75 + n2 * 0.25))
    gaps = ss(0.3, 0.5, n9 * 0.5 + n4 * 0.5)
    fallen = ss(0.8, 1.8, above) * (1 - ss(0.6, 0.85, slope)) * ss(0.5, 0.1, h - blur(h, 2.5)) * gaps
    f = to_cliff + (n1 - 0.5) * 1.2
    lay(GRAVEL, fallen * ss(1.5, 0.5, f / foot))
    lay(STONES, fallen * ss(0.85, 0.4, f / foot))
    lay(SCREE, fallen * ss(0.5, 0.2, f / foot))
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
    # How hard a stretch is trodden changes along it, and its width with it.
    use = 0.35 + 0.65 * ss(0.25, 0.65, n9 * 0.6 + n4 * 0.4)
    edge = ss(3.8, 0.7, path_d + (n1 - 0.5) * 1.6 + (n4 - 0.5) * 2.2) * (0.55 + 0.45 * use)
    trod = np.maximum.reduce([edge * ss(4.0, 3.0, path_d), ss(0.1, 0.65, core + (n1 - 0.5) * 0.35), worn, dirt_base * 0.8])
    ring = ss(7.0, 0.5, camp_d + (n4 - 0.5) * 5)
    flat = 1 - ss(0.6, 0.8, slope)
    lay(GRAVEL, flat * 0.7 * ss(5.5, 2.0, path_d + (n2 - 0.5) * 2.4) * ss(0.1, 0.9, n9))
    # A vertex holds two textures. Only soil may meet the worn earth, or a third one
    # takes turns with them along the edge and cuts it into steps.
    onpath = ss(4.5, 2.5, path_d + (n2 - 0.5) * 1.5)
    trod = trod * (1 - yard) + yard * np.maximum(trod * ss(1.5, -2.5, camp_d + (n2 - 0.5) * 3), edge * onpath)
    # The camp is worn where people walk: a lane through it, its middle, and less towards its sides.
    camp_in = ss(2.0, -2.0, camp_d)
    lanes = np.maximum(ss(5.0, 1.5, np.abs(wx - k["CAMP_O"][0] + (n9 - 0.5) * 8)), ss(-5.0, -11.0, camp_d + (n4 - 0.5) * 5))
    idle = camp_in * (1 - lanes) * ss(0.35, 0.6, n4 * 0.5 + n2 * 0.3 + n1 * 0.2)
    trod = trod * (1 - idle)
    trod = blur(trod * (onpath + (1 - onpath) * (1 - P["pad_break"] * ss(0.2, 1.0, n9 * 0.75 + n2 * 0.25))), P["soft_m"])
    lay(SOIL, flat * ss(0.0, 0.5, blur(trod, 1.2)) * (1 - trod) * (1 - wet))
    ring = ring * (1 - blur(idle, P["soft_m"]))
    lay(EARTH, flat * np.maximum(trod, ring * (0.5 + 0.5 * n9)))
    # Grit gathers on the crown of a path, between the wheels, well inside its edges.
    lay(GRAVEL, 0.8 * P["chips"] * flat * ss(1.5, 0.7, path_d + (n1 - 0.5) * 1.2) * ss(0.55, 0.8, trod) * ss(0.32, 0.55, n4 * 0.5 + n1 * 0.5))
    # Chippings lie where feet don't keep the camp swept.
    lay(GRAVEL, 0.8 * flat * blur(idle * ss(0.45, 0.7, n9 * 0.6 + n2 * 0.4), 0.3))
    # Mud dries and cracks where water stood: the low, level spots of worn ground.
    level = flat * ss(0.16, 0.06, slope)
    lay(CLAY, level * P["clay"] * np.maximum(trod, ring) * 0.95 * ss(0.62, 0.72, dip * 0.5 + n4 * 0.35 + n1 * 0.15) * (1 - wet))
    n14 = noise(rng, 14.0)
    open_yard = np.maximum(ss(1.0, -4.0, camp_d), ss(13.0, 9.0, pit_d))
    # The pit floor: chippings under the walls, thinning towards the trodden middle.
    floor = flat * ss(22.0, 19.0, pit_d)
    reach = to_cliff + (n4 - 0.5) * 4 + (n1 - 0.5) * 1.5
    lay(GRAVEL, 0.85 * floor * ss(8.0, 1.5, reach))
    lay(STONES, 0.8 * floor * ss(3.5, 0.5, reach))
    # Ground nobody walks on, in the camp's corners and under the pit's walls, stays damp and soft.
    edge_of = np.maximum(ss(-8.0, -2.5, camp_d) * ss(1.0, -2.0, camp_d), ss(6.0, 2.0, reach) * ss(13.0, 9.0, pit_d))
    soft = blur(flat * open_yard * edge_of * ss(0.35, 0.8, n14 * 0.7 + n4 * 0.3), P["soft_m"]) * ss(1.5, 4.0, path_d)
    # Small flecks of mud read as stuck-on squares.
    spots, count = ndi.label(soft > 0.3)
    size = ndi.sum_labels(np.ones_like(soft), spots, np.arange(count + 1)) * S * S
    soft = soft * ss(0.0, 0.6, blur(((spots > 0) & (size[spots] > 8.0)).astype(float), 0.5))
    # Damp soil all round it first, so mud only ever meets soil.
    lay(SOIL, ss(0.03, 0.3, blur(soft, 1.4)))
    lay(MUD, 0.8 * ss(0.25, 0.9, soft))
    # Water's edge.
    lay(SOIL, (1 - rock) * 0.75 * ss(3.0, 0.0, np.abs(water_d - 2.5) + (n2 - 0.5) * 2))
    lay(MUD, (1 - rock) * ss(3.2, 0.8, water_d + (n4 - 0.5) * 3.0) * ss(0.0, 0.6, water_d + (n1 - 0.5)))
    lay(MUD, flat * ss(0.32, 0.62, wet + (n2 - 0.5) * 0.4) * ss(0.0, 1.0, water_d + (n1 - 0.5)))
    washed = blur(flat * ss(0.5, 0.68, runoff + (n4 - 0.5) * 0.3) * (1 - top) * ss(0.6, 0.45, dip), 0.6) * ss(1.5, 4.0, path_d)
    lay(SOIL, ss(0.03, 0.3, blur(washed, 1.0)))
    lay(MUD, 0.8 * ss(0.2, 0.9, washed))
    shore = 1 - ss(0.7, 1.1, slope)  # the gully walls stay rock
    lay(BED, shore * np.maximum(ss(0.02, 0.4, stream), ss(0.8, -0.2, water_d + (n1 - 0.5))))
    lay(STONES, 0.85 * shore * ss(0.5, 0.8, n2) * ss(1.2, 0.2, np.abs(water_d)) * (stream < 0.95))
    lay(MOSS, 0.75 * P["moss"] * ss(0.4, 0.7, n4 * 0.6 + n1 * 0.4) * np.maximum(ss(4.0, 1.0, water_d), cave)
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
    # One or the other, with the textures' own heights drawing the line between them.
    blend = ss(0.5 - P["crisp"], 0.5 + P["crisp"], blend)
    auto = (P["auto"] > 0) & (w[CLIFF] + w[SOIL] > 0.97)
    out = (lo.astype("<u4") << 27) | (hi.astype("<u4") << 22) | (np.round(blend * 255).astype("<u4") << 14) | auto.astype("<u4")
    out |= ctl & 0b110  # holes and navigation stay
    # Patches some metres across, each turned and scaled its own way, ragged at the edges. Rock keeps its beds level.
    seeds = rng.uniform(0, [h.shape[0], h.shape[1]], (int(h.size * S * S / 30), 2))
    at = np.stack([np.mgrid[0:h.shape[0], 0:h.shape[1]][i] + (m - 0.5) * 14 + rng.normal(0, 0.8, h.shape) for i, m in enumerate((n2, n1))], -1)
    cell = cKDTree(seeds).query(at)[1]
    loose = ~np.isin(lo, (CLIFF, PALE, DARK, CUT)) & ~np.isin(hi, (PALE, DARK, CUT)) & ~auto
    turn = rng.integers(0, 16, len(seeds))[cell] if P["turn"] else np.zeros_like(cell)
    size = np.array([0, 0, 1, 7])[rng.integers(0, 4, len(seeds))][cell] if P["resize"] else np.zeros_like(cell)
    out |= np.where(loose, turn << 10 | size << 7, 0).astype("<u4")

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
    puddle = P["puddle"] * flat * (1 - top) * np.maximum(ss(0.52, 0.62, dip * 0.5 + n4 * 0.35 + n1 * 0.15) * ss(0.12, 0.4, wet), 0.8 * soft * ss(0.55, 0.7, n2 * 0.5 + n4 * 0.5)) * (1 - ss(0.05, 0.4, stream))
    shade = (1 - 0.45 * puddle) * (1 - P["damp_dark"] * soak) * (1 - 0.38 * seep) * (1 - 0.22 * ss(0.5, 0.9, hollow) * (1 - rock)) * strata * (1 - P["hollow"] * (1 - sky))
    # Wheel ruts, and the pale crown between them.
    ruts = ss(0.35, 0.1, np.abs(path_d - 0.75 + (n4 - 0.5) * 0.3)) * ss(0.3, 0.7, n4) * trod * flat
    for n in ("ROAD", "FLOOR_PATH", "SADDLE_ROAD", "CAMP_ROAD", "TOWN_PATH"):
        for x, z in (k[n][0], k[n][-1]):
            ruts = ruts * ss(2.0, 6.0, near(x, z, 1, 1))  # they fade before the path ends
    shade = shade * (1 - 0.16 * ruts) * (1 - 0.14 * (1 - trod) * flat * ss(7, 3, path_d))
    drift = P["drift"] * (n25 * 0.65 + n9 * 0.35)
    # Open ground is dusty and pale; towards the walls it keeps its damp, and
    # right against them the sky barely reaches it.
    margin = P["margin"] * flat * (1 - top) * (1 - 0.6 * trod)
    shade = shade * (1 - margin * ss(9.0, 1.0, to_cliff + (n9 - 0.5) * 6)) * (1 - margin * ss(1.6, 0.2, to_cliff + (n1 - 0.5) * 0.4) * ss(0.4, 1.5, above))
    warm = (n25 - 0.5) * 0.05
    # Stains. Rims bleach, and drips run down from them; iron rusts the cut walls; fires leave soot.
    streak = ndi.gaussian_filter(rng.random(h.shape), 1.2)
    streak = ss(0.48, 0.62, (streak - streak.min()) / np.ptp(streak))
    drips = rock * ss(0.3, 2.5, above) * ss(6.0, 2.5, above) * streak * ss(0.4, 0.6, n9)
    rust = P["rust"] * rock * ss(24.0, 20.0, pit_d) * ss(0.72, 0.86, n4 * 0.6 + n2 * 0.4) * streak * ss(1.4, 2.2, slope)
    soot = np.zeros(h.shape)
    for x, z, radius in FIRES:
        soot = np.maximum(soot, ss(1.0, 0.15, near(x, z, radius, radius) + (n1 - 0.5) * 0.5 + (n2 - 0.5) * 0.4))
    shade = shade * (1 - 0.28 * P["drips"] * drips) * (1 - 0.7 * P["soot"] * soot)
    rgb = np.stack([shade * (1 - drift - np.maximum(warm, 0)), shade * (1 - drift), shade * (1 - drift + np.minimum(warm, 0) * 1.5)], -1)
    rgb = rgb * (1 - rust[..., None] * np.array([0.05, 0.28, 0.45]))
    alpha = 0.5 - P["damp_wet"] * np.clip(soak + 0.5 * seep, 0, 1) - 0.08 * puddle
    col = np.round(np.clip(np.dstack([rgb, alpha]), 0, 1) * 255).astype("u1")

    write(d, "new_control", out)
    write(d, "new_color", col)
    names = "cliff pale dark cut earth clay gravel stones scree soil dry turf moss mud bed".split()
    inside = (top < 0.5)
    print("in the valley:", ", ".join(f"{n} {100 * w[i][inside].mean():.0f}%" for i, n in enumerate(names)),
          f"; puddles {100 * (puddle[inside] > 0.5).mean():.1f}%; auto {100 * auto.mean():.0f}% of all")


main()
