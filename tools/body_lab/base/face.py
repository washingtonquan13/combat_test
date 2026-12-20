"""face.py BODY -- the face layer: one shape on top of the base body that firms up its features. The base files are not changed.
Writes humans/{body}_face.npz: `face` (a move per source point, source units, so it can be a shape key) and `move` (metres per working point).
Parts: source sliders (SLIDE), the face's own forms made stronger (CRISP), and what the sliders lack (lid crease, nostrils, lips)."""
import os, sys
import numpy as np
import scipy.sparse as sp
from scipy.sparse.linalg import splu
HERE = os.path.dirname(os.path.abspath(__file__))
R = os.path.join(HERE, '../../../reports/body_lab'); SRC, HUMANS, SKIN = R + '/vitruvian_src', R + '/humans', R + '/skin'

SLIDE = {
    'male': {'Face_FrontalBone_BrowRidge': .40, 'Eyes_EyebrowsDroop': -.15, 'Cheeks_BoneDefinition': .62, 'Face_Zygomatic_Bone': .55, 'Cheeks_UpperCheek_Bone': .5,
             'Jaw_Definition': .55, 'Jaw_Mandible_GonialAngle': .35, 'Jaw_Width': .35, 'Chin_Portrusion': .45, 'Chin_Width': .45, 'Chin_ChinCleft': .25,
             'Nose_NasalBone': .5, 'Nose_TipCrease': .6, 'Nose_NasalBone_AnteriorNasalAperature': -.15, 'Mouth_PhiltrumDepth': .8, 'Mouth_Lips_UpperLipArch': .5,
             'Mouth_Lips_BottomLipDepth': .5, 'Eyes_EyelidsCrease': 1.5, 'Head_TemporalLines': .5},
    'female': {'Cheeks_BoneDefinition': .50, 'Face_Zygomatic_Bone': .5, 'Cheeks_UpperCheek_Bone': .6, 'Jaw_Definition': .5, 'Jaw_Mandible_GonialAngle': .1, 'Chin_Width': -.25,
               'Chin_Portrusion': .35, 'Face_FrontalBone_BrowRidge': .15, 'Eyes_EyelidsAngle': .4, 'Nose_NasalBone': .3, 'Nose_NasalBone_AnteriorNasalAperature': -.35,
               'Nose_TipCrease': .5, 'Mouth_PhiltrumDepth': .8, 'Mouth_Lips_UpperLipArch': .7, 'Mouth_Lips_BottomLipDepth': 1.0, 'Mouth_Lips_UpperLipDepth': .6,
               'Mouth_Lips_Height': .25, 'Eyes_EyelidsCrease': 1.5}}
CRISP = {'male': ((.0035, .9), (.010, .45)), 'female': ((.0035, .75), (.010, .28))}   # (size of form in metres, how much stronger)
LID = {'male': dict(up=.0046, deep=.0012, fold=.0010), 'female': dict(up=.0060, deep=.0010, fold=.0008)}
# lips, metres: how far the red edge of each lip moves and how far the lip comes forward. The lower lip is the fuller one
LIP = {'male': dict(top=-.0029, low=.0024, top_out=-.0012, low_out=.0016), 'female': dict(top=-.0034, low=.0029, top_out=-.0012, low_out=.0022)}

step = lambda x, a, b: (lambda t: t * t * (3 - 2 * t))(np.clip((x - a) / (b - a), 0, 1))


def normals(V, T):
    f = np.cross(V[T[:, 1]] - V[T[:, 0]], V[T[:, 2]] - V[T[:, 0]]); N = np.zeros_like(V)
    for k in range(3): np.add.at(N, T[:, k], f)
    return N / np.maximum(np.linalg.norm(N, axis=1), 1e-12)[:, None]


def rounder(V, T):
    """returns f(X, size): X spread over the surface by that distance (implicit heat flow, cotangent weights)"""
    n = len(V); I, J, W = [], [], []; M = np.zeros(n)
    for a, b, c in ((0, 1, 2), (1, 2, 0), (2, 0, 1)):
        i, j, k = T[:, a], T[:, b], T[:, c]; u, v = V[i] - V[k], V[j] - V[k]; ar = np.linalg.norm(np.cross(u, v), axis=1)
        w = np.clip((u * v).sum(1) / np.maximum(ar, 1e-12), .02, 20) / 2
        I += [i, j]; J += [j, i]; W += [w, w]; np.add.at(M, i, ar / 6)
    A = sp.csr_matrix((np.concatenate(W), (np.concatenate(I), np.concatenate(J))), (n, n)); L = sp.diags(np.asarray(A.sum(1)).ravel()) - A; D = sp.diags(M + 1e-12)
    def f(X, size):
        s = splu((D + size * size / 4 * L).tocsc())
        for _ in range(2): X = s.solve(D @ X)
        return X
    return f


def ids_at(u, v, a, b):
    return np.hypot(u - a, v - b).argmin()


def slide(body, shape, scale):
    d = np.zeros(shape)
    for k, w in SLIDE[body].items():
        m = np.load(f'{SRC}/face_shapes/{k}.npz', allow_pickle=False); d[m['idx']] += w * m['delta']
    return d * scale


