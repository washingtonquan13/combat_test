"""paint_parts.py [female] [S] -- procedural sheets for the harpy, painted from the 3D surface like skin/paint.py.
  harpy_10_*        legs: dark grey-black scutes on the shank, tan net of small scales on the feet, black glossy claws
  harpy_11_feather  the feather sheet (RGBA, alpha cut-out): flight feathers, coverts and shaggy body feathers (cards.KINDS)
  harpy_12_*        hand talons: black, glossy, a little lighter at the root
  female_2_*_harpy  the arm sheet: brown under the forearm feathers, tan scales on the hands
  female_3_*_harpy  the leg sheet: brown under the thigh feathers
Each surface sheet gets colour, rough and normal (from relief, as paint.py makes it).  Output: reports/body_lab/parts/sheets."""
import _quiet
import os, sys
import numpy as np
from PIL import Image
from scipy.ndimage import distance_transform_edt, gaussian_filter
from _quiet import REPORTS, PARTS, LAB
sys.path.insert(0, os.path.join(LAB, 'skin'))
from paint import noise, cells, step, unit, sheet
os.environ.pop('RIG_PLAIN', None)            # paint.py paints on the plain rig; the parts need the full one (same vertices)
import build, assemble
OUT = f'{PARTS}/sheets'
PARTSET = ['harpy_legs', 'harpy_hands', 'harpy_arms', 'harpy_thighs', 'harpy_wings']
lin = lambda c: (np.asarray(c, np.float32) / 255) ** 2.2
srgb = lambda x: np.where(x <= .0031308, x * 12.92, 1.055 * np.maximum(x, 1e-9) ** (1 / 2.4) - .055)
BROWN, DARKBROWN, TAN, SCUTE, CLAW = lin((112, 72, 42)), lin((58, 36, 22)), lin((168, 112, 62)), lin((92, 80, 68)), lin((16, 14, 14))


class Fake:
    def __init__(s, V, Q): s.V, s.Q = V, Q


def texels(V, Q, uv, tile, S):
    tri, ba, C, _ = sheet(Fake(V, Q), uv, tile, S)
    on = tri >= 0
    c, (u, v) = C[tri[on]], ba[on].T
    at = lambda A: (A[c[:, 0]].T * (1 - u - v) + A[c[:, 1]].T * u + A[c[:, 2]].T * v).T.astype(np.float32)
    at.C, at.ba = c, ba[on]                                                # corners and weights, to sample a subset
    return tri, on, at


def save_sheet(name, on, P, col, rough, relief, S):
    """Lean on memory: every full-size buffer is float32 and freed as soon as it is used."""
    near = distance_transform_edt(~on, return_distances=False, return_indices=True).astype(np.int16)
    sv = lambda a, n: Image.fromarray((np.clip(a, 0, 1) * 255 + .5).astype(np.uint8)).save(f'{OUT}/{name}_{n}.png', compress_level=1)

    def full(x):
        A = np.zeros((S, S) + x.shape[1:], np.float32); A[on] = x
        return A[near[0], near[1]]
    c = full(col); sv(srgb(c), 'colour'); del c
    sv(full(rough), 'rough')
    h = full(relief)
    X = np.zeros((S, S, 3), np.float32); X[on] = P
    dx = np.roll(X, -1, 1); dx -= X; sx = np.linalg.norm(dx, axis=2); del dx
    dy = np.roll(X, -1, 0); dy -= X; sy = np.linalg.norm(dy, axis=2); del dy, X
    ok = on & np.roll(on, -1, 1) & np.roll(on, -1, 0) & (sx < .004) & (sy < .004)
    mid = np.median(sx[ok])
    sx, sy = [np.where(ok, np.maximum(s_, mid * .25), mid).astype(np.float32) * 1000 for s_ in (sx, sy)]
    del ok
    gx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) / 2 / sx; del sx
    gy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) / 2 / sy; del sy, h
    nm = np.stack([-gx, gy, np.ones_like(gx)], 2); del gx, gy
    nm /= np.linalg.norm(nm, axis=2, keepdims=True)
    sv(nm * .5 + .5, 'normal')
    print(f'[paint_parts] {name}: {on.sum() / 1e6:.1f}M texels')


