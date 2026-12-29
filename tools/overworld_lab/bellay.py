"""Bellay, Act One's city, as a greybox: the six districts of the first loop, in 1999 and in 2052 (docs/plans/bellay.md).
python -I tools/overworld_lab/bellay.py OUT_DIR [2052|1999|both] [things]   writes bellay_YEAR/: what greybox.py writes, and wall.bin, the water's edge

2052 is edited by hand now, in bellay_2052.tscn, which nothing here writes. `things` adds things.json and things.bin: every
building, street, tree and stretch of shore by itself, from which bellay_to_scene.gd made that scene, once.

Streets and blocks are the street plan's (bellay_plan.json), built as drawn; land and water are the atlas's. Both are 1000 x 740,
east right, south down, at SCALE metres to a unit. Both years use the same streets and lots; only what became of them differs.
Metres; x east, z south, water level 0.
"""
import sys, os, re, json
from collections import Counter, defaultdict
import numpy as np
from scipy.ndimage import gaussian_filter, distance_transform_edt, label
from shapely import LineString, Point, Polygon, STRtree, box, contains_xy, distance, get_parts, points, prepare, unary_union
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from greybox import (N, STEP, HALF, X, Z, SLOPE, Shapes, across, corners, curve, joined, nearest, noise, outline, ramp, strip,
                     GREY, HOME, ROAD, CONCRETE, MARK, BLOCK, LEAF, DEAD, RUST, WHITE)

SCALE, MIDDLE = 4.0, np.array((492.0, 318.0))
def at(u, v): return (u - MIDDLE[0]) * SCALE, (v - MIDDLE[1]) * SCALE


def drawn(d):
    """An SVG path of the atlas (absolute M L Q T C S Z) as lines in metres."""
    t = re.findall(r'[MLQTCSZ]|-?\d+\.?\d*', d); out = []; i = 0; op = p = c = None; s = np.linspace(0, 1, 25)[1:, None]
    def n():
        nonlocal i; q = np.array((float(t[i]), float(t[i + 1]))); i += 2; return q
    while i < len(t):
        if t[i].isalpha(): op = t[i]; i += 1
        if op == 'Z': continue
        if op == 'M': p = n(); out.append([p]); op = 'L'; c = None; continue
        if op == 'L': p = n(); out[-1].append(p); c = None; continue
        a = (2 * p - c if c is not None else p) if op in 'TS' else n()
        if op in 'QT': e = n(); out[-1] += list((1 - s) ** 2 * p + 2 * s * (1 - s) * a + s * s * e); c = a
        else: b = n(); e = n(); out[-1] += list((1 - s) ** 3 * p + 3 * s * (1 - s) ** 2 * a + 3 * s * s * (1 - s) * b + s ** 3 * e); c = b
        p = e
    return [(np.array(l) - MIDDLE) * SCALE for l in out]


# ---- the atlas ----
RIVER = 'M-10 220C110 196 136 304 229 264S329 187 411 223S476 328 566 322S718 263 774 332'
CHANNELS = 'M320 275Q360 313 350 367T337 485 300 588 M390 254Q348 322 393 380T370 464 M539 322Q578 418 547 455T537 545 524 655 M630 308Q694 410 678 473L634 670'
LAKES = 'M183 335C204 273 280 267 304 288S370 284 348 342 315 389 279 376 234 425 196 391 176 361 183 335Z M605 17Q802 -39 867 45L831 87 738 82 682 49Z'
BASIN = 'M341 235Q396 267 488 296L467 380 410 465 292 459 273 386Z'
FLOODS = 'M329 285Q412 291 424 364T341 449L313 372Z M559 378Q622 368 666 423L621 464 558 436Z'      # 2052
WILD = 'M376 313L424 267 465 365 376 440 276 453 312 376Z M186 174L235 155 251 216 190 263 117 216Z M442 494L483 460 549 485 601 531 493 518Z M612 399L679 357 741 393 680 445Z M699 142L765 118 826 172 774 221 693 212Z'      # 2052
# The streetcar shares the plan's Court Avenue.
SPINE = 'M419 192L472 238 534 272 594 279'
PLAN = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'bellay_plan.json'), encoding='utf8'))
DECKS = dict(A=11.0, B=9.0, C=13.0, D=13.0, E=13.0, F=13.0)      # how high the bridges stand; the plan leaves it open
TRAM = SPINE + ' 670 228'
TOWPATH = PLAN['deck2052'][3:]      # from the loading shed to the south landing
FERRY = ((598.0, 303.4), (602.6, 333.2))      # the two slips, on the atlas's line from Ferry Ward to River Gardens
CRATER = (566, 166, 52)
ZONES = {7: '219,85 258,55 313,56 343,97 322,140 243,146 219,123', 8: '197,201 247,155 323,154 332,205 260,247 218,264 171,240', 9: '367,79 430,46 494,64 512,109 450,124 391,114', 10: '567,83 647,88 749,89 791,129 752,165 651,157 609,114',
         17: '670,429 717,421 774,444 791,490 757,530 696,539 673,522 580,515 551,473 605,462', 1: '485,192 554,197 568,248 558,306 489,277 459,241', 2: '568,248 633,244 646,306 558,319', 3: '345,159 412,139 485,192 459,241 420,224 381,203 332,205',
         4: '447,130 543,111 616,126 633,194 554,197 485,192 412,139', 5: '633,194 708,184 736,226 735,289 646,306 633,244 568,248 554,197',
         15: '381,451 404,412 424,398 473,359 530,376 555,435 516,507 416,524 339,534 301,503 346,481', 16: '530,331 640,313 706,317 692,367 657,395 617,379 530,376'}
LEVEES = 'M21 197Q99 190 151 226T268 216Q348 159 420 201L488 272Q526 335 661 274T799 333 M112 272Q190 319 287 257L353 227 M397 242Q442 249 464 302T634 335Q717 300 750 362'
CANAL = 'M511 497L475 439 430 430 405 414 394 385'      # the mills' water, to the gate on the basin's edge
RAIL = 'M0 173L151 183 281 132 465 114 672 159 812 140'
POWER = 'M14 117L137 127 257 85 454 117 640 145 816 161 927 346 866 408 754 484 548 512 449 497 M454 117L483 240'
FARMS = 'M0 393L119 406 175 537 0 536Z'
MARSH = 'M0 531L181 553 249 509 401 545 468 540 576 558 728 490 766 385 960 439 1000 416 1000 640 0 640Z'
PARK = 'M518 434Q532 358 612 376L665 434 614 464Z'
BURN = ['M-96 -24L-53 -58 -24 -90 15 -61 64 -69 67 -31 95 -2 63 20 79 74 25 61 -2 96 -28 67 -82 87 -65 35 -102 10Z', 'M-86 -10L-52 -53 3 -68 73 -47 66 23 85 60 20 51 -15 104 -88 73 -51 42Z']
NAMES = {1: 'Bellay Exchange', 2: 'Ferry Ward', 3: 'Mercy Rise', 14: 'The Cut', 15: 'South Bank', 16: 'River Gardens'}
# What a district is built of: kind of building, its colour.
FABRIC = {18: ('cottage', (.70, .68, .62)), 7: ('walkup', (.60, .50, .42)), 8: ('mill', (.54, .34, .28)), 9: ('walkup', (.64, .62, .58)), 10: ('cottage', (.66, .62, .54)), 17: ('mill', (.52, .52, .52)),
          1: ('office', (.60, .62, .66)), 2: ('arcade', (.60, .34, .27)), 3: ('ward', (.76, .70, .60)), 4: ('walkup', (.62, .56, .50)),
          5: ('mill', (.56, .36, .30)), 15: ('cottage', (.60, .47, .40)), 16: ('terrace', (.80, .78, .71))}

STEEL, LIME, BRICK, GREEN, PUMP, TIMBER, PATCH = (.30, .29, .30), (.80, .73, .58), (.58, .31, .24), (.22, .44, .38), (.47, .66, .56), (.45, .35, .25), (.66, .42, .25)
CLOTH = [(.72, .22, .18), (.86, .66, .24), (.25, .38, .62), (.85, .82, .74), (.30, .52, .42)]
MAIN, STREET, WALK = 20.0, 8.0, PLAN['deckU'] * SCALE


def heights(parts):
    """The height of a paved place from the roads round it, each (line, its heights, its width): the nearer the more. As
    greybox.py's, for hundreds of streets at once: it asks only the 32 nearest places on any of them, a metre apart."""
    from scipy.spatial import cKDTree
    P, Y, W = [], [], []
    for line, y, width in parts:
        s = np.r_[0, np.cumsum(np.hypot(*np.diff(line, axis=0).T))]; f = np.linspace(0, s[-1], int(s[-1]) + 2)
        P.append(np.c_[np.interp(f, s, line[:, 0]), np.interp(f, s, line[:, 1])]); Y.append(np.interp(f, s, y)); W.append(np.full(len(f), width * .4))
    tree, Y, W = cKDTree(np.concatenate(P)), np.concatenate(Y), np.concatenate(W)
    def at_(x, z):
        d, i = tree.query(np.c_[np.ravel(x), np.ravel(z)], k=32, workers=4); w = np.maximum(d - W[i], .3) ** -4.0
        return ((w * Y[i]).sum(1) / w.sum(1)).reshape(np.shape(x))
    return at_


class Masses(Shapes):
    """Shapes that remember what each triangle belongs to: things[of[i]] for the i-th batch. The first thing is the streets."""
    walked = False; things = []; now = 0
    def __init__(self): super().__init__(); self.of = []
    def tris(self, t, colour): super().tris(t, colour); self.of.append(Masses.now)
    def sheet(self, poly, y, up, down, colour):
        """As greybox.py's, a whole city's streets at once: cut in quarters down to 80 m squares. Its edges, a point every 4 m, carry the height."""
        from shapely import clip_by_rect, constrained_delaunay_triangles, orient_polygons, segmentize
        t, cells = [], []
        def split(g, i, j, n):
            if g.is_empty: return
            if n == 8: cells.extend(q for q in get_parts(g) if q.geom_type == 'Polygon' and q.area > 1e-3); return
            m = n // 2
            for a in (0, 1):
                for b in (0, 1): split(clip_by_rect(g, (i + a * m) * 10, (j + b * m) * 10, (i + (a + 1) * m) * 10, (j + (b + 1) * m) * 10), i + a * m, j + b * m, m)
        for part in get_parts(poly):
            if part.geom_type != 'Polygon' or part.area < .5: continue
            part = orient_polygons(segmentize(part, 4.0)); split(part, -128, -128, 256)
            for ring in (part.exterior, *part.interiors):
                c = np.array(ring.coords)[:, :2]; g = y(*c.T); hi = np.c_[c[:, 0], g + up, c[:, 1]]; lo = np.c_[c[:, 0], g - down, c[:, 1]]
                t.append(np.stack([lo[:-1], lo[1:], hi[1:], lo[:-1], hi[1:], hi[:-1]], 1).reshape(-1, 3))
        if cells and self.walked:      # what is walked on in even 10 m pieces: walkers catch on long slivers
            from shapely import intersection
            b = np.array([box(i, j, i + 10, j + 10) for i in range(-1280, 1280, 10) for j in range(-1280, 1280, 10)]); P = np.array(cells); p_, b_ = STRtree(b).query(P, predicate='intersects')
            cells = [g for g in get_parts(intersection(P[p_], b[b_])) if g.geom_type == 'Polygon' and g.area > 1e-2]
        if cells:
            top = np.array([q.exterior.coords[:3] for q in get_parts(constrained_delaunay_triangles(np.array(cells)))])[..., :2]
            e1, e2 = top[:, 1] - top[:, 0], top[:, 2] - top[:, 0]; back = e1[:, 0] * e2[:, 1] - e1[:, 1] * e2[:, 0] < 0; top[back] = top[back][:, ::-1]
            f = top.reshape(-1, 2); t.append(np.c_[f[:, 0], y(*f.T) + up, f[:, 1]])
        if t: self.tris(np.concatenate(t), colour)


