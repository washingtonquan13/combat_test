"""make_glb.py male|female -- the finished rig as a .glb for Godot, plus the numbers its helper-bone script needs (.json).
Skeleton rest = Godot's humanoid T-pose turned to our own bone lengths; the mesh stays in the A-pose it was made in, and each
bone's bind matrix takes care of the difference.  Axes: ours are Z up facing -Y, Godot's are Y up facing +Z."""
import json, os, struct, sys
import numpy as np
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', 'rig'))
import dress, fixes
from build import get
from skin import unit
OUT = os.path.join(HERE, '..', '..', '..', 'reports', 'body_lab', 'godot')
body = sys.argv[1]
rig = get(body)
C = np.array([[1, 0, 0], [0, 0, 1], [0, -1, 0]], float)          # ours -> Godot's
prof = json.load(open(OUT + '/profile.json'))
H = {b: C @ rig.H[b] for b in rig.bones}
core = [b for b in rig.bones if b not in rig.drive]
kids = {b: [k for k in core if rig.parent[k] == b] for b in core}


def mat(q):
    x, y, z, w = np.asarray(q, float) / np.linalg.norm(q)
    return np.array([[1-2*(y*y+z*z), 2*(x*y-z*w), 2*(x*z+y*w)], [2*(x*y+z*w), 1-2*(x*x+z*z), 2*(y*z-x*w)], [2*(x*z-y*w), 2*(y*z+x*w), 1-2*(x*x+y*y)]])


def quat(m):
    K = np.array([[m[0,0]-m[1,1]-m[2,2], 0, 0, 0], [m[0,1]+m[1,0], m[1,1]-m[0,0]-m[2,2], 0, 0],
                  [m[0,2]+m[2,0], m[1,2]+m[2,1], m[2,2]-m[0,0]-m[1,1], 0], [m[2,1]-m[1,2], m[0,2]-m[2,0], m[1,0]-m[0,1], np.trace(m)]]) / 3
    v = np.linalg.eigh(K)[1][:, -1]
    return v * (1 if v[3] >= 0 else -1)


def swing(a, b):                         # least turn taking direction a to b
    a, b = unit(a), unit(b)
    v, c = np.cross(a, b), a @ b
    X = np.array([[0, -v[2], v[1]], [v[2], 0, -v[0]], [-v[1], v[0], 0]])
    return np.eye(3) + X + X @ X / (1 + c)


T = {}                                   # global T-pose turn of every profile bone
def tpose(b):
    if b not in T:
        p = prof[b]['parent']
        T[b] = (tpose(p) if p in prof else np.eye(3)) @ mat(prof[b]['rot'])
    return T[b]


def aim(b):                              # where our bone points, in the A-pose
    return unit(C @ rig.axis(b))


B = {}                                   # global A-pose turn: the bind pose
for b in core:
    t = tpose(b)
    S = b[:4] if b.startswith('Left') else b[:5]
    n = b[len(S):]
    if n in ('UpperArm', 'LowerArm', 'UpperLeg', 'LowerLeg'):
        B[b] = swing(t[:, 1], aim(b)) @ t
    elif n == 'Hand':                    # both the way it points and the way the palm faces
        def basis(f, across):
            f = unit(f); a = unit(across - (across @ f) * f)
            return np.stack([a, f, np.cross(a, f)], 1)
        mid = H[S + 'MiddleProximal'] - H[b]
        ours = basis(mid, H[S + 'IndexProximal'] - H[S + 'LittleProximal'])
        B[b] = ours @ basis(t[:, 1], np.array([0, 0, 1.])).T @ t
    elif any(k in n for k in ('Thumb', 'Index', 'Middle', 'Ring', 'Little')):
        base = B[S + 'Hand'] @ tpose(S + 'Hand').T @ t
        B[b] = swing(base[:, 1], aim(b)) @ base
    else:                                # trunk, head, shoulders, feet: stand as the T-pose stands
        B[b] = t
