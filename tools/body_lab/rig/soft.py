"""soft.py -- the parts of a body that move a little after it does: chest, belly, seat, outer thighs. One setup for every body.
python -I soft.py BODY.npz RIG.npz SHAPE_SETTINGS.json|- MODEL.json FILE.glb ...

Each area is painted once, on the points every Vitruvian body shares, from the library's own shapes: where a slider would move the
skin is where there is something soft. How far an area may move is measured on the body itself, by one rule for everyone: how far it
stands out from the flat of its own edge. So men and women differ in degree only, and so do lean and heavy people.

Every .glb gets twins of the bones an area hangs on, and the area's share of their weights goes to the twins, skin and clothes alike: a
point of cloth takes the share of the skin under it. The game shifts the twins and nothing else, so while they are still every pose bends
exactly as it did without them. MODEL.json gets "soft" for vitruvian_body.gd. Running it again starts from the files as they were."""
import json, os, struct, sys
import numpy as np
from scipy.sparse import coo_matrix, diags
from scipy.spatial import cKDTree
LAB = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', '..', 'reports', 'body_lab'))
# name: the library shape it is painted from, whether left and right are apart, softness (chest = 1), most share of a point,
# metres it stands out with nothing soft on it (bone and muscle alone), and for the full amount
AREAS = {'Breast': ('Chest_Breast_Size', True, 1.0, .85, .012, .050), 'Belly': ('Stomach_Bloating', False, .8, .7, .025, .075),
         'Glute': ('Waist_GluteSize', True, .6, .7, .035, .085), 'Thigh': ('Legs_Thigh_Size', True, .5, .5, .030, .070)}
C = np.array([[1, 0, 0], [0, 0, 1], [0, -1, 0]], float)      # ours (z up, front -y) -> Godot's
s01 = lambda x, a, b: (lambda t: t * t * (3 - 2 * t))(np.clip((x - a) / (b - a), 0, 1))


def normals(V, Q):
    f = np.cross(V[Q[:, 2]] - V[Q[:, 0]], V[Q[:, 3]] - V[Q[:, 1]]); n = np.zeros_like(V)
    for i in range(4): np.add.at(n, Q[:, i], f)
    return n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)


def paint():
    """name -> weight of every shared point, 0 to 1, smooth at its edges. Painted on the plain female body; the points are everyone's."""
    z = np.load(f'{LAB}/humans/female.npz'); V, Q = z['V'].astype(float), z['Q'].astype(int)
    keep = np.load(f'{LAB}/humans/female_layers.npz')['keep']; N = normals(V, Q)
    r = np.load(f'{LAB}/humans/female_rig.npz'); names = [str(b) for b in r['bones']]
    arm = r['W'][:, [i for i, b in enumerate(names) if any(k in b for k in ('Arm', 'Hand', 'Shoulder'))]].sum(1)
    e = np.r_[Q[:, [0, 1]], Q[:, [1, 2]], Q[:, [2, 3]], Q[:, [3, 0]]]; e = np.unique(np.r_[e, e[:, ::-1]], axis=0)
    A = coo_matrix((np.ones(len(e)), (e[:, 0], e[:, 1])), (len(V),) * 2).tocsr(); A = diags(1 / np.maximum(np.asarray(A.sum(1)).ravel(), 1)) @ A
    out = {}
    for name, (shape, pair, _, most, _, _) in AREAS.items():
        m = np.load(f'{LAB}/vitruvian_src/shapes/{shape}.npz'); d = np.zeros((max(len(keep), keep.max() + 1), 3)); d[m['idx']] = m['delta']
        w = np.linalg.norm(d[keep], axis=1)
        if name in ('Breast', 'Belly'): w = w * s01(-N[:, 1], -.35, .25)
        if name == 'Glute': w = w * s01(N[:, 1], -.25, .35)
        if name == 'Thigh': w = w * s01(np.sign(V[:, 0]) * N[:, 0], -.1, .6)
        w = w * (1 - s01(arm, .05, .4)); w = s01(w / np.quantile(w[w > 0], .97), .12, .95)
        for _ in range(25): w = .5 * w + .5 * (A @ w)
        for side, g in ((('Left', 1), ('Right', -1)) if pair else (('', 0),)):
            p = w * (s01(g * V[:, 0], -.004, .03) if g else 1)
            out[side + name] = np.where(p < .02, 0, p / p.max() * most)
    total = sum(out.values()); return {k: p / np.maximum(total, 1) for k, p in out.items()}


