"""makeup_mask.py HEAD_DIR OUT.png [--wing=.006] [--lips=trace.json] [--view=LOOK.jpg] -- where lipstick, eyeshadow, liner and blush go on one head.
Red = lipstick, green = eyeshadow, blue = liner, alpha = blush. The eyes and cheeks are found from the head itself (lid edges, brow
hairs, mouth corners), so any head on this base mesh works. The lip border is paint, not mesh: it starts from the traced outline
below and is pulled onto the strongest colour edge of this head's own skin picture; --lips gives another outline (points across 0..1)."""
import json, os, sys
import numpy as np
from PIL import Image
from scipy import ndimage as nd
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import dijkstra
from scipy.spatial import cKDTree
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import surface

S = 2048
# her lip border, traced on the face sheet (reports/body_lab/head5_fit/scripts/eyes_final/lips.py), in sheet units
BOX, STEP = np.array([735, 1126]) / 2048, 570 / 900 / 2048
UPPER = [(95, 262), (150, 222), (200, 180), (250, 135), (310, 108), (370, 135), (440, 145), (500, 122), (560, 138), (640, 165), (700, 205), (760, 235), (815, 262)]
LOWER = [(740, 300), (690, 335), (620, 375), (540, 395), (440, 402), (340, 392), (270, 365), (210, 325), (150, 290)]
smooth = lambda x, a, b: np.clip((x - a) / (b - a), 0, 1) ** 2 * (3 - 2 * np.clip((x - a) / (b - a), 0, 1))
unit = lambda v: v / np.linalg.norm(v)


def resample(line, n, closed=False):
    line = np.asarray(line, float)
    if closed:
        line = np.concatenate([line, line[:1]])
    s = np.r_[0, np.cumsum(np.linalg.norm(np.diff(line, axis=0), axis=1))]
    t = np.linspace(0, s[-1], n, endpoint=not closed)
    return np.stack([np.interp(t, s, line[:, k]) for k in range(line.shape[1])], 1)


def lips(folder, own):
    line = np.array(json.load(open(own)), float) if own else BOX + np.array(UPPER + LOWER) * STEP
    L = resample(line, 240, True) * S
    L = nd.gaussian_filter1d(L, 3, axis=0, mode='wrap')
    out = np.roll(L, -1, 0) - np.roll(L, 1, 0)
    out = np.stack([out[:, 1], -out[:, 0]], 1); out /= np.linalg.norm(out, axis=1, keepdims=True)
    skin = np.asarray(Image.open(folder + '/skin0.png').convert('RGB').resize((S, S))).astype('f4')
    red = nd.gaussian_filter(skin[..., 0] / (skin[..., 1] + 1), 3)       # lips are redder than skin whatever the light
    r = np.arange(-14, 15)
    at = L[:, None] + out[:, None] * r[None, :, None]
    v = nd.map_coordinates(red, [at[..., 1], at[..., 0]], order=1)
    edge = -np.gradient(v, axis=1) - .0009 * np.abs(r) / 14               # falls outward; prefer staying near the trace
    pull = np.where(edge.max(1) > .0012, r[edge.argmax(1)], 0).astype(float)
    pull = nd.gaussian_filter1d(nd.median_filter(pull, 21, mode='wrap'), 8, mode='wrap')
    L += out * (pull + 5)[:, None]                                        # the paint is soft: its visible border lies a little outside the steepest point
    from PIL import ImageDraw
    im = Image.new('L', (S * 2, S * 2)); ImageDraw.Draw(im).polygon([tuple(p * 2 + 1) for p in L], fill=255)
    print('lips moved by px: mean %.1f, most %.1f' % (pull.mean(), np.abs(pull).max()))
    return nd.gaussian_filter(np.asarray(im.resize((S, S), Image.BOX)) / 255., 2.2), L / S


