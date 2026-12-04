"""World plan: the overworld's logic, before any geometry.

A prototype of the two-pass generator (before the fall, then the fall),
planned on a 12.8 m grid over the same painted map build_tile_world.py
reads. It decides roads, lots, catastrophes, decay tiers, caps, move cost
and zones, and writes them as data plus preview images. It builds no mesh
and touches nothing the live map reads.

Who decides what (the hybrid, "option C"):
  the painting         ground, hills, forest, city, river (world_tiles.txt)
  landmarks.json       landmarks by id, tile and offset; doors and NPCs
                       ride on a landmark as anchors
  painted = and -      hints: routing is cheaper through those tiles
  this file            every road, every lot, everything after the fall

Pass 1, before the fall
  1. terrain fields, borrowed from build_tile_world (land, river, forest)
  2. the road graph: Delaunay over landmarks, its MST plus short loops;
     class from importance; highways run edge to edge through the city
  3. each road routed by Dijkstra over slope, water and forest cost,
     highways first; a placed road is cheap to reuse, so later ones merge
  4. junctions where routes meet; each segment smoothed for drawing
  5. ribbon lots along roads, deeper near important places
Pass 2, the fall and what grew back
  6. catastrophes: craters (the city blasts), a flood, a fault
  7. decay tiers 1-4; fortified hubs pinned at 1; neighbours differ by
     at most one (a min sweep, which is 1-Lipschitz)
  8. road states from tier: intact, cracked, ghost; cuts sever
  9. caps: every dead end is a severance, a barricade or a ghost start
     (asserted)
 10. reachability: a cut that would strand a landmark is spared
 11. lot decay picks a kit piece from the theme
 12. move cost and zone id baked per cell

Run: python tools/overworld_kit/world_plan.py [--seed 1999] [--theme postapoc]
Writes tools/overworld_kit/plan_out/ (plan.npz, plan.json, *.png).
"""
import argparse
import hashlib
import heapq
import json
import math
import os
import sys
import time
from unittest import mock

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy import ndimage
from scipy.sparse import csr_matrix
from scipy.sparse.csgraph import dijkstra, minimum_spanning_tree
from scipy.spatial import Delaunay

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
for _m in ("bpy", "bmesh", "mathutils"):
    sys.modules.setdefault(_m, mock.MagicMock())
import build_tile_world as B  # noqa: E402  (its main() only runs as __main__)

HALF, TILE = B.HALF, B.TILE
PC = 12.8  # plan cell, metres
PN = int(round(2 * HALF / PC))
_c = -HALF + (np.arange(PN) + 0.5) * PC
PX, PY = np.meshgrid(_c, _c)  # [row = y from the south, column = x]
N8 = ((0, 1), (1, 0), (0, -1), (-1, 0), (1, 1), (1, -1), (-1, 1), (-1, -1))

HIGHWAY, ARTERIAL, ROAD, TRACK = 4, 3, 2, 1
CLASS_NAME = {HIGHWAY: "highway", ARTERIAL: "arterial", ROAD: "road", TRACK: "track"}
INTACT, CRACKED, GHOST, SEVERED = 0, 1, 2, 3
STATE_NAME = {INTACT: "intact", CRACKED: "cracked", GHOST: "ghost", SEVERED: "severed"}
SEVERANCE, BARRICADE, GHOST_START = "severance", "barricade", "ghost_start"


# ------------------------------------------------------------------ theme

THEMES = {
    "postapoc": {
        "tiers": {1: "Core", 2: "Urban Ruin", 3: "Overgrown", 4: "Wilderness"},
        "catastrophes": {"crater": "Blast crater", "flood": "Burst-dam flood", "fault": "Quake fault"},
        "caps": {SEVERANCE: "Catastrophic Severance", BARRICADE: "Fortified Barricade", GHOST_START: "Ghost Road"},
        # lot kit by [decay tier][density band]
        "kit": {
            1: {"dense": "block_lived", "mid": "house_patched", "sparse": "farm_worked"},
            2: {"dense": "block_shell", "mid": "house_burnt", "sparse": "farm_wrecked"},
            3: {"dense": "block_vined", "mid": "house_vined", "sparse": "farm_gone_to_seed"},
            4: {"dense": "foundation_rubble", "mid": "foundation", "sparse": "fence_posts"},
        },
    },
    "fantasy": {
        "tiers": {1: "Warded Hold", 2: "Ruined Quarter", 3: "Wildwood Ruin", 4: "Untamed"},
        "catastrophes": {"crater": "Starfall pit", "flood": "Drowned vale", "fault": "Rift"},
        "caps": {SEVERANCE: "Rift Break", BARRICADE: "Palisade Gate", GHOST_START: "Old Way"},
        "kit": {
            1: {"dense": "tenement_lived", "mid": "cottage", "sparse": "croft"},
            2: {"dense": "tenement_ruin", "mid": "cottage_burnt", "sparse": "croft_ruin"},
            3: {"dense": "tenement_ivy", "mid": "cottage_ivy", "sparse": "croft_wild"},
            4: {"dense": "plinth_stones", "mid": "hearth_stones", "sparse": "dry_wall"},
        },
    },
}


def stream(seed, step):
    """One independent random stream per step, so changing one step's draws
    never shifts another's."""
    h = hashlib.sha256(f"{seed}:{step}".encode()).digest()
    return np.random.default_rng(int.from_bytes(h[:8], "little"))


# ------------------------------------------------------------------ grid helpers

def cell_of(x, y):
    j = int(np.clip((x + HALF) / PC, 0, PN - 1))
    i = int(np.clip((y + HALF) / PC, 0, PN - 1))
    return i * PN + j