def measure(V, W, bones, P, settings):
    """One record for each area of this body."""
    soft = []; hard = 1 - .35 * np.clip(settings.get('muscle', 0) + .5 * settings.get('tone', 0), 0, 1)
    for name, p in P.items():
        base = name.replace('Left', '').replace('Right', ''); side = name[:-len(base)]
        _, _, softness, _, bare, full = AREAS[base]; q = p / p.max()
        core, rim = q > .75, (q > .04) & (q < .22)
        a = np.c_[V[rim], np.ones(rim.sum())]; mid = V[core].mean(0)
        # how far the middle stands out from the plane through its rim, along that plane's normal
        c = V[rim].mean(0); n = np.linalg.svd(V[rim] - c)[2][2]; out = abs((V[core] - c) @ n).mean()
        f = (W * (p ** 2)[:, None]).sum(0); f /= f.sum(); top = np.argsort(-f)[:4]; f4 = f[top] / f[top].sum()
        soft.append({'area': name, 'head': (C @ mid).tolist(), 'follow': {bones[i]: float(x) for i, x in zip(top, f4) if x > .02}, 'stands_out': round(float(out), 4),
                     'amount': round(float(np.clip((out - bare) / (full - bare), .05, 1.5) * softness * hard), 3)})
    return soft


def share(J, O, S, twins, first):
    """Moves each area's share of a point's weights to the twins, in the proportions the point has. Its own four bones keep their places
    and the twins get four more, so nothing is dropped and it bends as before."""
    twin = np.full((S.shape[1], max(J.max() + 1, first)), -1)
    for i, (a, at) in enumerate(twins): twin[a, at] = first + i
    n = len(J); T = twin[:, J].transpose(1, 0, 2); can = np.where(T >= 0, O[:, None], 0)      # point, area, bone
    S = S / np.maximum(S.sum(1, keepdims=True), 1); give = can * (S / np.maximum(can.sum(2), 1e-9))[..., None]
    give *= np.minimum(1, O / np.maximum(give.sum(1), 1e-9))[:, None]                          # never more than a bone has
    flat, who = give.reshape(n, -1), T.reshape(n, -1); m = J.shape[1]; o = np.argsort(-flat, 1)[:, :4]
    W = np.take_along_axis(flat, o, 1); W[W < 1e-3] = 0; bone = np.take_along_axis(who, o, 1); own = O.copy()
    np.add.at(own, (np.arange(n)[:, None].repeat(4, 1), o % m), -W)
    J, W = np.c_[J, np.where(W > 0, bone, 0)], np.c_[np.maximum(own, 0), W]
    if m > 4:                                # a piece that already followed eight: the least of the twelve go
        o = np.argsort(-W, 1)[:, :8]; J, W = np.take_along_axis(J, o, 1), np.take_along_axis(W, o, 1); share.lost = max(share.lost, 1 - W.sum(1).min())
        J = np.where(W > 0, J, 0); W = W / W.sum(1, keepdims=True)
    return J, W


share.lost = 0.0


def undo(g, blob):
    """a file as it was before this script"""
    old = g.get('extras', {}).pop('soft', None) if 'extras' in g else None
    if old:
        for m, p, j, w, *more in old['prims']:
            a = g['meshes'][m]['primitives'][p]['attributes']; a.pop('JOINTS_1', 0); a.pop('WEIGHTS_1', 0)
            a.update(JOINTS_0=j, WEIGHTS_0=w); a.update(zip(('JOINTS_1', 'WEIGHTS_1'), more))
        g['skins'][0]['joints'] = g['skins'][0]['joints'][:old['joints']]; g['skins'][0]['inverseBindMatrices'] = old['ibm']
        g['nodes'] = g['nodes'][:old['nodes']]; g['accessors'] = g['accessors'][:old['acc']]; g['bufferViews'] = g['bufferViews'][:old['views']]; del blob[old['bytes']:]
        for x in g['nodes']:
            if 'children' in x: x['children'] = [c for c in x['children'] if c < old['nodes']]
    return old


def write(path, g, blob):
    g['buffers'][0]['byteLength'] = len(blob); js = json.dumps(g).encode(); js += b' ' * (-len(js) % 4); blob += b'\0' * (-len(blob) % 4)
    with open(path + '.new', 'wb') as f:
        f.write(struct.pack('<III', 0x46546C67, 2, 28 + len(js) + len(blob)) + struct.pack('<II', len(js), 0x4E4F534A) + js + struct.pack('<II', len(blob), 0x4E4942) + blob)
    os.replace(path + '.new', path)


def read(path):
    b = open(path, 'rb').read(); n = struct.unpack_from('<I', b, 12)[0]; return json.loads(b[20:20 + n]), bytearray(b[28 + n:])