rest = {}
for b in core:
    p = rig.parent[b]
    if p:
        rest[b] = (B[p].T @ (H[b] - H[p]), tpose(p).T @ tpose(b))
    else:
        rest[b] = (H[b], tpose(b))
for b in rig.bones:
    if b in rig.drive:
        p = rig.parent[b]
        B[b] = B[p]
        rest[b] = (B[p].T @ (H[b] - H[p]), np.eye(3))

# ---- what gets drawn: bare skin, and the test clothes as their own surface
shapes = [(n, D) for f in rig.fix for n, D in zip(f[3], f[4])]
A = fixes.smoother(rig)[0]
where = dress.cut(rig)
a, b_, t, ctri = where
def top4(W):
    o = np.argsort(-W, 1)[:, :4]
    w = np.take_along_axis(W, o, 1)
    return np.where(w > 0, o, 0).astype(np.uint16), (w / w.sum(1, keepdims=True)).astype(np.float32)
def tri(Q):
    return np.concatenate([Q[:, [0, 1, 2]], Q[:, [0, 2, 3]]])
def tnormals(V, F):
    n = np.cross(V[F[:, 1]] - V[F[:, 0]], V[F[:, 2]] - V[F[:, 0]])
    N = np.zeros_like(V)
    for k in range(3):
        np.add.at(N, F[:, k], n)
    return N / np.maximum(np.linalg.norm(N, axis=1, keepdims=True), 1e-12)
N0 = fixes.normals(rig.V, rig.Q)
LW = dress.loosen(rig, rig.W, A)           # the cloth follows the bones more evenly than the skin does
CW = LW[a] * (1 - t) + LW[b_] * t
CV = dress.shell(rig, rig.V, A, where)
CN = tnormals(CV, ctri)
surf = []
sa, sb, st, stri = dress.skin_cut(rig)
on = lambda X: X[sa] * (1 - st) + X[sb] * st
skinM, clothM = [], []
for n, D in shapes:
    skinM.append((on(D), on(fixes.normals(rig.V + D, rig.Q) - N0)))
    LD = dress.loosen(rig, D, A)
    d = LD[a] * (1 - t) + LD[b_] * t
    clothM.append((d, tnormals(CV + d, ctri) - CN))
surf.append((on(rig.V), on(N0), on(rig.W), stri, skinM, [.55, .55, .55, 1]))
surf.append((CV, CN, CW, ctri, clothM, [.05, .07, .11, 1]))

blob, views, acc = bytearray(), [], []
def put(x, kind, comp, target=None, mm=False):
    x = np.ascontiguousarray(x)
    while len(blob) % 4: blob.append(0)
    views.append({'buffer': 0, 'byteOffset': len(blob), 'byteLength': x.nbytes, **({'target': target} if target else {})})
    blob.extend(x.tobytes())
    e = {'bufferView': len(views) - 1, 'componentType': comp, 'count': len(x) if kind != 'SCALAR' else x.size, 'type': kind}
    if mm: e.update(min=x.min(0).tolist(), max=x.max(0).tolist())
    acc.append(e)
    return len(acc) - 1
f32 = lambda x: (x @ C.T).astype(np.float32)
prims, mats = [], []
for V, N, W, F, M, col in surf:
    j, w = top4(W)
    at = {'POSITION': put(f32(V), 'VEC3', 5126, 34962, True), 'NORMAL': put(f32(N), 'VEC3', 5126, 34962),
          'JOINTS_0': put(j, 'VEC4', 5123, 34962), 'WEIGHTS_0': put(w, 'VEC4', 5126, 34962)}
    tg = [{'POSITION': put(f32(d), 'VEC3', 5126, 34962, True), 'NORMAL': put(f32(n), 'VEC3', 5126, 34962)} for d, n in M]
    prims.append({'attributes': at, 'indices': put(F.astype(np.uint32).ravel(), 'SCALAR', 5125, 34963), 'material': len(mats), 'targets': tg})
    mats.append({'doubleSided': len(mats) == 1, 'pbrMetallicRoughness': {'baseColorFactor': col, 'metallicFactor': 0, 'roughnessFactor': .62}})
