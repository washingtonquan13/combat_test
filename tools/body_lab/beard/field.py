"""One head as pictures, so that a beard made once can stand on it and move with it: any beard fits any head.
  python -I field.py HEAD.glb OUT_DIR
place.bin 256x240 rgba32f: where the skin is, mm. out.bin the same: the way out of it. moves.bin 128x120 rgba16f, one layer a face shape: how far
it carries the skin, mm. field.json: names of the shapes. All over WINDOW of the face picture."""
import sys, os, json, struct, numpy as np
from scipy.interpolate import LinearNDInterpolator, NearestNDInterpolator
from scipy.spatial import Delaunay
SRC, OUT = sys.argv[1:3]; os.makedirs(OUT, exist_ok=True); WINDOW = (.14, .28, .72, .68)
b = open(SRC, 'rb').read(); n = struct.unpack('<I', b[12:16])[0]; j = json.loads(b[20:20 + n]); D = b[28 + n:]
def get(i):
    a = j['accessors'][i]; w = j['bufferViews'][a['bufferView']]; c = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3}[a['type']]
    return np.frombuffer(D, {5126: '<f4', 5125: '<u4', 5123: '<u2'}[a['componentType']], a['count'] * c, w.get('byteOffset', 0) + a.get('byteOffset', 0)).reshape(-1, c)
me = j['meshes'][0]; p = next(p for p in me['primitives'] if j['materials'][p['material']]['name'] == 'skin_0'); A = p['attributes']
V, N, UV = get(A['POSITION']).astype(float) * 1000, get(A['NORMAL']).astype(float), get(A['TEXCOORD_0']).astype(float)
k = np.flatnonzero((UV[:, 0] > .08) & (UV[:, 0] < .92) & (UV[:, 1] > .22) & (UV[:, 1] < .99)); k = k[np.unique(np.round(UV[k] * 1e5).astype(int), axis=0, return_index=True)[1]]; tri = Delaunay(UV[k])
def grid(w, h): x, y = np.meshgrid((np.arange(w) + .5) / w * WINDOW[2] + WINDOW[0], (np.arange(h) + .5) / h * WINDOW[3] + WINDOW[1]); return np.stack([x, y], -1).reshape(-1, 2)
def lay(a, g):
    r = LinearNDInterpolator(tri, a)(g); bad = np.isnan(r[:, 0])
    if bad.any(): r[bad] = NearestNDInterpolator(UV[k], a)(g[bad])
    return r
G = grid(256, 240); four = lambda a: np.c_[a, np.ones(len(a))]
r = lay(np.c_[V[k], N[k]], G); r[:, 3:] /= np.linalg.norm(r[:, 3:], axis=1, keepdims=True)
four(r[:, :3]).astype('<f4').tofile(OUT + '/place.bin'); four(r[:, 3:]).astype('<f4').tofile(OUT + '/out.bin')
M = [get(t['POSITION']).astype(float)[k] * 1000 for t in p['targets']]; G = grid(128, 120); inside = (UV[k, 1] > .5)
keep = [i for i, m in enumerate(M) if np.linalg.norm(m[inside], axis=1).max() > .15]; r = lay(np.concatenate([M[i] for i in keep], 1), G)
with open(OUT + '/moves.bin', 'wb') as f:
    for q in range(len(keep)): f.write(four(r[:, q * 3:q * 3 + 3]).astype('<f2').tobytes())
json.dump(dict(shapes=[me['extras']['targetNames'][i] for i in keep]), open(OUT + '/field.json', 'w')); print(OUT, 'shapes', len(keep))