def scales(P, gap, seed, squash=None, depth=.25):
    """Raised scales: per texel the relief (mm) and a darkening in the grooves, plus a per-scale tint."""
    edge, cid, _ = cells(P, gap, seed, squash)
    groove = 1 - step(edge, 0, .12)
    tint = (np.random.default_rng(seed).random(cid.max() + 1).astype(np.float32) - .5)[cid]
    dome = np.sqrt(np.clip(edge, 0, .5) / .5)
    return depth * dome - .05 * groove, groove, tint


def legs(r, S):
    m = r.part_quads
    uv = np.zeros((len(r.Q), 4, 2)); uv[m] = r.part_uv
    keep = np.where(m)[0]
    tri, on, at = texels(r.V, r.Q[keep], uv[keep], 10, S)
    P = at(r.V)
    claw = np.repeat(r.part_claw, 2)[tri[on]]
    z = P[:, 2]
    shank = step(z + .035 * noise(P, .015, 4), .07, .17)                    # shank above the toes, foot below
    knee = step(z + .03 * noise(P, .025, 9), .45, .50)                    # under the thigh feathers: brown skin, ragged edge
    r1, g1, t1 = scales(P, .012, 1, P * (1, 1, 2.4), .5)               # big transverse scutes
    r2, g2, t2 = scales(P, .0035, 2, None, .18)                          # small net scales on the feet
    col = (SCUTE * (1 + .5 * t1[:, None]) * (1 - .7 * g1[:, None])) * shank[:, None] + \
          (TAN * .8 * (1 + .35 * t2[:, None]) * (1 - .5 * g2[:, None])) * (1 - shank[:, None])
    col = col * (1 + .12 * noise(P, .03, 5)[:, None])
    col = col * (1 - knee[:, None]) + BROWN * .8 * knee[:, None]
    relief = r1 * shank + r2 * (1 - shank)
    relief = relief * (1 - knee)                                          # scutes fade out under the feathers
    rough = .55 - .15 * shank + .1 * g1 * shank
    # claws: black, glossy, a little grey toward the root
    tipwards = noise(P, .004, 7) * .1
    col[claw] = CLAW * (1.6 + tipwards[claw, None])
    rough[claw], relief[claw] = .22, 0
    save_sheet('harpy_10', on, P, col, rough, relief, S)


def talons(r, S=1024):
    m = r.part_quads
    uv = np.zeros((len(r.Q), 4, 2)); uv[m] = r.part_uv
    keep = np.where(m)[0]
    T = np.floor(uv[keep].mean(1)[:, 0]).astype(int)
    keep = keep[T == 12]
    tri, on, at = texels(r.V, r.Q[keep], uv[keep], 12, S)
    P = at(r.V)
    # grey horn at the root, black at the tip: the root is where the claw meets the finger
    import harpy_hands as hh
    base = build.get('female')
    _, H, T = hh.shaped(base)
    roots = np.array([T[f'{S_}{f}Distal'] for _, S_ in hh.SIDES for f in hh.FINGERS])
    d = np.min(np.linalg.norm(P[:, None] - roots[None], axis=2), 1)
    root = 1 - step(d, .002, .012)
    col = np.repeat(CLAW[None], len(P), 0) * (1.3 + .4 * noise(P, .003, 9)[:, None])
    col = col * (1 - root[:, None]) + lin((88, 78, 66)) * (1 + .25 * noise(P, .002, 10)[:, None]) * root[:, None]
    save_sheet('harpy_12', on, P, col, .2 + .35 * root, np.zeros(len(P), np.float32), S)