def thing(kind, name, x, z, y, turn=0.0, part=None):
    """What is built from here on is one thing: its kind, its name, the middle of its foot, its turn, its district."""
    Masses.now = len(Masses.things); Masses.things.append((kind, name, float(x), float(z), float(y), float(turn), part)); return Masses.now


def way(points_, r=12): return curve(corners(points_, r) + [tuple(points_[-1])])


def planned():
    """The plan's streets as (name, width in metres, line, what 2052 did to it, bridge), its segments run together. A street bends
    softly between junctions and goes straight through them, so that whatever meets it there does meet it."""
    from shapely import line_merge, MultiLineString
    fixed = Counter(n for r in PLAN['roads'] for n in (r['a'], r['b'])); fixed = {tuple(PLAN['nodes'][n]) for n, k in fixed.items() if k > 2}
    runs = defaultdict(list)
    for r in PLAN['roads']: runs[r['name'], r['widthU'], r['post'], r['bridge']].append(r['xy'])
    for (name, wide, post, bridge), segments in runs.items():
        for l in get_parts(line_merge(MultiLineString(segments))):
            p = [tuple(q) for q in l.coords]; q = np.array([at(*v) for v in p]); out = [q[0]]
            for i in range(1, len(p) - 1):
                a, b = q[i - 1] - q[i], q[i + 1] - q[i]; la, lb = np.hypot(*a), np.hypot(*b); a, b = a / la, b / lb
                if a @ b < -.9995: continue      # straight on
                turn = .6 if p[i] in fixed else min(12, .18 * la, .18 * lb); out += [q[i] + a * turn * 2.5, q[i] + a * turn, q[i] + b * turn, q[i] + b * turn * 2.5]
            yield name, wide * SCALE, curve(out + [q[-1]]), post, bridge


def largest(block, w, d, margin=2.5):
    """Where a thing w by d stands largest in a block, along one of its sides: x, z, its turn, its scale (at most 1)."""
    room = block.buffer(-margin); prepare(room); x0, z0, x1, z1 = room.bounds; c = np.array(block.exterior.coords); best = (0,)
    turns = {round(float((np.arctan2(*(b - a)[::-1]) + np.pi / 4) % (np.pi / 2) - np.pi / 4), 3) for a, b in zip(c, c[1:]) if np.hypot(*(b - a)) > 20}
    for t in turns:
        for x in np.arange(x0, x1, 3):
            for z in np.arange(z0, z1, 3):
                k = best[0] + .02
                while k <= 1 and room.contains(outline(x, z, w * k, d * k, t)): best = (k, x, z, t); k += .02
    return best[1], best[2], best[3], best[0]


def junctions(parts):
    """Keep yellow paint clear of intersecting corridors, including T junctions."""
    beds = [strip(line, width) for line, _, width in parts]
    tree = STRtree(beds)
    cuts = []
    for i, bed in enumerate(beds):
        if parts[i][2] < 12:
            continue
        for j in tree.query(bed, predicate='intersects'):
            if j == i or (j < i and parts[j][2] >= 12):
                continue
            # A side street only reaches the kerb. Carry its opening across
            # the complete carriageway so neither stripe runs past the turn.
            cuts.append((bed & beds[j]).buffer(parts[i][2] / 2 + 3, quad_segs=4))
    return unary_union(cuts)


