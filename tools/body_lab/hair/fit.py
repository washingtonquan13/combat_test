"""How one hairstyle is moved to sit on another head: a small volume, so that the hairs themselves are kept only once.
  python -I fit.py CARDS_DIR STRIPS_DIR FROM_STAGE TO_STAGE BODY_DIR OUT_FILE
CARDS_DIR: what pack.py wrote, from STRIPS_DIR, what strips.py wrote. BODY_DIR: what body.sh wrote for the wearer. OUT_FILE: X.bin, half floats RGBA,
millimetres to go; the shader adds what it finds there. X.json beside it: its box, the joints there, and the room each has to the body; X_guides.bin: the
guides at rest."""
import sys, os, json, time, numpy as np
from scipy.spatial import cKDTree
from scipy.ndimage import map_coordinates, gaussian_filter
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); from heads import Head, carrier
CARDS, STRIPS, FROM, TO, BODY, OUT = sys.argv[1:7]; T0 = time.time(); j = json.load(open(CARDS + '/cards.json')); STEP = 4.
lo, hi = np.array(j['low']) * 1000 - 1, np.array(j['high']) * 1000 + 1; dim = np.ceil((hi - lo) / STEP).astype(int) + 1; hi = lo + (dim - 1) * STEP
A = Head(FROM); own = os.path.abspath(FROM) == os.path.abspath(TO); B = A if own else Head(TO); carry = None if own else carrier(A, B); at = lambda i: lo + i * STEP
def goes(q):
    if own: return np.zeros_like(q)
    _, h0, off = A.at(q); to = carry(q, off); n, h1, far = B.at(to); push = np.where(far < 16, np.minimum(h0, 1.8) - h1, 0)       # as near to the new skin as it was to the old, never in it
    return to + n * np.where(h0 < 3, push, np.maximum(push, 0))[:, None] - q
# only the cells hair is in, and those beside them
S = np.fromfile(CARDS + '/cards.bin', 'u1', j['size'][0] * j['size'][1] * 4).reshape(-1, 4); X = []
for g in j['groups']:
    p = S[g['points_at']:g['points_at'] + g['hairs'] * g['rows'] * 4].reshape(-1, 16).astype(int); X.append(np.stack([p[:, 0] * 256 + p[:, 1], p[:, 2] * 256 + p[:, 3], p[:, 4] * 256 + p[:, 5]], 1) / 65535 * (np.array(j['high']) - j['low']) * 1000 + np.array(j['low']) * 1000)
X = np.concatenate(X); cell = np.floor((X - lo) / STEP).astype(int); need = np.zeros(dim, bool)
for d in np.ndindex(2, 2, 2): need[tuple((cell + d).T)] = True
i = np.argwhere(need); F = np.zeros((*dim, 4), 'f4'); F[need, :3] = goes(at(i)); r, k = cKDTree(i).query(np.argwhere(~need)); F[~need] = F[tuple(i[k].T)]
q = X[np.random.default_rng(1).choice(len(X), 60000)]; true = goes(q); got = np.stack([map_coordinates(F[..., k], ((q - lo) / STEP).T, order=1) for k in range(3)], 1); d = np.linalg.norm(got - true, axis=1); near = A.at(q)[1] < 2; h = B.at(q + got)[1]
print(os.path.basename(OUT), 'size', dim, '%.1f MB' % (F.size * 2 / 1e6), 'goes mm', np.percentile(np.linalg.norm(true, axis=1), [50, 95]).round(1), '| off by mm', np.percentile(d, [50, 95, 99]).round(2), 'at the skin', np.percentile(d[near], [50, 95, 99]).round(2) if near.any() else '', '| height there', np.percentile(h[near], [1, 5, 50]).round(2), 'was', np.percentile(A.at(q[near])[1], [1, 5, 50]).round(2), '%.0f s' % (time.time() - T0))
NAME = os.path.splitext(OUT)[0]; F.transpose(2, 1, 0, 3).astype('<f2').tofile(OUT)
def far_goes(q): return q if own else carry(q, A.at(q)[2])                                  # joints and guides hang where they hang, and may lie under the skin
b = json.load(open(STRIPS + '/bones.json')); joints = far_goes(np.array(b['at'], float) * 1000) / 1000
raw = open(STRIPS + '/guides.bin', 'rb').read(); m, n = np.frombuffer(raw, '<u4', 2); G = np.frombuffer(raw, '<f4', m * n * 4, 8).reshape(-1, 4).copy(); G[:, :3] += goes(G[:, :3] * 1000.) / 1000; G.astype('<f4').tofile(NAME + '_guides.bin')
caps = np.array([c[1:] for c in json.load(open(BODY + '/hair_shapes.json'))['capsules']]); a, ab = caps[:, :3], caps[:, 3:6] - caps[:, :3]                             # fit_shapes.py's room
t = np.clip(((joints[:, None] - a) * ab).sum(2) / np.maximum((ab * ab).sum(1), 1e-9), 0, 1); free = (np.linalg.norm(joints[:, None] - a - ab * t[..., None], axis=2) - caps[:, 6]).min(1); chains = {}
for k, name in enumerate(b['names']):
    if name.startswith('hair') and '_' in name: c, l = name[4:].split('_'); chains.setdefault(int(c), []).append((int(l), max(float(free[k]), 0)))
json.dump(dict(size=dim.tolist(), low=(lo / 1000).tolist(), high=(hi / 1000).tolist(), joints=joints.round(5).tolist(), room=[[round(r, 4) for _, r in sorted(chains[c])] for c in sorted(chains)]), open(NAME + '.json', 'w'))
