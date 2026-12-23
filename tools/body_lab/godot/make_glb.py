"""make_glb.py male|female [fine] [harpy] -- the finished rig as a .glb for Godot, plus the numbers its helper-bone script needs (.json).
Skeleton rest = Godot's humanoid T-pose turned to our own bone lengths; the mesh stays in the A-pose it was made in, and each
bone's bind matrix takes care of the difference.  "harpy": the female with the harpy parts grafted on (parts/assemble.py), written as
female_harpy.glb; her extra wing and feather bones have no T-pose of their own, so they rest where they were made, turned as their parent is.
Axes: ours are Z up facing -Y, Godot's are Y up facing +Z."""
import json, os, struct, sys
import numpy as np
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', 'rig'))
import dress, fixes
from build import get
from skin import unit
OUT = os.path.join(HERE, '..', '..', '..', 'reports', 'body_lab', 'godot')
body = sys.argv[1]
NAME = body + ('_harpy' if 'harpy' in sys.argv else '')
rig = get(body)
plain = rig                                # the cloth is always worked out on the plain body
HARPY = 'harpy' in sys.argv
if HARPY:
    sys.path.insert(0, os.path.join(HERE, '..', 'parts'))
    import assemble
    from paint_parts import PARTSET
    rig = assemble.get(body, PARTSET)
C = np.array([[1, 0, 0], [0, 0, 1], [0, -1, 0]], float)          # ours -> Godot's
prof = json.load(open(OUT + '/profile.json'))
H = {b: C @ rig.H[b] for b in rig.bones}
core = [b for b in rig.bones if b not in rig.drive and b in prof]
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
    if n in ('Shoulder', 'UpperArm', 'LowerArm', 'UpperLeg', 'LowerLeg'):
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
    else:                                # trunk, head, feet: stand as the T-pose stands
        B[b] = t
# The bodies were sculpted leaning back a little, and clips turn a body from its rest: taken as it was made, every clip leaned
# back by as much.  So the trunk is stood up to the line from hips to neck of a motion-capture skeleton at rest (Motifect's),
# and carries the collarbones with it.  Neck and head keep their own turn, so the face stays level.
UPRIGHT = -1.72                          # degrees the neck stands forward of the hips there; ours were 5 back (man), 4 (woman)
line = H['Neck'] - H['Hips']
LEAN = np.radians(UPRIGHT) - np.arctan2(line[2], line[1])
stand = np.array([[1, 0, 0], [0, np.cos(LEAN), -np.sin(LEAN)], [0, np.sin(LEAN), np.cos(LEAN)]])
print('trunk stood up by %.1f degrees' % np.degrees(LEAN))
for b in ('Hips', 'Spine', 'Chest', 'UpperChest', 'LeftShoulder', 'RightShoulder'):
    t = tpose(b)
    B[b] = B[b] @ t.T @ stand.T @ t
rest = {}
for b in core:
    p = rig.parent[b]
    if p:
        rest[b] = (B[p].T @ (H[b] - H[p]), tpose(p).T @ tpose(b))
    else:
        rest[b] = (H[b], tpose(b))
for b in rig.bones:
    if b in rig.drive or b not in prof:
        p = rig.parent[b]
        B[b] = B[p]
        rest[b] = (B[p].T @ (H[b] - H[p]), np.eye(3))

# ---- what gets drawn: skin, eyes and lid edges, and the test clothes, each as its own surface
shapes = [(n, D) for f in rig.fix for n, D in zip(f[3], f[4])]
A = fixes.smoother(plain)[0]
where = dress.cut(plain)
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
LW = dress.loosen(plain, plain.W, A)         # the cloth follows the bones more evenly than the skin does
CW = np.zeros((len(a), len(rig.bones))); CW[:, :len(plain.bones)] = LW[a] * (1 - t) + LW[b_] * t
CV = dress.shell(plain, plain.V, A, where)
CN = tnormals(CV, ctri)
BRIEFS_Z = 1.09                            # harpy: the shorts cut off above their waistband (the feather coat covers the hips), and the
if HARPY:                                  # top's back panel taken out so the wing roots show -- as parts/live_harpy.py shows her
    tn = np.cross(CV[ctri[:, 1]] - CV[ctri[:, 0]], CV[ctri[:, 2]] - CV[ctri[:, 0]])
    tn /= np.linalg.norm(tn, axis=1, keepdims=True) + 1e-12
    ctri = ctri[~((CV[ctri][:, :, 2].max(1) < BRIEFS_Z) | ((CV[ctri][:, :, 2].mean(1) > 1.0) & (tn[:, 1] > .2)))]
