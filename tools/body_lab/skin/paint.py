"""paint.py BODY TILE SIZE [TONE] -- paints skin by code onto one sheet of the body: colour, height, normal, shininess.
Everything is worked out on the body's 3D surface, never on the flat sheet, so nothing breaks at a sheet's edges.
Colour = two pigments, brown (melanin) and blood (haemoglobin), so any skin tone comes from the same painting."""
import os, sys
import numpy as np
from PIL import Image
from scipy.ndimage import distance_transform_edt, gaussian_filter, map_coordinates
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components
from scipy.spatial import cKDTree
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', 'rig'))
os.environ['RIG_PLAIN'] = '1'
import fixes
from build import get
OUT = os.path.join(HERE, '..', '..', '..', 'reports', 'body_lab', 'skin')
MM = {0: .106, 1: .253, 2: .188, 3: .261}                      # millimetres per pixel at 4096
PALM = [([(-.95, .70), (-.55, .70), (-.12, .80), (.10, .90), (.22, 1.03)], 1.2), ([(.62, .70), (.25, .64), (-.2, .53), (-.6, .36)], 1.1), ([(.62, .72), (.30, .56), (.10, .32), (.08, .04)], 1.3)]
TONES = {'fair': .10, 'light': .22, 'olive': .42, 'brown': .85, 'dark': 1.6}
step = lambda x, a, b: np.clip((x - a) / (b - a), 0, 1) ** 2 * (3 - 2 * np.clip((x - a) / (b - a), 0, 1))
unit = lambda v: v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-12)


def noise(P, size, seed, octaves=1, fall=.5):
    """Smooth random field in space, about -1..1; `size` is the width of a blob in metres."""
    out, amp, tot = np.zeros(len(P), np.float32), 1., 0.
    for o in range(octaves):
        g = np.random.default_rng(seed + o).normal(size=(64, 64, 64)).astype(np.float32)
        out += amp * map_coordinates(g, (P / (size / 2 ** o) + 17.3 * o).T, order=1, mode='grid-wrap').astype(np.float32)
        tot += amp * amp
        amp *= fall
    return out / (tot ** .5 * .8)


def cells(P, gap, seed, squash=None):
    """Random points about `gap` apart scattered over the surface -> per pixel: edge (0 on the line between two cells) and cell id."""
    rng = np.random.default_rng(seed)
    X = P if squash is None else squash
    k = np.unique(np.floor(X / gap + rng.random(3)).astype(np.int32), axis=0, return_index=True)[1]
    S = X[k] + rng.normal(size=(len(k), 3)) * gap * .18
    d, i = cKDTree(S).query(X, 2, workers=4)
    return ((d[:, 1] - d[:, 0]) / gap).astype(np.float32), i[:, 0], (d[:, 0] / gap).astype(np.float32)