def save_things(o, solid, soft, lines, trees, shore, street_of, part_of):
    """The same triangles, thing by thing, each about its own foot: things.json, and the meshes in things.bin."""
    def camel(name): return ''.join(re.findall(r"\w+", name.title().replace("'", '')))
    def loose(mass):
        v = np.concatenate(mass.v).reshape(-1, 3, 3); c = np.concatenate(mass.c)[::3]; of = np.repeat(mass.of, [len(t) // 3 for t in mass.v]); return v, c, of
    layers = [loose(m) for m in (solid, lines, soft)]; things = list(Masses.things); street = {}
    for v, c, of in layers[:2]:      # the streets' triangles go to the street they lie nearest to, or to the bridge that carries it
        i = np.flatnonzero(of == 0); mid = v[i].mean(1); names, spots = street_of(mid[:, 0], mid[:, 2])
        for name in sorted({n for n in names if isinstance(n, str)} - street.keys()): j = names.index(name); street[name] = len(things); things.append(('Roads', name.split('/')[1], *spots[j], 0.0, name.split('/')[0]))
        of[i] = [street[n] if isinstance(n, str) else n for n in names]
    out, meshes, kept, blob, at_ = [], [], defaultdict(list), [], 0; used = Counter()
    order = [np.argsort(of, kind='stable') for _, _, of in layers]; cuts = [np.searchsorted(of[k], np.arange(len(things) + 1)) for (_, _, of), k in zip(layers, order)]
    for t, (kind, name, x, z, y, turn, part) in enumerate(things):
        row = dict(kind=kind, part=camel(part or part_of([x], [z])[0]), x=x, y=y, z=z, turn=-turn); cos, sin = np.cos(turn), np.sin(turn)
        for what, (v, c, _), k, cut in zip(('mesh', 'lines', 'green'), layers, order, cuts):
            k = k[cut[t]:cut[t + 1]]
            if not len(k): continue
            q = v[k].reshape(-1, 3) - (x, y, z); q = np.c_[q[:, 0] * cos + q[:, 2] * sin, q[:, 1], q[:, 2] * cos - q[:, 0] * sin]; tone = c[k]
            same = next((m for m, q_, tone_ in kept[kind, name, len(q)] if abs(q - q_).max() < .005 and abs(tone - tone_).max() < .002), None)      # what is alike shares one mesh
            if same is None:
                same = len(meshes); kept[kind, name, len(q)].append((same, q, tone)); w = q.reshape(-1, 3, 3); n = np.cross(w[:, 2] - w[:, 0], w[:, 1] - w[:, 0]); n /= np.maximum(np.linalg.norm(n, axis=1), 1e-9)[:, None]
                meshes.append(dict(at=at_, points=len(q))); at_ += len(q) * 40 + 24
                for code, data in ((36, q), (36, np.repeat(n, 3, 0)), (37, np.repeat(np.c_[tone, np.ones(len(tone))], 3, 0))): blob += [np.array([code, len(q)], '<u4').tobytes(), data.astype('<f4').tobytes()]      # as Shapes.save() does
            row[what] = same
        if len(row) == 6: continue
        row['name'] = camel(name); same = row['part'], kind, row['name']; used[same] += 1; row['number'] = used[same]; out.append(row)
    for row in out: row['alone'] = used[row['part'], row['kind'], row['name']] == 1
    json.dump(dict(things=out, meshes=meshes, trees=trees, shore=[dict(s, part=camel(part_of(*np.mean(s['line'], 0)[[0, 2]].reshape(2, 1))[0])) for s in shore]), open(o + '/things.json', 'w')); open(o + '/things.bin', 'wb').write(b''.join(blob))
    print('  things', len(out), 'meshes', len(meshes), 'trees', len(trees), 'stretches of shore', len(shore), Counter(r_['kind'] for r_ in out))


def build(year, out, by_thing=False):
    Masses.things, Masses.now = [('Roads', 'Streets', 0, 0, 0, 0, None)], 0; trees, shore = [], []
    then = year == 1999; rng = np.random.default_rng(1999); slope = SLOPE['D']
    solid, soft, lines = Masses(), Masses(), Masses(); solid.walked = True
    river = curve(drawn(RIVER)[0]); channels = [curve(l) for l in drawn(CHANNELS)]; off_river = nearest(river, X, Z)[0]
    zones = {k: Polygon([at(*map(float, p.split(','))) for p in v.split()]) for k, v in ZONES.items()}
    basin = Polygon(drawn(BASIN)[0]); floods = [Polygon(l) for l in drawn(FLOODS)]; wild = [Polygon(l) for l in drawn(WILD)]; cx, cz = at(*CRATER[:2]); cr = CRATER[2] * SCALE
    def within(poly, soft_by):
        """1 inside an outline, 0 outside, its edge `soft_by` metres wide and wandering."""
        i = contains_xy(poly, X, Z); d = (distance_transform_edt(i) - distance_transform_edt(~i)) * STEP
        return ramp(-soft_by, soft_by, d + soft_by * .8 * noise(40, 61))

    # The land: a low coast, a firm terrace in the north, natural banks along the river, the mill ridge, and the basin behind them.
    h = 4.2 + 1.2 * noise(14, 1) + .5 * noise(40, 2) + 9 * ramp(60, -900, Z + 120 * noise(6, 3)) + 2.2 * np.exp(-((off_river - 95) / 60) ** 2)
    mercy, mill = at(405, 178), at(462, 470)
    h += 7 * np.exp(-(((X - mercy[0]) / 260) ** 2 + ((Z - mercy[1]) / 170) ** 2)) + 9 * np.exp(-(((X - mill[0]) / 330) ** 2 + ((Z - mill[1]) / 150) ** 2))
    h -= 3 * ramp(500, 1000, Z)
    low_ground = within(basin, 60) * (1 - .75 * ramp(60, 170, Z - mill[1] + 200))
    h = h * (1 - low_ground) + (1.7 + 1.1 * noise(46, 4) + .5 * noise(110, 5)) * low_ground
    if not then:
        for f, deep in zip(floods, (1.5, 1.2)):
            k = within(f, 26); bed = -deep + 1.9 * ramp(.35, .75, noise(70, 6)); h = h * (1 - k) + np.minimum(h, bed) * k
    for l in drawn(LAKES): k = within(Polygon(l), 16); h = h * (1 - k) - 3 * k
    off_side = np.minimum.reduce([nearest(l, X, Z)[0] for l in channels]); k = ramp(26, 10, off_side + 4 * noise(50, 7)); h = h * (1 - k) - 3.5 * k
    canal = drawn(CANAL)[0]; off_canal = nearest(curve(canal), X, Z)[0]; k = ramp(13, 6, off_canal + 2 * noise(60, 71)); h = h * (1 - k) - 2.4 * k; off_side = np.minimum(off_side, off_canal + 9)
    k = within(Polygon(drawn(MARSH)[0]), 60); pools = ramp(.05, -.35, noise(60, 72) + .5 * noise(120, 73)); h = h * (1 - k) + (1.5 - 2.9 * pools) * k
    # Levees, along the atlas's lines: a crest one can walk. The basin between them is left open to the river's water. In 2052 they are slumped, and gone in places.
    levees = [curve(corners(l, 20) + [tuple(l[-1])]) for l in drawn(LEVEES)]; off_levee = np.minimum.reduce([nearest(l, X, Z)[0] for l in levees])
    crest = 9.5 - (0 if then else 1.2 + 5 * ramp(.35, .7, noise(26, 74))); h = np.where((off_river > 62) & (off_side > 24), np.maximum(h, crest - np.maximum(off_levee - 4, 0) / 2.4), h)
    burnt = np.zeros_like(h)
    if not then:
        for i, d in enumerate(BURN): burnt = np.maximum(burnt, within(Polygon([(q / SCALE + MIDDLE) * 1.04 * SCALE + (cx, cz) for q in drawn(d)[0]]), 26) * (.7 + .3 * i))
    if not then:
        # Ground Zero: a bowl with a torn lip, water standing in the middle of it.
        d = np.hypot(X - cx, Z - cz) * (1 + .07 * noise(18, 8)); lip = 15 * np.exp(-((d - cr) / 34) ** 2)
        bowl = -9 + 24 * ramp(.3, 1.0, d / cr); h = np.where(d < cr, np.minimum(bowl, h + lip), h + lip)
    k = ramp(56, 38, off_river + 5 * noise(30, 9)); h = h * (1 - k) - 7 * k
    base = h.copy()
    def ground(x, z):
        i = np.clip((np.asarray(z) + HALF) / STEP, 0, N - 1.001); j = np.clip((np.asarray(x) + HALF) / STEP, 0, N - 1.001); a, b = i.astype(int), j.astype(int); u, v = i - a, j - b
        return (h[a, b] * (1 - v) + h[a, b + 1] * v) * (1 - u) + (h[a + 1, b] * (1 - v) + h[a + 1, b + 1] * v) * u
    def stand(x, z): return float(ground(x, z))
    def heading(l, i): d = l[min(i + 1, len(l) - 1)] - l[max(i - 1, 0)]; return float(np.arctan2(d[1], d[0]))
    def value(f, x, z): return float(f[int(np.clip((z + HALF) / STEP, 0, N - 1)), int(np.clip((x + HALF) / STEP, 0, N - 1))])

    # ---- roads, as in D: one outline, one surface, and the land brought to it ----
    parts, broken = [], []
    level = gaussian_filter(np.maximum(base, 2.4), 9)
    def nearest_field(f, l): c = ((l + HALF) / STEP).astype(int).clip(0, N - 1); return f[c[:, 1], c[:, 0]]
    def on_level(l): c = ((l + HALF) / STEP).astype(int).clip(0, N - 1); return level[c[:, 1], c[:, 0]] + 1.0
    def road(line, width, deck=0):
        y = np.convolve(np.pad(on_level(line), 12, 'edge'), np.ones(25) / 25, 'valid')
        if deck: y = np.maximum(y, deck - np.maximum(nearest(river, *line.T)[0] - 62, 0) * .1); y = np.convolve(np.pad(y, 4, 'edge'), np.ones(9) / 9, 'valid')
        far = nearest_field(off_levee, line); y = np.maximum(y, 10.0 - np.maximum(far - 8, 0) * .09); y = np.convolve(np.pad(y, 4, 'edge'), np.ones(9) / 9, 'valid')      # over the levee, not through it
        parts.append((line, y, width)); return line
    streets, spans, links_all = [], [], []
    for name, wide, line, post, bridge in planned():
        if name.startswith('Gatehouse') or (not then and post == 'raised walk'): continue      # the timber walk is laid further down
        if wide == WALK and np.hypot(*(line - at(418, 430)).T).min() < 2: continue             # as is the path from it to the first street
        if max(abs(line).min(0)) > HALF: continue
        road(line, wide, DECKS.get(bridge, 0)); streets.append((name, line, wide, post))
        if wide == STREET: links_all.append(line)
        if bridge in ('B', 'C', 'D', 'E') and bridge: over = nearest(river, *line.T)[0]; spans.append((bridge, line, parts[-1][1], wide, over, int(np.argmin(over))))
    spans.sort(key=lambda q: q[0])
    rail = rail_lines = [road(way(l, 40), 11.0) for l in drawn(RAIL)]; tram = [way(l) for l in drawn(TRAM)]
    roads = [strip(l, w) for l, _, w in parts]; hole = unary_union([*broken, Point(0, 9e4)])
    if not then:      # the plan's damage: what it calls severed is cut where the damage lies, what it keeps is kept whole
        broken.append(Point(at(*PLAN['breaks'][0][:2])).buffer(PLAN['breaks'][0][2] * SCALE))
        hole = unary_union([*broken, Point(cx, cz).buffer(cr + 6), *(Point(at(a, b)).buffer(c * SCALE) for a, b, c in PLAN['breaks'][1:])]) - unary_union([strip(l, w + 2) for _, l, w, post in streets if post != 'severed'])
    sheet_ = box(6 - HALF, 6 - HALF, HALF - 6, HALF - 6); roads = (joined(roads, 4) - hole) & sheet_
    slips = [np.array(at(*p)) for p in FERRY]; inland = [np.array(at(594, 279)), np.array(at(606, 353))]
    quay = [way([inland[i], slips[i] + (inland[i] - slips[i]) * .3]) for i in (0, 1)]; shore_ = unary_union([strip(np.array([quay[i][-1], slips[i] + (slips[i] - inland[i]) * .2]), 20) for i in (0, 1)]); roads = roads - shore_      # the street gives way to the stage
    towpath = way([at(*p) for p in TOWPATH], 6); timber = spans[0][1]; timber = timber if timber[0, 1] < timber[-1, 1] else timber[::-1]; gate = np.array(at(400, 403))
    landing = way([at(418, 430), at(429.6652, 447.9465)]); footpath = way([at(*p) for p in ((429.6652, 447.9465), (431, 450), (442.9737, 461.0526), (457, 474))], 3)
    # In 2052 a timber walk follows the drowned road's crown, then the old towpath, as far as dry ground.
    planked = way([at(*p) for p in PLAN['deck2052']], 6); low_ = np.flatnonzero(ground(*towpath.T) < 1.2)
    trail = np.r_[towpath[-3:], landing[1:]] if not then else np.r_[towpath, landing[1:]]
    planks = planked if not then else towpath[max(low_[0] - 2, 1):low_[-1] + 3]

    # Where the landmarks stand: each in a block of the plan, as large as the block lets it.
    blocks = {b['id']: Polygon([at(*p) for p in b['xy']]) for b in PLAN['blocks']}; lots = []
    court_at, clinic_at, bowl = largest(blocks['B071'], 97, 86), largest(blocks['B047'], 88, 66), largest(blocks['B045'], 214, 178, 6)
    court, clinic, clock, stack = np.array(court_at[:2]), np.array(clinic_at[:2]), np.array(at(603.4, 290)), np.array(at(470, 487))
    bowl_at = np.array(bowl[:2]); tank = np.array(at(406.5, 482))
    bays = [np.array(at(*p)) for p in ((613.1, 289), (618, 289), (612.1, 278.7), (617, 278.7), (621.9, 278.7))]
    own = [Point(court).buffer(40), Point(clock).buffer(13), *(box(*(q - (10, 15)), *(q + (10, 15))) for q in bays), box(stack[0] - 16, stack[1] - 16, stack[0] + 112, stack[1] + 68), Point(clinic).buffer(40), Point(gate).buffer(40), Point(tank).buffer(14), Point(at(623, 543)).buffer(60), Point(at(557, 244)).buffer(26), Point(at(557, 299)).buffer(20), Point(at(480, 207)).buffer(26), *([Point(bowl_at).buffer(80)] if then else [])]
    keep = unary_union(own); near_water = np.minimum(off_river - 58, off_side - 32)
    # How built up a place is. The atlas's outlines are planning boundaries: they say which part of town a place belongs to and
    # where the middle of it is. Where building stops is the land's doing: it thins out over some 150 m past them, runs on
    # along the roads, leaves gaps inside, and keeps off low, wet and rail ground.
    away = []
    for k, zone in zones.items(): i = contains_xy(zone, X, Z); away.append((distance_transform_edt(~i) - distance_transform_edt(i)) * STEP + 26 * noise(22, 200 + k))
    kin = np.array(list(zones))[np.argmin(away, 0)]; out_of = np.min(away, 0) + 60 * noise(13, 190) + 24 * noise(44, 191)
    off_road = nearest(np.concatenate([l for l, _, w in parts if w >= 12]), X, Z)[0]; wetness = ramp(1.6, 3.4, gaussian_filter(base, 4)) if then else ramp(.8, 2.6, gaussian_filter(base, 4))
    dev = np.maximum(ramp(110, -50, out_of), .75 * ramp(75, 35, off_road) * ramp(420, 60, out_of)) * wetness * (1 - .8 * ramp(.3, .55, noise(24, 192))) * ramp(8, 30, near_water) * (1 - within(basin, 30)) * (1 - .9 * within(Polygon(drawn(PARK)[0]), 16))
    # What stands in a block: along its streets first, each at its district's setback, then inside, while a street is within
    # 45 m, until the block holds the share of roofs the plan gives it.
    LOT = {'office': (26, 24), 'arcade': (15, 17), 'ward': (19, 21), 'walkup': (18, 18), 'mill': (30, 24), 'cottage': (13, 13), 'terrace': (24, 15)}
    share = {d['id']: (d['coveragePct'] / 100, d['setbackU'] * SCALE) for d in PLAN['districts']}; taken_ = unary_union([keep, *(strip(l, 13) for l in rail), *(strip(l, w + 2) for _, l, w, _ in streets)]); prepare(taken_); roofs = defaultdict(lambda: [0, 0])
    lines_ = {b['id']: next(np.array(r['xy']) for r in PLAN['roads'] if r['id'] == b['front']) for b in PLAN['blocks']}; kerbs = unary_union([strip(l, w) for _, l, w, _ in streets]); prepare(kerbs)
    for b in PLAN['blocks']:
        block, k = blocks[b['id']], b['district']; kind = FABRIC[k][0] if k in FABRIC else 'cottage'; cover, back = share[k]; W, D_ = LOT[kind]; q = np.random.default_rng([77, int(b['id'][1:])]); room = block.buffer(-back - .8)
        if room.is_empty or max(map(abs, block.bounds)) > HALF + 200: continue
        prepare(room); net = (block - taken_).area; got, mine = 0.0, []
        def stand_at(x, z, w, d, turn):
            nonlocal got
            p_ = outline(x, z, w, d, turn)
            if got > cover * net or not room.contains(p_) or taken_.intersects(p_) or any(p_.distance(o) < (.4 if kind == 'arcade' else 1.6) for o in mine) or kerbs.distance(p_) > 42: return False
            mine.append(p_); got += w * d; lots.append((k, x, z, w, d, turn, int(q.integers(1 << 30)), b['post'])); return True
        edges = [g_ for part in get_parts(room) for ring in (part.exterior,) for g_ in zip(np.array(ring.coords)[:-1], np.array(ring.coords)[1:])]
        for a_, c_ in sorted(edges, key=lambda e: -np.hypot(*(e[1] - e[0]))):
            run = np.hypot(*(c_ - a_)); e = (c_ - a_) / max(run, 1e-6); n_ = np.array((-e[1], e[0])); n_ = n_ if room.contains(Point((a_ + c_) / 2 + n_ * 2)) else -n_; t = 0.0
            while t < run - 7:
                for f in (1, .8, .62):
                    w, d = W * f * q.uniform(.9, 1.1), D_ * f * q.uniform(.9, 1.1)
                    if stand_at(*(a_ + e * (t + w / 2) + n_ * (d / 2 + .3)), w, d, float(np.arctan2(e[1], e[0]))): t += w + (.5 if kind == 'arcade' else 2); break
                else: t += 3
        front = lines_[b['id']]; turn = float(np.arctan2(*(front[-1] - front[0])[::-1])); x0, z0, x1, z1 = room.bounds
        for f in (1, .75, .55, .42):
            for x in np.arange(x0, x1, 4):
                for z in np.arange(z0, z1, 4): stand_at(x, z, W * f, D_ * f, turn)
        roofs[k][0] += got; roofs[k][1] += net
    pieces = get_parts(roads); kept = [g for g in pieces if g.area > 2500]
    lost = len(pieces) - len(kept); roads = unary_union([Polygon(g.exterior, [q for q in g.interiors if Polygon(q).area > 160]) for g in kept])
    on_road = heights(parts); on_road_ = on_road
    wet_edge = ramp(44, 60, off_river + 4) * ramp(18, 28, off_side)      # under a bridge the land keeps its bed
    def earth(poly, y, keep_=1.0, drop=.3, reach=60):
        nonlocal h
        inside = contains_xy(poly.buffer(3), X, Z); d, (a, b) = distance_transform_edt(~inside, return_indices=True); d = d * STEP
        t = np.zeros_like(h); t[inside] = y(X[inside], Z[inside]) - drop; t = t[a, b]; t = np.where(inside, t, gaussian_filter(t, 2.0))
        h = h * (1 - keep_) + np.clip(h, t - np.maximum(d - 3, 0) / 1.7, t + np.maximum(d - 3, 0) / 1.3) * keep_; h = np.where(inside, np.minimum(h, t), h)
        return d
    # The blocks' ground comes level with the streets round them.
    town = unary_union([strip(l, STREET) for l in links_all]).buffer(30).buffer(-26); k = ramp(14, 0, distance_transform_edt(~contains_xy(town, X, Z)) * STEP) * wet_edge; h = h * (1 - k) + np.maximum(level + .5, h * .3) * k
    before = h.copy(); paved = earth(roads, on_road, wet_edge, 1.6)
    river_band = strip(river, 116)
    channel_band = unary_union([strip(l, 50) for l in channels])
    def verge(poly, y, colour, out_=5.0, fall=2.4):
        ring = poly.buffer(out_) - poly - river_band - channel_band
        from scipy.spatial import cKDTree; from shapely import segmentize
        kerb = cKDTree(np.concatenate([np.array(q.coords)[:, :2] for g in get_parts(segmentize(poly, .8)) for q in (g.exterior, *g.interiors)]))
        solid.sheet(ring, lambda x, z: y(x, z) - fall * np.minimum(kerb.query(np.c_[x, z])[0], out_) / out_, 0, 1.6, colour)
    solid.sheet(roads, on_road, 0, 1.6, ROAD if then else (.25, .25, .24)); verge(roads, on_road, (.40, .38, .32))
    inner_road = roads.buffer(-1); prepare(inner_road)
    def paint(poly, y, colour): lines.sheet(poly, y, .45, .2, colour)
    paint(roads - roads.buffer(-.9), on_road, (.58, .56, .53))
    stripe_area = inner_road - junctions(parts)
    worn = ([], [])
    for line, y, w in parts:
        if w < 12: continue
        for side in ((-.55, .55) if w > 13 else (0,)): paint((LineString(line).offset_curve(side).buffer(.25, cap_style='flat') if side else strip(line, .5)) & stripe_area, on_road, (.72, .56, .20))
        if not then and w != 11:      # patched and grown over
            for i in range(4, len(line) - 4, 9):
                q = np.random.default_rng(i * 7 + int(w)); c = line[i] + q.uniform(-w / 3, w / 3, 2); worn[q.integers(2)].append(Point(c).buffer(q.uniform(1.5, 4), 3))

    for w, c in zip(worn, ((.17, .17, .18), (.33, .38, .24))):
        if w: paint(unary_union(w) & inner_road, on_road, c)
    ridge = next(l for n_, l, *_ in streets if n_ == 'Mill Ridge' and np.hypot(*(l - at(457, 474)).T).min() < 3); i = int(np.argmin(np.hypot(*(ridge - at(457, 474)).T))); i += 3 if i < len(ridge) - 6 else -3
    for side in np.arange(-6.4, 6.5, 1.6): paint(LineString(ridge[max(i - 1, 0):i + 1]).offset_curve(side).buffer(.45, cap_style='flat') & inner_road, on_road, (.80, .79, .74))      # the marked crossing at the mill's foot gate
    for l in rail:      # one bed with the roads it crosses; in 2052 grown over, and taken up in places
        bed = strip(l, 8.5) & roads.buffer(-.6); paint(bed, on_road, (.44, .39, .33)); q = np.random.default_rng(5)
        for i in range(0, len(l) - 9, 8):
            if not then and q.random() < .35: continue
            for s in (-1.7, 1.7): paint(LineString(l[i:i + 9]).offset_curve(s).buffer(.35, cap_style='flat') & bed, lambda x, z: on_road(x, z) + .25, (.30, .26, .25))
    for l in tram:
        for s in (-3.6, -1.4, 1.4, 3.6): paint(LineString(l).offset_curve(s).buffer(.22, cap_style='flat') & inner_road, on_road, (.55, .56, .58) if then else (.42, .30, .24))
    # Bridges: parapets that hold whoever crosses, piers, and an abutment on each bank. A broken one is barred at the gap.
    high_decks = []; carried = {}
    for letter, line, y, w, over, mid in spans:
        on = np.flatnonzero(over < 74); a, b = on[0], on[-1]; run = line[a:b + 1]; high_decks.append(strip(run, w + 2)); wood = letter == 'B'; tone = TIMBER if wood else (GREY if letter != 'E' else (.35, .48, .50))
        rail = (strip(run, w) - strip(line[max(a - 3, 0):b + 4], w - 2.4)) - hole      # open at both ends
        carried[id(line)] = (thing('Bridges', next(n_ for n_, l, *_ in streets if l is line)[4:], *line[mid], y[mid], heading(line, mid)), over)
        rail = rail & roads.buffer(.2); solid.sheet(rail, on_road, 3.4, 1.8, tone)
        for i in range(a + 3, b - 2, 7):
            if over[i] > 60 or any(q.buffer(4).contains(Point(line[i])) for q in broken) or (letter == 'D' and abs(i - mid) < 6): continue
            solid.box(*line[i], 5, w * .8, -12, y[i] - 1.4, tone if wood else CONCRETE, heading(line, i))
        for i in (a, b): j = i + (4 if i == a else -4); solid.box(*line[j], 24, w + 10, -9, y[max(j - 3, 0):j + 4].min() - .5, CONCRETE, heading(line, j))
        if letter == 'E':
            for i in (mid - 5, mid + 5):
                for s in (-1, 1): q = np.array((-np.sin(heading(line, i)), np.cos(heading(line, i)))); solid.box(*(line[i] + q * s * (w / 2 + 3)), 6, 6, -10, y[i] + 30, (.35, .48, .50), heading(line, i))
        if letter == 'C' and not then:
            for side, i in ((-1, mid - 12), (1, mid + 12)):
                d = np.array((np.cos(heading(line, i)), np.sin(heading(line, i)))); q = np.array((-d[1], d[0]))
                solid.box(*(line[i] + d * side * 3), 3, w, y[i] - 1, y[i] + 4, RUST, heading(line, i))
                for s in np.linspace(-.42, .42, 7): solid.box(*(line[i] + q * s * w - d * side * 5), 9, .7, y[i] - 1.6, y[i] - .8, RUST, heading(line, i) + s * .5, lean=(0, 0))
                solid.box(*(line[i] - d * side * 14 + q * 5 * side), 16, w * .7, -5, 2.5 + 2 * (side > 0), CONCRETE, heading(line, i) + .35, .8, lean=(4, 2))

    # ---- The Cut: the timber walk and the towpath ----
    walks = []
    def boards(line, width, y, rails=True):
        nonlocal h
        poly = strip(line, width); walks.append(poly); solid.sheet(poly, y, 0, .7, TIMBER)
        k = contains_xy(poly.buffer(3), X, Z) & ~contains_xy(roads.buffer(2), X, Z); h[k] = np.minimum(h[k], y(X[k], Z[k]) - 1.0)      # no bank through the boards
        for i in range(0, len(line) - 1, 1): paint(across(line, i, .35, width * .96, 1), y, (.30, .23, .17))
        q = np.gradient(line, axis=0); q /= np.linalg.norm(q, axis=1)[:, None]; q = np.c_[-q[:, 1], q[:, 0]]
        for i in range(0, len(line), 3):
            for s in (-1, 1): p = line[i] + q[i] * s * (width / 2 + .5); top = float(y(*p)); solid.box(*p, 1.1, 1.1, -7, top + (3 if rails else 1.4), np.array(TIMBER) * .8)
        return poly
    crown = 2.4
    ends_ = on_road(*planks[0:1].T)[0] if not then else crown
    def on_walk(x, z):
        i = nearest(planks, x, z)[1]; a = crown + (ends_ - crown) * ramp(12, 0, i); e = float(trail_y[j]); return a + (e - crown) * ramp(len(planks) - 8, len(planks) - 1, i)
    trail_y = np.convolve(np.pad(np.maximum(ground(*trail.T), 2.4), 5, 'edge'), np.ones(11) / 11, 'valid') + .4
    if len(planks): trail_y[:4] = np.maximum(trail_y[:4], 2.6)
    j = nearest(trail, *planks[-1:].T)[1][0]
    path_poly = strip(trail, WALK) - roads.buffer(-.5) - (strip(planks[2:-2], WALK) if then else Point(0, 9e4)); on_trail = heights([(trail, trail_y, WALK), *parts])
    earth(path_poly, on_trail, ramp(14, 26, off_side), .8, 40); thing('Roads', 'Mill path', *trail[len(trail) // 2], trail_y[len(trail) // 2]); solid.sheet(path_poly, on_trail, 0, 1, (.56, .46, .31))
    thing('Bridges', 'Timber walk', *planks[len(planks) // 2], 0); boards(planks, WALK, on_walk)
    g = gate; y0 = 5.0      # the pump house on its piers, east of the way, and the rust-coloured gate beside it
    gx, gz = g[0] + 38, g[1] - 4; pump_house = thing('Landmarks', 'Pump house', gx, gz, 0)
    for a in (-1, 0, 1):
        for b in (-1, 1): solid.box(gx + a * 17, gz + b * 10, 4, 5, -8, y0, CONCRETE)
    solid.box(gx, gz, 46, 30, y0 - 1.5, y0, CONCRETE); solid.box(gx + 3, gz - 1, 34, 20, y0, y0 + 17, PUMP); solid.box(gx + 3, gz - 1, 37, 23, y0 + 17, y0 + 19, np.array(PUMP) * .8)
    for s in (-9, 3, 15): solid.box(gx + s, gz + 9.2, 5, .6, y0 + 3, y0 + 11, np.array(PUMP) * .5)
    thing('Landmarks', 'Rust gate', gx - 11, gz - 24, 0); solid.box(gx - 26, gz - 24, 5, 5, -8, y0 + 15, RUST); solid.box(gx + 4, gz - 24, 5, 5, -8, y0 + 15, RUST); solid.box(gx - 11, gz - 24, 36, 4, y0 + 11, y0 + 15, RUST); solid.box(gx - 11, gz - 24, 26, 2, -4, y0 + 7, np.array(RUST) * .8)
    Masses.now = pump_house; foot = planks[int(np.argmin(np.hypot(*(planks - (gx - 17, gz)).T)))]; way_in = np.array((gx - 17, gz)) - foot; link = np.linspace(foot + way_in / np.hypot(*way_in) * 2, (gx - 17, gz), 5); walks.append(strip(link, 7)); solid.sheet(strip(link, 7), lambda x, z: crown + (y0 - crown) * ramp(g[0] + 3, gx - 24, x), 0, .7, TIMBER)
    walks.append(box(gx - 23, gz - 15, gx + 23, gz + 15))
    if not then:
        solid.box(gx - 14, gz + 7, 16, 13, y0 + 9, y0 + 10, PATCH, 0, lean=(-1, 1)); solid.box(gx + 6, gz - 3, 16, 9, y0 + 20, y0 + 21, (.16, .20, .34), lean=(0, -1)); solid.round(gx + 21, gz + 5, 4, y0, y0 + 10, GREY)
        for i, c in enumerate(CLOTH[:4]): solid.box(gx - 14 + i * 4, gz + 14, 2.6, .5, y0 + 5, y0 + 8.4, c)
        for i, s in enumerate((.12, .3, .55, .8)):      # the drowned road's crown shows, with what was left on it
            p = planked[int(s * 26)] + (0, 0); x, z = p[0] - 14 * (1 if i % 2 else -1), p[1] + 3; thing('Wrecks', 'Road slab', x, z, 0, .5 * i); solid.box(x, z, 12, 9, -2, .35, ROAD, .5 * i); thing('Wrecks', 'Drowned car', x + 1, z, 0, .6 * i); solid.box(x + 1, z, 5, 11, -1, 2.6, RUST, .6 * i); solid.box(x + 1, z, 4.2, 5, 2.6, 4.4, np.array(RUST) * .7, .6 * i)
    # The sawmill and its loading ramp, where the street narrows.
    p = timber[int(np.argmin(abs(timber[:, 1] - at(0, 282)[1])))]; y = stand(p[0] + 44, p[1])
    thing('Landmarks', 'Sawmill', p[0] + 50, p[1] - 4, y, .25); solid.house(p[0] + 50, p[1] - 4, 44, 26, y, 17 if then else 13, np.array(TIMBER) * 1.15, .25); solid.box(p[0] + 20, p[1] + 10, 24, 12, y - 5, on_road(np.array([p[0]]), np.array([p[1]]))[0] + .2, TIMBER, .25)
    for k in range(3): thing('Landmarks', 'Log stack', p[0] + 34, p[1] + 26 + 7 * k, y, .2); solid.box(p[0] + 34, p[1] + 26 + 7 * k, 24, 4.5, y - 1, y + 3.5 - k * .6, np.array(TIMBER) * (.9 + .1 * k), .2)

    # ---- the ferry: a floating stage on each bank ----
    stages = []
    for i in (0, 1):
        d = (slips[1 - i] - slips[i]); d = d / np.hypot(*d); run = curve([quay[i][-1] - d * 6, slips[i] + d * 14]); a, b = float(on_road(*quay[i][-1:].T)[0]), 2.4
        stages.append((run[-1], d)); thing('Bridges', 'Ferry stage', *run[-2], 0, np.arctan2(d[1], d[0])); poly = boards(run, 13, lambda x, z, r=run, a=a, b=b: a + (b - a) * ramp(1, 8, nearest(r, x, z)[1]))
        q = np.array((-d[1], d[0]))
        for s in (-1, 1): solid.box(*(run[-2] + q * s * 9), 2.6, 2.6, -8, 9, GREEN)

    # ---- what stands apart ----
    marks, plots = [], []; route = np.r_[timber[:int(np.argmin(np.hypot(*(timber - planked[0]).T)))], planked] if not then else np.r_[timber, towpath[1:]]      # to the south landing; the footpath goes on to the mill
    route = np.r_[route, landing[1:], footpath[1:], way([at(457, 474), at(501, 381), at(573, 408), at(606, 353)])[1:], [stages[1][0] - stages[1][1] * 7]]; ferry_at = len(route)
    route = np.r_[route, [stages[0][0] - stages[0][1] * 7], quay[0][::-1], way(drawn(SPINE)[0])[::-1][1:]]
    def low(x, z, r, y0_, high):
        near = route[(abs(route[:, 0] - x) < r + 7) & (route[:, 1] < z - r)]; return high if not len(near) else min(high, ((z - r - near[:, 1]).min() - 3) * slope)
    def frame(x, z, w, d, y, H, turn, q, colour):
        """An office tower the glass has gone from: core, columns and floors, the top of it torn down to one corner."""
        c, s = np.cos(turn), np.sin(turn); step = 9.0; n = max(int(H / step), 2); gone = q.uniform(.45, .8); cu, cv = q.choice([-1, 1], 2)
        def p(u, v): return x + u * c - v * s, z + u * s + v * c
        solid.box(x, z, w * .3, d * .3, y - 5, y + H * q.uniform(.75, .95), np.array(colour) * .8, turn)
        for f in range(1, n + 1):
            k = 1 if f / n < gone else max(1 - (f / n - gone) / (1 - gone) * .75, .3); u, v = cu * w * (1 - k) / 2, cv * d * (1 - k) / 2
            solid.box(*p(u, v), w * k, d * k, y + f * step - 1.1, y + f * step, np.array(colour) * (1.1 if f % 2 else 1), turn)
            for a in (-1, 0, 1):
                for b in (-1, 1): solid.box(*p(u + a * w * k * .46, v + b * d * k * .46), 1.8, 1.8, y + (f - 1) * step - 2, y + f * step, np.array(colour) * .75, turn)
        for f in range(1, int(n * gone)):      # a few panes still hang
            if q.random() < .55: solid.box(*p(q.uniform(-.25, .25) * w, q.choice([-1, 1]) * d * .5), w * q.uniform(.2, .45), .7, y + f * step, y + f * step + 8, (.24, .33, .44), turn)
    def turned(x0, z0, turn, k):
        """solid.box in a landmark's own metres: turned with its block, as large as the block allows."""
        c, s_ = np.cos(turn), np.sin(turn)
        def put(u, v, w, d, y0_, y1_, colour, t=0.0, *more, **how): solid.box(x0 + (u * c - v * s_) * k, z0 + (u * s_ + v * c) * k, w * k, d * k, y0_, y1_, colour, t + turn, *more, **how)
        return put
    x, z, turn, k_ = court_at; y = stand(x, z); thing('Landmarks', 'Courthouse', x, z, y, turn); put = turned(*court_at); put(0, 0, 94, 82, y - 8, y + 6, np.array(LIME) * .9)
    tiers = ((84, 64, 6, 34), (62, 48, 34, 62), (44, 38, 62, 92), (30, 27, 92, 112), (16, 15, 112, 124))
    for i, (w, d, a, b) in enumerate(tiers):
        hurt = not then and i >= 1
        if i == 4 and not then: put(-5, 0, 9, 10, y + a - 8, y + a + 3, LIME, .1, .7); continue
        if not hurt: put(0, 0, w, d, y + a, y + b, LIME); put(0, 0, w + 3, d + 3, y + b - 2, y + b, np.array(LIME) * .85); continue
        put(-w * .16, 0, w * .68, d, y + a, y + b, LIME); put(w * .3, d * .2, w * .4, d * .6, y + a, y + a + (b - a) * (.5 - .1 * i), np.array(LIME) * .85)
        for k in range(3): put(w * (.2 + .12 * k), -d * .3, 1.6, 1.6, y + a, y + b - 6 * k, STEEL)
        put(w * .3, -d * .1, w * .34, d * .7, y + b - 12, y + b - 11, STEEL)
    for a in range(-3, 4): put(a * 10, 34, 4, 4, y + 6, y + 26, np.array(LIME) * 1.08)
    marks.append(('Courthouse', x, z, 84 * k_, 112 if then else 104)); plots.append(outline(x, z, 95 * k_, 83 * k_, turn))

    x, z = clock; y = max(stand(x, z), 3); thing('Landmarks', 'Ferry clock', x, z, y); solid.box(x, z, 15, 15, y - 8, y + 36, (.90, .87, .76)); solid.box(x, z, 18, 18, y + 36, y + 39, (.80, .77, .66)); solid.box(x, z, 13, 13, y + 39, y + 45, (.90, .87, .76)); solid.dome(x, z, 9, y + 45, 11, GREEN)
    for a, b, w, d in ((0, 8, 8, .8), (0, -8, 8, .8), (8, 0, .8, 8), (-8, 0, .8, 8)): solid.box(x + a, z + b, w, d, y + 24, y + 33, (.16, .16, .18))
    marks.append(('Ferry clock', x, z, 18, 56)); plots.append(outline(x, z, 20, 20))
    for i, (u, z) in enumerate(bays):      # the market sheds: in 2052 three bays are roofed again, the others stand open
        y = max(stand(u, z), 3); H = low(u, z, 14, y, 17); whole = then or i in (0, 1, 2); thing('Landmarks', 'Market shed', u, z, y)
        if whole: solid.house(u, z, 28, 19.6, y, H, BRICK, np.pi / 2); solid.prism(np.array([(-10, -15), (10, -15), (10, 15), (-10, 15)]), np.array([(-10, -.6), (10, -.6), (10, .6), (-10, .6)]), y + H * .58, y + H + .6, GREEN if (then or i != 1) else PATCH, 0, (u, z))
        else:
            for a in (-9.4, 9.4): solid.box(u + a, z, 1.4, 28, y - 4, y + H * (.75 if a < 0 else .45), BRICK)
            solid.box(u, z - 13.4, 19, 1.4, y - 4, y + H * .5, BRICK); [solid.box(u, z + b, 19, 1, y + H * .7, y + H * .75, STEEL) for b in (-7, 3)]
        plots.append(outline(u, z, 19.4, 29))
        for k in range(3): solid.box(u - 7 + 7 * k, z + 16.6, 1, 1, y - 5, y + 7, GREEN)
        solid.box(u, z + 15, 20, 5, y + 6.4, y + 7.4, GREEN if then or whole else PATCH, lean=(0, 1))
    x, z = stack; y = stand(x, z)
    for i, (a, b) in enumerate(((0, 0), (30, 5), (60, 1))):      # three mill chimneys; one is left
        H = 78 if i == 0 else 66; thing('Landmarks', 'Mill chimney' if then or i == 0 else 'Chimney stump', x + a, z + b, y)
        if then or i == 0: solid.round(x + a, z + b, 8, y - 5, y + H, BRICK, 12, .66); solid.round(x + a, z + b, 6.4, y + H, y + H + 3, WHITE, 12, 1)
        else: solid.round(x + a, z + b, 8, y - 5, y + 13 + 6 * i, BRICK, 12, .93, ); solid.box(x + a + 16, z + b + 9, 34, 8, y - 2, y + 4, BRICK, .5 + i, .8)
    marks.append(('Mill chimney', x, z, 16, 78)); plots.append(Point(x, z).buffer(12))
    for i in range(3):
        u, v = x + 23 + 34 * i, z + 42; H = 19; thing('Landmarks', 'Mill house', u, v, y); solid.house(u, v, 32, 38, y, H if then or i == 0 else 10, BRICK, 0); plots.append(outline(u, v, 33, 41))
        if not then and i == 0: solid.box(u - 6, v + 4, 14, 20, y + 13, y + 15, PATCH)
    tx, tz = tank; T = stand(tx, tz); thing('Landmarks', 'Mill tank', tx, tz, T)
    for a in range(4): solid.box(tx + 7 * np.cos(a * np.pi / 2 + .8), tz + 7 * np.sin(a * np.pi / 2 + .8), 1.8, 1.8, T - 4, T + 30, STEEL)
    solid.round(tx, tz, 11, T + 28, T + 42, GREY if then else (.52, .60, .62), 12); solid.round(tx, tz, 11, T + 42, T + 48, GREY, 12, .1); marks.append(('Mill tank', tx, tz, 22, 48)); plots.append(Point(tx, tz).buffer(12))
    x, z, turn, k_ = clinic_at; y = stand(x, z); thing('Landmarks', 'Clinic', x, z, y, turn); COPPER = (.32, .55, .47); put = turned(*clinic_at); c, s_ = np.cos(turn), np.sin(turn)      # the hospital: two wings and the closed bridge between them
    for a, w in ((-27, 34), (27, 30)):
        mid_ = (x + a * k_ * c, z + a * k_ * s_); put(a, 0, w, 62, y - 6, y + 30, (.82, .76, .66)); plots.append(outline(*mid_, (w + 1) * k_, 63 * k_, turn))
        if then: solid.prism(np.array([(-w / 2, -32), (w / 2, -32), (w / 2, 32), (-w / 2, 32)]) * k_, np.array([(-2, -26), (2, -26), (2, 26), (-2, 26)]) * k_, y + 30, y + 43, COPPER, turn, mid_)
        else:
            for k in range(5): put(a, -26 + 13 * k, w, 1.2, y + 31, y + 32.4, TIMBER); put(a, -26 + 13 * k, 1.4, 1.4, y + 30, y + 40, TIMBER)
            put(a, 14, w * .96, 26, y + 38, y + 39, PATCH if a < 0 else CLOTH[3], lean=(0, 2))
    put(0, 4, 24, 9, y + 14, y + 23, (.74, .78, .74)); marks.append(('Clinic', x, z, 80 * k_, 40))
    marks.append(('Pump house', gx, gz, 40, 22))
    def works(u, v, w, d, H, colour, turn=0.0, name='Pump station'):
        x, z = at(u, v); y = stand(x, z); thing('Landmarks', name, x, z, y, turn); solid.box(x, z, w, d, y - 5, y + H, colour, turn); plots.append(outline(x, z, w, d, turn)); return x, z, y
    works(557, 299, 24, 16, 14, PUMP); works(430, 425, 20, 14, 12, PUMP, .2)      # P2 at the market's outfall, P3 on the mill ridge
    x, z, y = works(557, 244, 34, 30, 24, (.58, .56, .52), name='Telephone exchange'); T = 60 if then else 34      # the telephone exchange and its mast
    for a in (-1, 1):
        for b in (-1, 1): solid.box(x + a * 5, z + b * 5, 1.3, 1.3, y + 24, y + 24 + T, STEEL, lean=(-a * 3.5, -b * 3.5))
    for k in range(3): solid.box(x, z, 12 - 2 * k, 12 - 2 * k, y + 30 + 9 * k, y + 31 + 9 * k, STEEL)
    for a, b in ((-1, -1), (1, -1), (-1, 1), (1, 1)):      # the settling tanks below South Bank
        x, z = np.array(at(623, 543)) + (a * 24, b * 24); y = stand(x, z); thing('Landmarks', 'Settling tank', x, z, y); solid.round(x, z, 19, y - 4, y + 5, CONCRETE, 16); solid.round(x, z, 16, y + 5, y + 5.3, (.20, .28, .26), 16); plots.append(Point(x, z).buffer(20))
    x, z = at(480, 207); y = stand(x, z); thing('Landmarks', 'Switchyard', x, z, y); plots.append(outline(x, z, 36, 30))      # the switchyard
    for a in (-12, 0, 12): solid.box(x + a, z - 6, 7, 6, y - 2, y + 8, GREY); solid.box(x + a, z + 8, 1.4, 1.4, y - 2, y + 18, STEEL); solid.box(x, z + 8, 30, 1, y + 15 + .1 * a, y + 16 + .1 * a, STEEL)
    pylons = []
    for l in drawn(POWER):
        l = curve(corners(l, 8) + [tuple(l[-1])]); before_ = None
        for i in range(10, len(l) - 4, 34):
            x, z = l[i]; near_ = [l[min(i + o, len(l) - 1)] for o in (0, 3, -3, 6, -6)]; spot = next((q for q in near_ if max(abs(q)) < HALF - 24 and roads.distance(Point(q)) > 9 and not any(o.distance(Point(q)) < 9 for o in plots) and value(near_water, *q) > 6 and not (not then and np.hypot(q[0] - cx, q[1] - cz) < cr + 40)), None)
            if spot is None: before_ = None; continue
            x, z = spot; y = stand(x, z); t = heading(l, i) + np.pi / 2; q = np.random.default_rng(i); plots.append(outline(x, z, 10, 10, t)); fell = not then and q.random() < .4; thing('Landmarks', 'Fallen pylon' if fell else 'Pylon', x, z, y, 0 if fell else t)
            if fell: solid.box(x, z, 46, 5, y, y + 4, STEEL, q.uniform(0, 3), .5); before_ = None; continue
            solid.box(x, z, 8, 8, y - 4, y + 52, STEEL, t, .18)
            for up, wide in ((36, 26), (44, 20)): solid.box(x, z, wide, 1.6, y + up, y + up + 1.4, STEEL, t)
            if then and before_ is not None:
                a, b = before_[0], np.array((x, y + 36, z)); u = np.array((np.cos(t), 0, np.sin(t)))
                for s_ in (-12, 12):
                    for f in range(8):
                        p, r_ = (a + (b - a) * g_ + u * s_ - (0, 14 * g_ * (1 - g_) * 4 * .25, 0) for g_ in (f / 8, (f + 1) / 8)); o = (0, .35, 0); solid.tris([p, r_, r_ + o, p, r_ + o, p + o, p, r_ + o, r_, p, p + o, r_ + o], (.2, .2, .22))
            before_ = (np.array((x, y + 36, z)),)
    if then:      # Parish Stadium, where Ground Zero will be
        sx, sz, turn, k_ = bowl; y = stand(sx, sz); thing('Landmarks', 'Stadium', sx, sz, y, turn); put = turned(*bowl)
        for i in range(28):
            a = i * np.pi / 14; put(92 * np.cos(a), 74 * np.sin(a), 26, 22, y - 5, y + 24, (.72, .74, .76), a, 1, (9 * np.cos(a), 9 * np.sin(a)))
        put(0, 0, 96, 66, y, y + .6, (.30, .46, .26)); c, s_ = np.cos(turn), np.sin(turn)
        plots.append(Polygon([(sx + (105 * np.cos(a_) * c - 87 * np.sin(a_) * s_) * k_, sz + (105 * np.cos(a_) * s_ + 87 * np.sin(a_) * c) * k_) for a_ in np.linspace(0, 6.2, 40)]))

    # ---- ordinary buildings: the same lots in both years ----
    kept_off = unary_union([roads.buffer(.3), path_poly.buffer(2), *walks, *plots]); prepare(kept_off); done = list(plots); tree = None; count = dict(whole=0, frame=0, shell=0, floor=0, repaired=0)
    grown = unary_union([*wild, basin])
    deep = np.array
    placed = []; index = {}
    def clear(p):
        c = (int(p.centroid.x // 60), int(p.centroid.y // 60)); near = [o for a in (-1, 0, 1) for b in (-1, 0, 1) for o in index.get((c[0] + a, c[1] + b), ())]
        return not kept_off.intersects(p) and not any(p.intersects(o) for o in near)
    district_ = {d['id']: d['name'] for d in PLAN['districts']}; storeys = {d['id']: [int(v) for v in d['storeys'].split('–')] for d in PLAN['districts']}      # a storey is 4.2 m, a little tall, as everything here is
    for k, x, z, w, d, turn, seed, fate in lots:
        kind, tone = FABRIC[k]; tall = w > 19
        for spot in (outline(x, z, w * 1.04, d * 1.04, turn),):
            if not then and fate == 'lost' or not clear(spot): continue
            q = np.random.default_rng(seed)
            roll, luck = q.random(), q.random(); height = 4.2 * q.uniform(*storeys[k]) * (.55 + .6 * np.exp(-np.hypot(x - court[0], z - court[1]) / 190) if kind == 'office' else 1); height = max(height, 7.5)
            shade = np.array(tone) * q.uniform(.85, 1.08); shape = np.random.default_rng([seed, k])
            if max(abs(x), abs(z)) > HALF - 20 or near_water[int((z + HALF) / STEP), int((x + HALF) / STEP)] < 4: continue
            wet = not then and base[int((z + HALF) / STEP), int((x + HALF) / STEP)] < .3; y = stand(x, z)
            blast = 0 if then else max(float(ramp(cr + 200, cr + 20, np.hypot(x - cx, z - cz))) * .7, value(burnt, x, z))
            if not then and np.hypot(x - cx, z - cz) < cr + 26: continue
            # What fifty years and the blast made of it: by its district's upkeep, by how near Ground Zero it stands.
            care = {18: .6, 1: .30, 2: .78, 3: .66, 4: .05, 5: .30, 7: .6, 8: .4, 9: .45, 10: .35, 17: .5, 15: .74, 16: .72}[k] * (1 - .8 * blast)
            state = 'whole' if then else ('repaired' if roll < care * .45 else 'whole' if roll < care else 'shell' if roll < care + (1 - care) * .5 else 'floor' if luck < .55 else 'gone')
            if not then and kind == 'office' and state in ('shell', 'floor') and luck < .85: state = 'frame'
            if state == 'gone': continue
            H = low(x, z, max(w, d) / 2, y, height)
            if H < 5: continue
            index.setdefault((int(spot.centroid.x // 60), int(spot.centroid.y // 60)), []).append(spot); placed.append(spot); count[state] += 1; thing('Buildings', kind + dict(shell=' ruin', floor=' floor', frame=' frame').get(state, ''), x, z, y, turn, district_[k])
            if state == 'floor': solid.box(x, z, w, d, y - 4, y + .7, shade * .7, turn); continue
            if state == 'shell':
                f = shape.uniform(.3, .6); c, si = np.cos(turn), np.sin(turn)
                for u, v, ww, dd, g_ in ((0, -.5, w, 1.6, 1), (-.5, 0, 1.6, d, .8), (.5, .1, 1.6, d * .7, .55), (.1, .5, w * .6, 1.6, .4)): solid.box(x + u * w * c - v * d * si, z + u * w * si + v * d * c, ww, dd, y - 4, y + max(H * f * g_ * 1.4, 3), shade * .82, turn)
                solid.box(x, z, w * .9, d * .9, y - 4, y + .8, shade * .6, turn)
                if luck < .5: soft.dome(x, z, min(w, d) * .4, y, H * .6, np.array(LEAF) * shape.uniform(.9, 1.3), 7, 2)
                continue
            if state == 'frame': frame(x, z, w, d, y, max(H, 18), turn, shape, STEEL); continue
            if kind == 'office':
                solid.box(x, z, w, d, y - 6, y + H, (.24, .34, .50) if shape.random() < .6 and then else shade, turn); solid.box(x, z, w * .4, d * .4, y + H, y + H + 4, shade * .8, turn)
            elif kind in ('walkup', 'terrace'):
                solid.box(x, z, w, d, y - 6, y + H, shade, turn)
                if kind == 'terrace' and tall:
                    for f in range(1, int(H / 4.2)): solid.box(x, z, w * 1.06, d * 1.14, y + f * 4.2 - .7, y + f * 4.2, shade * .84, turn)
            else: solid.house(x, z, w, d, y, H, shade, turn)
            if state == 'repaired': solid.box(x, z, w * .55, d * .5, y + H * (.62 if kind not in ('office', 'walkup', 'terrace') else 1), y + H + 1.4, [PATCH, GREEN, CLOTH[3], (.16, .20, .34)][shape.integers(4)], turn)
    plots += placed
    print('  roofs, share of block (plan)', {NAMES.get(k, k): f'{v[0] / v[1]:.0%} ({share[k][0]:.0%})' for k, v in roofs.items()})
    print('  buildings by part of town', {NAMES.get(k, k): sum(1 for p in placed if value(kin, p.centroid.x, p.centroid.y) == k) for k in zones}, 'outside every outline', sum(not any(z.contains(p.centroid) for z in zones.values()) for p in placed))

    if not then:
        # What people have put up since: stalls on the quay and along the market street, skiffs, gardens.
        stall = [clock + (6 + 9 * i, 33 + (i % 2) * 3) for i in range(12)] + [np.array(at(594, 279)) + (a, b) for a, b in ((-60, 14), (-46, 14), (-32, 15), (-18, 15), (-70, -16), (-52, -15), (-34, -14))] + [np.array(at(604, 345)) + (a, b) for a, b in ((18, 0), (18, 12), (-18, 4), (-18, 16))]
        stall_road = roads.buffer(-2.5); prepare(stall_road)
        for i, (x, z) in enumerate(stall):
            y = stand(x, z)
            if y < 1 or stall_road.contains(Point(x, z)) or any(o.contains(Point(x, z)) for o in plots): continue
            y = max(y, 2); thing('Stalls', 'Stall', x, z, y); solid.box(x, z, 6, 5, y, y + 1.6, TIMBER); solid.box(x, z, 7.6, 6.6, y + 5, y + 5.8, CLOTH[i % 5], lean=(0, .8)); [solid.box(x + a, z + b, .5, .5, y, y + 5, TIMBER) for a in (-3, 3) for b in (-2.6, 2.6)]
        for u, v, t in ((612, 306, .2), (621, 305, -.2), (590, 336, .3), (612, 335, .1), (405, 396, .8), (396, 415, 2)):
            x, z = at(u, v)
            if stand(x, z) < -.6: thing('Boats', 'Skiff', x, z, 0, t); hull = np.array([(-6, -2), (4, -2), (8, 0), (4, 2), (-6, 2)], float); solid.prism(hull * .8, hull, -.8, 1.4, TIMBER, t, (x, z))
    # The landing the skiffs use on the drowned terraces' side, and cars where they stopped on the broken bridge.
    if not then:
        _, line, y, w, over, mid = spans[1]
        for i in list(range(mid - 32, mid - 15, 4)) + list(range(mid + 16, mid + 33, 4)):
            for s in (-4.6, 4.6):
                q = np.random.default_rng(i * 3 + int(s)); 
                if q.random() < .3: continue
                a = heading(line, i); x, z = line[i] + np.array((-np.sin(a), np.cos(a))) * s; t = np.array([(.50, .24, .18), (.52, .50, .46), (.26, .32, .38)][q.integers(3)]); a += np.pi / 2 + q.uniform(-.15, .15); thing('Wrecks', 'Car', x, z, y[i], a); solid.box(x, z, 5, 11, y[i] - .4, y[i] + 2.4, t, a); solid.box(x, z, 4.2, 5, y[i] + 2.4, y[i] + 4.2, t * .6, a, .85)

    # ---- trees ----
    Masses.now = -1      # none of the things: they are listed by themselves
    taken = unary_union([roads.buffer(6), path_poly.buffer(7), *(w.buffer(8) for w in walks), *[p.buffer(2) for p in plots], keep.buffer(-30)]); prepare(taken); prepare(basin); prepare(grown); n_tree = 0; tree_sites = []
    built_up = unary_union(list(zones.values())); prepare(built_up); river_side = off_river
    green, fen = Polygon(drawn(PARK)[0]), Polygon(drawn(MARSH)[0]); prepare(green); prepare(fen); bark = (.36, .30, .25); clump = noise(30, 12)
    for a in np.arange(-HALF + 14, HALF - 10, 17):
        for b in np.arange(-HALF + 14, HALF - 10, 17):
            q = rng.random(6); x, z = a + (q[0] - .5) * 13, b + (q[1] - .5) * 13; i, j = int((z + HALF) / STEP), int((x + HALF) / STEP); y = float(h[i, j]); here = Point(x, z); swamp = basin.contains(here)
            if off_river[i, j] < 60 or off_side[i, j] < 20 or y < -2.4 or taken.contains(here): continue
            scorch = 0 if then else float(burnt[i, j]) * .9
            thick = .85 if swamp else (.12 * float(1.4 - dev[i, j]) if dev[i, j] > .3 else .55 if green.contains(here) else .03 if fen.contains(here) else .30 * ramp(-.3, .5, clump[i, j]) + (.45 if z < at(0, 90)[1] else .04))
            if not then: thick = max(thick, .62 if grown.contains(here) else .22 if dev[i, j] > .3 else thick * 1.5)
            if q[2] > thick or (y < .2 and not swamp and then): continue
            if scorch > q[3]:
                if q[4] < .25: trees.append(('Dead trunk', x, y, z, 1.2, 9 + 5 * q[5], *DEAD)); soft.round(x, z, 1.2, y - 2, y + 9 + 5 * q[5], DEAD, 5, .3)
                continue
            y = max(y, -1.4)
            if swamp:      # cypress: a flared foot, a bare trunk, a flat crown
                H = low(x, z, 7, max(y, 0), 24 + 13 * q[4]); r = 6.5 + 2.5 * q[5]
                if H < 9: continue
                c = np.array((.26, .33, .20)) * (.85 + .4 * q[3]) if q[4] < .8 else np.array((.45, .32, .20)); trees.append(('Cypress' if q[4] < .8 else 'Brown cypress', x, y, z, r, H, *c)); soft.round(x, z, 2.6, y - 2, y + 3, bark, 6, .4); soft.round(x, z, 1.1, y + 2, y + H * .8, bark, 5, .7); soft.dome(x, z, r, y + H * .62, H * .38, c, 8, 2)
            else:
                H = low(x, z, 8, y, 11 + 8 * q[4]); r = 6 + 3.5 * q[5]
                if H < 5: continue
                trees.append(('Tree', x, y, z, r, H, *(np.array(LEAF) * (.85 + .4 * q[3])))); soft.dome(x, z, r, y - 1, H, np.array(LEAF) * (.85 + .4 * q[3]), 8, 2)
            n_tree += 1; tree_sites.append((x, z))

    # ---- the water's edge: nobody walks into it ----
    import cv2
    wet = (h < -.05).astype(np.uint8); low_decks = unary_union([*walks, path_poly, roads - unary_union(high_decks)])
    outlines, tree_ = cv2.findContours(cv2.resize(h.astype('f4'), None, fx=2, fy=2, interpolation=cv2.INTER_LINEAR).__lt__(-.05).astype(np.uint8), cv2.RETR_CCOMP, cv2.CHAIN_APPROX_NONE)
    rings = [Polygon((c[:, 0] + .5) * STEP / 2 - HALF - STEP / 2).buffer(0) for c in outlines if len(c) > 3]; water = unary_union([r for r, t in zip(rings, tree_[0]) if t[3] < 0]) - unary_union([r for r, t in zip([Polygon((c[:, 0] + .5) * STEP / 2 - HALF - STEP / 2).buffer(0) if len(c) > 3 else Polygon() for c in outlines], tree_[0]) if t[3] >= 0])
    # A pool too small to go round is stepped over.
    water = unary_union([g for g in get_parts(water) if g.area > 90]).buffer(1.2).buffer(-1.2); under = water.boundary & low_decks.buffer(-.7); water = water - low_decks.buffer(-.7); water = water.simplify(.5)
    wall = Shapes()
    bridged = unary_union(high_decks)
    def fence(ring, y0_, y1_):
        c = np.array(ring.coords)[:, :2]; lo, hi = np.c_[c[:, 0], np.full(len(c), y0_), c[:, 1]], np.c_[c[:, 0], np.full(len(c), y1_), c[:, 1]]; t = np.stack([lo[:-1], lo[1:], hi[1:], lo[:-1], hi[1:], hi[:-1]], 1).reshape(-1, 3); wall.tris(np.r_[t, t[::-1]], (1, 0, 0))
    def stretch(where, c, y):      # for the scene, in stretches of some 300 m: a wall under a bridge ends at the line itself, in the open high over it
        c = np.c_[c[:, 0], y, c[:, 1]]; far = np.r_[0, np.cumsum(np.hypot(*np.diff(c[:, [0, 2]], axis=0).T))]; ends = [0, *(np.searchsorted(far, np.linspace(0, far[-1], max(round(far[-1] / 300), 1) + 1)[1:-1])), len(c) - 1]
        for a, b in zip(ends, ends[1:]):
            if b > a: shore.append(dict(where=where, line=c[a:b + 1].round(2).tolist()))
    for g in get_parts(water):
        if g.geom_type == 'Polygon' and g.area > 4:
            for ring in (g.exterior, *g.interiors): fence(ring, -12, 6.5)      # low enough to pass under a bridge
        # Clear of the bridges it stands high: whoever runs down off a levee would leap a low one.
        for line in get_parts(g.boundary - bridged):
            if line.geom_type == 'LineString' and line.length > .1: fence(line, 6.5, 45)
        for line in get_parts(g.boundary - bridged.buffer(-1)):      # in the scene the high wall runs on to the parapet
            if line.geom_type == 'LineString' and line.length > .1: stretch('Open', np.array(line.coords)[:, :2], np.full(len(line.coords), 2.0))
        for line in get_parts(g.boundary & bridged):      # and under a bridge, up to its deck
            if line.geom_type == 'LineString' and line.length > .1:
                fine = line.segmentize(4); c = np.array(fine.coords); tops = on_road(*c.T) - 1.8; stretch('UnderBridges', c, np.maximum(tops, 6.5))      # each stretch to the deck above it
                for i in range(len(c) - 1):
                    if min(tops[i:i + 2]) > 6.5: fence(LineString(c[i:i + 2]), 6.5, float(min(tops[i:i + 2])))
    for line in get_parts(under):      # and nobody slips in beneath a low crossing
        if line.geom_type == 'LineString' and line.length > .1:
            c = np.array(line.coords); y_ = min(on_road(*c.T).min() if line.intersects(roads) else 2.4, on_trail(*c.T).min() if line.intersects(path_poly) else 99) - 2.0
            if y_ > -1: fence(line, -12, y_); stretch('UnderBridges', c, np.full(len(c), y_))
    fence(box(-HALF + 14, -HALF + 14, HALF - 14, HALF - 14).exterior, -20, 60)

    # ---- faults looked for at every build ----
    P = np.array(plots); a, b = STRtree(P).query(P, predicate='intersects'); faults = []
    ways = unary_union([roads, path_poly, *walks]); prepare(ways); onto = sum(p.intersection(ways).area > 1 for p in P if ways.intersects(p))
    # Walked on a 2 m grid: from the clinic, can one reach the gatehouse, the chimney, both slips and the courthouse?
    land = ~contains_xy(water, X, Z) & (abs(X) < HALF - 14) & (abs(Z) < HALF - 14); masses = unary_union([p.buffer(1.2) for p in plots]); land &= ~contains_xy(masses, X, Z)
    on_deck = contains_xy(unary_union(high_decks) & roads, X, Z); land |= on_deck; land &= ~contains_xy(unary_union([Point(0, 9e4), *(q.buffer(2) for q in broken)]), X, Z); regions, _ = label(land)
    def region(p): i, j = int((p[1] + HALF) / STEP), int((p[0] + HALF) / STEP); return regions[max(i - 2, 0):i + 3, j - 2:j + 3].max()
    home = region(at(419, 192)); names = dict(gatehouse=planks[len(planks) // 2], chimney=trail[-1], south_slip=stages[1][0] - stages[1][1] * 8, north_slip=stages[0][0] - stages[0][1] * 8, courthouse=court + (0, 60))
    reach = {n_: bool(region(p) == home) for n_, p in names.items()}
    inner = contains_xy(roads.buffer(-.5), X, Z)
    for i, j in zip(a[a < b], b[a < b]): print('  one in another', [tuple(np.round(np.array(P[k].centroid.coords[0]) / SCALE + MIDDLE).astype(int)) + (round(P[k].area),) for k in (i, j)])
    for p in P:
        if ways.intersects(p) and p.intersection(ways).area > 1: print('  on a road', np.round(np.array(p.centroid.coords[0]) / SCALE + MIDDLE), round(p.area))
    bad = inner & (h > on_road(X, Z)); print('  land through a road at', sorted({(round(x / SCALE + MIDDLE[0]), round(z / SCALE + MIDDLE[1])) for x, z in zip(X[bad], Z[bad])})[:8])
    whole_plan = unary_union([strip(l, 1) for _, l, w, post in streets]) & sheet_; missing = (whole_plan - hole - roads.buffer(1) - shore_).length / 2
    far_off = sum(roads.distance(p) > 45 for p in placed)
    river_sites = np.array(tree_sites + [p.centroid.coords[0] for p in plots])
    in_river = np.count_nonzero(nearest(river, *river_sites.T)[0] < 52)
    for what, n_ in (('metres of the plan\'s streets not built', round(missing)), ('buildings over 45 m from a road', far_off),
                     ('buildings on a road, path or walk', onto), ('buildings in one another', int((a < b).sum())), ('places cut off from the clinic: ' + ', '.join(k for k, v in reach.items() if not v), sum(not v for v in reach.values())), ('places where the land breaks through a road', int((h[inner] > on_road(X[inner], Z[inner])).sum())),
                     ('tree or building centres in the Belle', in_river)):
        if n_: faults.append(f'{n_} {what}')
    for g in get_parts(whole_plan - hole - roads.buffer(1) - shore_): print('  street missing', np.round(np.array(g.centroid.coords[0]) / SCALE + MIDDLE, 1), round(g.length / 2))
    print(year, 'checks:', '; '.join(faults) or 'no faults', '| loose bits of road dropped', lost, 'pieces of road', len(get_parts(roads)), [round(g.area) for g in get_parts(roads)])

    colour = np.empty((N, N, 3)); colour[:] = (.37, .41, .28) if then else (.35, .38, .25)
    def tint(k, c): colour[:] = colour * (1 - k[..., None]) + np.array(c) * k[..., None]
    tint(ramp(16, 0, distance_transform_edt(~contains_xy(unary_union(list(blocks.values())), X, Z)) * STEP) * (.85 if then else .55), (.44, .42, .39)); tint(within(Polygon(drawn(MARSH)[0]), 50) * .8, (.40, .44, .26)); tint(within(basin, 30) * .7, (.27, .32, .20)); tint(ramp(5, 2, off_levee) * (h > 5.5) * .7, (.52, .48, .34)); tint(ramp(2.2, .7, h) * .5, (.42, .38, .28)); tint(ramp(.3, -3, h), (.13, .17, .18))
    if not then: d = np.hypot(X - cx, Z - cz); tint(burnt * .9, (.30, .23, .19)); tint(ramp(cr + 20, cr - 40, d) * .6, (.24, .20, .18))
    tint(ramp(MAIN / 2 + 5, MAIN / 2 + 1, paved + 11) * .7, (.36, .34, .30))
    o = f'{out}/bellay_{year}'; os.makedirs(o, exist_ok=True)
    h.astype('<f4').tofile(o + '/height.bin'); np.dstack([colour * 255, np.full((N, N), 128)]).astype(np.uint8).tofile(o + '/color.bin')
    if by_thing:
        from scipy.spatial import cKDTree
        blocks_ = STRtree([blocks[b['id']] for b in PLAN['blocks']])
        def part_of(x, z): i = blocks_.nearest(points(x, z)); wet_ = contains_xy(basin, x, z); return ['The Cut' if w else district_[PLAN['blocks'][k]['district']] for w, k in zip(wet_, i)]
        S = [(line, y, w, *carried.get(id(line), (0, None))) for line, y, w in parts]; whose = np.concatenate([np.full(len(l), i) for i, (l, *_) in enumerate(S)]); P_ = np.concatenate([l for l, *_ in S]); Y_ = np.concatenate([y for _, y, *_ in S]); half_ = np.array([w / 2 for _, _, w, *_ in S])[whose]
        deck_ = np.concatenate([np.where(o_ < 74, t_, 0) if t_ else np.zeros(len(l), int) for l, _, _, t_, o_ in S]); names_ = np.array([n_ for n_, *_ in streets] + ['Railway'] * len(rail_lines))[whose]; full = np.array([f'{p}/{n_}' for p, n_ in zip(part_of(*P_.T), names_)], object)
        lengths = Counter(full)
        for n_ in set(names_):      # an end of a street that hardly reaches into a district stays with the rest of it
            own_ = [f for f in lengths if f.split('/')[1] == n_]; most = max(own_, key=lengths.get)
            for f in own_:
                if lengths[f] < 8: full[full == f] = most
        near_ = cKDTree(P_); first = {}
        for i, f in enumerate(full): first.setdefault(f, []).append(i)
        middle = {f: i[len(i) // 2] for f, i in first.items()}
        def street_of(x, z):
            d, i = near_.query(np.c_[x, z], k=32); i = i[np.arange(len(i)), (d - half_[i]).argmin(1)]
            return [int(deck_[j]) or full[j] for j in i], [(P_[middle[full[j]]][0], P_[middle[full[j]]][1], Y_[middle[full[j]]]) for j in i]
        save_things(o, solid, soft, lines, trees, shore, street_of, part_of)
    n = [s.save(f'{o}/{f}.bin') for s, f in ((solid, 'solid'), (soft, 'soft'), (lines, 'paint'), (wall, 'wall'))]
    s = np.r_[0, np.cumsum(np.hypot(*np.diff(route, axis=0).T))]
    legs = {}; stops = [('Mercy Rise', at(419, 192)), ('The Cut', at(393, 351)), ('Gatehouse', at(400, 403)), ('South Bank', at(457, 474)), ('River Gardens', at(606, 353)), ('Ferry Ward', at(594, 279)), ('Bellay Exchange', at(510, 257)), ('Mercy Rise', at(419, 192))]; last = 0
    places = []
    for name, p in stops[:-1]: i = last + int(np.argmin(np.hypot(*(route[last:] - p).T))) if name != 'Mercy Rise' else 0; places.append((name, float(s[i]))); last = i
    places.append(('Mercy Rise', float(s[-1])))
    json.dump(dict(route=route.round(2).tolist(), ferry_at=ferry_at, ferry=[[*(p - d * 8).round(2).tolist()] for p, d in stages], boat=[[*(p + d * 7).round(2).tolist()] for p, d in stages], places=places, marks=marks, length=float(s[-1])), open(o + '/route.json', 'w'))
    print(year, count, 'trees', n_tree, 'triangles', n, 'route %.0f m' % s[-1], [(a_[0], round(b_[1] / 48 - a_[1] / 48, 1)) for a_, b_ in zip(places, places[1:])], 'land', round(float(h.max())))


if __name__ == '__main__':
    by_thing = 'things' in sys.argv; which = sys.argv[2] if len(sys.argv) > 2 else 'both'
    for year in ((2052, 1999) if which == 'both' else (int(which),)): build(year, sys.argv[1], by_thing)
