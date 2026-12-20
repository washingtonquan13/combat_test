"""hair.py BODY [BROWS LASHES] -- eyebrows and eyelashes as their own small file, {body}_hair.glb. Nothing is painted on the skin or joined to the body.
Every hair is a real curved strand: a ribbon that hair.gdshader turns towards the camera. Positions are in the body's rest space (hang them on the Head bone).
A strand carries its direction (TANGENT), the skin's outward side (NORMAL), UV = across and along, UV2 = thickness in mm and a random shade.
Strand lists are also kept in {body}_hair.npz, each lash with its place on the lid edge, so lashes can follow the lids once those move."""
import json, struct, sys
import numpy as np
from scipy.interpolate import LinearNDInterpolator, PchipInterpolator
OUT = '../../../reports/body_lab/skin'
body = sys.argv[1]
male = body == 'male'
rng = np.random.default_rng(11 if male else 23)
unit = lambda a: a / np.maximum(np.linalg.norm(a, axis=-1, keepdims=True), 1e-12)
step = lambda x, a, b: (lambda t: t * t * (3 - 2 * t))(np.clip((x - a) / (b - a), 0, 1))
mm = .001

z = np.load(f'{OUT}/{body}_mesh.npz'); lid = np.load(f'{OUT}/{body}_lids.npz')
V = z['V'] + lid['fill']
heads = np.unique(z['Q'][np.floor(z['UV'].mean(1)[:, 0]) == 0])

# Brow shape, mm. Places: out from the middle of the face, and up from the middle of the eye opening; half is half the brow's height.
BROW = dict(
    male=dict(x=[12, 24, 36, 47, 56, 64], up=[18.0, 21.0, 22.8, 22.6, 20.0, 16.0], half=[5.6, 6.2, 5.6, 4.5, 3.3, 1.7], count=1050, length=10.5, thick=.115),
    female=dict(x=[12.5, 23, 34, 45, 53, 60], up=[17.4, 20.2, 22.6, 23.2, 21.2, 17.8], half=[4.2, 4.6, 4.1, 3.3, 2.5, 1.3], count=820, length=9.0, thick=.095))[body]
LASH = dict(male=dict(top=190, low=80, top_len=7.6, low_len=4.2, curl=50, thick=.125),
            female=dict(top=210, low=90, top_len=9.4, low_len=4.8, curl=66, thick=.135))[body]
S = 9                                                            # points along a strand