def sheet(rig, uv, tile, S):
    """Which quad and where in it, for every pixel of one sheet."""
    tri = np.full((S, S), -1, np.int32)
    ba = np.zeros((S, S, 2), np.float32)
    T = np.floor(uv.mean(1)).astype(int)
    faces = np.where((T[:, 0] == tile) & (T[:, 1] == 0))[0]
    C = []
    for f in faces:
        for c in ((0, 1, 2), (0, 2, 3)):
            p = (uv[f][list(c)] - (tile, 0)) * (S, -S) + (0, S) - .5
            lo, hi = np.maximum(np.floor(p.min(0)).astype(int), 0), np.minimum(np.ceil(p.max(0)).astype(int) + 1, S)
            C.append(rig.Q[f][list(c)])
            if (hi <= lo).any():
                continue
            x, y = np.meshgrid(np.arange(lo[0], hi[0]), np.arange(lo[1], hi[1]))
            a, b = p[1] - p[0], p[2] - p[0]
            den = a[0] * b[1] - a[1] * b[0]
            if abs(den) < 1e-12:
                continue
            u = ((x - p[0, 0]) * b[1] - (y - p[0, 1]) * b[0]) / den
            v = (a[0] * (y - p[0, 1]) - a[1] * (x - p[0, 0])) / den
            m = (u >= -1e-4) & (v >= -1e-4) & (u + v <= 1 + 1e-4)
            tri[y[m], x[m]] = len(C) - 1
            ba[y[m], x[m]] = np.stack([u[m], v[m]], 1)
    # small separate pieces of the sheet are the nails
    key = np.unique(np.round(uv[faces].reshape(-1, 2), 5), axis=0, return_inverse=True)[1].reshape(-1, 4)
    n, lab = connected_components(coo_matrix((np.ones(key.size), (np.repeat(np.arange(len(key)), 4), key.ravel() + len(key))), shape=(len(key) + key.max() + 1,) * 2), directed=False)
    nail = np.zeros(len(key), bool)
    for l in np.unique(lab[:len(key)]):
        mem = lab[:len(key)] == l
        nail[mem] = np.ptp(rig.V[rig.Q[faces[mem]]].reshape(-1, 3), 0).max() < .03
    return tri, ba, np.array(C), np.repeat(nail, 2)