def into(path, soft, tree, P):
    g, blob = read(path); undo(g, blob)
    while len(blob) % 4: blob.append(0)
    was = {'prims': [], 'joints': len(g['skins'][0]['joints']), 'ibm': g['skins'][0]['inverseBindMatrices'], 'nodes': len(g['nodes']), 'acc': len(g['accessors']), 'views': len(g['bufferViews']), 'bytes': len(blob)}
    KIND = {5126: '<f4', 5123: '<u2', 5121: 'u1'}; SIZE = {'VEC3': 3, 'VEC4': 4, 'MAT4': 16}
    def get(i):
        a = g['accessors'][i]; v = g['bufferViews'][a['bufferView']]; t = np.dtype(KIND[a['componentType']]); k = SIZE[a['type']]
        assert v.get('byteStride', t.itemsize * k) == t.itemsize * k
        return np.frombuffer(bytes(blob[(o := v.get('byteOffset', 0) + a.get('byteOffset', 0)):o + a['count'] * k * t.itemsize]), t).reshape(-1, k)
    def put(x, like):
        while len(blob) % 4: blob.append(0)
        g['bufferViews'].append({'buffer': 0, 'byteOffset': len(blob), 'byteLength': x.nbytes, **({'target': 34962} if like['type'] != 'MAT4' else {})}); blob.extend(x.tobytes())
        g['accessors'].append({'bufferView': len(g['bufferViews']) - 1, 'componentType': 5123 if x.dtype.kind == 'u' else 5126, 'count': len(x), 'type': like['type']}); return len(g['accessors']) - 1
    skin = g['skins'][0]; names = [g['nodes'][j]['name'] for j in skin['joints']]; ibm = get(skin['inverseBindMatrices']).reshape(-1, 4, 4); more = []
    twins = [(a, names.index(b)) for a, s in enumerate(soft) for b in s['follow']]
    for a, at in twins:
        more.append(ibm[at]); g['nodes'].append({'name': 'Soft' + soft[a]['area'] + names[at]}); g['nodes'][skin['joints'][at]].setdefault('children', []).append(len(g['nodes']) - 1); skin['joints'].append(len(g['nodes']) - 1)
    skin['inverseBindMatrices'] = put(np.concatenate([ibm, np.array(more, '<f4')]).reshape(-1, 16), {'type': 'MAT4'})
    done = {}; stack = np.stack([P[s['area']] for s in soft], 1); touched = far = 0
    for m, mesh in enumerate(g['meshes']):
        for k, p in enumerate(mesh['primitives']):
            a = p['attributes']
            if 'JOINTS_0' not in a: continue
            key = tuple(a[x] for x in ('POSITION', 'JOINTS_0', 'WEIGHTS_0', 'JOINTS_1', 'WEIGHTS_1') if x in a)
            if key not in done:
                X = get(key[0]) @ C; d, i = tree.query(X, 6); w = 1 / (d + .002) ** 2; w /= w.sum(1, keepdims=True); S = (stack[i] * w[..., None]).sum(1)
                S[d[:, 0] > .08] = 0; S[S < .015] = 0; done[key] = None
                if S.any():
                    J, O = np.concatenate([get(k) for k in key[1::2]], 1).astype(int), np.concatenate([get(k) for k in key[2::2]], 1).astype(float); O = O / O.sum(1, keepdims=True)
                    J8, W8 = share(J, O, S, twins, was['joints']); same = ~S.any(1)
                    done[key] = [put(x.astype(t), {'type': 'VEC4'}) for x, t in ((J8[:, :4], '<u2'), (W8[:, :4], '<f4'), (J8[:, 4:], '<u2'), (W8[:, 4:], '<f4'))]; touched += (~same).sum(); far = max(far, d[~same, 0].max())
            if done[key]:
                was['prims'].append([m, k, *key[1:]]); a.update(zip(('JOINTS_0', 'WEIGHTS_0', 'JOINTS_1', 'WEIGHTS_1'), done[key]))
    g.setdefault('extras', {})['soft'] = was; write(path, g, blob); print('  %s: %d points moved with the soft areas, farthest %.1f cm off the skin' % (os.path.basename(path), touched, far * 100) + (', at most %.3f of a point let go' % share.lost if share.lost else ''))


if __name__ == '__main__':
    if sys.argv[1] == '--out':               # files without its work, which the outfits are fitted on (docs/guides/outfits.md)
        for f in sys.argv[2:]:
            g, blob = read(f)
            if undo(g, blob): write(f, g, blob)
        sys.exit()
    body, rig, settings, model = sys.argv[1:5]; V = np.load(body)['V'].astype(float); r = np.load(rig); P = paint()
    own = json.load(open(settings)) if settings != '-' else {}
    n = len(next(iter(P.values()))); soft = measure(V[:n], r['W'][:n], [str(b) for b in r['bones']], P, own)
    print(' '.join('%s %.1f cm -> %.2f' % (s['area'], s['stands_out'] * 100, s['amount']) for s in soft))
    if model != '-':
        j = json.load(open(model)); j['soft'] = soft; json.dump(j, open(model, 'w')); tree = cKDTree(V[:n])
        for f in sys.argv[5:]: into(f, soft, tree, P)