def brow(sg):
    """One eyebrow and the soft shade under it. Worked out flat, seen from the front, then laid on the skin.
    All hairs follow one flow: up and out by the nose, then the lower half sweeps up and the upper half down into a ridge that runs to the tail."""
    rim = lid[('left' if sg > 0 else 'right') + '_rim'][:112]; eye_up = (rim[:, 2].min() + rim[:, 2].max()) / 2
    P = V[heads]; P = P[(P[:, 0] * sg > -.012) & (P[:, 0] * sg < .085) & (abs(P[:, 2] - eye_up - .022) < .028) & (P[:, 1] < P[:, 1].min() + .11)]
    depth = LinearNDInterpolator(P[:, [0, 2]], P[:, 1])
    X, U, W = (np.array(BROW[k], float) for k in ('x', 'up', 'half')); knots = np.linspace(0, 1, len(X))
    fx, fu, fw = (PchipInterpolator(knots, a) for a in (X, U, W)); fine = np.linspace(-.1, 1.1, 400); xs = fx(np.clip(fine, 0, 1)) + (fine - np.clip(fine, 0, 1)) * 45
    place = lambda q: np.interp(q[..., 0], xs, fine)                              # 0 at the nose end, 1 at the tail
    across = lambda q, s: (q[..., 1] - fu(np.clip(s, 0, 1))) / fw(np.clip(s, 0, 1))   # -1 lower edge, 1 upper edge
    waves = [(rng.uniform(.25, .9, 2) * rng.choice([-1, 1], 2), rng.uniform(0, 6.28)) for _ in range(6)]
    ripple = lambda q: sum(np.sin(q[..., 0] * k[0] + q[..., 1] * k[1] + f) for k, f in waves) / 2.4

    def flow(q):
        s = place(q); v = np.clip(across(q, s), -1.3, 1.3); c = np.clip(s, 0, 1)
        slope = np.degrees(np.arctan2(fu.derivative()(c), fx.derivative()(c)))
        return slope + 66 * (1 - step(s, -.02, .42)) + 30 * (.25 - v) * step(s, .06, .36) * (1 - .35 * step(s, .6, 1)) + 6 * ripple(q)

    def full(q):                                                                  # how full the brow is here
        s = place(q); v = across(q, s)
        return step(v, -1.12, -.62) * (1 - step(v, .45, 1.15)) * step(s, -.05, .2) * (1 - .6 * step(s, .45, .9)) * (1 - step(s, .86, 1.04))

    roots = np.zeros((0, 2)); lo, hi = np.array([X[0] - 4, U.min() - 8]), np.array([X[-1] + 2, U.max() + 8]); gap, n = .42, BROW['count']
    while len(roots) < n:                                                         # evenly scattered roots, closer together where it is full
        q = rng.uniform(lo, hi, (4000, 2)); q = q[rng.random(len(q)) < full(q)]
        for r in q:
            if len(roots) >= n: break
            if not len(roots) or ((roots - r) ** 2).sum(1).min() > gap ** 2: roots = np.vstack([roots, r])
        gap *= .93
    s = place(roots); f = full(roots); short = rng.random(n) < .22 + .4 * (1 - f)
    size = BROW['length'] * (.72 + .28 * step(s, 0, .3)) * (1 - .45 * step(s, .55, 1)) * rng.uniform(.75, 1.1, n) * np.where(short, .55, 1)
    lean = rng.normal(0, 5, n) + np.where(rng.random(n) < .05, rng.normal(0, 16, n), 0); curl = rng.normal(0, 7, n)
    at, strands, t = roots, [], np.linspace(0, 1, S)
    for k in range(S):
        strands.append(at); a = np.radians(flow(at) + lean + curl * t[k])
        at = at + np.stack([np.cos(a), np.sin(a)], 1) * (size / (S - 1))[:, None]

    def lay(q, rise):
        q = q * mm; q = np.stack([q[..., 0] * sg, q[..., 1] + eye_up], -1); y = lambda p: depth(p[..., 0], p[..., 1]); h = 1.5 * mm
        dx = (y(q + [h, 0]) - y(q - [h, 0])) / (2 * h); dz = (y(q + [0, h]) - y(q - [0, h])) / (2 * h)
        out = unit(np.stack([dx, -np.ones_like(dx), dz], -1))
        return np.stack([q[..., 0], y(q), q[..., 1]], -1) + out * rise[..., None] * mm, out
    p, out = lay(np.stack(strands, 1), -.12 + rng.uniform(.35, 1.0, n)[:, None] * np.sin(np.pi * t ** .7 * .8))
    good = np.isfinite(p).all((1, 2)) & np.isfinite(out).all((1, 2))
    if not good.all(): print('lost', (~good).sum(), 'brow hairs, x', np.round(roots[~good].min(0), 1), np.round(roots[~good].max(0), 1))
    thick = BROW['thick'] * np.where(short, .65, 1) * rng.uniform(.75, 1.15, n) * (.75 + .25 * step(s, 0, .25))
    # the shade: a thin see-through sheet, as strong as the hair above it is full
    i, j = np.meshgrid(np.linspace(-.1, 1.06, 90), np.linspace(-1.35, 1.35, 22), indexing='ij'); c = np.clip(i, 0, 1)
    grid = np.stack([np.interp(i, fine, xs), fu(c) + j * fw(c)], -1); sp, so = lay(grid, np.full(i.shape, .05))
    v = across(grid, i); a = step(v, -1.25, -.45) * (1 - step(v, .2, 1.3)) * step(i, -.08, .3) * (1 - step(i, .9, 1.05)) * (.9 + .1 * ripple(grid * 1.5))
    k = np.arange(90 * 22).reshape(90, 22); F = np.stack([k[:-1, :-1], k[1:, :-1], k[1:, 1:], k[:-1, 1:]], -1).reshape(-1, 4)
    shade = sp.reshape(-1, 3), so.reshape(-1, 3), np.nan_to_num(np.clip(a, 0, 1)).reshape(-1, 1), F[:, [0, 1, 2, 0, 2, 3]].reshape(-1, 3)
    return p[good], out[good], thick[good], np.full((good.sum(), 2), -1.), shade