def wing_limb(r, S=2048):
    """Tile 13, the wing limbs: the back's own skin where they leave the shoulder blades, then small brown feathers."""
    from harpy_wings import CHAIN
    m = r.part_quads
    uv = np.zeros((len(r.Q), 4, 2)); uv[m] = r.part_uv
    keep = np.where(m)[0]
    keep = keep[np.floor(uv[keep].mean(1)[:, 0]).astype(int) == 13]
    tri, on, at = texels(r.V, r.Q[keep], uv[keep], 13, S)
    P = at(r.V)
    sk = np.asarray(Image.open(f'{REPORTS}/skin/female_1_colour_light.png').convert('RGB'))[::8, ::8].reshape(-1, 3)
    sk = sk[sk.sum(1) > 60]
    skin = lin(np.median(sk, 0))
    root = CHAIN[0] * np.stack([np.sign(P[:, 0]), np.ones(len(P)), np.ones(len(P))], 1)
    dist = np.linalg.norm(P - root, axis=1)
    fe = step(dist + .008 * noise(P, .02, 41), .03, .10)
    r1, g1, t1 = scales(P, .007, 42, P * (1, 1, 1.8), .3)
    tone = (1 + .15 * t1[:, None]) * (1 - .35 * g1[:, None]) * (1 + .08 * noise(P, .02, 43)[:, None])
    col = skin * (1 - fe[:, None]) + BROWN * .8 * tone * fe[:, None]
    rough = .5 + .2 * fe
    save_sheet('harpy_13', on, P, col, rough, r1 * fe, S)


