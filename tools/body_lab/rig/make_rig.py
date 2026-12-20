"""make_rig.py SRC HUMANS -- one shared skeleton for both base humans.  Run with python -X utf8 -I.
Joint positions and starting weights are the source's own (CC0, rig_src/*mixamo.npz), so each bone sits inside each body;
bones carry Godot's SkeletonProfileHumanoid names.  Arm twist bones are ours.  Writes HUMANS/<body>_rig.npz."""
import sys
import numpy as np
SRC, OUT = sys.argv[1:3]
load = lambda p: np.load(p, allow_pickle=False)
base = load(SRC + '/Default.npy')
w = load(SRC + '/rig_src/weights_mixamo.npz')
j = load(SRC + '/rig_src/joints_Mixamo.npz')
names = lambda z: [s.decode() for s in z['names'].item().split(b'\0')]
NAME = {'Hips': 'Hips', 'Spine': 'Spine', 'Spine1': 'Chest', 'Spine2': 'UpperChest', 'Neck': 'Neck', 'Head': 'Head'}
PARENT = {'Hips': None, 'Spine': 'Hips', 'Chest': 'Spine', 'UpperChest': 'Chest', 'Neck': 'UpperChest', 'Head': 'Neck'}
for S in ('Left', 'Right'):
    part = {'Shoulder': 'Shoulder', 'Arm': 'UpperArm', 'ForeArm': 'LowerArm', 'Hand': 'Hand',
            'UpLeg': 'UpperLeg', 'Leg': 'LowerLeg', 'Foot': 'Foot', 'ToeBase': 'Toes'}
    up = {'Shoulder': 'UpperChest', 'UpperArm': S + 'Shoulder', 'LowerArm': S + 'UpperArm', 'Hand': S + 'LowerArm',
          'UpperLeg': 'Hips', 'LowerLeg': S + 'UpperLeg', 'Foot': S + 'LowerLeg', 'Toes': S + 'Foot'}
    for f in ('Thumb', 'Index', 'Middle', 'Ring', 'Pinky'):
        seg = ('Metacarpal', 'Proximal', 'Distal') if f == 'Thumb' else ('Proximal', 'Intermediate', 'Distal')
        out = 'Little' if f == 'Pinky' else f
        for k, g in enumerate(seg):
            part[f'Hand{f}{k + 1}'] = out + g
            up[out + g] = S + (out + seg[k - 1] if k else 'Hand')
    NAME.update({S + a: S + b for a, b in part.items()})
    PARENT.update({S + a: b for a, b in up.items()})
BONES = list(PARENT)                     # every parent comes before its children
src_bone = {v: k for k, v in NAME.items()}


def spread(z):                           # name -> (vertex indices, weights)
    end = np.cumsum(z['cnt'].astype(int))
    return {n.split(':')[1]: (z['idx'][e - c:e], z['weights'][e - c:e].astype(float)) for n, e, c in zip(names(z), end, z['cnt'].astype(int))}


WS, JS = spread(w), spread(j)
for body in ('male', 'female'):
    z = load(f'{OUT}/{body}_layers.npz')
    full = base.copy()
    for k, a in zip(z['names'], z['weights']):
        m = load(f'{SRC}/shapes/{k}.npz')
        full[m['idx']] += a * m['delta']
    full = (full + z['smoothing'] - (0, 0, float(z['floor']))) * float(z['scale'])
    V = load(f'{OUT}/{body}.npz')['V']
    assert abs(full[z['keep']] - V).max() < 1e-6

    def joint(n):
        i, a = JS[n]
        return (full[i] * a[:, None]).sum(0) / a.sum()
    H, T = {}, {}
    for b in BONES:
        s = src_bone[b]
        T[b] = joint(s + '_tail')
        H[b] = joint(s + '_head') if s + '_head' in JS else T[PARENT[b]]
    W = np.zeros((len(base), len(BONES)))
    for k, b in enumerate(BONES):
        i, a = WS[src_bone[b]]
        W[i, k] = a
    W = W[z['keep']]
    # exact left/right symmetry for the skeleton
    for b in BONES:
        if b.startswith('Left'):
            r = 'Right' + b[4:]
            for D in (H, T):
                D[b] = (D[b] + D[r] * (-1, 1, 1)) / 2
                D[r] = D[b] * (-1, 1, 1)
        elif not b.startswith('Right'):
            H[b][0] = T[b][0] = 0
    miss = W.sum(1) < 1e-6
    print(body, 'bones', len(BONES), 'unweighted', miss.sum(), 'max influences', (W > 1e-4).sum(1).max(), 'sum', W.sum(1).min().round(3), W.sum(1).max().round(3))
    if miss.any():
        print('  unweighted z range', V[miss].min(0).round(3), V[miss].max(0).round(3))
    for b in BONES:
        if not b.startswith('Right') and not any(f in b for f in ('Thumb', 'Index', 'Middle', 'Ring', 'Little')):
            print('  ', b, H[b].round(3), T[b].round(3))
    np.savez(f'{OUT}/{body}_rig.npz', bones=BONES, parents=[PARENT[b] or '' for b in BONES],
             head=np.array([H[b] for b in BONES]), tail=np.array([T[b] for b in BONES]), W=W.astype(np.float32))
