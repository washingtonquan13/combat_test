"""step2.py -- bend test for the assembled harpy: six poses, seam and knee numbers against the plain female, grey pictures
from raster.py, posed meshes as .npz (V, Q) and one contact sheet, all in reports/body_lab/parts/harpy_step2/.
stand / crouch / step / grab / strike are harpy/pose_leg.py's poses, rewritten as our rig's pose tables; squat is poses.py's own."""
import _quiet
import os
import numpy as np
from PIL import Image, ImageDraw
from _quiet import PARTS
import assemble, build, fixes, poses
from raster import render
from skin import rot, unit
OUT = f'{PARTS}/harpy_step2'
os.makedirs(OUT, exist_ok=True)
TOES = (('In', 3, 1), ('Mid', 4, 0), ('Out', 3, -1), ('Back', 2, 0))


def table(r, name):
    """pose_leg.py turned world-axis turns about each bone's head; with every turn about X these are the same tables."""
    P, lean = {}, [0]

    def body(deg):
        lean[0] = deg
        P['Hips'], P['Spine'], P['Neck'] = rot('X', deg), rot('X', -deg * .25), rot('X', -deg * .5)

    def leg(S, thigh, shin, foot):
        P[S + 'UpperLeg'], P[S + 'LowerLeg'], P[S + 'Foot'] = rot('X', thigh - lean[0]), rot('X', shin - thigh), rot('X', foot - shin)

    def toes(S, curl, claw=0, spread=0, back=None):
        for t, c, k in TOES:
            ch = [b for b in r.bones if b.startswith(S + t) and b[len(S + t):].isdigit()]
            d = r.H[ch[-1]] - r.H[ch[0]]           # joint centres, as pose_leg.py
            d = unit(d * (1, 1, 0))
            ax = np.cross(d, (0, 0, -1))
            for i in range(1, c + 2):
                R = rot('Z', spread * k * (-1 if S == 'Left' else 1)) if i == 1 and spread and k else np.eye(3)
                P[f'{S}{t}{i}'] = R @ rot(ax, claw if i == c + 1 else back if t == 'Back' and back is not None else curl)

    if name == 'squat':
        return poses.make(r, 'squat')
    if name == 'stand':
        body(6)
        for S in ('Left', 'Right'):
            leg(S, -27, 30, 0)
    elif name == 'crouch':
        body(34)
        for S in ('Left', 'Right'):
            leg(S, -56, 52, 0)
    elif name == 'step':
        body(8)
        leg('Left', -38, 10, 0)
        leg('Right', 4, 44, 26)
        for t in ('In1', 'Mid1', 'Out1'):
            P['Right' + t] = rot('X', -26)
    elif name == 'grab':
        body(6)
        leg('Right', -27, 30, 0)
        leg('Left', -84, -2, 22)
        toes('Left', 42, 24, 0, 48)
    elif name == 'strike':
        body(-6)
        leg('Right', -18, 26, 0)
        leg('Left', -76, -40, -44)
        toes('Left', -16, 10, 12)
    return P


def edges(Q):
    e = np.sort(np.stack([Q, np.roll(Q, -1, 1)], 2).reshape(-1, 2), 1)
    return np.unique(e, axis=0)


def lap_n(X, Q, E, idx):                     # how far each vertex sits out from its neighbours' middle, along its normal
    N = fixes.normals(X, Q)
    s = np.zeros_like(X); c = np.zeros(len(X))
    np.add.at(s, E[:, 0], X[E[:, 1]]); np.add.at(s, E[:, 1], X[E[:, 0]])
    np.add.at(c, E[:, 0], 1); np.add.at(c, E[:, 1], 1)
    return ((X[idx] - s[idx] / c[idx, None]) * N[idx]).sum(1)


def crumple(X, Q, faces, A):                 # check.py's two numbers: faces turned inside out, edges folded past 60 degrees
    n = np.cross(X[Q[:, 2]] - X[Q[:, 0]], X[Q[:, 3]] - X[Q[:, 1]])
    n /= np.linalg.norm(n, axis=1, keepdims=True)
    s = fixes.normals(fixes.relax(X, A, 12), Q)
    bad = ((n * s[Q].mean(1)).sum(1) < 0) & faces
    E = {}
    for i in np.nonzero(faces)[0]:
        q = Q[i]
        for k in range(4):
            E.setdefault((min(q[k], q[k - 1]), max(q[k], q[k - 1])), []).append(i)
    P2 = np.array([v for v in E.values() if len(v) == 2])
    ang = np.degrees(np.arccos(np.clip((n[P2[:, 0]] * n[P2[:, 1]]).sum(1), -1, 1)))
    return int(bad.sum()), int((ang > 60).sum())