ibm = []
for b in rig.bones:
    M = np.eye(4); M[:3, :3] = B[b].T; M[:3, 3] = -B[b].T @ H[b]
    ibm.append(M.T)
ibm = put(np.array(ibm, np.float32).reshape(-1, 16), 'MAT4', 5126)
nodes = [{'name': b, 'translation': rest[b][0].tolist(), 'rotation': quat(rest[b][1]).tolist()} for b in rig.bones]
for i, b in enumerate(rig.bones):
    if rig.parent[b]:
        nodes[rig.bones.index(rig.parent[b])].setdefault('children', []).append(i)
root = [i for i, b in enumerate(rig.bones) if not rig.parent[b]]
nodes.append({'name': 'Body', 'mesh': 0, 'skin': 0})
g = {'asset': {'version': '2.0', 'generator': 'body_lab'}, 'scene': 0, 'scenes': [{'nodes': root + [len(nodes) - 1]}], 'nodes': nodes,
     'meshes': [{'name': 'Body', 'primitives': prims, 'extras': {'targetNames': [n for n, _ in shapes]}, 'weights': [0] * len(shapes)}],
     'skins': [{'joints': list(range(len(rig.bones))), 'inverseBindMatrices': ibm}], 'materials': mats,
     'accessors': acc, 'bufferViews': views, 'buffers': [{'byteLength': len(blob)}]}
js = json.dumps(g).encode(); js += b' ' * (-len(js) % 4); blob += b'\0' * (-len(blob) % 4)
with open(f'{OUT}/{body}.glb', 'wb') as f:
    f.write(struct.pack('<III', 0x46546C67, 2, 28 + len(js) + len(blob)))
    f.write(struct.pack('<II', len(js), 0x4E4F534A) + js + struct.pack('<II', len(blob), 0x004E4942) + blob)

# ---- numbers for body_helpers.gd, in Godot's axes; "source" turns are measured from the A-pose, relative to the source's parent
L = lambda v: [float(x) for x in v]
helpers = []
for b, (src, f) in rig.drive.items():
    half = f == 'half'
    helpers.append({'bone': b, 'parent': rig.parent[b], 'source': src, 'swing': half or 'UpperArm' in b, 'half': half,
                    'twist': 0 if half else float(f), 'axis': L(C @ rig.axis(src if half else b)), 'head': L(H[b]),
                    'push': L(C @ rig.push.get(b, np.zeros(3)))})
fx = [{'source': f[0], 'axis': L(C @ rig.axis(f[0])), 'dirs': [L(C @ d) for d in f[1]], 'inverse': f[2].tolist(), 'shapes': f[3]} for f in rig.fix]
low = float(rig.V[:, 2].min())
# a test pose worked out here, so the Godot script can be checked against this code point for point
import poses
chk = {}
for p in ('squat', 'strike'):
    P = poses.make(rig, p); Gs = rig.solve(P)
    chk[p] = {'bones': {b: [L((C @ Gs[b][0] @ C.T).T.ravel()), L(C @ Gs[b][1])] for b in rig.bones},
              'shapes': {n: float(v) for f in rig.fix for n, v in zip(f[3], fixes.amounts(f, P.get(f[0], np.eye(3)), rig.axis(f[0])))}}
json.dump({'hips': float(H['Hips'][1]), 'width': float(fixes.WIDTH), 'helpers': helpers, 'fixes': fx, 'check': chk}, open(f'{OUT}/{body}.json', 'w'))
print(body, len(rig.bones), 'bones', [len(s[0]) for s in surf], 'points', len(shapes), 'shapes', round(os.path.getsize(f'{OUT}/{body}.glb') / 1e6, 1), 'MB, lowest', round(low, 4))
for b in ('LeftHand', 'LeftUpperArm', 'LeftIndexProximal', 'LeftThumbMetacarpal', 'LeftUpperLeg'):
    print(b, 'turn from T', round(np.degrees(np.arccos(np.clip((np.trace(B[b] @ tpose(b).T) - 1) / 2, -1, 1)))), np.round(B[b][:, 1], 2))