def walk(P, near, sources):
    """Distance along the skin in metres, from `sources` (pixel list) over the pixels of the slice `near`, and which source is closest."""
    Q = P[near]; h, w = Q.shape[:2]; idx = np.arange(h * w).reshape(h, w)
    a, b, d = [], [], []
    for dy, dx in ((0, 1), (1, 0), (1, 1), (1, -1), (1, 2), (2, 1), (1, -2), (2, -1)):   # sixteen ways to step: near enough round
        y0, x0, x1 = 0, max(0, -dx), w - max(0, dx)
        i, j = idx[:h - dy, x0:x1].ravel(), idx[dy:, x0 + dx:x1 + dx].ravel()
        a.append(i); b.append(j); d.append(np.linalg.norm(Q.reshape(-1, 3)[i] - Q.reshape(-1, 3)[j], axis=1) + 1e-9)
    G = coo_matrix((np.concatenate(d), (np.concatenate(a), np.concatenate(b))), shape=(h * w,) * 2).tocsr()
    s = np.clip(np.round(sources - [near[1].start, near[0].start]).astype(int), 0, [w - 1, h - 1]) @ [1, w]
    u, first = np.unique(s, return_index=True)
    dist, _, src = dijkstra(G, directed=False, indices=u, return_predecessors=True, min_only=True)
    back = np.zeros(h * w, int); back[u] = first
    return dist.reshape(h, w), back[np.maximum(src, 0)].reshape(h, w)


def eye(head, P, side, wing):
    """Eyeshadow and liner of one eye. side +1 = the head's left (x > 0)."""
    skin, lids = head['skin_0'], head['lids']
    ring = next(r for r in surface.loops(lids) if lids['P'][r][:, 0].mean() * side > 0)
    R = lids['P'][ring]
    d, i = cKDTree(skin['P']).query(R); assert d.max() < 1e-4, 'the lids do not meet the skin'
    uv = skin['UV'][i]
    across = R[:, 0] * side
    a, b = across.argmin(), across.argmax()                                # inner and outer corner
    turn = np.roll(np.arange(len(ring)), -a); cut = np.where(turn == b)[0][0]
    one, two = turn[:cut + 1], np.r_[turn[cut:], a][::-1]
    up, low = (one, two) if R[one, 1].mean() > R[two, 1].mean() else (two, one)
    Up, Low = resample(np.c_[uv[up], R[up]], 400), resample(np.c_[uv[low], R[low]], 400)
    c = uv.mean(0) * S; wide = np.ptp(uv[:, 0]) * S
    near = (slice(int(c[1] - wide * 1.0), int(c[1] + wide * .7)), slice(int(c[0] - wide * 1.25), int(c[0] + wide * 1.25)))
    dup, iu = walk(P, near, Up[:, :2] * S - .5); dlo, il = walk(P, near, Low[:, :2] * S - .5)
    t, tl = iu / 399, il / 399
    Q = P[near]
    x = (np.arange(near[1].start, near[1].stop) + .5) / S; y = (np.arange(near[0].start, near[0].stop) + .5) / S
    X, Y = np.meshgrid(x, y)
    from PIL import ImageDraw
    im = Image.new('L', (S, S)); ImageDraw.Draw(im).polygon([tuple(p * S) for p in np.r_[Up[:, :2], Low[::-1, :2]]], fill=255)
    inside = np.asarray(im)[near] > 0                                      # the lid's own edge and lining, hidden or wet
    above = (dup < dlo)
    # liner: thickens toward the outer corner, then leaves it as a wing pointing along the lower lid, up to the brow's tail
    width = .0005 + .0011 * smooth(t, .15, .95)
    upper = np.where(above | inside, 1 - smooth(dup, width * .75, width * 1.25), 0) * smooth(t, .0, .06)
    corner = Up[-1, 2:]; along = unit(unit(Low[-12, 2:] - Low[-130, 2:]) + np.array([0, .22, 0]))
    dn, k = cKDTree(P[near].reshape(-1, 3)).query(corner); n = np.cross(along, [0, 0, 1.]); n = unit(n)
    n *= np.sign(n[1]) or 1
    s, h = (Q - corner) @ along, (Q - corner) @ n
    size = .0012 * np.clip(1 - s / max(wing, 1e-6), 0, 1) ** .8
    flick = (1 - smooth(np.abs(h - .0002), size * .7 - .00012, size * .7 + .00016)) * (s > -.0025) * (s < wing) * (np.linalg.norm(Q - corner, axis=-1) < wing + .004) if wing > 0 else 0
    lower = (1 - smooth(dlo, .0002, .0009)) * ~inside * ~above * smooth(tl, .45, .95) * .55
    liner = np.maximum(np.maximum(upper, flick * ~inside), lower)
    # eyeshadow: fullest on the lid, gone two thirds of the way to the brow; a thin smoke under the outer lower lashes
    brow = head['brows']['P']; brow = brow[brow[:, 0] * side > 0]
    db = cKDTree(brow).query(Q.reshape(-1, 3), workers=4)[0].reshape(t.shape)
    f = dup / (dup + db + 1e-6)
    shade = (1 - smooth(f, .22, .78)) * above
    outer = np.maximum(0, (Q - corner) @ np.array([side, 0, 0.]))          # fades out past the corner and by the nose
    inner = np.maximum(0, (Up[0, 2:] - Q) @ np.array([side, 0, 0.]))
    shade = shade * (1 - smooth(outer, .001, .011)) * smooth(t, -.25, .35) * (1 - smooth(inner, .0, .005))
    under = (1 - smooth(dlo, .0008, .0042)) * ~above * smooth(tl, .25, .9) * .5 * (1 - smooth(outer, .001, .009))
    shade = np.where(inside, 1, np.maximum(shade, under))
    full = np.zeros((2, S, S), 'f4')
    full[0][near], full[1][near] = nd.gaussian_filter(shade, 5), nd.gaussian_filter(liner, .7)
    return full, dict(outer=corner, inner=Up[0, 2:], mid=R.mean(0))