plain = build.get('female')
r = assemble.get('female', ['harpy_legs'])
nk, keep = r.n_keep, r.keep
E, Eh = edges(r.Q), edges(plain.Q)
Ar, Ah = fixes.smoother(r)[0], fixes.smoother(plain)[0]
# seam band: edges with both ends within 4 cm of a ring vertex; knee region: within 12 cm of the knee joint
num = np.full(len(plain.V), -1); num[keep] = np.arange(nk)
ring_k = np.concatenate([rg for rg, _, _ in r.rings])
ring_b = keep[ring_k]
dist = lambda V, idx: np.min(np.linalg.norm(V[:, None] - V[idx][None], axis=2), 1)
band_r = dist(r.V, ring_k) < .04
band_h = dist(plain.V, ring_b) < .04
Eb_r, Eb_h = E[band_r[E].all(1)], Eh[band_h[Eh].all(1)]
knee = lambda R: np.minimum(np.linalg.norm(R.V - R.H['LeftLowerLeg'], axis=1), np.linalg.norm(R.V - R.H['RightLowerLeg'], axis=1)) < .12
kf_r, kf_h = knee(r)[r.Q].all(1), knee(plain)[plain.Q].all(1)
seam_f = band_r[r.Q].all(1)
L0r, L0h = np.linalg.norm(np.diff(r.V[Eb_r], axis=1)[:, 0], axis=1), np.linalg.norm(np.diff(plain.V[Eb_h], axis=1)[:, 0], axis=1)
d0r, d0h = lap_n(r.V, r.Q, E, ring_k), lap_n(plain.V, plain.Q, Eh, ring_b)
print(f'seam band: {len(Eb_r)} harpy edges, {len(Eb_h)} human edges; ring {len(ring_k)} vertices; knee faces {kf_r.sum()} harpy, {kf_h.sum()} human')
print('%-7s | %-36s | %-30s | %-32s' % ('pose', 'seam stretch min..max (human)', 'ring dent change mm (human)', 'knee crumpled/edges>60 harpy|human'))
grey = np.where(r.part_quads & np.r_[np.zeros(len(r.Q) - len(r.part_claw), bool), r.part_claw], .55, .78)
np.savez(f'{OUT}/rest.npz', V=r.V, Q=r.Q, claw=grey < .7)
tiles = []
for name in ('stand', 'crouch', 'step', 'grab', 'strike', 'squat'):
    P = table(r, name)
    X, Xh = r.pose(P), plain.pose(P)
    diff_kept = abs(X[:nk] - Xh[keep]).max()
    Lr, Lh = np.linalg.norm(np.diff(X[Eb_r], axis=1)[:, 0], axis=1) / L0r, np.linalg.norm(np.diff(Xh[Eb_h], axis=1)[:, 0], axis=1) / L0h
    dr, dh = abs(lap_n(X, r.Q, E, ring_k) - d0r).max() * 1000, abs(lap_n(Xh, plain.Q, Eh, ring_b) - d0h).max() * 1000
    kr, kh = crumple(X, r.Q, kf_r, Ar), crumple(Xh, plain.Q, kf_h, Ah)
    sc = crumple(X, r.Q, seam_f, Ar)
    print('%-7s | %+5.1f%%..%+5.1f%% (%+5.1f%%..%+5.1f%%)  | %5.2f (%5.2f)                  | %d/%d | %d/%d   kept vs human %.0e, seam crumpled %d/%d'
          % (name, (Lr.min() - 1) * 100, (Lr.max() - 1) * 100, (Lh.min() - 1) * 100, (Lh.max() - 1) * 100, dr, dh, *kr, *kh, diff_kept, *sc))
    X = X - (0, 0, X[:, 2].min())
    np.savez(f'{OUT}/{name}.npz', V=X, Q=r.Q, claw=grey < .7)
    low = X[:, 2] < X[:, 2].min() + 1.0
    c = (X[low].min(0) + X[low].max(0)) / 2
    size = max(np.ptp(X[low], 0).max() * 1.08, .9)
    row = []
    for view, v in (('front', (0, -1, 0)), ('side', (1, 0, 0)), ('q', (.85, -.55, .15))):
        im = render(X, r.Q, c, v, size, px=560, aspect=600 / 560, grey=grey)
        im.save(f'{OUT}/{name}_{view}.png')
        ImageDraw.Draw(im).text((8, 6), f'{name} {view}', fill=(40, 40, 40))
        row.append(im)
    tiles.append(row)
w, h = tiles[0][0].size
sheet = Image.new('RGB', (3 * w, len(tiles) * h), (238, 238, 238))
for i, row in enumerate(tiles):
    for j, im in enumerate(row):
        sheet.paste(im, (j * w, i * h))
sheet.save(f'{OUT}/sheet.png')
print('sheet', sheet.size, f'{OUT}/sheet.png')
