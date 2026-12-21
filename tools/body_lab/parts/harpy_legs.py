"""harpy_legs.py [female] -- the recipe for the 'harpy_legs' part: bird shins, feet and talons below the knee.
The shape itself is the concept-B builder, harpy/make_leg_b.py, run unchanged (it only reads the base body); this recipe
turns its output into a part file, reports/body_lab/parts/{body}_harpy_legs.npz:
  ring_Left / ring_Right   closed loop of base vertex numbers where the part joins the body, one per side
  drop                     base vertex numbers the part removes
  V                        the new vertices
  Q                        new quads: a number below base_n is a BASE vertex, base_n + k is new vertex k
  W, W_bones               cage weights of the new vertices, over full bone names
  add_*                    new bones (name, parent, head, tail);  move_*  humanoid bones whose head/tail the part moves
  uv                       per quad corner, in UDIM tile 10 (u in [10, 11)) -- a plain placeholder projection for now
  claw                     per new quad: True where it is claw, not skin
The female coordinates are hard-coded in the cage (make_leg_b.py); female only for now."""
import _quiet
import os, runpy, sys
import numpy as np
from _quiet import LAB, REPORTS, PARTS
TILE = 10
SIDES = ((1, 'Left'), (-1, 'Right'))
TOES = ('In', 'Mid', 'Out', 'Back', 'Spur')      # make_leg_b.py's SEG: In 3, Mid 4, Out 3, Back 2, Spur 1, each + a claw bone


def make(body='female'):
    assert body == 'female', 'the harpy cage is drawn on the female; the male comes after approval'
    src = f'{REPORTS}/humans/{body}.npz'
    tmp = f'{PARTS}/{body}_harpy_legs_src.npz'
    argv = sys.argv
    sys.argv = ['make_leg_b.py', src, tmp]
    try:
        g = runpy.run_path(os.path.join(LAB, 'harpy', 'make_leg_b.py'), run_name='__main__')
    finally:
        sys.argv = argv
    H = np.load(src)['V']
    base_n = len(H)
    keep, drop = g['keep'], np.nonzero(g['drop'])[0]
    nk = len(keep)
    V, Q = g['V'], g['Q']
    new_V = V[nk:]
    # back to base numbering: kept vertex k -> keep[k]; new vertex j -> base_n + j
    to = np.r_[keep, base_n + np.arange(len(new_V))]
    newq = (Q >= nk).any(1)
    QN = to[Q[newq]]
    rings = {name: np.asarray(loop) for (s, _, loop, _), (_, name) in zip(g['sides'], SIDES)}
    # cage weights over full bone names; both legs carry the same weights (mirror images)
    names = [str(n) for n in g['NAMES']]
    full = lambda S, n: S + {'Shin': 'LowerLeg'}.get(n, n)
    W_bones = [full(S, n) for _, S in SIDES for n in names]
    W = np.zeros((len(new_V), len(W_bones)))
    n_leg = len(g['joints'][1][0])
    for k, (s, S) in enumerate(SIDES):
        W[k * n_leg:(k + 1) * n_leg, k * len(names):(k + 1) * len(names)] = g['joints'][s][1]
    # bones: the humanoid Foot now starts at the raised bird heel and runs to the toe pad; Toes starts amid the front toe roots
    bones = g['bones']                                   # (toe name, joint centres, claw length)
    chain = {t: np.array(p) for t, p, _ in bones}
    claw = {t: c for t, _, c in bones}
    heel = g['ANK']
    pad = np.mean([chain[t][0] for t in ('In', 'Mid', 'Out')], 0)
    add, move = [], []
    for s, S in SIDES:
        m = np.array((s, 1, 1.))
        move.append((S + 'Foot', heel * m, pad * m))
        move.append((S + 'Toes', pad * m, None))          # tail: the assembler keeps the human direction and length
        for t in TOES:
            c = chain[t]
            d = c[-1] - c[-2]
            pts = [*c, c[-1] + d / np.linalg.norm(d) * claw[t]]
            for i in range(len(pts) - 1):
                parent = (S + ('Foot' if t in ('Back', 'Spur') else 'Toes')) if i == 0 else f'{S}{t}{i}'
                add.append((f'{S}{t}{i + 1}', parent, pts[i] * m, pts[i + 1] * m))
    # claw faces: every corner owned by a claw bone and past the skin lip round it
    P = np.r_[H, new_V]
    tipcol = [W_bones.index(f'{S}{t}{len(chain[t])}') for _, S in SIDES for t in TOES]
    lip = np.zeros(len(P), bool)
    for (s, S) in SIDES:
        m = np.array((s, 1, 1.))
        for t in TOES:
            last, d = chain[t][-1] * m, chain[t][-1] - chain[t][-2]
            d = d / np.linalg.norm(d) * m
            q = g['LAST_Q'][t]                                  # the builder's last joint half width
            j = base_n + np.arange(len(new_V))
            col = W_bones.index(f'{S}{t}{len(chain[t])}')
            past = ((new_V - last) @ d > q * .64) & (W[:, col] > .999)
            lip[j[past]] = True
    is_claw = lip[QN].all(1)
    # placeholder UVs: cylinder round each leg, left leg in the left half of tile 10, right leg in the right half
    uv = np.zeros(QN.shape + (2,))
    for k, (s, S) in enumerate(SIDES):
        side = (P[QN[:, 0], 0] * s) > 0
        p = P[QN[side]]
        c = np.array((.19 * s, .03))
        a = (np.arctan2(p[..., 1] - c[1], (p[..., 0] - c[0]) * s) / (2 * np.pi)) % 1
        wrap = a.max(1) - a.min(1) > .5
        a[wrap] = np.where(a[wrap] < .5, a[wrap] + 1, a[wrap])
        v = np.clip((p[..., 2] - 0) / .42, 0, 1)
        uv[side, :, 0] = TILE + k * .5 + a / 1.05 * .5
        uv[side, :, 1] = v
    out = f'{PARTS}/{body}_harpy_legs.npz'
    np.savez(out, base_n=base_n, ring_Left=rings['Left'], ring_Right=rings['Right'], drop=drop, V=new_V, Q=QN,
             W=W, W_bones=W_bones, uv=uv.astype(np.float32), claw=is_claw,
             add_name=[a[0] for a in add], add_parent=[a[1] for a in add], add_head=[a[2] for a in add], add_tail=[a[3] for a in add],
             move_name=[a[0] for a in move], move_head=[a[1] for a in move],
             move_tail=[a[2] if a[2] is not None else np.full(3, np.nan) for a in move])
    os.remove(tmp)
    print(f'[harpy_legs] {out}: new vertices {len(new_V)}, new quads {len(QN)} ({is_claw.sum()} claw), dropped {len(drop)}, '
          f'ring {len(rings["Left"])}+{len(rings["Right"])}, new bones {len(add)}')
    return out


if __name__ == '__main__':
    make(*(sys.argv[1:] or ['female']))