def hands(rig, at, P, N):
    """Back-of-hand / palm side, finger wrinkles and creases, and how much is nail or fingertip."""
    n = len(P)
    loop, pad, valley = np.zeros(n, np.float32), np.zeros(n, np.float32), np.zeros(n, np.float32)
    back, wrinkle, knuckle, tip, along = np.zeros(n, np.float32), np.zeros(n, np.float32), np.zeros(n, np.float32), np.zeros(n, np.float32), np.zeros(n, np.float32)
    for side in ('Left', 'Right'):
        H = lambda b: rig.H[side + b]
        mine = P[:, 0] * (1 if side == 'Left' else -1) > 0
        f, a = unit(H('MiddleProximal') - H('Hand')), unit(H('IndexProximal') - H('LittleProximal'))
        palm = unit(np.cross(f, a))
        thumb = H('ThumbProximal') - H('Hand')
        palm *= np.sign(palm @ thumb) or 1                       # the thumb sits toward the palm
        arm = unit(H('Hand') - H('UpperArm'))
        back[mine] = -(N[mine] @ palm)
        o, L, wide = H('Hand'), np.linalg.norm(H('MiddleProximal') - H('Hand')), np.linalg.norm(H('IndexProximal') - H('LittleProximal'))
        m = np.where(mine & (N @ palm > .1))[0]
        pq = np.stack([(P[m] - H('MiddleProximal')) @ a / wide, (P[m] - o) @ f / L], 1)
        pq += np.stack([noise(P[m], .020, 140 + j, 3) for j in range(2)], 1) * .016
        for pts, g in PALM:                                      # the three big folds of the palm
            t = np.linspace(0, 1, 160)
            c = np.stack([np.interp(t, np.linspace(0, 1, 40), gaussian_filter(np.interp(np.linspace(0, 1, 40), np.linspace(0, 1, len(pts)), np.array(pts)[:, j]), 3, mode='nearest')) for j in range(2)], 1)
            d, i = cKDTree(c * (wide, L)).query(pq * (wide, L), 1, workers=4)
            ends = np.sin(np.clip(i / 159, 0, 1) * np.pi) ** .5
            vary = np.clip(1 + .45 * noise(P[m], .009, 144, 2), .35, 1.6)          # deeper and shallower along its length
            wrinkle[m] += g * ends * vary * np.exp(-(d / (.00042 + .00022 * vary)) ** 2)
            valley[m] = np.maximum(valley[m], g * ends * np.exp(-(d / .0026) ** 2))
            off = np.abs(d - .0016 - .0012 * noise(P[m], .012, 146))                # a finer broken line keeping it company
            wrinkle[m] += .38 * ends * np.exp(-(off / .00034) ** 2) * step(noise(P[m], .010, 147), .1, .9)
        # creases across the wrist, two clear and one faint, only on the palm side
        m = np.where(mine & (np.linalg.norm(P - o, axis=1) < .05))[0]
        s = (P[m] - o) @ arm + noise(P[m], .02, 150, 2) * .0012 - .10 * np.abs((P[m] - o) @ a) ** 2 / .02
        wrinkle[m] += step(-back[m], .1, .5) * sum(np.exp(-((s - c) / .0005) ** 2) * g for c, g in ((.004, .9), (-.003, .7), (-.013, .35)))
        valley[m] = np.maximum(valley[m], step(-back[m], .1, .5) * .6 * np.maximum(np.exp(-((s - .004) / .002) ** 2), np.exp(-((s + .003) / .002) ** 2)))
        along[mine] = (P[mine] - H('Hand')) @ arm                # metres past the wrist
        for finger in ('Thumb', 'Index', 'Middle', 'Ring', 'Little'):
            names = [b for b in rig.bones if b.startswith(side + finger) and b not in rig.drive]
            if finger != 'Thumb':                                # double fold where the finger leaves the palm, well past the knuckle
                ax, long = unit(rig.axis(names[0])), np.linalg.norm(rig.H[names[1]] - rig.H[names[0]])
                m = np.where(mine & (np.linalg.norm(P - rig.H[names[0]] - ax * long * .48, axis=1) < .016))[0]
                s = (P[m] - rig.H[names[0]]) @ ax - long * .48 + noise(P[m], .006, 155) * .0006
                wrinkle[m] += step(-back[m], .0, .5) * (np.exp(-(s / .0005) ** 2) + .7 * np.exp(-((s - .0019) / .00042) ** 2))
            last = names[-1]                                     # fingerprint: rings about the middle of the pad
            ctr = rig.H[last] + unit(rig.axis(last)) * .012 + palm * .006
            m = np.where(mine & (np.linalg.norm(P - ctr, axis=1) < .016))[0]
            loop[m] = np.linalg.norm((P[m] - ctr) * 1., axis=1) + .0012 * noise(P[m], .007, 157)
            pad[m] = 1 - step(np.linalg.norm(P[m] - ctr, axis=1), .010, .015)
            own = at(sum(rig.W[:, rig.bones.index(b)] for b in rig.bones if b.startswith(side + finger)))
            for k, b in enumerate(names):
                if finger == 'Thumb' and k == 0:
                    continue
                ax = unit(rig.axis(b) + (rig.axis(names[k - 1]) if k else 0))
                near = mine & (np.linalg.norm(P - rig.H[b], axis=1) < .022) & (own > .25)
                p = P[near]
                s = (p - rig.H[b]) @ ax
                r = np.linalg.norm(p - rig.H[b] - s[:, None] * ax, axis=1)
                w = own[near] * step(r, .004, .0065)
                bk = step(back[near], .15, .75)
                fr = step(-back[near], -.1, .5)
                s = s + noise(p, .006, 31 + k) * .0006
                big = 1.35 if k == 0 else 1
                # back: a few irregular folds either side of the joint; front: one or two clean creases
                # the folds bow round an oval and close up toward the sides; each one is broken, uneven and its own width
                lat = np.clip((p - rig.H[b]) @ unit(np.cross(ax, palm)) / .0095, -1, 1)
                q = s / (1 - .5 * lat ** 2) / big + noise(p, .0045, 300 + k, 2) * .0010
                lines = sum(np.exp(-((q - c) / wd) ** 2) * g * step(noise(p, .0048, 310 + j, 2), -.9, .5) for j, (c, g, wd) in enumerate((
                    (-.0058, .4, .0003), (-.0041, .8, .0005), (-.0029, .5, .0003), (-.0011, 1.1, .0005), (-.0002, .5, .0003), (.0016, 1.1, .0005), (.0027, .5, .0003), (.0046, .7, .00045))))
                cross = np.exp(-(noise(p + (s * .6)[:, None] * ax, .0030, 330 + k, 2) / .10) ** 2) * np.exp(-(q / .0050) ** 2)
                wrinkle[near] += w * bk * (.85 * lines + .30 * cross) * (.45 if k == 0 else 1)
                valley[near] = np.maximum(valley[near], .35 * w * bk * np.exp(-((np.abs(q) - .0013) / .0011) ** 2) * (k > 0))
                if k and not (finger == 'Thumb' and k == 1):
                    s2 = s + noise(p, .0035, 400 + k, 2) * .0005                 # wanders, thins out and breaks
                    c0 = np.exp(-((s2 + .0006) / .00042) ** 2) * np.clip(.8 + .5 * noise(p, .004, 410 + k), .25, 1.2)
                    c0 += .6 * np.exp(-((s2 - .0014 - noise(p, .005, 420) * .0005) / .0003) ** 2) * step(noise(p, .004, 415 + k), -.5, .6) * (k == 1)
                    wrinkle[near] += w * fr * c0 * 1.3
                    valley[near] = np.maximum(valley[near], w * fr * np.exp(-(s / .0018) ** 2))
                knuckle[near] = np.maximum(knuckle[near], w * bk * np.exp(-(s / (.0075 * big)) ** 2))
            last = names[-1]
            s = (P - rig.H[last]) @ unit(rig.axis(last))
            tip = np.maximum(tip, np.where(mine, own * step(s, .004, .018), 0))
    return back, np.minimum(wrinkle, 1.6), knuckle, tip, along, loop, pad, valley