def lashes(sg, upper):
    side = 'left' if sg > 0 else 'right'
    rim = lid[side + '_rim'].reshape(9, 112, 3); edge = rim[0]; n = LASH['top' if upper else 'low']
    X = edge[:, 0] * sg; i0, i1 = X.argmin(), X.argmax(); lo, hi = X[i0], X[i1]; mid = edge.mean(0)
    line = np.interp(X, [lo, hi], [edge[i0, 2], edge[i1, 2]]); half = np.where((edge[:, 2] > line) == upper)[0]
    half = half[np.argsort(X[half])]; path = edge[half]; d = np.r_[0, np.cumsum(np.linalg.norm(np.diff(path, axis=0), axis=1))]; d /= d[-1]
    s = np.sort(.14 + .84 * (np.arange(n) + rng.uniform(-.45, .45, n) + .5) / n)  # 0 by the nose, 1 at the outer corner
    root = np.stack([np.interp(s, d, path[:, k]) for k in range(3)], 1)
    away = np.stack([np.zeros(n), np.zeros(n), np.full(n, 1. if upper else -1.)], 1)
    root = root + away * (rng.choice([0, .25, .5], n, p=[.45, .35, .2])[:, None] + .1) * mm
    size = LASH['top_len' if upper else 'low_len'] * (.5 + .5 * step(s, .1, .55)) * (1 - .18 * step(s, .9, 1)) * rng.uniform(.78, 1.1, n)
    fan = np.radians(-22 + 66 * s ** 1.3 + rng.normal(0, 5, n)) * sg
    a0, a1 = ((-14, LASH['curl']) if upper else (-38, -8))
    wob = rng.normal(0, 6, n); t = np.linspace(0, 1, S); pts = [root]; ground = np.stack([np.sin(fan), -np.cos(fan), np.zeros(n)], 1)
    for k in range(S - 1):
        a = np.radians(a0 + (a1 - a0) * ((k + .5) / (S - 1)) ** .85 + wob)
        pts.append(pts[-1] + (ground * np.cos(a)[:, None] + np.array([0, 0, 1.]) * np.sin(a)[:, None]) * (size / (S - 1) * mm)[:, None])
    p = np.stack(pts, 1)
    i = 0                                                         # neighbours lean together in small bunches
    while i < n:
        k = rng.integers(1, 6); g = p[i:i + k]; g += (g.mean(0) - g) * (rng.uniform(.25, .75) * t ** 1.6)[None, :, None]; i += k
    out = np.repeat(unit(np.stack([np.sin(fan) * .5, -np.ones(n), np.full(n, .5 if upper else -.3)], 1))[:, None], S, 1)
    thick = LASH['thick'] * (1 if upper else .7) * rng.uniform(.8, 1.15, n)
    return p, out, thick, np.stack([np.interp(s, d, half), np.full(n, float(sg))], 1)