def blush(P, N, marks, mouth, side):
    """A soft streak from the apple of the cheek up toward the top of the ear."""
    eye_wide = np.linalg.norm(marks['outer'] - marks['inner'])
    drop = marks['mid'][1] - mouth[1]
    apple = np.array([marks['mid'][0] + side * .25 * eye_wide, marks['mid'][1] - .50 * drop])
    end = np.array([marks['outer'][0] + side * .85 * eye_wide, marks['mid'][1] - .22 * drop])
    p, way = P[..., :2] - apple, end - apple
    t = np.clip((p @ way) / (way @ way), 0, 1)
    d = np.linalg.norm(p - t[..., None] * way, axis=-1) / (.0165 - .0035 * t)
    return np.exp(-.5 * (d / .72) ** 2) * (1 - .35 * t) * smooth(P[..., 2], .0, .025) * smooth(N[..., 2], -.1, .25)


def main():
    opt = dict(a[2:].split('=') for a in sys.argv[1:] if a.startswith('--')); folder, out = [a for a in sys.argv[1:] if not a.startswith('--')]
    head = surface.load(folder + '/head4.glb'); P, N, on = surface.sheet(head['skin_0'], S)
    M = np.zeros((S, S, 4), 'f4')
    M[..., 0], line = lips(folder, opt.get('lips'))
    ends = P[tuple((line[[line[:, 0].argmin(), line[:, 0].argmax()]] * S).astype(int)[:, ::-1].T)]
    for side in (1, -1):
        (shade, liner), marks = eye(head, P, side, float(opt.get('wing', .006)))
        M[..., 1] = np.maximum(M[..., 1], shade); M[..., 2] = np.maximum(M[..., 2], liner)
        M[..., 3] = np.maximum(M[..., 3], blush(P, N, marks, ends.mean(0), side))
    Image.fromarray((np.clip(M, 0, 1) * 255 + .5).astype('u1'), 'RGBA').save(out)
    if 'view' in opt:
        Image.fromarray((np.clip(M[600:1450, 400:1650, [0, 1, 2]] + M[600:1450, 400:1650, 3:] * (.5, .3, 0), 0, 1) * 255).astype('u1')).save(opt['view'])


main()
