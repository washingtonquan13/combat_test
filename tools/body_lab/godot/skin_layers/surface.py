"""Reads the skin of a head or body .glb and says, for every pixel of a skin sheet, where on the 3D body it lies."""
import json, struct
import numpy as np
from scipy import ndimage as nd
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components

KINDS = {5121: 'u1', 5123: 'u2', 5125: 'u4', 5126: 'f4'}
WIDE = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4}


def load(path):
    """Every surface of a .glb by material name -> dict(P, N, UV, F)."""
    raw = open(path, 'rb').read()
    n = struct.unpack('<I', raw[12:16])[0]
    j, body = json.loads(raw[20:20 + n]), raw[28 + n:]

    def get(i):
        a = j['accessors'][i]; v = j['bufferViews'][a['bufferView']]; t = np.dtype(KINDS[a['componentType']]); w = WIDE[a['type']]
        at, step = v.get('byteOffset', 0) + a.get('byteOffset', 0), v.get('byteStride') or t.itemsize * w
        rows = np.lib.stride_tricks.as_strided(np.frombuffer(body, 'u1', offset=at)[:step * a['count']] if step * a['count'] + at <= len(body) else np.frombuffer(body, 'u1', offset=at), (a['count'], t.itemsize * w), (step, 1))
        return np.ascontiguousarray(rows).view(t).reshape(-1, w)
    out = {}
    for m in j['meshes']:
        for p in m['primitives']:
            a = p['attributes']
            out[j['materials'][p['material']]['name']] = dict(P=get(a['POSITION']).astype('f8'), N=get(a['NORMAL']).astype('f8'), UV=get(a['TEXCOORD_0']).astype('f8'), F=get(p['indices']).reshape(-1, 3).astype(int))
    return out


def placed(part, place):
    """A head surface moved into the body's space; `place` is the head folder's body.json."""
    B, o = np.array(place['basis']).reshape(3, 3), np.array(place['origin'])
    return dict(part, P=part['P'] @ B + o, N=part['N'] @ B)


def loops(part):
    """Open edges of a surface, as rings of points: the eye openings, the mouth, the neck."""
    key = np.unique(np.round(part['P'], 6), axis=0, return_inverse=True)[1].ravel()
    F = key[part['F']]
    E = np.concatenate([F[:, [0, 1]], F[:, [1, 2]], F[:, [2, 0]]])
    u, i, c = np.unique(np.sort(E, 1), axis=0, return_index=True, return_counts=True)
    B = E[i[c == 1]]
    lab = connected_components(coo_matrix((np.ones(len(B)), B.T), shape=(key.max() + 1,) * 2), directed=False)[1]
    first = np.zeros(key.max() + 1, int); first[key] = np.arange(len(key))
    rings = []
    for l in np.unique(lab[B[:, 0]]):
        b = B[lab[B[:, 0]] == l]; nxt = dict(b.tolist()); start = b[0, 0]; ring = [start]
        while (k := nxt.get(ring[-1])) is not None and k != start and len(ring) <= len(b):
            ring.append(k)
        rings.append(first[ring])
    return sorted(rings, key=len, reverse=True)


def sheet(part, size, pad=16):
    """-> P, N (size, size, 3) and mask of drawn pixels. `pad` pixels round every island copy the nearest skin, so no edge shows."""
    P, N, on = np.zeros((size, size, 3), 'f4'), np.zeros((size, size, 3), 'f4'), np.zeros((size, size), bool)
    uv = part['UV'] * size - .5
    for f in part['F']:
        p = uv[f]
        lo, hi = np.maximum(np.floor(p.min(0)).astype(int), 0), np.minimum(np.ceil(p.max(0)).astype(int) + 1, size)
        a, b = p[1] - p[0], p[2] - p[0]; den = a[0] * b[1] - a[1] * b[0]
        if (hi <= lo).any() or abs(den) < 1e-12:
            continue
        x, y = np.meshgrid(np.arange(lo[0], hi[0]), np.arange(lo[1], hi[1]))
        u = ((x - p[0, 0]) * b[1] - (y - p[0, 1]) * b[0]) / den; v = (a[0] * (y - p[0, 1]) - a[1] * (x - p[0, 0])) / den
        m = (u >= -1e-4) & (v >= -1e-4) & (u + v <= 1 + 1e-4)
        w = np.stack([1 - u[m] - v[m], u[m], v[m]], 1)
        P[y[m], x[m]] = w @ part['P'][f]; N[y[m], x[m]] = w @ part['N'][f]; on[y[m], x[m]] = True
    d, i = nd.distance_transform_edt(~on, return_indices=True)
    near = (d > 0) & (d <= pad)
    P[near], N[near] = P[i[0][near], i[1][near]], N[i[0][near], i[1][near]]
    N /= np.maximum(np.linalg.norm(N, axis=-1, keepdims=True), 1e-9)
    return P, N, on | near
