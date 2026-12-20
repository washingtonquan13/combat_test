"""export_shapes.py [male female] -- the body lab's face sliders, as one compact file per body: {body}_shapes.bin beside this script.
Reads the source face shapes and the finished body; writes nothing else. Run it again if make_glb.py starts cutting the body up
differently (the lab says so); a new face layer alone needs no new export.
File: 4-byte length, JSON header, then for every part and slider: point numbers (int32), moves (float32 x3, Godot's axes, metres)
and turns of the surface direction (float32 x3);
last, the sheet positions (float32 x2) of every point of the skin parts, in part order."""
import json, os, struct, sys
import numpy as np
from scipy.spatial import cKDTree
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', 'rig'))
os.environ['NO_FIXES'] = '1'               # only the rest body is needed, not its pose corrections
import dress, fixes
from build import get, HUMANS
R = os.path.normpath(os.path.join(HERE, '../../../reports/body_lab')); SKIN = R + '/skin'
C = np.array([[1, 0, 0], [0, 0, 1], [0, -1, 0]], float)          # ours -> Godot's

# group, name, source shape, how much of it a full slider adds (minus: the source shape works the other way round)
SLIDERS = [
    ('Brow', 'Brow ridge', 'Face_FrontalBone_BrowRidge', .9), ('Brow', 'Brow height', 'Face_BrowRidge_Raise', .8), ('Brow', 'Brow angle', 'Eyes_EyebrowsAngle', -.6),
    ('Eyes', 'Outer corner', 'Eyes_EyelidsAngle', 1.0), ('Eyes', 'Heavy upper lids', 'Eyes_Eyelid_hooded', .7), ('Eyes', 'Eye bags', 'Eyes_EyeBagsProminence', .5),
    ('Nose', 'Bridge height', 'Nose_NasalBone', 1.0), ('Nose', 'Nose length', 'Nose_NoseHeight', .45), ('Nose', 'Tip up or down', 'Nose_NasalAngle', -.8),
    ('Nose', 'Tip forward', 'Nose_Tip_Potrusion', 1.0), ('Nose', 'Nostril width', 'Nose_NasalBone_AnteriorNasalAperature', 1.0),
    ('Cheeks', 'Cheek hollows', 'Cheeks_BoneDefinition', .6), ('Cheeks', 'Cheekbone width', 'Face_Zygomatic_Bone', .8), ('Cheeks', 'Cheekbone height', 'Cheeks_CheeksBonePositionZ', .4),
    ('Jaw and chin', 'Jaw width', 'Jaw_Width', 1.3), ('Jaw and chin', 'Jaw corner', 'Jaw_Mandible_GonialAngle', .6), ('Jaw and chin', 'Chin forward', 'Chin_Portrusion', 1.0),
    ('Jaw and chin', 'Chin length', 'Chin_PosZ', -.5), ('Jaw and chin', 'Chin width', 'Chin_Width', 1.1),
    ('Lips', 'Mouth width', 'Mouth_Lips_Length', .9), ('Lips', 'Upper lip', 'Mouth_Lips_UpperLipDepth', .8), ('Lips', 'Lower lip', 'Mouth_Lips_BottomLipDepth', 1.3),
    ('Lips', 'Mouth height', 'Mouth_Lips_Height', .8),
    ('Ears', 'Ear size', 'Ears_Height+Ears_Length', .6), ('Ears', 'Ears stick out', 'Ears_Potrusion+Ears_PotrusionTop', .9)]
LID_MM = .5                                                      # no slider may move a lid edge further than this

step = lambda x, a, b: (lambda t: t * t * (3 - 2 * t))(np.clip((x - a) / (b - a), 0, 1))
unit = lambda a: a / np.maximum(np.linalg.norm(a, axis=-1, keepdims=True), 1e-12)


def glb(path):
    """{surface: points} of a .glb of ours"""
    b = open(path, 'rb').read(); n = struct.unpack('<I', b[12:16])[0]; g = json.loads(b[20:20 + n]); raw = b[28 + n:]; out = []
    for m in g['meshes']:
        for p in m['primitives']:
            a = g['accessors'][p['attributes']['POSITION']]; v = g['bufferViews'][a['bufferView']]
            out.append((g['materials'][p['material']]['name'] if len(m['primitives']) > 1 else m['name'],
                        np.frombuffer(raw, '<f4', a['count'] * 3, v['byteOffset']).reshape(-1, 3) @ C))
    return dict(out)