def paint(body, tile, S, tone):
    rig = get(body)
    uv = np.load(OUT + '/uv.npy').astype(float)
    tri, ba, C, isnail = sheet(rig, uv, tile, S)
    on = tri >= 0
    c, (u, v) = C[tri[on]], ba[on].T
    at = lambda A: (A[c[:, 0]].T * (1 - u - v) + A[c[:, 1]].T * u + A[c[:, 2]].T * v).T.astype(np.float32)
    V = rig.V.astype(np.float32)
    P, N = at(V), unit(at(fixes.normals(rig.V, rig.Q)))
    print(f'[paint] {on.sum() / 1e6:.1f}M pixels', flush=True)
    back, wrinkle, knuckle, tip, along, loop, pad, valley = hands(rig, at, P, N)
    armed = np.zeros(len(rig.V))
    for i, b in enumerate(rig.bones):
        if any(k in b for k in ('UpperArm', 'LowerArm', 'Hand', 'Thumb', 'Index', 'Middle', 'Ring', 'Little')):
            armed += rig.W[:, i]
    armed = at(armed)
    back, along = back * armed, np.where(armed > .5, along, -1)
    hand = step(along, -.012, .02)
    palm = hand * step(-back + .10 * noise(P, .008, 30, 2), .12, .42)
    inner = (1 - hand) * step(-back, -.1, .7)                    # inside of the forearm: paler, thinner
    elbow = np.zeros(len(P), np.float32)
    shoulder = np.zeros(len(P), np.float32)
    for side in ('Left', 'Right'):
        e = rig.H[side + 'LowerArm']
        ax = unit(rig.H[side + 'Hand'] - rig.H[side + 'UpperArm'])
        d = np.linalg.norm(P - e, axis=1)
        elbow = np.maximum(elbow, (1 - step(d, .025, .065)) * step(N @ np.array([0, 1., 0]), .2, .8))
        shoulder = np.maximum(shoulder, 1 - step(np.linalg.norm(P - rig.H[side + 'UpperArm'], axis=1), .05, .16))

    # ---- relief, in millimetres
    skin = P + np.stack([noise(P, .004, 5 + k) for k in range(3)], 1) * .00035
    e1, id1, _ = cells(P, .00125, 1, skin)                       # the fine diamond pattern
    e2, _, d2 = cells(P, .0032, 2, skin)                         # broader lines crossing it
    coarse = np.clip(1 + .5 * knuckle + .6 * elbow - .25 * inner, 0, 2)
    fine = .5 + .5 * noise(P, .03, 9, 2) * .5
    relief = -.030 * np.exp(-(e1 / .13) ** 2) - .022 * np.exp(-(e2 / .07) ** 2)
    relief += .012 * (np.random.default_rng(3).random(id1.max() + 1).astype(np.float32)[id1] - .5)
    relief *= 1.6 * coarse * (.75 + .5 * fine) * (1 - palm) * (.7 + .3 * hand)
    pore_e, _, pd = cells(P, .0042, 4)                           # hair follicles: sparse small pits
    pit = np.exp(-(pd / .055) ** 2) * (1 - palm) * (1 - .5 * inner)
    relief -= .065 * pit
    relief -= .30 * wrinkle * (1 - .45 * palm)
    relief += .05 * noise(P, .010, 21, 2) * (1 - palm)           # soft unevenness
    # palm skin: fine ridges that flow across it and ring the fingertips, plus a web of faint extra lines
    flow = .5 * noise(P, .055, 170) * .03 + P @ np.array([.55, .6, .58], np.float32)
    ridge = .6 * np.cos(2 * np.pi * flow / .00052) * (1 - pad) + 1.2 * np.cos(2 * np.pi * loop / .00052) * pad
    relief += .012 * ridge * palm
    # fine palm lines: each family is where a stretched random field crosses zero, so they curve, fade and cross like creases
    def lines(size, stretch, along_, seed, width):
        q = P - (P @ along_)[:, None] * along_ * (1 - 1 / stretch)
        f = noise(q.astype(np.float32), size, seed, 2)
        return np.exp(-(f / width) ** 2) * step(noise(P, size * 2.2, seed + 5), -.1, .9)
    web = np.zeros(len(P), np.float32)
    for side, sg in (('Left', 1), ('Right', -1)):
        m = P[:, 0] * sg > 0
        f_ = unit(rig.H[side + 'MiddleProximal'] - rig.H[side + 'Hand']).astype(np.float32)
        a_ = unit(rig.H[side + 'IndexProximal'] - rig.H[side + 'LittleProximal']).astype(np.float32)
        w = .9 * lines(.0075, 4., f_, 190, .050) + .7 * lines(.0070, 3.5, unit(a_ + .5 * f_), 200, .050) + .5 * lines(.0036, 2.5, unit(a_ - .6 * f_), 210, .075)
        web[m] = np.minimum(w, 1.2)[m]
    web *= palm * (1 - .75 * tip)
    relief -= .34 * valley * (1 - .6 * palm)
    relief -= .09 * web
    relief += .07 * noise(P, .0075, 187, 2) * palm               # soft padding between the lines
    # veins: long net under the skin of the back of the hand and the forearm
    Q = P.copy()
    for side, sg in (('Left', 1), ('Right', -1)):
        ax = unit(rig.H[side + 'Hand'] - rig.H[side + 'LowerArm']).astype(np.float32)
        m = P[:, 0] * sg > 0
        Q[m] -= ((P[m] @ ax) * .66)[:, None] * ax
    Q += np.stack([noise(P, .028, 40 + k, 2) for k in range(3)], 1) * .0045
    ev, _, _ = cells(P, .021, 6, Q)
    where = step(noise(P, .05, 50, 2), -.5, .6) * np.maximum(hand * step(back, .25, .8) * (1 - tip) * (1 - knuckle), .75 * inner * step(along, -.22, -.05))
    vein = np.exp(-(ev / .085) ** 2) * where
    soft = np.exp(-(ev / .16) ** 2) * where
    relief += (.30 if body == 'male' else .10) * soft

    # ---- pigments
    brown = TONES[tone] * (1 + .16 * back * (1 - palm) - .16 * inner + .07 * noise(P, .05, 60, 3) + .05 * noise(P, .004, 63, 2))
    brown *= 1 - (.35 + .35 * min(TONES[tone], 1)) * palm
    brown += TONES[tone] * (.10 * knuckle + .12 * elbow)
    rng = np.random.default_rng(12)
    fk = rng.choice(len(P), int(on.sum() * (MM[tile] * 4096 / S) ** 2 / 19), False)                         # freckles and a few moles, denser where the sun lands
    keep = rng.random(len(fk)) < np.clip(.15 + .55 * shoulder[fk] + .35 * step(back[fk], .1, .8) - 3 * palm[fk] - .5 * inner[fk], 0, 1) * step(noise(P[fk], .06, 66), -1, 1)
    fk = fk[keep]
    size, dark = rng.lognormal(np.log(.00062), .35, len(fk)), rng.uniform(.06, .30, len(fk))
    mole = rng.random(len(fk)) < .006
    size[mole], dark[mole] = rng.uniform(.0009, .0015, mole.sum()), rng.uniform(.8, 1.3, mole.sum())
    wob = P + np.stack([noise(P, .0016, 70 + k) for k in range(3)], 1) * .00028
    d, i = cKDTree(P[fk]).query(wob, 1, workers=4, distance_upper_bound=.004)
    hit = np.isfinite(d)
    spot = np.zeros(len(P), np.float32)
    spot[hit] = dark[i[hit]] * (1 - step(d[hit] / size[i[hit]], .45, 1.25))
    brown += spot * (.6 + .5 * TONES[tone])
    blood = .50 + .075 * noise(P, .022, 80, 3) + .06 * noise(P, .0045, 84, 2)
    blood += .30 * knuckle + .22 * elbow + .10 * palm + .20 * tip + .06 * hand - .06 * inner
    pale = step(noise(P, .010, 88, 2), .3, 1.6) * palm           # pale mottling of a palm
    blood -= .26 * pale
    blood += .07 * web + .06 * valley * palm + .15 * palm * np.clip(noise(P, .026, 188, 2), -1, 1)
    blood += .08 * np.clip(wrinkle, 0, 1) * palm + .10 * pit
    # light lost per unit of each pigment, red / green / blue
    col = np.array([.80, .64, .495]) * np.exp(-np.outer(brown, [.42, .80, 1.25]) - np.outer(np.maximum(blood, .05), [.06, .58, .46]))
    blue = (vein * .5 + soft * .5) * (.32 if body == 'male' else .20) / (1 + TONES[tone])
    col *= 1 - np.outer(blue, [1., .45, .25])
    col *= (1 - .10 * np.clip(wrinkle, 0, 1) * (1 - palm) - .06 * np.exp(-(e1 / .12) ** 2) * (1 - palm))[:, None]

    col *= 1 - np.outer(np.clip(.27 * np.clip(wrinkle, 0, 1.2) * (.75 + .5 * noise(P, .006, 431, 2)) + .12 * valley + .22 * web, 0, .5) * palm, [.46, .72, .74])   # light does not reach the bottom of a crease
    shine = .59 - .02 * hand + .05 * noise(P, .02, 90, 2) + .05 * noise(P, .0016, 92) + .05 * np.exp(-(e1 / .16) ** 2) * (1 - palm) + .06 * pit + .03 * palm - .02 * tip + .07 * elbow + .05 * np.clip(wrinkle, 0, 1)

    nail = isnail[tri[on]]
    print('[paint] nail share', round(float(nail.mean()), 4))
    if nail.any():                                               # smooth plate, pale half-moon at the root, whiter free edge
        near = np.full(nail.sum(), 9., np.float32); pos = np.zeros(nail.sum(), np.float32); Pn = P[nail]
        for side in ('Left', 'Right'):
            for finger in ('Thumb', 'Index', 'Middle', 'Ring', 'Little'):
                b = [x for x in rig.bones if x.startswith(side + finger) and x not in rig.drive][-1]
                ax, d = unit(rig.axis(b)), np.linalg.norm(Pn - rig.H[b] - unit(rig.axis(b)) * .014, axis=1)
                m = d < near
                q = (Pn[m] - rig.H[b]) @ ax
                lo, hi = np.percentile(q[d[m] < .016], [1, 99]) if (d[m] < .016).any() else (0, 1)
                near[m], pos[m] = d[m], (q - lo) / (hi - lo)
        root, edge = 1 - step(pos, .06, .25), step(pos, .91, .97)
        base = col[~nail & (tip > .5)].mean(0)
        c = base * np.array([1.04, .98, 1.0]) * (1 + .03 * noise(Pn, .004, 160))[:, None]
        c = c + (np.array([.80, .66, .58]) - c) * (.20 * root + .42 * edge)[:, None]
        col[nail], relief[nail], shine[nail] = c, .004 * noise(Pn, .0015, 161), .24
        # the fold of skin round the plate: a narrow dark groove where they meet, then a soft raised rim
        ends = np.where(~nail & (tip > .3))[0]
        out = cKDTree(Pn[::5]).query(P[ends], 1, workers=4, distance_upper_bound=.006)[0]
        out = np.minimum(out, .006)
        groove = np.exp(-(out / .00045) ** 2)
        relief[ends] += .10 * np.exp(-((out - .0013) / .0007) ** 2) - .10 * groove
        col[ends] *= 1 - np.outer(groove, [.17, .30, .30])
        into = cKDTree(P[ends][::5]).query(Pn, 1, workers=4, distance_upper_bound=.004)[0]
        side = np.exp(-(np.minimum(into, .004) / .00040) ** 2) * (1 - edge)
        col[nail] *= 1 - np.outer(side, [.28, .42, .42])

    # ---- back onto the sheet, colours run a little past every edge
    near = distance_transform_edt(~on, return_distances=False, return_indices=True)
    def full(x):
        A = np.zeros((S, S) + x.shape[1:], np.float32)
        A[on] = x
        return A[near[0], near[1]]
    h = full(relief)
    # normal from the relief, with each pixel's true size on the body
    X = np.zeros((S, S, 3), np.float32); X[on] = P
    dx, dy = np.roll(X, -1, 1) - X, np.roll(X, -1, 0) - X
    sx, sy = np.linalg.norm(dx, axis=2), np.linalg.norm(dy, axis=2)
    ok = on & np.roll(on, -1, 1) & np.roll(on, -1, 0) & (sx < .002) & (sy < .002)
    mid = np.median(sx[ok])
    sx, sy = [np.where(ok, np.maximum(s, mid * .25), mid) * 1000 for s in (sx, sy)]
    gx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) / 2 / sx
    gy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) / 2 / sy
    nm = unit(np.stack([-gx, gy, np.ones_like(gx)], 2))          # green up, as Godot and Blender read it
    s = lambda x: np.where(x <= .0031308, x * 12.92, 1.055 * np.maximum(x, 1e-9) ** (1 / 2.4) - .055)
    path = f'{OUT}/{body}_{tile}'
    save = lambda a, n: Image.fromarray((np.clip(a, 0, 1) * 255 + .5).astype(np.uint8)).save(f'{path}_{n}.png', compress_level=1)
    save(s(full(col)), f'colour_{tone}')
    save(nm * .5 + .5, 'normal')
    save(full(shine), 'rough')
    print('[paint] mean', [round(float(x), 2) for x in s(col.mean(0))], 'relief mm', np.percentile(relief, [1, 50, 99]).round(3), 'freckles', len(fk), 'moles', mole.sum())


if __name__ == '__main__':
    paint(sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), sys.argv[4] if len(sys.argv) > 4 else 'light')