def ribbons(parts):
    p, out, thick, _ = (np.concatenate([q[k] for q in parts]) for k in range(4)); n = len(p)
    along = unit(np.gradient(p, axis=1)); out = unit(out - along * (out * along).sum(-1, keepdims=True))
    t = np.linspace(0, 1, S); wide = thick[:, None] * (1 - .8 * t ** 1.6) * np.minimum(1, .6 + 3 * t)
    shade = np.repeat(rng.random(n)[:, None], S, 1); two = lambda a: np.repeat(a[:, :, None], 2, 2)
    uv = np.stack(np.broadcast_arrays(np.array([0., 1.])[None, None], t[None, :, None] * np.ones((n, 1, 1))), -1)
    uv2 = np.stack([two(wide), two(shade)], -1)
    b = (np.arange(n)[:, None] * S + np.arange(S - 1)[None]).ravel() * 2
    F = np.stack([b, b + 1, b + 2, b + 1, b + 3, b + 2], 1)
    g = lambda a: np.stack([a[..., 0], a[..., 2], -a[..., 1]], -1)
    tan = np.concatenate([g(along), np.ones((n, S, 1))], -1)
    flat = lambda a: np.repeat(a[:, :, None], 2, 2).reshape(-1, a.shape[-1]).astype('<f4')
    return dict(POSITION=flat(g(p)), NORMAL=flat(g(out)), TANGENT=flat(tan), TEXCOORD_0=uv.reshape(-1, 2).astype('<f4'),
                TEXCOORD_1=uv2.reshape(-1, 2).astype('<f4')), F.astype('<u4')


def shades(parts):
    sh = [q[4] for q in parts]; g = lambda a: np.stack([a[:, 0], a[:, 2], -a[:, 1]], 1).astype('<f4'); n = len(sh[0][0])
    al = np.concatenate([q[2] for q in sh]); F = np.concatenate([q[3] + i * n for i, q in enumerate(sh)])
    return dict(POSITION=g(np.concatenate([q[0] for q in sh])), NORMAL=g(np.concatenate([q[1] for q in sh])), TEXCOORD_0=np.hstack([al, al]).astype('<f4')), F.astype('<u4')


def save(objects):
    blob, views, acc, meshes = b'', [], [], []

    def add(a, kind, comp, target):
        nonlocal blob
        views.append(dict(buffer=0, byteOffset=len(blob), byteLength=a.nbytes, target=target)); blob += a.tobytes()
        e = dict(bufferView=len(views) - 1, componentType=comp, count=len(a), type=kind)
        if kind == 'VEC3': e |= dict(min=a.min(0).tolist(), max=a.max(0).tolist())
        acc.append(e); return len(acc) - 1
    for name, (att, F) in objects.items():
        ids = {k: add(a, f'VEC{a.shape[1]}', 5126, 34962) for k, a in att.items()}
        meshes.append(dict(name=name, primitives=[dict(attributes=ids, indices=add(F.reshape(-1, 1), 'SCALAR', 5125, 34963), material=0)]))
    doc = dict(asset=dict(version='2.0'), scene=0, scenes=[dict(nodes=list(range(len(meshes))))], nodes=[dict(name=m['name'], mesh=i) for i, m in enumerate(meshes)],
               meshes=meshes, materials=[dict(name='hair')], accessors=acc, bufferViews=views, buffers=[dict(byteLength=len(blob))])
    j = json.dumps(doc).encode(); j += b' ' * (-len(j) % 4)
    with open(f'{OUT}/{body}_hair.glb', 'wb') as f:
        f.write(struct.pack('<III', 0x46546C67, 2, 28 + len(j) + len(blob)) + struct.pack('<II', len(j), 0x4E4F534A) + j + struct.pack('<II', len(blob), 0x004E4942) + blob)


B = [brow(1), brow(-1)]; L = [lashes(sg, up) for sg in (1, -1) for up in (True, False)]
save(dict(BrowShade=shades(B), Brows=ribbons(B), Lashes=ribbons(L)))
keep = lambda q, k: np.concatenate([r[k] for r in q])
np.savez_compressed(f'{OUT}/{body}_hair.npz', brows=keep(B, 0), brow_thick=keep(B, 2), lashes=keep(L, 0), lash_thick=keep(L, 2), lash_place=keep(L, 3))
print(body, 'brow hairs', [len(b[0]) for b in B], 'lashes', [len(l[0]) for l in L])