def make(body):
    rig = get(body); lay = np.load(f'{HUMANS}/{body}_layers.npz'); keep, scale = lay['keep'], float(lay['scale'])
    lids = np.load(f'{SKIN}/{body}_lids.npz'); uv = np.load(SKIN + '/uv.npy').astype(float); V = rig.V + lids['fill']; Q = rig.Q
    tile = np.floor(uv.mean(1)[:, 0]).astype(int); uv[:, :, 0] -= tile[:, None]
    hidden = (dress.cover(rig)[Q] > .004).all(1); real = glb(f'{R}/godot/{body}.glb')
    seen = {}
    # the same cutting-up as make_glb.py, with or without its "fine" setting
    def parts(Q, uv, tile, hidden):
        out = {}; seen.clear()
        for k, name in ((0, 'head'), (1, 'torso'), (2, 'arms'), (3, 'legs'), (7, 'mouth')):
            f = (tile == k) & ~hidden; key = np.concatenate([Q[f].reshape(-1, 1), np.round(uv[f].reshape(-1, 2) * 2 ** 20)], 1).astype(np.int64)
            u = np.unique(key, axis=0); out[name] = u[:, 0]; seen[name] = u[:, 1:] / 2 ** 20 * [1, -1] + [0, 1]
        return out
    up = lambda X: X; at = parts(Q, uv, tile, hidden); Q2 = Q
    if len(at['head']) != len(real['head']):
        e = np.sort(np.stack([Q, np.roll(Q, -1, 1)], 2).reshape(-1, 2), 1); E, inv = np.unique(e, axis=0, return_inverse=True); inv = inv.reshape(-1, 4) + len(V)
        up = lambda X: np.concatenate([X, X[E].mean(1), X[Q].mean(1)]); mid = len(V) + len(E) + np.arange(len(Q))
        Q2 = np.stack([Q, inv, np.repeat(mid[:, None], 4, 1), np.roll(inv, 1, 1)], 2).reshape(-1, 4)
        c = uv.mean(1, keepdims=True).repeat(4, 1); h = (uv + np.roll(uv, -1, 1)) / 2; uv = np.stack([uv, h, c, np.roll(h, 1, 1)], 2).reshape(-1, 4, 2)
        at = parts(Q2, uv, np.repeat(tile, 4), np.repeat(hidden, 4))
    whole = up(V)
    for k, i in at.items():
        assert len(i) == len(real[k]), f'{k}: {len(i)} points here, {len(real[k])} in the .glb'
        gap = np.linalg.norm(whole[i] - real[k], axis=1).max() * 1000; print(f'  {k}: {len(i)} points, furthest from the .glb {gap:.4f} mm')

    # what the eye needs: lid edges may slide a little over the ball, never into it
    half = {s: V[Q][:, :, 0].mean(1) * g > 0 for s, g in (('left', 1), ('right', -1))}; ring = np.unique(np.concatenate([lids[s + '_a'] for s in half] + [lids[s + '_b'] for s in half]))
    near = cKDTree(V[ring]).query(V)[0]; out = np.zeros_like(V)
    for s, h in half.items():
        ball = V[np.unique(Q[(tile == 4) & h])]; m = (ball.min(0) + ball.max(0)) / 2; m[1] = ball[:, 1].max() - np.ptp(ball[:, 0]) / 2
        side = V[:, 0] * (1 if s == 'left' else -1) > 0; out[side] = unit(V[side] - m)
    flat = 1 - step(near, .002, .007)
    # hair and lid edges: which skin they ride on
    hair = np.load(f'{SKIN}/{body}_hair.npz'); parts_h = glb(f'{SKIN}/{body}_hair.glb')
    H = np.unique(Q[tile == 0]); qh = Q[tile == 0]; T = np.concatenate([qh[:, [0, 1, 2]], qh[:, [0, 2, 3]]])
    def ride(P):
        """for each place: three skin points and their shares, on the nearest triangle"""
        c = cKDTree(V[T].mean(1)).query(P, 8)[1]; a, b, d = (V[T[c][:, :, k]] for k in range(3)); u, v, w = b - a, d - a, P[:, None] - a
        uu, vv, uv_, wu, wv = ((x * y).sum(-1) for x, y in ((u, u), (v, v), (u, v), (w, u), (w, v))); D = uu * vv - uv_ ** 2 + 1e-18
        s = np.stack([np.zeros_like(D), (vv * wu - uv_ * wv) / D, (uu * wv - uv_ * wu) / D], -1); s[..., 0] = 1 - s.sum(-1)
        s = np.clip(s, 0, 1); s /= s.sum(-1, keepdims=True); gap = np.linalg.norm((np.stack([a, b, d], 2) * s[..., None]).sum(2) - P[:, None], axis=-1)
        k = gap.argmin(1); i = np.arange(len(P)); return T[c[i, k]], s[i, k]
    brow, shade = ride(parts_h['Brows']), ride(parts_h['BrowShade']); carry = lambda r, D: (D[r[0]] * r[1][:, :, None]).sum(1)
    S = 18; lash = parts_h['Lashes'].reshape(-1, S, 3); rows = np.repeat(np.linspace(0, 1, 9), 112)
    edge = np.concatenate([lids[s + '_rim'][:112] for s in half]); root = np.repeat(cKDTree(edge).query(lash[:, 0])[1], S)

    surfaces = list(at) + ['lid_left', 'lid_right', 'Brows', 'BrowShade', 'Lashes']; head = dict(body=body, sliders=[], parts=[[k, len(at[k]) if k in at else len({**real, **parts_h}[k])] for k in surfaces], counts=[])
    blob = []; n0 = fixes.normals(whole, Q2); moves = []
    for group, name, source, full in SLIDERS:
        d = np.zeros(lay['smoothing'].shape)
        for f in source.split('+'):
            z = np.load(f'{R}/vitruvian_src/face_shapes/{f}.npz', allow_pickle=False); d[z['idx']] += z['delta']
        D = d[keep] * scale * full; D -= out * ((D * out).sum(1) * flat)[:, None]
        most = np.linalg.norm(D[ring], axis=1).max() * 1000; calm = min(1, LID_MM / max(most, 1e-9)); D *= (1 - (1 - calm) * (1 - step(near, .001, .009)))[:, None]
        moves.append(D); D2 = up(D); turn = (fixes.normals(whole + D2, Q2) - fixes.normals(whole - D2, Q2)) / 2; counts = []
        rim = {s: D[lids[s + '_a']] * (1 - lids[s + '_t'])[:, None] + D[lids[s + '_b']] * lids[s + '_t'][:, None] for s in half}
        every = {k: (D2[i], turn[i]) for k, i in at.items()}
        for s in half: every['lid_' + s] = (np.tile(rim[s], (9, 1)) * (1 - rows)[:, None], None)
        every.update(Brows=(carry(brow, D), None), BrowShade=(carry(shade, D), None), Lashes=(np.concatenate([rim[s] for s in half])[root], None))
        for k in surfaces:
            m, t = every[k]; t = np.zeros_like(m) if t is None else t
            i = np.where((np.linalg.norm(m, axis=1) > 2e-6) | (np.linalg.norm(t, axis=1) > .002))[0]; counts.append(len(i))
            blob += [i.astype('<i4').tobytes(), (m[i] @ C.T).astype('<f4').tobytes(), (t[i] @ C.T).astype('<f4').tobytes()]
        head['sliders'].append([group, name]); head['counts'].append(counts)
        print(f'  {name:18s} moves the skin up to {np.linalg.norm(D[H], axis=1).max() * 1000:4.1f} mm, lid edge {most:4.2f} -> {np.linalg.norm(D[ring], axis=1).max() * 1000:4.2f} mm')
    blob += [seen[k].astype('<f4').tobytes() for k in at]          # sheet positions, so the lab can tell its body still matches
    j = json.dumps(head).encode(); j += b' ' * (-len(j) % 4)
    with open(f'{HERE}/{body}_shapes.bin', 'wb') as f: f.write(struct.pack('<I', len(j)) + j + b''.join(blob))
    print(f'{body}: {len(SLIDERS)} sliders, {os.path.getsize(f"{HERE}/{body}_shapes.bin") / 1e6:.1f} MB')
    # faces with everything mixed: how far off are added-up surface directions, and does any lid skin sink into the eyeball?
    rng = np.random.default_rng(5); near_lid = np.intersect1d(H, np.where(near < .006)[0]); M = np.array(moves); worst = []
    turns = [(fixes.normals(whole + up(D), Q2) - fixes.normals(whole - up(D), Q2)) / 2 for D in moves]; hi = np.unique(at['head'])
    for k in range(6):
        w = np.clip(rng.normal(0, .35, len(M)), -.7, .7) if k else np.where(rng.random(len(M)) < .5, -1., 1.)
        X = np.tensordot(w, M, 1); true = fixes.normals(whole + up(X), Q2); mix = unit(n0 + sum(a * t for a, t in zip(w, turns)))
        e = np.degrees(np.arccos(np.clip((true * mix).sum(1), -1, 1)))[hi]; sink = ((X * out).sum(1))[near_lid]
        worst.append((round(np.percentile(e, 50), 2), round(np.percentile(e, 99), 1), round(sink.min() * 1000, 2)))
    print('  direction error in degrees (middle, 99%) and furthest lid skin goes towards the eye, mm; first = every slider at an end:', worst)


for b in sys.argv[1:] or ('male', 'female'): make(b)