# skin: one surface per painted sheet, points split where the sheet has a seam; the under-eye easing from lids.py goes on top of the base
SKIN = os.path.join(HERE, '..', '..', '..', 'reports', 'body_lab', 'skin')
uv, lids = np.load(SKIN + '/uv.npy').astype(float), np.load(f'{SKIN}/{body}_lids.npz')
fill, cover = lids['fill'], dress.cover(plain)
if HARPY:                                  # her own quads: the kept base quads with their skin UVs, then the parts on tiles 10-13
    keepq = np.isin(np.arange(len(plain.V)), rig.keep)[plain.Q].all(1)
    uv = np.concatenate([uv[keepq], rig.part_uv])
    pad = lambda x: np.concatenate([x[rig.keep], np.zeros((len(rig.V) - rig.n_keep,) + x.shape[1:])])
    fill, cover = pad(fill), pad(cover)
    bare = (rig.V[:, 2] < BRIEFS_Z + .01) | (N0[:, 1] > .2)    # no cloth left over the hips, nor over the back
    cover = np.where(bare, 0, cover)
VF = rig.V + fill; NF = fixes.normals(VF, rig.Q)
tile = np.floor(uv.mean(1)[:, 0]).astype(int); uv[:, :, 0] -= tile[:, None]
hidden = (cover[rig.Q] > .004).all(1)
moves = [(D, fixes.normals(rig.V + D, rig.Q) - N0) for _, D in shapes]
if 'fine' in sys.argv:                     # close-up version: every quad split in four, new points lifted onto the curve so outlines are round
    Q = rig.Q; e = np.sort(np.stack([Q, np.roll(Q, -1, 1)], 2).reshape(-1, 2), 1)
    E, inv, used = np.unique(e, axis=0, return_inverse=True, return_counts=True); inv = inv.reshape(-1, 4) + len(VF)
    def up(X): return np.concatenate([X, X[E].mean(1), X[Q].mean(1)])
    def lift(ids, share):                  # half the gap to the neighbours' tangent planes is exact on a circle
        mid = VF[ids].mean(1)
        return (((VF[ids] - mid[:, None]) * NF[ids]).sum(2, keepdims=True) * NF[ids]).mean(1) * share[:, None]
    bend = (NF[E[:, 0]] * NF[E[:, 1]]).sum(1)
    VF2 = up(VF)
    VF2[len(VF):len(VF) + len(E)] += lift(E, .5 * (used == 2) * np.clip(bend / .5, 0, 1))
    VF2[len(VF) + len(E):] += lift(Q, np.full(len(Q), .5))
    mid = len(VF) + len(E) + np.arange(len(Q)); before = np.roll(inv, 1, 1)
    Q2 = np.stack([Q, inv, np.repeat(mid[:, None], 4, 1), before], 2).reshape(-1, 4)
    c = uv.mean(1, keepdims=True).repeat(4, 1); h = (uv + np.roll(uv, -1, 1)) / 2
    uv = np.stack([uv, h, c, np.roll(h, 1, 1)], 2).reshape(-1, 4, 2)
    tile4, hidden = np.repeat(tile, 4), np.repeat(hidden, 4)
    n = up(NF); NF = n / (np.linalg.norm(n, axis=1, keepdims=True) + 1e-12); VF = VF2
    skin_W, moves = up(rig.W), [(up(D), up(N)) for D, N in moves]
else:
    Q2, tile4, skin_W = rig.Q, tile, rig.W
surf = []                                  # name, points, normals, weights, triangles, moves, sheet position, tint
SHEETS = ((0, 'head'), (1, 'torso'), (2, 'arms'), (3, 'legs'), (7, 'mouth'))
if HARPY:
    SHEETS += ((10, 'harpy_legs'), (11, 'harpy_feather'), (12, 'harpy_talon'), (13, 'harpy_wing'))
for k, name in SHEETS:
    f = (tile4 == k) & ~hidden
    key = np.concatenate([Q2[f].reshape(-1, 1), np.round(uv[f].reshape(-1, 2) * 2 ** 20)], 1).astype(np.int64)
    u, q = np.unique(key, axis=0, return_inverse=True); i = u[:, 0]
    surf.append((name, VF[i], NF[i], skin_W[i], tri(q.reshape(-1, 4)), [(D[i], N[i]) for D, N in moves], u[:, 1:] / 2 ** 20 * [1, -1] + [0, 1], None))