def feathers(S=4096):
    """The feather sheet, painted flat: each cell is one feather, root at the bottom of the cell (v=0), tip at the top."""
    from cards import KINDS
    img = np.zeros((S, S, 4), np.float32)
    rng = np.random.default_rng(11)
    for kind, cellist in KINDS.items():
        for x0, y0, cw, ch in cellist:
            W, H = int(cw * S), int(ch * S)
            c0, r0 = int(x0 * S), int((1 - y0 - ch) * S)
            yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
            t = 1 - (yy + .5) / H                                        # 0 root .. 1 tip
            u = (xx + .5) / W * 2 - 1                                    # -1 left edge .. 1 right edge (shaft at 0)
            long_ = W / H                                                 # card width / length in texels
            prim = kind == 'flight' and x0 >= .25                        # flight cells 2-3: primaries, 0-1: secondaries
            if prim:                                                     # narrow leading vane, broad trailing vane,
                notch = 1 - .45 * step(t, .55, .68)                      # both cut in (emarginated) toward a slotted tip
                wl = .95 * np.sqrt(np.clip(t / .06, 0, 1)) * np.clip((1 - t) / .30, 0, 1) ** .5 * (1 - .4 * step(t, .6, .75))
                wr = .55 * np.sqrt(np.clip(t / .06, 0, 1)) * np.clip((1 - t) / .35, 0, 1) ** .6 * notch
            elif kind == 'flight':                                       # broad, nearly even, rounded square tip
                wl = .97 * np.sqrt(np.clip(t / .05, 0, 1)) * np.clip((1 - t) / .10, 0, 1) ** .35
                wr = .80 * np.sqrt(np.clip(t / .05, 0, 1)) * np.clip((1 - t) / .12, 0, 1) ** .4
            else:
                wl = wr = .95 * np.clip(t / .12, 0, 1) ** .6 * np.clip((1 - t) / .3, 0, 1) ** .55
            half = np.where(u < 0, wl, wr)
            a = np.abs(u)
            # barbs: lines slanting toward the tip; ragged edge and a few splits
            seed = rng.integers(1 << 30)
            ph = (t * H / (6 if kind == 'flight' else 4) - a * W / 14)
            nz = np.random.default_rng(seed).normal(size=4096)
            barb = np.floor(ph).astype(int) % 4096
            rag = (.03 + (.15 if kind == 'body' else .02)) * nz[barb] ** 2
            split = (np.abs(nz[(barb * 7) % 4096]) > (2.2 if kind == 'body' else 2.7)) & (a > .45)
            fluff = (t < (.3 if kind == 'body' else .07))            # downy base: soft and broken
            alpha = (a < half * (1 - rag)) & ~split
            alpha &= ~(fluff & (np.random.default_rng(seed + 1).random(alpha.shape) < .45 * (1 - t / (.45 if kind == 'body' else .1))) & (a > .15))
            alpha = gaussian_filter(alpha.astype(np.float32), .6)
            line = .5 + .5 * np.cos(2 * np.pi * ph)
            # colour: warm brown with darker bars, darker tip, pale down at the root, light shaft
            tone = rng.uniform(.75, 1.15) if kind != 'body' else rng.choice((.5, .65, .8, 1.0)) * rng.uniform(.9, 1.1)
            bars = .5 + .5 * np.sin(t * (9 if kind == 'flight' else 4) * np.pi + rng.uniform(0, 6) + .6 * a)
            col = BROWN * tone * (1 - (.28 if kind != 'body' else .2) * bars[..., None]) * (1 - (.07 if kind == 'flight' else .15) * line[..., None])
            col = col * (1 - .35 * step(t, .7, 1)[..., None])            # darker tips
            if kind == 'flight':                                         # flight feathers are the darkest brown
                col = col * .62
            elif kind == 'covert':                                       # coverts: a paler fringe at the tip and sides
                col = col * (1 + .45 * (step(a, .55, .9) * step(t, .35, .7) + step(t, .78, .95) * .6))[..., None]
            # shade toward the root: the part of each feather that lies under the next one is in its shadow
            col = col * (.45 + .55 * step(t, .0, .45 if kind == 'flight' else .6))[..., None]
            if kind == 'flight':                                         # eagle bands: broad dark bars, pale between
                band = step(np.sin(t * (7 if prim else 5) * np.pi + rng.uniform(0, 6)), -.2, .5)
                col = col * (1 - .35 * band[..., None] * step(t, .15, .3)[..., None])
            col = col + (BROWN * .8 - col) * ((1 - step(t, 0, .3 if kind == 'body' else .08))[..., None] * .5)   # pale down
            col = col * (1 - .3 * step(a, .55, 1)[..., None] * (kind == 'flight'))
            shaft = np.exp(-(a / (.035 / max(long_ * 8, .4))) ** 2) * (t < .97)
            col = col + ((lin((205, 185, 150)) if kind != 'flight' else BROWN * 1.25) * (1 - .5 * t[..., None]) - col) * shaft[..., None] * (.4 if kind == 'flight' else .3)
            alpha = np.maximum(alpha, shaft * (t > .02))
            img[r0:r0 + H, c0:c0 + W, :3] = srgb(col)
            img[r0:r0 + H, c0:c0 + W, 3] = alpha
    # colour runs past the cut edge so filtering never darkens it
    on = img[..., 3] > .5
    near = distance_transform_edt(~on, return_distances=False, return_indices=True)
    img[..., :3] = img[near[0], near[1], :3]
    Image.fromarray((np.clip(img, 0, 1) * 255 + .5).astype(np.uint8), 'RGBA').save(f'{OUT}/harpy_11_feather.png', compress_level=1)
    print('[paint_parts] feather sheet')


