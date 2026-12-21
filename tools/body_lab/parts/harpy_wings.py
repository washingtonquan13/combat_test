"""harpy_wings.py [female] -- the 'harpy_wings' part (concept B): big brown eagle wings from the upper back, folded upright.
Ringless (nothing of the base is cut).  Three new bones per side under UpperChest:
  Wing1  shoulder-blade root, up and out      Wing2  up to the wrist peak (about head-top height)
  Wing3  from the peak down and out to the outer edge
Feathers are cards (cards.py), layered back to front so the back view sees the coverts on top:
  secondaries  rooted along Wing1+Wing2, hanging to mid-thigh
  primaries    rooted along Wing3, hanging to the calves, fanning out to the outer edge
  coverts      three rows of shorter feathers over the top of the wing;  scapulars over the roots
Every card is rigid on the bone(s) at its root, blended across each joint."""
import _quiet
import sys
import numpy as np
from _quiet import PARTS
import build
from cards import unit, feather, KINDS, Builder
SIDES = ((1, 'Left'), (-1, 'Right'))
CHAIN = np.array([(.065, .150, 1.30), (.150, .195, 1.50), (.235, .215, 1.63), (.385, .240, 1.31)])   # root, elbow, wrist peak, tip


def along(t):
    """Point on the chain (left side), t in 0..3; the bone weights there (Wing1/2/3, blended over the joints)."""
    i = min(int(t), 2)
    f = t - i
    p = CHAIN[i] + (CHAIN[i + 1] - CHAIN[i]) * f
    w = np.zeros(3); w[i] = 1
    for j in (1, 2):                                   # blend 15% of a bone either side of each joint
        k = np.clip((t - j + .15) / .3, 0, 1)
        if abs(t - j) < .15:
            w[:] = 0; w[j - 1], w[j] = 1 - k, k
    return p, w


def back_y(z):
    """Behind the body (and the raptor heels) at height z, with room."""
    return np.interp(z, (.2, .5, .8, .95, 1.1, 1.3, 1.5), (.20, .19, .23, .25, .22, .21, .20))


def make(body='female'):
    assert body == 'female'
    base = build.get(body)
    B = Builder(base)
    rng = np.random.default_rng(9)
    for s, S in SIDES:
        names = [f'{S}Wing{k}' for k in (1, 2, 3)]
        m = np.array((s, 1, 1.))
        for k, nm in enumerate(names):
            B.add.append((nm, f'{S}Wing{k}' if k else 'UpperChest', CHAIN[k] * m, CHAIN[k + 1] * m))
        cols = [B.col(nm) for nm in names]

        def W(w):
            row = np.zeros(len(B.bones)); row[cols] = w
            return row

        def card(t, tip, width, kind, layer, n_back=(0, 1, 0), lift=.04, curl=.05):
            p, w = along(t)
            p = p * m + np.array((0, .012 * layer, 0))
            tip = np.array(tip) * m
            tip[1] = max(tip[1], back_y(tip[2]) + .012 * layer)
            d = tip - p
            L = np.linalg.norm(d)
            n = unit(np.array(n_back, float) - (np.array(n_back) @ unit(d)) * unit(d))
            cell = KINDS[kind][rng.integers(len(KINDS[kind]))]
            V, Q, UV = feather(p, d / L, n, L, width, cell, rows=8 if kind == 'flight' else 5, lift=lift, curl=curl, cup=.06)
            B.piece(V, Q, UV, W(w))

        # layer 0: secondaries along root->peak (t 0.15..2), tips hanging to the back of the thighs
        for i, t in enumerate(np.linspace(.25, 1.95, 15)):
            p, _ = along(t)
            x = p[0] + .02 + .05 * (t / 2)
            card(t, (x + rng.normal() * .008, 0, .72 + .12 * (1 - t / 2) + rng.normal() * .015), .075, 'flight', 0)
        # layer 1: primaries along the peak->tip, fanning out to the outer edge and down to the calves
        for i, t in enumerate(np.linspace(2.0, 2.95, 11)):
            p, _ = along(t)
            f = (t - 2) / .95
            card(t, (p[0] + .03 + .06 * f + rng.normal() * .006, 0, .36 + .22 * f + rng.normal() * .015), .07, 'flight', 1 + f)
        # layers 2-4: coverts, three rows, each shorter and higher, over the upper wing
        for row, (n, L0) in enumerate(((20, .34), (18, .22), (16, .13))):
            for t in np.linspace(.2 + .1 * row, 2.85 - .2 * row, n):
                p, _ = along(t)
                drop = L0 * rng.uniform(.9, 1.1)
                card(t, (p[0] + .02 + rng.normal() * .006, 0, p[2] - drop), .06 - .01 * row, 'covert', 2.5 + row, lift=.08)
        # scapulars: short body feathers over the wing roots on the shoulder blades
        for t in np.linspace(0, .7, 7):
            p, _ = along(t)
            card(t, (p[0] - .03 + rng.normal() * .01, 0, p[2] - .12), .045, 'body', 5.5, lift=.1)
    out = f'{PARTS}/{body}_harpy_wings.npz'
    B.write(out)
    return out


if __name__ == '__main__':
    make(*(sys.argv[1:] or ['female']))