def pos_of(k):
    return np.array((_c[k % PN], _c[k // PN]))


def tile_mask(pred):
    col = np.clip(((PX + HALF) / TILE).astype(int), 0, B.NT - 1)
    row = np.clip(((HALF - PY) / TILE).astype(int), 0, B.NT - 1)
    T = np.array([[pred(B.TILES[r][c]) for c in range(B.NT)] for r in range(B.NT)])
    return T[row, col]


def lip_clamp(t):
    """t[c] = min over neighbours of t[n] + 1, to a fixed point: neighbours
    then differ by at most one, and nothing is raised."""
    t = t.copy()
    while True:
        p = np.pad(t, 1, constant_values=99)
        m = t.copy()
        for di, dj in N8:
            m = np.minimum(m, p[1 + di:1 + di + PN, 1 + dj:1 + dj + PN] + 1)
        if (m == t).all():
            return t
        t = m


def grid_graph(cost, Hp, climb=6.0):
    """8-connected weighted graph; inf cost cells have no edges."""
    rows, cols, w = [], [], []
    idx = np.arange(PN * PN).reshape(PN, PN)
    for di, dj in N8:
        a = idx[max(0, -di):PN - max(0, di), max(0, -dj):PN - max(0, dj)]
        b = idx[max(0, di):PN - max(0, -di) or None, max(0, dj):PN - max(0, -dj) or None]
        ca, cb = cost.flat[a.ravel()], cost.flat[b.ravel()]
        ok = np.isfinite(ca) & np.isfinite(cb)
        step = PC * math.hypot(di, dj)
        dh = np.abs(Hp.flat[a.ravel()] - Hp.flat[b.ravel()])
        rows.append(a.ravel()[ok])
        cols.append(b.ravel()[ok])
        w.append((step * (ca + cb) / 2 + climb * dh)[ok])
    return csr_matrix((np.concatenate(w), (np.concatenate(rows), np.concatenate(cols))), shape=(PN * PN, PN * PN))


def route(cost, Hp, a, b):
    d, pred = dijkstra(grid_graph(cost, Hp), indices=a, return_predecessors=True)
    if not np.isfinite(d[b]):
        return None
    path, k = [b], b
    while k != a:
        k = int(pred[k])
        path.append(k)
    return path[::-1]


def connected(adj, start, removed=frozenset()):
    seen, stack = {start}, [start]
    while stack:
        u = stack.pop()
        for v in adj.get(u, ()):
            if v not in seen and frozenset((u, v)) not in removed:
                seen.add(v)
                stack.append(v)
    return seen


# ------------------------------------------------------------------ the plan

def plan(seed, theme_name):
    T0 = time.time()
    theme = THEMES[theme_name]
    log = []

    def say(*a):
        s = " ".join(str(x) for x in a)
        log.append(s)
        print(s)

    # 1. terrain, exactly as build_tile_world.main() makes it
    Ub = B.tile_field(lambda t: t[0] == "C", 120)
    Ub = np.clip(Ub + 4 * Ub * (1 - Ub) * ((B.fbm(B.GX, B.GY, 480, 77) - 0.5) * 1.3 + (B.fbm(B.GX, B.GY, 150, 78) - 0.5) * 0.5), 0, 1)
    K = B.tile_field(lambda t: t[0] == "^" or t == "L1", 130)
    F = B.tile_field(lambda t: t[0] == "f" or t == "L3", 90)
    F = B.sstep((F + (B.fbm(B.GX, B.GY, 130, 81) - 0.5) * 0.55 - 0.38) / 0.16)
    G = B.Graph("v")
    G.run_off(2700.0)
    river_all = B.spline(B.meander(B.thin(max(G.walk(), key=len)), 70.0, 11), 6.0)
    river = river_all[(np.abs(river_all[:, 0]) <= HALF + 12) & (np.abs(river_all[:, 1]) <= HALF + 12)]
    river_d = np.full((B.GN, B.GN), 300.0)
    B.stamp_dist(river_d, river, 260.0)
    sites = B.find_sites()
    ctiles = np.array([B.centre(c, r) for r in range(B.NT) for c in range(B.NT) if B.ground(c, r) == "C"])
    cc = ctiles.mean(0)
    park = cc + np.array((-340.0, -360.0))
    H = B.land(Ub, K, river_d, sites, park)

    Hp = B.samp(H, PX, PY)
    Up = B.samp(Ub, PX, PY)
    Fp = B.samp(F, PX, PY)
    Kp = B.samp(K, PX, PY)
    Rd = B.samp(river_d, PX, PY)
    wet = Rd < B.RIVER_W / 2
    gy, gx = np.gradient(Hp, PC)
    slope = np.hypot(gx, gy)
    say(f"terrain {PN}x{PN} cells of {PC} m, {time.time() - T0:.1f}s")

    # landmarks and anchors
    L = json.load(open(os.path.join(HERE, "landmarks.json"), encoding="utf-8"))
    marks = []
    for m in L["landmarks"]:
        p = B.centre(*m["tile"]) + np.array(m["offset"], float)
        marks.append({**m, "p": p, "cell": cell_of(*p)})
    by_id = {m["id"]: m for m in marks}

    # highway exits: where a painted highway runs off the map
    exits = []
    Gh = B.Graph("h")
    for node in Gh.tiles():
        _, c, r = node
        outs = [d for d in B.DIRS if not B.inside(c + d[0], r + d[1])]
        if Gh.deg(node) >= 2 or not outs:
            continue
        linked = [(b[1] - c, b[2] - r) for b, _ in Gh.adj[node] if b[0] == "t"]
        dc, dr = next((o for o in outs if (-o[0], -o[1]) in linked), outs[0])
        x = B.edge_point(c, r, dc, dr, "h") - np.array((dc, -dr)) * PC
        exits.append({"id": f"exit_{len(exits)}", "p": x, "cell": cell_of(*x)})
    say("landmarks", len(marks), "exits", len(exits))

    # terrain cost (no hints, no roads): what walking and building both pay
    base = 1.0 + 40.0 * slope ** 2 + 0.7 * Fp + 0.3 * Kp - 0.2 * Up
    base = np.where(wet, 28.0, base)
    for m in marks + exits:
        base.flat[m["cell"]] = 1.0
    hint = {HIGHWAY: tile_mask(lambda t: t[0] != "L" and t[1] in "=#"),
            ROAD: tile_mask(lambda t: t[0] != "L" and t[1] in "-+")}

    # 2. the road graph
    P = np.array([m["p"] for m in marks])
    tri = Delaunay(P)
    cand = set()
    for s in tri.simplices:
        for a, b in ((s[0], s[1]), (s[1], s[2]), (s[0], s[2])):
            cand.add((min(a, b), max(a, b)))
    n = len(marks)
    Wm = np.zeros((n, n))
    for a, b in cand:
        Wm[a, b] = np.linalg.norm(P[a] - P[b])
    mst = minimum_spanning_tree(csr_matrix(Wm)).toarray()
    mst = mst + mst.T
    links = {(a, b) for a, b in cand if mst[a, b] > 0}
    Dm = dijkstra(csr_matrix(mst), directed=False)
    for a, b in sorted(cand - links, key=lambda e: Wm[e]):
        ln = Wm[a, b]
        if ln < 1500 and Dm[a, b] > 1.6 * ln:
            links.add((a, b))
            say("loop", marks[a]["id"], "-", marks[b]["id"], f"{ln:.0f} m vs {Dm[a, b]:.0f} m by tree")
    plan_links = []
    hub = by_id["city_centre"]
    for e in exits:
        plan_links.append((HIGHWAY, e, hub))
    for a, b in links:
        mi = min(marks[a]["importance"], marks[b]["importance"])
        plan_links.append((ARTERIAL if mi >= 4 else ROAD if mi >= 2 else TRACK, marks[a], marks[b]))
    plan_links.sort(key=lambda t: (-t[0], np.linalg.norm(t[1]["p"] - t[2]["p"])))

    # 3. route, highways first; placed road is cheap to reuse
    rclass = np.zeros((PN, PN), np.int8)
    edges = {}  # frozenset(cell a, cell b) -> class
    adj = {}
    routes = []
    for cls, a, b in plan_links:
        cost = base.copy()
        h = hint[HIGHWAY] if cls == HIGHWAY else hint[ROAD]
        cost = np.where(h, cost * (0.45 if cls == HIGHWAY else 0.6), cost)
        cost = np.where(rclass > 0, cost * 0.4, cost)
        if cls == HIGHWAY:  # a highway keeps out of the hills and woods harder
            cost = cost + 1.5 * Fp + 2.0 * Kp
        path = route(cost, Hp, a["cell"], b["cell"])
        if path is None:
            raise RuntimeError(f"no route {a['id']} -> {b['id']}")
        for k in path:
            rclass.flat[k] = max(rclass.flat[k], cls)
        for u, v in zip(path[:-1], path[1:]):
            e = frozenset((u, v))
            edges[e] = max(edges.get(e, 0), cls)
            adj.setdefault(u, set()).add(v)
            adj.setdefault(v, set()).add(u)
        routes.append({"cls": cls, "from": a["id"], "to": b["id"], "cells": len(path)})
        say(f"route {CLASS_NAME[cls]:8s} {a['id']:>12s} -> {b['id']:<12s} {len(path) * PC:6.0f} m")
    say(f"routed {len(routes)} in {time.time() - T0:.1f}s")

    # 3b. city streets: a block grid inside the painted city, turned to the
    # main roads through it and bent slowly, so it reads as a planned
    # quarter that grew. A street is where a block index changes between
    # neighbours, so each is a 4-connected line and two that cross share a
    # cell: every crossing is a real junction. Every third line is an avenue.
    citym = (Up > 0.55) & ~wet & (slope < 0.3)
    main_cells = [k for k in np.flatnonzero((rclass >= ARTERIAL).ravel()) if np.hypot(*(pos_of(k) - cc)) < 700]
    Q = np.array([pos_of(k) for k in main_cells]) - cc
    ev, evec = np.linalg.eigh(Q.T @ Q)
    th = math.atan2(evec[1, -1], evec[0, -1]) + 0.3 * (B.samp(B.fbm(B.GX, B.GY, 900, 91), PX, PY) - 0.5)
    X = PX - cc[0] + 30 * (B.samp(B.fbm(B.GX, B.GY, 300, 92), PX, PY) - 0.5)
    Y = PY - cc[1] + 30 * (B.samp(B.fbm(B.GX, B.GY, 300, 93), PX, PY) - 0.5)
    BLK = 90.0
    iu = np.floor((X * np.cos(th) + Y * np.sin(th)) / BLK).astype(int)
    iv = np.floor((-X * np.sin(th) + Y * np.cos(th)) / BLK).astype(int)

    # The street is the low side of each boundary, taken against all eight
    # neighbours: that line is 4-connected however the warped boundary
    # steps (testing only right and down neighbours leaves diagonal-only
    # steps, and spur pruning then deletes the whole cross street).
    def level_edges(ix):
        p = np.pad(ix, 1, mode="edge")
        hi = np.zeros(ix.shape, bool)
        for di in (-1, 0, 1):
            for dj in (-1, 0, 1):
                if di or dj:
                    hi |= p[1 + di:1 + di + ix.shape[0], 1 + dj:1 + dj + ix.shape[1]] > ix
        return hi, hi & (ix % 3 == 0)

    eu, au = level_edges(iu)
    evv, av_ = level_edges(iv)
    street = citym & (eu | evv) & (rclass == 0)
    avenue = street & (au | av_)
    sadj = {}
    for k in np.flatnonzero(street.ravel()):
        i, j = divmod(int(k), PN)
        for di, dj in ((0, 1), (1, 0), (0, -1), (-1, 0)):
            ii, jj = i + di, j + dj
            # the highway counts: through the city it runs at grade, as a
            # boulevard, so a quarter it borders opens onto it
            if 0 <= ii < PN and 0 <= jj < PN and (street[ii, jj] or rclass[ii, jj] > 0):
                v = ii * PN + jj
                sadj.setdefault(int(k), set()).add(v)
    # prune spurs: a street that leads nowhere was never built
    stack = [k for k, vs in sadj.items() if len(vs) <= 1]
    while stack:
        k = stack.pop()
        if k not in sadj:
            continue
        for v in sadj.pop(k):
            if v in sadj:
                sadj[v].discard(k)
                if len(sadj[v]) <= 1:
                    stack.append(v)
    # and loops that never meet a road
    tied, front = set(), [k for k, vs in sadj.items() if any(v not in sadj for v in vs)]
    while front:
        k = front.pop()
        if k in tied:
            continue
        tied.add(k)
        front.extend(v for v in sadj[k] if v in sadj and v not in tied)
    sadj = {k: vs for k, vs in sadj.items() if k in tied}
    for k, vs in sadj.items():
        ck = ARTERIAL if avenue.flat[k] else ROAD
        rclass.flat[k] = ck
        for v in vs:
            e = frozenset((k, v))
            cv = ARTERIAL if (v in sadj and avenue.flat[v] and avenue.flat[k]) else ROAD
            edges[e] = max(edges.get(e, 0), cv)
            adj.setdefault(k, set()).add(v)
            adj.setdefault(v, set()).add(k)
    street = np.zeros((PN, PN), bool)
    street.flat[list(sadj)] = True
    say("city streets", len(sadj), "cells", f"block {BLK:.0f} m", f"grid turned {math.degrees(math.atan2(evec[1, -1], evec[0, -1])):.0f} deg")

    # pre-fall reachability: every landmark on the network
    pre = connected(adj, by_id["town"]["cell"])
    for m in marks + exits:
        assert m["cell"] in pre, f"{m['id']} not on the road network before the fall"
    say("pre-fall: every landmark and exit on one network")

    # hint coverage: how many painted road tiles carry a road
    for cls, h in hint.items():
        tiles = {}
        col = np.clip(((PX + HALF) / TILE).astype(int), 0, B.NT - 1)
        row = np.clip(((HALF - PY) / TILE).astype(int), 0, B.NT - 1)
        for i, j in zip(*np.nonzero(h)):
            tiles.setdefault((col[i, j], row[i, j]), False)
            if rclass[i, j] >= (HIGHWAY if cls == HIGHWAY else TRACK):
                tiles[(col[i, j], row[i, j])] = True
        miss = sorted(k for k, v in tiles.items() if not v)
        say(f"hint {CLASS_NAME[cls]}: {sum(tiles.values())}/{len(tiles)} painted tiles carry one", "missed", miss)

    # 4. junctions and segments
    special = {m["cell"] for m in marks + exits}
    nodes = {u for u in adj if len(adj[u]) != 2 or u in special}
    segs, used = [], set()
    for a in nodes:
        for b in adj[a]:
            if frozenset((a, b)) in used:
                continue
            used.add(frozenset((a, b)))
            cells, prev, cur = [a, b], a, b
            while cur not in nodes:
                nxt = next(v for v in adj[cur] if v != prev)
                used.add(frozenset((cur, nxt)))
                cells.append(nxt)
                prev, cur = cur, nxt
            cls = max(edges[frozenset(e)] for e in zip(cells[:-1], cells[1:]))
            segs.append({"cells": cells, "cls": cls})
    junctions = [u for u in nodes if len(adj[u]) >= 3]
    say("segments", len(segs), "junctions", len(junctions))

    def polyline(cells):
        pts = [pos_of(k) for k in cells]
        if len(pts) < 3:
            return np.array(pts)
        return B.spline(B.thin(pts, 40.0), 4.0)

    for s in segs:
        s["line"] = polyline(s["cells"])

    # 5. ribbon lots
    W = np.zeros((PN, PN))
    for m in marks:
        W += m["importance"] * np.exp(-np.hypot(PX - m["p"][0], PY - m["p"][1]) / 380.0)
    density = np.clip(W / 5.0, 0, 1)
    density = np.maximum(density, B.sstep((Up - 0.35) / 0.4))
    lot = np.zeros((PN, PN), np.int32)  # lot id + 1
    lots = []
    blocked = (rclass > 0) | wet | (slope > 0.3) | citym  # the city is filled by blocks, below
    for s in segs:
        if s["cls"] == HIGHWAY:
            continue  # limited access: nothing fronts a highway
        cells = s["cells"]
        for t in range(2, len(cells) - 2, 2):
            k = cells[t]
            i, j = divmod(k, PN)
            ia, ja = divmod(cells[t - 2], PN)
            ib, jb = divmod(cells[t + 2], PN)
            tx, ty = jb - ja, ib - ia
            ln = math.hypot(tx, ty) or 1.0
            nx, ny = -ty / ln, tx / ln
            d = density[i, j] * (1.0 if s["cls"] >= ROAD else 0.5)
            depth = int(round(1 + 3 * d))
            if d < 0.12:
                continue
            for side in (1, -1):
                strip = []
                for q in range(1, depth + 1):
                    for w_ in (0.0, 0.5):  # two along, so strips touch
                        ii = int(round(i + side * ny * q + w_ * ty / ln))
                        jj = int(round(j + side * nx * q + w_ * tx / ln))
                        if 0 <= ii < PN and 0 <= jj < PN and not blocked[ii, jj] and lot[ii, jj] == 0:
                            strip.append(ii * PN + jj)
                if len(strip) >= 2:
                    lid = len(lots)
                    for c in strip:
                        lot.flat[c] = lid + 1
                    band = "dense" if d > 0.6 else "mid" if d > 0.3 else "sparse"
                    lots.append({"id": lid, "cells": strip, "road": k, "band": band, "density": float(d), "kind": "ribbon"})
    n_ribbon = len(lots)
    # city blocks: what the streets enclose, one lot per grid block, so a
    # block a pruned street failed to close still splits on the grid
    open_city = citym & (rclass == 0)
    comp, _ = ndimage.label(open_city)
    key = np.where(open_city, (comp.astype(np.int64) * 4096 + (iu % 64)) * 64 + (iv % 64), -1)
    road_near = ndimage.maximum_filter(rclass > 0, 3)
    for kv in np.unique(key[key >= 0]):
        cells = np.flatnonzero((key == kv).ravel())
        if len(cells) < 3 or not road_near.flat[cells].any():
            continue
        lid = len(lots)
        lot.flat[cells] = lid + 1
        d = float(density.flat[cells].mean())
        band = "dense" if Up.flat[cells].mean() > 0.7 else "mid"
        lots.append({"id": lid, "cells": cells.tolist(), "road": int(cells[0]), "band": band, "density": d, "kind": "block"})
    city = citym & (lot > n_ribbon)
    say("ribbon lots", n_ribbon, "city blocks", len(lots) - n_ribbon, "lot cells", int((lot > 0).sum()))

    # 6. catastrophes
    rng = stream(seed, "catastrophe")
    craters = []
    # strikes fall on the city, never on top of one another: a new bowl
    # keeps its rim clear of every earlier one
    picks = []
    for br in (200, 130, 120, 110, 100, 90):
        for _ in range(200):
            a_, r_ = rng.uniform(0, 2 * math.pi), rng.uniform(0, 520)
            dx, dy = r_ * math.cos(a_), r_ * math.sin(a_)
            if all(math.hypot(dx - qx, dy - qy) > (br + qb) * 0.85 for qx, qy, qb in picks):
                break
        picks.append((dx, dy, float(br)))
    for dx, dy, br in picks:
        x, y = cc[0] + dx, cc[1] + dy
        for _ in range(20):  # off the river, as the live build does
            if float(B.samp(river_d, x, y)) > br * 0.3 + B.RIVER_W / 2 + 25:
                break
            x += 20 if float(B.samp(river_d, x + 20, y)) > float(B.samp(river_d, x - 20, y)) else -20
        craters.append((x, y, float(br)))
    # the flood: the river burst its banks below the city, where the land is low
    low = Hp < B.WATER + 6.0 + 4.0 * (B.samp(B.fbm(B.GX, B.GY, 160, 41), PX, PY) - 0.5)
    flood = low & (Rd < 170) & ~wet & (PY < cc[1] - 150)
    flood = ndimage.binary_opening(flood, iterations=1)
    # the fault: one wandering line across the map, kept clear of fortified hubs
    fort = [m for m in marks if m["fortified"]]
    for attempt in range(50):
        ang = rng.uniform(0, math.pi)
        o = np.array((rng.uniform(-900, 900), rng.uniform(-900, 900)))
        u = np.array((math.cos(ang), math.sin(ang)))
        t = np.arange(-2400, 2400, 8.0)
        line = o + t[:, None] * u
        nrm = np.array((-u[1], u[0]))
        line = line + nrm * ((B.vnoise(line[:, 0], line[:, 1], 260, 33 + attempt) - 0.5) * 160)[:, None]
        line = line[(np.abs(line[:, 0]) < HALF) & (np.abs(line[:, 1]) < HALF)]
        if len(line) < 100:
            continue
        if min(B.nearest(m["p"], line)[0][0] for m in fort) > 450:
            break
    fault_line = line
    fd = np.full((PN, PN), 1e9)
    sub = fault_line[::2]
    fdist, _ = B.nearest(np.stack([PX.ravel(), PY.ravel()], 1), sub)
    fd = fdist.reshape(PN, PN)
    gap = B.samp(B.fbm(B.GX, B.GY, 90, 52), PX, PY) > 0.62  # the chasm closes now and then
    chasm = (fd < PC * 0.9) & ~gap
    fault_cut = (fd < PC * 1.6) & ~gap  # 8-connected roads step diagonally: cut wider than the drawn chasm
    fault_open = ~(B.samp(B.fbm(B.GX, B.GY, 90, 52), fault_line[:, 0], fault_line[:, 1]) > 0.62)
    say("craters", len(craters), "flood cells", int(flood.sum()), "fault cells", int(chasm.sum()), f"(attempt {attempt})")

    cd = np.full((PN, PN), 1e9)
    cut_crater = np.zeros((PN, PN), bool)
    pit = np.zeros((PN, PN), bool)
    bowl = np.zeros((PN, PN), bool)
    for x, y, br in craters:
        dd = np.hypot(PX - x, PY - y)
        cd = np.minimum(cd, dd / br)
        cut_crater |= dd < br * 0.24
        pit |= dd < br * 0.18
        bowl |= dd < br * 0.45

    # 7. decay tiers
    built = np.maximum(density * (lot > 0), np.where(city, 1.0, 0.0))
    built = np.maximum(built, ndimage.maximum_filter(built, 3) * 0.7)
    t0 = np.full((PN, PN), 4, np.int16)
    t0[built > 0.15] = 3
    t0[built > 0.55] = 2
    t0[(Fp > 0.6) & (t0 == 2) & (built < 0.85)] = 3  # the wood came back first
    t0[flood & (t0 < 3)] = 3
    t0[bowl & (t0 < 3)] = 3  # nothing stands in a blast bowl; weeds take the rubble
    core = np.zeros((PN, PN), bool)
    # walls follow the ground, not a compass: each ring's edge is warped
    warp = 140.0 * (B.samp(B.fbm(B.GX, B.GY, 110, 71), PX, PY) - 0.5) * 2
    for m in fort:
        core |= np.hypot(PX - m["p"][0], PY - m["p"][1]) + 0.4 * warp < 170.0
    t0[core] = 1
    # a held settlement keeps its surroundings worked: a cleared fringe, then
    # overgrown fields, before the wild
    for m in fort:
        dm = np.hypot(PX - m["p"][0], PY - m["p"][1]) + warp
        t0[(dm < 300.0) & (t0 > 2)] = 2
        t0[(dm < 440.0) & (t0 > 3)] = 3
    tier = lip_clamp(t0)
    assert (tier[core] == 1).all()
    for di, dj in N8:
        a = tier[max(0, -di):PN - max(0, di), max(0, -dj):PN - max(0, dj)]
        b = tier[max(0, di):PN - max(0, -di) or None, max(0, dj):PN - max(0, -dj) or None]
        assert np.abs(a.astype(int) - b).max() <= 1
    say("tiers", {int(k): int((tier == k).sum()) for k in (1, 2, 3, 4)}, "lowered by the clamp", int((tier < t0).sum()))

    # 8. road states
    cut_by = {}  # cell -> why
    for k in adj:
        i, j = divmod(k, PN)
        if cut_crater[i, j]:
            cut_by[k] = "crater"
        elif fault_cut[i, j]:
            cut_by[k] = "fault"
        elif flood[i, j]:
            cut_by[k] = "flood"
    state = {}
    for k in adj:
        tk = tier.flat[k]
        state[k] = INTACT if tk == 1 else GHOST if tk == 4 else CRACKED

    def state_runs(cells):
        out = []
        for k in cells:
            if out and state[k] == state[out[-1][-1]]:
                out[-1].append(k)
            else:
                out.append([k])
        return out

    # a road doesn't flicker: a short stretch takes the state either side of it
    for s in segs:
        rs = state_runs(s["cells"])
        for n_, r in enumerate(rs):
            if len(rs) > 1 and len(r) < 6:
                nb = rs[n_ - 1] if n_ > 0 else rs[n_ + 1]
                for k in r:
                    state[k] = state[nb[-1] if n_ > 0 else nb[0]]

    # 10 (before the cuts land). a cut run that would strand a landmark is spared
    runs, seen = [], set()
    for k in cut_by:
        if k in seen:
            continue
        run, stack = [], [k]
        seen.add(k)
        while stack:
            u = stack.pop()
            run.append(u)
            for v in adj[u]:
                if v in cut_by and v not in seen:
                    seen.add(v)
                    stack.append(v)
        runs.append(run)
    # Every cut lands. A landmark it strands gets a detour track walked
    # around the damage (what survivors would wear into the ground); only
    # when no detour exists is a cut spared as passable wreckage.
    start = by_id["town"]["cell"]
    must = [m for m in marks] + exits
    for run in runs:
        for u in run:
            state[u] = SEVERED
    spared, detours = [], []
    # the whole footprint that cut the roads is impassable, not just the
    # road cells it cut: else a detour walks the cut road's own shoulder
    hard = pit | chasm | fault_cut | cut_crater | flood | (wet & (rclass == 0))
    dcost = np.where(hard, np.inf, base)
    # rough ground: on open flat land a shortest path is a ruler line; a
    # worn track bends round whatever was easier underfoot
    dcost = dcost * (1.0 + 3.0 * B.samp(B.fbm(B.GX, B.GY, 40, 61), PX, PY) ** 2)
    dcost = np.where(rclass > 0, dcost * 0.4, dcost)

    def live_adj():
        return {u: {v for v in vs if state[v] != SEVERED} for u, vs in adj.items() if state[u] != SEVERED}

    for _ in range(len(must) + len(runs)):
        live = live_adj()
        main_ = connected(live, start) if start in live else set()
        lost = [m for m in must if m["cell"] not in main_]
        if not lost:
            break
        m = lost[0]
        comp = connected(live, m["cell"]) if m["cell"] in live else {m["cell"]}
        dc = dcost.copy()
        for u, st in state.items():
            if st == SEVERED:
                dc.flat[u] = np.inf
        for u in list(main_) + list(comp):
            dc.flat[u] = min(dc.flat[u], 1.0) if np.isfinite(dc.flat[u]) else 1.0
        src_cells = np.fromiter(main_, int)
        dist, pred, _ = dijkstra(grid_graph(dc, Hp), indices=src_cells, min_only=True, return_predecessors=True)
        cl = np.fromiter(comp, int)
        tgt = int(cl[np.argmin(dist[cl])])
        if np.isfinite(dist[tgt]):
            path, k = [tgt], tgt
            while pred[k] >= 0:
                k = int(pred[k])
                path.append(k)
            path = path[::-1]
            fresh = [u not in state for u in path]
            for u, v in zip(path[:-1], path[1:]):
                adj.setdefault(u, set()).add(v)
                adj.setdefault(v, set()).add(u)
                e = frozenset((u, v))
                edges[e] = max(edges.get(e, 0), TRACK)
            for u in path:
                if u not in state:
                    state[u] = GHOST if tier.flat[u] == 4 else CRACKED
                rclass.flat[u] = max(rclass.flat[u], TRACK)
            detours.append({"cells": path, "fresh": fresh, "for": m["id"]})
            say(f"detour for {m['id']}: {len(path) * PC:.0f} m around the cut")
            continue
        # no way round: spare the cut run nearest the stranded part
        cand_runs = [r for r in runs if state[r[0]] == SEVERED]
        cp = np.array([pos_of(u) for u in comp])
        r = min(cand_runs, key=lambda r: np.min(np.linalg.norm(cp - pos_of(r[0]), axis=1)))
        spared.append({"why": cut_by[r[0]], "cells": len(r), "at": pos_of(r[len(r) // 2]).round(1).tolist()})
        for u in r:
            state[u] = GHOST
        say(f"no detour for {m['id']}: {cut_by[r[0]]} cut spared as a wreck crossing")
    severed_runs = sum(state[r[0]] == SEVERED for r in runs)
    say("cut runs", len(runs), "severed", severed_runs, "spared", len(spared), "detours", len(detours))

    # 9. caps
    live = {u: {v for v in vs if state[v] != SEVERED} for u, vs in adj.items() if state[u] != SEVERED}
    caps = []
    # A cap sits where a road stops. A road the damage stopped ends in a
    # severance, or, out in the wild where it had already faded, as a ghost
    # road that peters out short of the break (a junction beside a cut ends
    # the cut branch, so it is capped too). The barricade is the one cap
    # mid-road: the gate where a road enters a held core.
    for u, vs in live.items():
        gone_nb = [v for v in adj[u] if state[v] == SEVERED]
        if gone_nb:  # that branch stops here, even where the cell is a junction
            kind = GHOST_START if state[u] == GHOST else SEVERANCE
            caps.append({"cell": u, "kind": kind, "why": cut_by[gone_nb[0]]})
        for v in vs:
            if tier.flat[u] == 2 and tier.flat[v] == 1 and core.flat[v]:
                caps.append({"cell": v, "kind": BARRICADE, "why": "fortified core"})
    # a road that fades out on its own: where a live stretch becomes a long
    # ghost run, the ghost road starts (no damage, just disuse)
    for s in segs:
        rs = state_runs(s["cells"])
        for r0, r1 in zip(rs[:-1], rs[1:]):
            for live_r, ghost_r, at in ((r0, r1, r1[0]), (r1, r0, r0[-1])):
                if state[live_r[0]] in (INTACT, CRACKED) and state[ghost_r[0]] == GHOST and len(ghost_r) >= 10:
                    caps.append({"cell": at, "kind": GHOST_START, "why": "faded"})
    # One marker per place: caps of one kind close together are one cap (a
    # wide road meeting a crater is one severance, not three; the two
    # banks of one cut are one severance, not two). Every cell is kept for
    # the dead-end check.
    clusters = []
    for c in sorted(caps, key=lambda c: c["cell"]):
        i, j = divmod(c["cell"], PN)
        for cl in clusters:
            near = 4 if c["kind"] == SEVERANCE else 2
            if cl["kind"] == c["kind"] and any(max(abs(i - a_), abs(j - b_)) <= near for a_, b_ in cl["ij"]):
                cl["cells"].append(c["cell"])
                cl["ij"].append((i, j))
                break
        else:
            clusters.append({"kind": c["kind"], "why": c["why"], "cells": [c["cell"]], "ij": [(i, j)]})
    caps = [{"cell": cl["cells"][len(cl["cells"]) // 2], "kind": cl["kind"], "why": cl["why"], "cells": cl["cells"]} for cl in clusters]
    cap_cells = {u for c in caps for u in c["cells"]}
    ends = [u for u, vs in live.items() if len(vs) <= 1]
    bad = [u for u in ends if u not in special and u not in cap_cells]
    assert not bad, f"uncapped dead ends at {[pos_of(u).round(0).tolist() for u in bad]}"
    say("caps", {k: sum(c["kind"] == k for c in caps) for k in (SEVERANCE, BARRICADE, GHOST_START)},
        "dead ends", len(ends), "all capped or at a landmark")
    reach_after = connected(live, start)
    assert all(m["cell"] in reach_after for m in must), "a landmark lost its road"
    say("post-fall: every landmark and exit still on the road network from the town")

    # danger: what the fall left (craters, fault, flood) and how far you are
    # from a road still worth the name. A ghost road or a severed one keeps
    # nobody safe; a held core does.
    safe = np.zeros(PN * PN, bool)
    for k, st in state.items():
        safe[k] = st in (INTACT, CRACKED)
    off_road = ndimage.distance_transform_edt(~safe.reshape(PN, PN)) * PC
    flood_near = ndimage.distance_transform_edt(~flood) * PC
    # the open chasm is the hazard; where the fault closed, only the
    # broken ground along it (aftershocks, sinkholes) is
    open_near = ndimage.distance_transform_edt(~chasm) * PC
    # Each hazard is a chance of trouble; they combine as "any of them"
    # (1 - product of misses), so two weak ones never outrank one strong
    # one and nothing needs rescaling: 1 means certain trouble.
    terms = (0.95 * np.exp(-(cd / 1.1) ** 2),
             0.8 * np.exp(-open_near / 120.0),
             0.25 * np.exp(-fd / 120.0),
             np.where(flood, 0.85, 0.85 * np.exp(-flood_near / 80.0)),
             0.6 * B.sstep((off_road - 80.0) / 900.0))
    miss = np.ones((PN, PN))
    for t_ in terms:
        miss *= 1.0 - t_
    danger = 1.0 - miss
    for m in fort:
        danger *= 1.0 - 0.9 * np.exp(-(np.hypot(PX - m["p"][0], PY - m["p"][1]) / 260.0) ** 2)
    danger = np.clip(ndimage.gaussian_filter(danger, 1.5), 0, 1)

    # 12. move cost and zones
    road_mult = np.ones((PN, PN))
    for k, s in state.items():
        road_mult.flat[k] = {INTACT: 0.45, CRACKED: 0.6, GHOST: 0.8, SEVERED: 1.0}[s]
    on_road = np.zeros(PN * PN, bool)
    for k, s in state.items():
        on_road[k] = s != SEVERED
    on_road = on_road.reshape(PN, PN)
    move = np.where(wet & on_road, 1.0, base) * road_mult
    move = np.where(wet & ~np.isin(np.arange(PN * PN).reshape(PN, PN), [k for k, s in state.items() if s != SEVERED]), np.inf, move)
    move = np.where(pit | chasm, np.inf, move)
    move = np.where(flood, move * 2.5, move)
    for m in marks + exits:
        move.flat[m["cell"]] = 1.0
    Gm = grid_graph(move, Hp, climb=4.0)
    # A zone is a walk from its landmark, and a bigger place reaches
    # farther: each cell goes to the landmark it is the smallest fraction of
    # that landmark's reach from. Cells nobody reaches are wilderness.
    zone = np.zeros(PN * PN, np.int16)
    best = np.full(PN * PN, np.inf)
    for n_, m in enumerate(marks):
        reach = 250.0 + 100.0 * m["importance"]
        f_ = dijkstra(Gm, indices=m["cell"], limit=reach) / reach
        win = f_ < best
        best[win] = f_[win]
        zone[win] = n_ + 1
    zone = zone.reshape(PN, PN)
    d_town = dijkstra(Gm, indices=start)
    for m in marks:
        assert np.isfinite(d_town[m["cell"]]), f"{m['id']} unreachable on foot"
    say("on foot from the town:", {m["id"]: round(float(d_town[m["cell"]])) for m in marks})
    say("impassable cells", int(np.isinf(move).sum()))

    # 11. lot decay picks a kit piece
    for lt in lots:
        tk = int(np.median([tier.flat[c] for c in lt["cells"]]))
        lt["tier"] = tk
        lt["kit"] = theme["kit"][tk][lt["band"]]
    kits = {}
    for lt in lots:
        kits[lt["kit"]] = kits.get(lt["kit"], 0) + 1
    say("lot kits", dict(sorted(kits.items(), key=lambda kv: -kv[1])))

    # anchors ride their landmark
    anchors = []
    for a in L["anchors"]:
        p = by_id[a["landmark"]]["p"] + np.array(a["offset"], float)
        z = float(B.samp(H, p[0], p[1]))
        anchors.append({"name": a["name"], "landmark": a["landmark"], "godot": [round(p[0], 1), round(z, 2), round(-p[1], 1)]})

    seg_out = []
    for s in segs:
        sts = [state[k] for k in s["cells"]]
        seg_out.append({"cls": CLASS_NAME[s["cls"]], "states": {STATE_NAME[k]: sts.count(k) for k in set(sts)},
                        "line": s["line"].round(1).tolist()})
    data = {
        "seed": seed, "theme": theme_name, "cell": PC, "n": PN, "half": HALF,
        "landmarks": [{k: (v.round(1).tolist() if isinstance(v, np.ndarray) else v) for k, v in m.items()} for m in marks],
        "exits": [{"id": e["id"], "p": e["p"].round(1).tolist()} for e in exits],
        "routes": routes, "segments": seg_out,
        "junctions": [pos_of(u).round(1).tolist() for u in junctions],
        "caps": [{"kind": c["kind"], "label": theme["caps"][c["kind"]], "why": c["why"], "p": pos_of(c["cell"]).round(1).tolist()} for c in caps],
        "spared": spared,
        "detours": [{"for": d_["for"], "length_m": round(len(d_["cells"]) * PC)} for d_ in detours],
        "craters": [list(map(lambda v: round(v, 1), c)) for c in craters],
        "lots": [{k: v for k, v in lt.items() if k != "cells"} | {"cells": len(lt["cells"])} for lt in lots],
        "anchors": anchors,
        "log": log,
    }
    grids = {"height": Hp.astype(np.float32), "tier": tier.astype(np.int8), "danger": danger.astype(np.float32),
             "move_cost": move.astype(np.float32), "zone_id": zone, "road_class": rclass, "lot_id": lot,
             "flood": flood, "chasm": chasm, "crater_pit": pit}
    state_grid = np.full((PN, PN), -1, np.int8)
    for k, s in state.items():
        state_grid.flat[k] = s
    grids["road_state"] = state_grid
    ctx = {"segs": segs, "state": state, "marks": marks, "exits": exits, "caps": caps, "craters": craters,
           "fault": fault_line, "fault_open": fault_open, "bowl": bowl, "river": river, "Fp": Fp, "Kp": Kp, "Up": Up, "wet": wet, "lots": lots,
           "city": city, "density": density, "theme": theme, "spared": spared, "detours": detours,
           "street_th": th, "citym": citym, "tier": tier}
    say(f"done in {time.time() - T0:.1f}s")
    return data, grids, ctx


# ------------------------------------------------------------------ pictures

S = 4  # pixels per cell
FONT = ImageFont.truetype("arial.ttf", 22)
SMALL = ImageFont.truetype("arial.ttf", 16)
BIG = ImageFont.truetype("arialbd.ttf", 30)


def px(p):
    return ((p[0] + HALF) / PC * S, (HALF - p[1]) / PC * S)


def to_img(rgb):
    """[row = y from the south] float rgb -> north-up image."""
    a = np.clip(rgb[::-1] * 255, 0, 255).astype(np.uint8)
    return Image.fromarray(a).resize((PN * S, PN * S), Image.NEAREST)


def shade(Hp):
    gy, gx = np.gradient(Hp, PC)
    l = (-gx * 0.6 + gy * 0.6 + 1.0) / np.sqrt(1 + gx ** 2 + gy ** 2)
    return np.clip(0.55 + 0.45 * (l - 0.6) * 2.5, 0.35, 1.15)


def mix(*pairs):
    out = np.zeros(pairs[0][0].shape + (3,))
    for w, col in pairs:
        out += w[..., None] * np.array(col)
    return out


def draw_line(d, line, fill, width, dash=None):
    pts = [px(p) for p in line]
    if dash is None:
        d.line(pts, fill=fill, width=width, joint="curve")
        return
    on, off = dash
    acc, draw = 0.0, True
    for a, b in zip(pts[:-1], pts[1:]):
        ln = math.dist(a, b)
        if draw:
            d.line([a, b], fill=fill, width=width)
        acc += ln
        if acc > (on if draw else off):
            acc, draw = 0.0, not draw


FAULT_COL = (200, 90, 255)
# a qualitative palette, one per zone, far enough apart to tell at a glance
ZONE_COLS = [(0.89, 0.73, 0.35), (0.55, 0.8, 0.3), (0.3, 0.65, 0.9), (0.85, 0.35, 0.4), (0.7, 0.5, 0.9),
             (0.95, 0.55, 0.2), (0.35, 0.85, 0.75), (0.95, 0.6, 0.85), (0.6, 0.6, 0.35), (0.5, 0.35, 0.25)]


def label(d, p, text, fill=(255, 255, 255), font=FONT, dx=0, dy=0):
    x, y = px(p)
    d.text((x + 10 + dx, y - 12 + dy), text, fill=fill, font=font, stroke_width=3, stroke_fill=(0, 0, 0))


def render(data, g, ctx, out):
    sh = shade(g["height"])[..., None]
    Fp, Kp, Up, wet = ctx["Fp"], ctx["Kp"], ctx["Up"], ctx["wet"]
    terrain = np.full((PN, PN, 3), (0.62, 0.6, 0.45))
    terrain = terrain * (1 - Kp[..., None]) + np.array((0.55, 0.5, 0.42)) * Kp[..., None]
    terrain = terrain * (1 - Fp[..., None]) + np.array((0.25, 0.4, 0.22)) * Fp[..., None]
    terrain = terrain * (1 - Up[..., None] * 0.8) + np.array((0.5, 0.5, 0.52)) * (Up[..., None] * 0.8)
    terrain = terrain * sh
    terrain[wet] = (0.2, 0.35, 0.55)
    imgs = {}

    # pass 1: before the fall
    a = terrain.copy()
    lotc = {"dense": (0.85, 0.55, 0.35), "mid": (0.9, 0.75, 0.45), "sparse": (0.75, 0.82, 0.45)}
    blockc = {"dense": (0.72, 0.5, 0.42), "mid": (0.8, 0.62, 0.5)}
    for lt in ctx["lots"]:
        col = blockc[lt["band"]] if lt["kind"] == "block" else lotc[lt["band"]]
        for c in lt["cells"]:
            a.flat[c * 3:c * 3 + 3] = col
    im = to_img(a)
    d = ImageDraw.Draw(im)
    style = {HIGHWAY: ((250, 210, 90), 7), ARTERIAL: ((255, 255, 255), 5), ROAD: ((175, 175, 175), 3), TRACK: ((190, 140, 90), 3)}
    for s in sorted(ctx["segs"], key=lambda s: s["cls"]):
        fill, w = style[s["cls"]]
        draw_line(d, s["line"], (20, 20, 20), w + 3)
        draw_line(d, s["line"], fill, w)
    for m in ctx["marks"]:
        x, y = px(m["p"])
        r = 6 + 2 * m["importance"]
        d.ellipse((x - r, y - r, x + r, y + r), fill=(200, 40, 40) if m["fortified"] else (40, 40, 40), outline=(255, 255, 255), width=3)
        label(d, m["p"], m["id"])
    for e in ctx["exits"]:
        x, y = px(e["p"])
        d.rectangle((x - 8, y - 8, x + 8, y + 8), fill=(90, 200, 255), outline=(0, 0, 0), width=2)
    d.text((16, 12), "Pass 1 - before the fall: roads by class, city blocks, ribbon lots", fill=(255, 255, 255), font=BIG, stroke_width=3, stroke_fill=(0, 0, 0))
    used = sorted({s["cls"] for s in ctx["segs"]}, reverse=True)
    names = {HIGHWAY: "highway", ARTERIAL: "arterial / avenue", ROAD: "road / street", TRACK: "track"}
    im = legend(im, [(style[c][0], names[c]) for c in used]
                + [((184, 128, 107), "city block, dense"), ((204, 158, 128), "city block, edge"),
                   ((217, 140, 89), "dense lot"), ((230, 191, 115), "mid lot"), ((191, 209, 115), "sparse lot"),
                   ((200, 40, 40), "fortified landmark"),
                   ((40, 40, 40), "landmark"), ((90, 200, 255), "map exit (square)")])
    imgs["pass1"] = im

    # pass 2: after the fall
    tcol = {1: (0.95, 0.78, 0.3), 2: (0.7, 0.42, 0.32), 3: (0.42, 0.62, 0.3), 4: (0.3, 0.33, 0.26)}
    b = np.zeros((PN, PN, 3))
    for k, col in tcol.items():
        b[g["tier"] == k] = col
    b = b * sh
    b[g["flood"]] = b[g["flood"]] * 0.4 + np.array((0.25, 0.45, 0.75)) * 0.6
    b[wet] = (0.15, 0.28, 0.48)
    b[g["chasm"]] = (0.08, 0.05, 0.05)
    b[ctx["bowl"]] = b[ctx["bowl"]] * 0.55 + np.array((0.35, 0.28, 0.22)) * 0.45
    b[g["crater_pit"]] = (0.12, 0.1, 0.09)
    im = to_img(b)
    d = ImageDraw.Draw(im)
    for x, y, br in ctx["craters"]:
        cx, cy = px((x, y))
        r = br * 0.45 / PC * S
        d.ellipse((cx - r, cy - r, cx + r, cy + r), outline=(255, 120, 60), width=3)
    # the fault: a faint line where it has closed (roads cross intact
    # there), dashed bold where it is open
    fl, fo = ctx["fault"], ctx["fault_open"]
    draw_line(d, fl, (120, 70, 150), 1)
    i0 = None
    for i in range(len(fl) + 1):
        if i < len(fl) and fo[i]:
            i0 = i if i0 is None else i0
        elif i0 is not None:
            if i - i0 > 1:
                draw_line(d, fl[i0:i], FAULT_COL, 3, dash=(10, 6))
            i0 = None
    state = ctx["state"]
    for s in sorted(ctx["segs"], key=lambda s: s["cls"]):
        _, w = style[s["cls"]]
        # draw each run of one state along the segment
        cells = s["cells"]
        run = [cells[0]]
        for k in cells[1:] + [None]:
            if k is not None and state[k] == state[run[-1]]:
                run.append(k)
                continue
            st = state[run[-1]]
            # join to the next run so states meet without a hole, but never
            # into or out of a severed run: that has to read as a gap
            join = k is not None and st != SEVERED and state[k] != SEVERED
            line = np.array([pos_of(c) for c in (run + ([k] if join else []))])
            if st == INTACT:
                draw_line(d, line, (20, 20, 20), w + 3)
                draw_line(d, line, (255, 255, 255), w)
            elif st == CRACKED:
                draw_line(d, line, (20, 20, 20), w + 2)
                draw_line(d, line, (225, 200, 150), w, dash=(14, 5))
            elif st == GHOST:
                draw_line(d, line, (210, 210, 200), max(2, w - 1), dash=(2, 7))
            if k is not None:
                run = [k]
    # only the new track a detour wore: where it borrows a road still in
    # use, that road is drawn already. Each piece reaches one cell onto the
    # road it leaves from so it visibly joins it.
    for dt in ctx["detours"]:
        cells, fresh = dt["cells"], dt["fresh"]
        i = 0
        while i < len(cells):
            if not fresh[i]:
                i += 1
                continue
            j = i
            while j < len(cells) and fresh[j]:
                j += 1
            line = np.array([pos_of(c) for c in cells[max(0, i - 1):min(len(cells), j + 1)]])
            draw_line(d, line, (20, 20, 20), 8)
            draw_line(d, line, (255, 150, 40), 4)
            i = j
    for e in ctx["exits"]:
        x, y = px(e["p"])
        d.rectangle((x - 8, y - 8, x + 8, y + 8), fill=(90, 200, 255), outline=(0, 0, 0), width=2)
    for c in ctx["caps"]:
        x, y = px(pos_of(c["cell"]))
        if c["kind"] == SEVERANCE:
            d.line((x - 9, y - 9, x + 9, y + 9), fill=(255, 40, 40), width=5)
            d.line((x - 9, y + 9, x + 9, y - 9), fill=(255, 40, 40), width=5)
        elif c["kind"] == BARRICADE:
            d.rectangle((x - 8, y - 8, x + 8, y + 8), fill=(60, 120, 255), outline=(255, 255, 255), width=2)
        else:
            d.ellipse((x - 7, y - 7, x + 7, y + 7), fill=(170, 170, 160), outline=(0, 0, 0), width=2)
    for sp in ctx["spared"]:
        x, y = px(sp["at"])
        d.ellipse((x - 14, y - 14, x + 14, y + 14), outline=(255, 0, 255), width=3)
    for m in ctx["marks"]:
        x, y = px(m["p"])
        d.ellipse((x - 8, y - 8, x + 8, y + 8), fill=(30, 30, 30), outline=(255, 255, 255), width=2)
        label(d, m["p"], m["id"])
    d.text((16, 12), "Pass 2 - after the fall: decay tiers, road states, caps", fill=(255, 255, 255), font=BIG, stroke_width=3, stroke_fill=(0, 0, 0))
    th = ctx["theme"]
    capn = {k: sum(c["kind"] == k for c in ctx["caps"]) for k in (SEVERANCE, BARRICADE, GHOST_START)}
    stn = {k: int(sum(v == k for v in state.values()) * PC) for k in (INTACT, CRACKED, GHOST)}
    im = legend(im, [(tuple(int(v * 255) for v in tcol[k]), f"tier {k} {th['tiers'][k]}") for k in (1, 2, 3, 4)]
           + [((255, 255, 255), f"road: intact (solid) {stn[INTACT]} m"), ((225, 200, 150), f"road: cracked (long dash) {stn[CRACKED]} m"),
              ((210, 210, 200), f"road: ghost (dots) {stn[GHOST]} m"), (None, "gap in a road: severed"),
              ((255, 150, 40), f"detour track round a cut ({len(ctx['detours'])})"),
              ((255, 40, 40), f"X {th['caps'][SEVERANCE]} ({capn[SEVERANCE]})"),
              ((60, 120, 255), f"[] {th['caps'][BARRICADE]}: gate into a core ({capn[BARRICADE]})"),
              ((170, 170, 160), f"o {th['caps'][GHOST_START]} ({capn[GHOST_START]})")]
           + ([((255, 0, 255), "spared cut")] if ctx["spared"] else [])
           + [((255, 120, 60), th["catastrophes"]["crater"] + " (ring: bowl)"),
              (FAULT_COL, th["catastrophes"]["fault"] + " (faint: closed)"),
              ((64, 115, 191), th["catastrophes"]["flood"]), ((25, 20, 20), "pit / chasm"),
              ((90, 200, 255), "map exit (square)"),
              (None, ""), (None, "every landmark and exit reachable"), (None, "from the town after the fall: yes")])
    imgs["pass2"] = im

    # danger
    def heat(dg):
        return np.stack([0.15 + 0.85 * dg, 0.15 + 0.5 * dg * (1 - dg) * 2, 0.25 * (1 - dg) + 0.05], -1)

    im = to_img(heat(g["danger"]))
    d = ImageDraw.Draw(im)
    for e in ctx["exits"]:
        x, y = px(e["p"])
        d.rectangle((x - 8, y - 8, x + 8, y + 8), fill=(90, 200, 255), outline=(0, 0, 0), width=2)
    for m in ctx["marks"]:
        x, y = px(m["p"])
        d.ellipse((x - 6, y - 6, x + 6, y + 6), fill=(255, 255, 255), outline=(0, 0, 0), width=2)
        label(d, m["p"], m["id"])
    d.text((16, 12), "Danger heat", fill=(255, 255, 255), font=BIG, stroke_width=3, stroke_fill=(0, 0, 0))
    sw = [tuple(int(v * 255) for v in heat(np.array(x))) for x in (1.0, 0.5, 0.0)]
    im = legend(im, [(sw[0], "worst (1.0)"), (sw[1], "even odds (0.5)"), (sw[2], "safe (0.0)"),
                     (None, ""), (None, "each hazard is a chance;"), (None, "they combine as any-of:"),
                     (None, "craters, the fault, the flood"), (None, "(worst inside it), and"),
                     (None, "distance from a road still"), (None, "in use (wild land alone tops"), (None, "out at 0.6). A held core calms it."),
                     (None, ""), ((90, 200, 255), "map exit (square)")])
    imgs["danger"] = im

    # move cost and zones
    # move cost in four bands, by what it costs per metre against open flat
    # ground (1.0); the flood doubles-and-a-half whatever lies under it
    mv = g["move_cost"]
    fin = np.isfinite(mv)
    BANDS = ((1.5, 1.0, "open ground (under 1.5x)"),
             (4.0, 0.62, "rough: hills, woods (1.5-4x)"), (np.inf, 0.3, "very rough (over 4x)"))
    bright = np.zeros_like(mv)
    for hi, bv, _ in BANDS[::-1]:
        bright[fin & (mv < hi)] = bv
    zc = np.array([(0.45, 0.45, 0.45)] + [ZONE_COLS[i % len(ZONE_COLS)] for i in range(len(ctx["marks"]))])
    # zone colour washed toward grey so the brightness bands still read
    c = (0.55 * zc[g["zone_id"]] + 0.45 * 0.75) * bright[..., None]
    rs = g["road_state"]
    c[fin & (rs >= 0) & (rs != SEVERED)] = (0.97, 0.97, 0.9)  # roads in use, zone or not
    ii, jj = np.indices((PN, PN))
    hatch = g["flood"] & ((ii + jj) % 3 == 0)
    c[hatch] = (0.3, 0.55, 1.0)
    c[~fin] = (0.0, 0.0, 0.0)
    # borders between zones only: impassable holes (pits, the chasm) take
    # their nearest neighbour's zone first so they don't draw outlines
    z = g["zone_id"].copy()
    _, near = ndimage.distance_transform_edt(~fin, return_indices=True)
    z[~fin] = z[near[0][~fin], near[1][~fin]]
    edge = ndimage.morphological_gradient(z, size=2) > 0
    c[edge & fin] = (0.95, 0.2, 0.85)
    im = to_img(c)
    d = ImageDraw.Draw(im)
    for m in ctx["marks"]:
        label(d, m["p"], m["id"])
    # anchors on one landmark share one label, so close ones never stack
    by_mark = {}
    for a in data["anchors"]:
        p = (a["godot"][0], -a["godot"][2])
        x, y = px(p)
        d.ellipse((x - 4, y - 4, x + 4, y + 4), fill=(255, 255, 0), outline=(0, 0, 0))
        by_mark.setdefault(a["landmark"], (p, []))[1].append(a["name"])
    for p, names_ in by_mark.values():
        label(d, p, " / ".join(names_), fill=(255, 255, 120), font=SMALL, dy=24)
    d.text((16, 12), "Zones and move cost", fill=(255, 255, 255), font=BIG, stroke_width=3, stroke_fill=(0, 0, 0))
    im = legend(im, [(tuple(int(v * 255) for v in zc[i + 1]), f"{m['id']} (reach {250 + 100 * m['importance']} m walk)")
                     for i, m in enumerate(ctx["marks"])]
                + [((149, 149, 149), "wilderness (no zone)"), ((242, 51, 217), "zone border"),
                   ((247, 247, 230), "road in use (0.45-0.8x)"), ((0, 0, 0), "impassable"),
                   ((76, 140, 255), "flood hatch: 2.5x slower"), ((255, 255, 0), "door / NPC anchor"), (None, "")]
                + [(None, "brightness = move cost (shown on")] + [(None, "wilderness; zones tint the same)")]
                + [(tuple(int((0.55 * 0.45 + 0.45 * 0.75) * 255 * bv) for v in (1, 1, 1)), text) for _, bv, text in BANDS])
    imgs["zones"] = im

    for k, v in imgs.items():
        v.save(os.path.join(out, f"{k}.png"))
    w, h = imgs["pass1"].size
    sheet = Image.new("RGB", (w * 2, h * 2))
    for i, k in enumerate(("pass1", "pass2", "danger", "zones")):
        sheet.paste(imgs[k], ((i % 2) * w, (i // 2) * h))
    sheet.resize((w, h), Image.LANCZOS).save(os.path.join(out, "sheet.png"))


SIDE = 340


def legend(im, items):
    """The map with a sidebar on its right holding the key, so no key ever
    sits on top of the map."""
    out = Image.new("RGB", (im.width + SIDE, im.height), (24, 24, 24))
    out.paste(im, (0, 0))
    d = ImageDraw.Draw(out)
    x0, y0 = im.width + 18, 60
    for i, (col, text) in enumerate(items):
        y = y0 + i * 32
        if col is not None:
            d.rectangle((x0, y + 4, x0 + 22, y + 22), fill=col)
        d.text((x0 + 34, y + 1), text, fill=(235, 235, 235), font=SMALL)
    return out


def build_export(ctx):
    """What the Blender build (build_tile_world.py) reads: every road as a
    smoothed line with its class, whether it is a city street, and the state
    at each point; the detours' new track the same way; the craters."""
    state, out = ctx["state"], []

    def line_states(line, cells):
        cp = np.array([pos_of(k) for k in cells])
        near = np.argmin(((line[:, None, :] - cp[None]) ** 2).sum(-1), 1)
        return [int(state[cells[k]]) for k in near]

    for s in ctx["segs"]:
        cells, line = s["cells"], s["line"]
        if len(line) < 2:
            continue
        city = float(np.mean([ctx["citym"].flat[k] for k in cells])) > 0.5
        out.append({"cls": CLASS_NAME[s["cls"]], "city": city, "line": line.round(2).tolist(), "st": line_states(line, cells)})
    for d in ctx["detours"]:
        path, fresh = d["cells"], d["fresh"]
        runs, cur = [], []
        for n, u in enumerate(path):  # the new track, a cell onto the road at each end
            if fresh[n]:
                if not cur and n > 0:
                    cur.append(path[n - 1])
                cur.append(u)
            elif cur:
                runs.append(cur + [u])
                cur = []
        if cur:
            runs.append(cur)
        for r in runs:
            if len(r) < 3:
                continue
            line = B.spline(B.thin([pos_of(k) for k in r], 40.0), 4.0)
            out.append({"cls": "track", "city": False, "line": line.round(2).tolist(), "st": line_states(line, r), "detour": d["for"]})
    return {"roads": out, "craters": [list(map(float, c)) for c in ctx["craters"]],
            "caps": [{"kind": c["kind"], "p": pos_of(c["cell"]).round(1).tolist()} for c in ctx["caps"]]}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--seed", type=int, default=1999)
    ap.add_argument("--theme", default="postapoc", choices=sorted(THEMES))
    ap.add_argument("--out", default=os.path.join(HERE, "plan_out"))
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    open(os.path.join(a.out, ".gdignore"), "w").close()  # debug PNGs, not game textures
    data, grids, ctx = plan(a.seed, a.theme)
    np.savez_compressed(os.path.join(a.out, "plan.npz"), **grids)
    with open(os.path.join(a.out, "plan.json"), "w", encoding="utf-8") as f:
        json.dump(data, f, indent=1)
    with open(os.path.join(a.out, "build.json"), "w", encoding="utf-8") as f:
        json.dump(build_export(ctx), f)
    np.savez_compressed(os.path.join(a.out, "build.npz"), street_th=ctx["street_th"].astype(np.float32),
                        tier=grids["tier"], flood=grids["flood"], chasm=grids["chasm"])
    render(data, grids, ctx, a.out)
    print("wrote", a.out)


if __name__ == "__main__":
    main()
