"""Takes painted hair off a head's skin sheet: the scalp gets the colour of the bare skin round it, as if stretched over it, and the forehead's fine grain.
  python -I bare_scalp.py HEAD_STAGE SCALP.npz SIZE OUT.png
HEAD_STAGE: head4.glb, skin0.png. SCALP: the head's flat scalp pictures (tools/body_lab/hair/twists.py), sd = how far inside the hair's outline, in steps of
.44 mm. SIZE: .94 for a head made smaller by bodyshape/head_size.py after those pictures were made, else 1."""
import sys, json, struct, numpy as np
from PIL import Image
from scipy.spatial import cKDTree
from scipy.sparse import coo_matrix, diags
from scipy.sparse.linalg import cg
from scipy.ndimage import map_coordinates, gaussian_filter, distance_transform_edt
STAGE, SCALP, SIZE, OUT = sys.argv[1], sys.argv[2], float(sys.argv[3]), sys.argv[4]; rng = np.random.default_rng(1); nz = lambda a: a / np.maximum(np.linalg.norm(a, axis=-1, keepdims=True), 1e-9)
b = open(STAGE + '/head4.glb', 'rb').read(); m = struct.unpack('<I', b[12:16])[0]; J = json.loads(b[20:20 + m]); b = b[28 + m:]
def get(i): a = J['accessors'][i]; v = J['bufferViews'][a['bufferView']]; c = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3}[a['type']]; return np.frombuffer(b, {5126: '<f4', 5125: '<u4', 5123: '<u2'}[a['componentType']], a['count'] * c, v.get('byteOffset', 0) + a.get('byteOffset', 0)).reshape(-1, c)
pr = next(q for m_ in J['meshes'] for q in m_['primitives'] if J['materials'][q['material']]['name'] == 'skin_0'); V, UV, T = get(pr['attributes']['POSITION']).astype(float), get(pr['attributes']['TEXCOORD_0']).astype(float), get(pr['indices']).reshape(-1, 3).astype(int)
im = np.asarray(Image.open(STAGE + '/skin0.png').convert('RGB')) / 255.; N = im.shape[0]
# where on the head every dot of the sheet lies
pos = np.full((N, N, 3), np.nan)
for t in T:
    a, b_, c = UV[t] * N
    x0, y0 = np.floor(np.minimum(np.minimum(a, b_), c) - 1).astype(int).clip(0); x1, y1 = np.ceil(np.maximum(np.maximum(a, b_), c) + 1).astype(int).clip(0, N); X, Y = np.meshgrid(np.arange(x0, x1) + .5, np.arange(y0, y1) + .5); d = (b_[0] - a[0]) * (c[1] - a[1]) - (c[0] - a[0]) * (b_[1] - a[1])
    if abs(d) < 1e-9 or not X.size: continue
    u = ((X - a[0]) * (c[1] - a[1]) - (c[0] - a[0]) * (Y - a[1])) / d; v = ((b_[0] - a[0]) * (Y - a[1]) - (X - a[0]) * (b_[1] - a[1])) / d; k = (u >= -.06) & (v >= -.06) & (u + v <= 1.06); w = np.stack([1 - u - v, u, v], -1)[k]; pos[y0:y1, x0:x1][k] = w @ V[t]
on = ~np.isnan(pos[..., 0]); p = pos[on]
C = np.array([0, -.067, -.042])                                                         # back to the size the pictures were made at
big = p.copy()
for _ in range(4): y0 = -.10 + (.09 - big[:, 2]) * .3; w = np.clip((big[:, 1] - y0 + .06) / .06, 0, 1); w = w * w * (3 - 2 * w); big = C + (p - C) / (1 + (SIZE - 1) * w[:, None])
q = np.stack([big[:, 0], -big[:, 2], big[:, 1]], 1) * 1000; Cn, AX = np.array([0, 8., 60.]), nz(np.array([0, .35, .94])); E1 = np.array([1., 0, 0]); E2 = np.cross(AX, E1); d = nz(q - Cn); r = np.arccos(np.clip(d @ AX, -1, 1)) / np.radians(132); x, y = d @ E1, d @ E2; h = np.maximum(np.hypot(x, y), 1e-9)
sd = map_coordinates(np.load(SCALP)['sd'].astype(float), np.stack([.5 + .5 * r * y / h, .5 + .5 * r * x / h]) * 1024 - .5, order=1, mode='nearest')
sd = np.where((np.abs(p[:, 0]) > .0745) & (np.abs(p[:, 1] - .008) < .036) & (np.abs(p[:, 2] + .036) < .024), -99, sd)  # not the ears
painted = np.full((N, N), -99.); painted[on] = sd; low = np.stack([gaussian_filter(im[..., k], 7) for k in range(3)], -1)
# skin as a net of places; those under the paint take the mean of their neighbours
flat_ = np.flatnonzero(on.ravel()); cand = flat_[(q[:, 2] > -60)]; pick = rng.choice(cand, min(90000, len(cand)), False); P = pos.reshape(-1, 3)[pick] * 1000; col = low.reshape(-1, 3)[pick]; un = painted.ravel()[pick] > -15; free = ~un
r, j = cKDTree(P).query(P, k=9, workers=6); ij = np.repeat(np.arange(len(P)), 8), j[:, 1:].ravel(); W = coo_matrix((1 / (r[:, 1:].ravel() + .3), ij), (len(P),) * 2).tocsr(); W = W + W.T; L = diags(np.asarray(W.sum(1)).ravel()) - W; U_, F_ = np.flatnonzero(un), np.flatnonzero(free); A = L[U_][:, U_]; new = col.copy()
for k in range(3): new[U_, k] = cg(A, -L[U_][:, F_] @ col[F_, k], x0=np.full(len(U_), np.median(col[F_, k])), rtol=1e-5, maxiter=3000)[0]
print('places', len(P), 'under paint', len(U_), 'their colour', new[U_].mean(0).round(3), 'the skin round it', col[free].mean(0).round(3))
todo = np.flatnonzero((painted.ravel() > -20) & on.ravel()); r, j = cKDTree(P).query(pos.reshape(-1, 3)[todo] * 1000, k=6, workers=6); w = 1 / (r + .4) ** 2; w /= w.sum(1, keepdims=True); fill = (new[j] * w[..., None]).sum(1)
f = im[int(.165 * N):int(.25 * N), int(.36 * N):int(.62 * N)]; g = f / np.stack([gaussian_filter(f[..., k], 7) for k in range(3)], -1); yy, xx = np.unravel_index(todo, (N, N)); tri = lambda i, n: np.abs((i + n) % (2 * n - 2) - (n - 1)); grain = g[tri(yy, g.shape[0]), tri(xx, g.shape[1])]
soft = np.clip((painted.ravel()[todo] + 17) / 8, 0, 1)[:, None]; soft = soft * soft * (3 - 2 * soft); out = im.reshape(-1, 3).copy(); out[todo] = out[todo] * (1 - soft) + fill * grain * soft; out = out.reshape(N, N, 3)
bad = ~on
i = distance_transform_edt(bad, return_distances=False, return_indices=True); near = distance_transform_edt(bad) < 24; out = np.where((bad & near & (painted[i[0], i[1]] > -15))[..., None], out[i[0], i[1]], out)
Image.fromarray((out.clip(0, 1) * 255).round().astype('u1')).save(OUT)