def base_sheets(S=4096, tiles=(1, 2, 3)):
    from harpy_thighs import waist_edge
    """Harpy versions of the female arm and leg sheets: the human paint, recoloured where concept B is not human."""
    base = build.get('female')
    uv = np.load(f'{REPORTS}/skin/uv.npy').astype(float)
    hand_b = [i for i, b in enumerate(base.bones) if any(k in b for k in ('Hand', 'Thumb', 'Index', 'Middle', 'Ring', 'Little'))]
    fore_b = [i for i, b in enumerate(base.bones) if 'LowerArm' in b]
    thigh_b = [i for i, b in enumerate(base.bones) if 'UpperLeg' in b or 'LowerLeg' in b]
    for tile in tiles:
        tri, on, at = texels(base.V, base.Q, uv, tile, S)
        P = at(base.V)
        src = lambda n: np.asarray(Image.open(f'{REPORTS}/skin/female_{tile}_{n}.png').convert('RGB'))
        col = (src('colour_light')[on].astype(np.float32) / 255) ** 2.2
        rough = src('rough')[on][:, 0].astype(np.float32) / 255
        relief = np.zeros(len(P), np.float32)
        if tile == 2:
            fore = at(base.W[:, fore_b].sum(1))
            # brown from about a tenth of the way down the forearm, as the feathers start
            tt = np.zeros(len(P), np.float32)
            for s, nm_ in ((1, 'Left'), (-1, 'Right')):
                side = P[:, 0] * s > 0
                ax = base.H[f'{nm_}Hand'] - base.H[f'{nm_}LowerArm']
                tt[side] = ((P[side] - base.H[f'{nm_}LowerArm']) @ ax) / (ax @ ax)
            # scales start just past the wrist joint, under the tips of the last row of forearm feathers
            hand = step(at(base.W[:, hand_b].sum(1)), .05, .2) * step(tt + .012 * noise(P, .006, 24), .995, 1.03)
            brown = step(fore + at(base.W[:, hand_b].sum(1)), .4, .7) * step(tt + .03 * noise(P, .01, 3), .04, .12) * (1 - hand)
            r2, g2, t2 = scales(P, .0028, 21, None, .14)
            sc = TAN * (1 + .3 * t2[:, None]) * (1 - .45 * g2[:, None]) * (1 + .1 * noise(P, .02, 22)[:, None])
            col = col * (1 - hand[:, None]) + sc * hand[:, None]
            col = col * (1 - brown[:, None]) + BROWN * .7 * (1 + .1 * noise(P, .01, 23)[:, None]) * brown[:, None]
            relief = r2 * hand
            rough = rough * (1 - hand) + (.5 + .15 * g2) * hand
            # scutes: overlapping transverse plates along the back of each finger and up the back of the hand
            import harpy_hands as hh
            palm = np.load(f'{REPORTS}/skin/female_mesh.npz')['palm']
            plate = np.zeros(len(P), np.float32)
            edge = np.zeros(len(P), np.float32)
            Cc, BA = at.C, at.ba
            def wfin(w, ix):
                c, (u, v) = Cc[ix], BA[ix].T
                return w[c[:, 0]] * (1 - u - v) + w[c[:, 1]] * u + w[c[:, 2]] * v
            for s_, S_ in ((1, 'Left'), (-1, 'Right')):
                ix = np.where((P[:, 0] * s_ > 0) & (hand > 0))[0]       # only this hand's texels
                Ph = P[ix]
                pc = palm * (s_, 1, 1)
                for f in hh.FINGERS:
                    names = hh.chain(S_, f)[(1 if f == 'Thumb' else 0):]
                    wv = base.W[:, [base.bones.index(b) for b in names]].sum(1).astype(np.float32)
                    root = base.H[names[0]]
                    ax = hh.unit(base.T[names[-1]] - root)
                    up = hh.dorsal_of(base, S_, f, pc)
                    sel = wv > .7
                    q = (Ph - root).astype(np.float32)
                    along = q @ ax
                    rad = q - np.outer(along, ax)
                    vq = base.V[sel] - root
                    cen = np.median(vq - np.outer(vq @ ax, ax), 0) if sel.any() else np.zeros(3)
                    back = step(hh.unit(rad - cen) @ up, -.1, .45)
                    wf = wfin(wv, ix)
                    saw = (along / .0052 + .25 * noise(Ph, .006, 61)) % 1
                    m = step(wf, .4, .8) * back
                    plate[ix] = np.maximum(plate[ix], m * (.10 + .30 * saw ** 1.6))
                    edge[ix] = np.maximum(edge[ix], m * step(saw, .86, .98))
                # back of the hand: bigger plates running down to the knuckles
                hv = base.W[:, base.bones.index(f'{S_}Hand')].astype(np.float32)
                hb = wfin(hv, ix)
                ax = hh.unit(base.T[f'{S_}Hand'] - base.H[f'{S_}Hand'])
                up = hh.dorsal_of(base, S_, 'Middle', pc)
                q = (Ph - base.H[f'{S_}Hand']).astype(np.float32)
                along = q @ ax
                sel = hv > .9
                vq = base.V[sel] - base.H[f'{S_}Hand']
                cen = np.median(vq - np.outer(vq @ ax, ax), 0)
                back = step(hh.unit(q - np.outer(along, ax) - cen) @ up, .1, .5)
                saw = (along / .0075 + .3 * noise(Ph, .01, 62)) % 1
                m = step(hb, .6, .95) * back * step(along, .01, .03)
                plate[ix] = np.maximum(plate[ix], m * (.10 + .30 * saw ** 1.6))
                edge[ix] = np.maximum(edge[ix], m * step(saw, .86, .98))
            pl = step(plate, .05, .12)
            # on the plates the pebble pattern gives way to smooth plates with dark overlapping edges
            plain = TAN * .92 * (1 + .25 * t2[:, None]) * (1 + .1 * noise(P, .02, 22)[:, None])
            col = col * (1 - (pl * hand)[:, None]) + plain * (pl * hand)[:, None]
            relief = relief * (1 - pl) + 1.6 * plate * hand
            col = col * (1 - .1 * pl[:, None] * hand[:, None]) * (1 - .7 * edge[:, None] * hand[:, None])
            rough = rough - .12 * pl * hand
            col = col * (1 - .35 * (hand * (1 - step(tt + .02 * noise(P, .008, 26), 1.0, 1.12)))[:, None])   # scales darken into the feathers at the wrist
        elif tile == 1:
            # no bottoms: the hips, seat and crotch under the feather coat are brown down, ragged at the waist
            down = step(waist_edge(P) - .01 - P[:, 2] + .015 * noise(P, .02, 33), 0, .03) * step(.24 - np.abs(P[:, 0]), 0, .03)
            col = col * (1 - down[:, None]) + BROWN * .6 * (1 + .1 * noise(P, .01, 34)[:, None]) * down[:, None]
        else:
            thigh = at(base.W[:, thigh_b].sum(1)) * step(1.075 - P[:, 2] + .02 * noise(P, .02, 31), 0, .03)
            col = col * (1 - thigh[:, None]) + BROWN * .7 * (1 + .1 * noise(P, .01, 32)[:, None]) * thigh[:, None]
        # keep the human normal map, add the scale relief on top
        save_sheet(f'female_{tile}_harpy', on, P, col, rough, relief, S)
        if tile == 2:
            n0 = src('normal').astype(np.float32) / 127.5 - 1
            n0[..., :2] += np.asarray(Image.open(f'{OUT}/female_2_harpy_normal.png'))[..., :2].astype(np.float32) / 127.5 - 1
            n0 /= np.linalg.norm(n0, axis=2, keepdims=True) + 1e-6
            Image.fromarray((np.clip(n0 * .5 + .5, 0, 1) * 255 + .5).astype(np.uint8)).save(f'{OUT}/female_2_harpy_normal.png', compress_level=1)
        else:
            Image.fromarray(src('normal')).save(f'{OUT}/female_{tile}_harpy_normal.png', compress_level=1)
        del tri, on, P, col, rough, relief


if __name__ == '__main__':
    os.makedirs(OUT, exist_ok=True)
    what = sys.argv[1:] or ['legs', 'talons', 'wing', 'feathers', 'base']
    if {'legs', 'talons', 'wing'} & set(what):
        r = assemble.get('female', PARTSET)
    if 'legs' in what: legs(r, 4096)
    if 'talons' in what: talons(r)
    if 'wing' in what: wing_limb(r)
    if 'feathers' in what: feathers()
    if "base" in what: base_sheets()
    for w in what:
        if w.startswith("base:"): base_sheets(tiles=tuple(int(t) for t in w[5:].split(",")))