def make(body):
    lay = np.load(f'{HUMANS}/{body}_layers.npz', allow_pickle=False); keep, scale = lay['keep'], float(lay['scale'])
    V0 = np.load(f'{HUMANS}/{body}.npz', allow_pickle=False)['V']; m = np.load(f'{SKIN}/{body}_mesh.npz'); Q = m['Q']; tile = np.floor(m['UV'].mean(1)[:, 0]).astype(int)
    full = slide(body, lay['smoothing'].shape, scale); V = V0 + full[keep]
    tall = V0[:, 2].max(); q = Q[(tile == 0) & (V0[Q].mean(1)[:, 2] > tall * .80)]
    ids, l = np.unique(q, return_inverse=True); l = l.reshape(-1, 4); T = np.concatenate((l[:, [0, 1, 2]], l[:, [0, 2, 3]]))
    P = V[ids].copy(); P0 = V0[ids]; e = np.load(f'{HUMANS}/{body}_eyeline.npz')   # lid edges of the plain base, so a rebuild never feeds on itself
    rims = [e['left'], e['right']]
    rim = np.concatenate(rims); ey = rim.mean(0)
    front = step(-P0[:, 1], .0, .045) * step(P0[:, 2], ey[2] - .145, ey[2] - .125)
    near = np.min(np.linalg.norm(P0[:, None] - rim[None, ::2], axis=2), axis=1)
    # 1. the forms that are already there, stronger. Not at the lid edge, where the eye has to keep fitting
    f = rounder(P, T); N = normals(P, T); out = np.zeros(len(P)); last = P
    for size, k in CRISP[body]:
        now = f(P, size); out += k * ((last - now) * N).sum(1); last = now
    cap = .0022; out = cap * np.tanh(out / cap)
    P += (N * (out * front * step(near, .001, .006))[:, None])
    # 2. eyelid crease: a fold line above the lash edge, with the lid skin rolling over it
    N = normals(P, T); L = LID[body]
    for r in rims:
        c = r.mean(0); side = np.sign(c[0]); top = r[r[:, 2] > np.interp(r[:, 0], *[x[np.argsort(r[[r[:, 0].argmin(), r[:, 0].argmax()], 0])] for x in (r[[r[:, 0].argmin(), r[:, 0].argmax()], 0], r[[r[:, 0].argmin(), r[:, 0].argmax()], 2])])]
        top = top[np.argsort(top[:, 0])]; x = P0[:, 0]; zt = np.interp(x, top[:, 0], top[:, 2]); h = P0[:, 2] - zt; a, b = top[0, 0], top[-1, 0]
        t = np.clip((x - a) / (b - a), 0, 1); t = t if side > 0 else 1 - t   # 0 at the nose
        on = step(t, .02, .20) * (1 - step(t, .93, 1.0)) * (N[:, 1] < -.05) * (P0[:, 1] < c[1] + .02) * (np.abs(x - c[0]) < .03)
        up = L['up'] * (.62 + .38 * np.sin(np.pi * np.clip(t * .9 + .05, 0, 1)))
        groove = np.exp(-((h - up) / .0011) ** 2); fold = np.exp(-((h - up - .0030) / .0019) ** 2)
        P += N * (on * (L['fold'] * fold - L['deep'] * groove))[:, None]
    # 3. nostrils: the cup goes up into the nose instead of ending in a shallow dome
    uv = np.zeros((len(V0), 2)); uv[Q[(tile == 0)]] = m['UV'][tile == 0]; u, v = uv[ids].T
    cup = 1 - step(np.hypot((np.abs(u - .5) - .0355) / .0125, (v - .4835) / .0105), .30, .95)
    P += cup[:, None] * np.array((0, .0022, .0065))
    # 4. lips: thinner above, fuller below. h = height over the line between the lips
    L = LIP[body]; x = np.abs(P0[:, 0]); row = 1 - v; line = (np.abs(row - .635) < .022) & (np.abs(u - .5) < .085) & (P0[:, 1] < P0[ids_at(u, v, .5, .387), 1] + .016)
    lipline = line & (np.abs(row - (.6335 + 0 * x)) < .019); fit = np.polyfit(x[lipline] * 100, P[lipline, 2], 4); w = x[lipline].max()
    h = P[:, 2] - np.polyval(fit, np.minimum(x, w) * 100); wide = 1 - step(x, w * .45, w * 1.02)
    mouth = wide * (P[:, 1] < P[ids_at(u, v, .5, .387), 1] + .020)
    P[:, 2] += mouth * (L['top'] * step(h, .0008, .0085) * (1 - step(h, .0095, .0175)) - L['low'] * step(-h, .0008, .0085) * (1 - step(-h, .0100, .0190)))
    pad = np.exp(-((x - .006) / .009) ** 2) * .35 + .65                  # two soft pads either side of the middle
    P[:, 1] -= mouth * (L['top_out'] * np.exp(-((h - .0055) / .0040) ** 2) + L['low_out'] * pad * np.exp(-((h + .0058) / .0045) ** 2))
    move = np.zeros_like(V0); move[ids] = P - V[ids]
    full[keep] += move; return full, scale, V0 + full[keep]


if __name__ == '__main__':
    b = sys.argv[1]; full, scale, V = make(b); V0 = np.load(f'{HUMANS}/{b}.npz', allow_pickle=False)['V']; d = np.linalg.norm(V - V0, axis=1) * 1000
    np.savez_compressed(f'{HUMANS}/{b}_face.npz', face=(full / scale).astype(np.float32), move=(V - V0).astype(np.float32)); print(f'[face] {b}: {(d > .05).sum()} points move, up to {d.max():.1f} mm')