# eyes: the clear-cover mesh from lids.py drawn as the eye itself. Its sheet position is the direction on the ball (middle = straight
# ahead, edge = 90 degrees), its normal points out from the ball's middle, its tint is the soft shadow of the lids
for side, sg in (('left', 1), ('right', -1)):
    ball = rig.V[np.unique(rig.Q[(tile == 4) & (rig.V[rig.Q][:, :, 0].mean(1) * sg > 0)])]
    mid = (ball.min(0) + ball.max(0)) / 2; mid[1] = ball[:, 1].max() - np.ptp(ball[:, 0]) / 2
    for part, name in (('cover', 'eye_' + side), ('rim', 'lid_' + side)):
        P, F = lids[f'{side}_{part}'], tri(lids[f'{side}_{part}_f'])
        F = F[(F[:, 0] != F[:, 1]) & (F[:, 1] != F[:, 2]) & (F[:, 0] != F[:, 2])]
        out = P - mid; out /= np.linalg.norm(out, axis=1, keepdims=True)
        flip = (np.cross(P[F[:, 1]] - P[F[:, 0]], P[F[:, 2]] - P[F[:, 0]]) * out[F[:, 0]]).sum(1) < 0
        if part == 'cover': F[flip] = F[flip][:, ::-1]
        elif flip.mean() > .5: F = F[:, ::-1]
        at = np.arccos(np.clip(-out[:, 1], -1, 1)) / np.pi; away = np.hypot(out[:, 0], out[:, 2]) + 1e-9
        W = np.zeros((len(P), len(rig.bones))); W[:, rig.bones.index('Head')] = 1
        surf.append((name, P, out if part == 'cover' else tnormals(P, F), W, F, [(0 * P, 0 * P)] * len(shapes),
                     np.stack([.5 + at * out[:, 0] / away, .5 - at * out[:, 2] / away], 1), lids[f'{side}_{part}_c'][:, :3]))
clothM = []
for n, D in shapes:
    if HARPY:                              # her shapes back onto the plain body's points, where the cloth was worked out
        Db = np.zeros_like(plain.V); Db[rig.keep] = D[:rig.n_keep]; D = Db
    LD = dress.loosen(plain, D, A)
    d = LD[a] * (1 - t) + LD[b_] * t
    clothM.append((d, tnormals(CV + d, ctri) - CN))
surf.append(('cloth', CV, CN, CW, ctri, clothM, CV[:, [0, 2]], None))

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
for name, V, N, W, F, M, at_uv, tint in surf:
    j, w = top4(W)
    at = {'POSITION': put(f32(V), 'VEC3', 5126, 34962, True), 'NORMAL': put(f32(N), 'VEC3', 5126, 34962),
          'JOINTS_0': put(j, 'VEC4', 5123, 34962), 'WEIGHTS_0': put(w, 'VEC4', 5126, 34962)}
    if at_uv is not None: at['TEXCOORD_0'] = put(at_uv.astype(np.float32), 'VEC2', 5126, 34962)
    if name.startswith('eye'):              # the sideways direction along the ball, so the eye shader knows which way the eye faces
        across = np.eye(3)[0] - N * N[:, :1]; across /= np.linalg.norm(across, axis=1, keepdims=True) + 1e-9
        at['TANGENT'] = put(np.concatenate([f32(across), np.ones((len(across), 1), np.float32)], 1), 'VEC4', 5126, 34962)
    if tint is not None: at['COLOR_0'] = put(tint.astype(np.float32), 'VEC3', 5126, 34962)
    tg = [{'POSITION': put(f32(d), 'VEC3', 5126, 34962, True), 'NORMAL': put(f32(n), 'VEC3', 5126, 34962)} for d, n in M]
    prims.append({'attributes': at, 'indices': put(F.astype(np.uint32).ravel(), 'SCALAR', 5125, 34963), 'material': len(mats), 'targets': tg})
    mats.append({'name': name, 'doubleSided': name in ('cloth', 'harpy_feather'), 'pbrMetallicRoughness': {'baseColorFactor': [.05, .07, .11, 1] if name == 'cloth' else [.6, .37, .29, 1], 'metallicFactor': 0, 'roughnessFactor': .62}})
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
with open(f'{OUT}/{NAME}.glb', 'wb') as f:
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
json.dump({'hips': float(H['Hips'][1]), 'width': float(fixes.WIDTH), 'helpers': helpers, 'fixes': fx, 'check': chk}, open(f'{OUT}/{NAME}.json', 'w'))
print(body, len(rig.bones), 'bones', {s[0]: len(s[1]) for s in surf}, 'points', len(shapes), 'shapes', round(os.path.getsize(f'{OUT}/{NAME}.glb') / 1e6, 1), 'MB, lowest', round(low, 4))
for b in ('LeftHand', 'LeftUpperArm', 'LeftIndexProximal', 'LeftThumbMetacarpal', 'LeftUpperLeg'):
    print(b, 'turn from T', round(np.degrees(np.arccos(np.clip((np.trace(B[b] @ tpose(b).T) - 1) / 2, -1, 1)))), np.round(B[b][:, 1], 2))
