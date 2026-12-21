"""harpy_thighs.py [female] -- the 'harpy_thighs' part (concept B): shaggy brown feathers from under the skirt, tapering toward the knee
(fewer, shorter, flatter feathers) so they thin out into the scaly shin.  Ringless: cards on the kept thigh skin, each with the skin's
weights at its root (see cards.py).  Needs the harpy_legs part file (roots only on skin that part keeps)."""
import _quiet
import sys
import numpy as np
from _quiet import PARTS
import build
from cards import unit, feather, KINDS, Builder, roots, surface_W
SIDES = ((1, 'Left'), (-1, 'Right'))
TOP, KNEE = .80, .515            # feathered band: from under the skirt hem to just above the leg part's ring
SEAM = .44                        # the feathers' last row reaches below this, over the knee's skin-to-scute seam


def make(body='female'):
    assert body == 'female'
    base = build.get(body)
    drop = np.zeros(len(base.V), bool)
    drop[np.load(f'{PARTS}/{body}_harpy_legs.npz')['drop']] = True
    B = Builder(base)
    rng = np.random.default_rng(5)
    C = base.V[base.Q].mean(1)
    Wq = base.W[base.Q].mean(1)
    for s, S in SIDES:
        cols = [i for i, b in enumerate(base.bones) if b.startswith(S + 'UpperLeg') or b.startswith(S + 'LowerLeg')]
        mask = (Wq[:, cols].sum(1) > .5) & (C[:, 2] < TOP) & (C[:, 2] > KNEE) & ~drop[base.Q].any(1)
        P, N = roots(base, mask, .019, 20 + s)
        W = surface_W(base, P)
        h = (TOP - P[:, 2]) / (TOP - KNEE)                     # 0 at the hem, 1 at the knee
        inner = np.clip(-N[:, 0] * s, 0, 1)                    # inside of the thigh: lie flatter, so the legs can close
        cell = KINDS['body']
        for i in range(len(P)):
            k = np.clip((h[i] - .5) / .5, 0, 1) ** 1.3            # taper toward the knee: fewer, shorter, flatter feathers
            edge = np.clip((h[i] - .82) / .12, 0, 1)               # the last row: a full fringe that lies over the knee,
            if rng.random() < .8 * k * (1 - edge):                 # so the feathers cover where skin turns to scutes
                continue
            d = unit(np.array((0, 0, -1.)) + rng.normal(size=3) * .22 * (1 - .6 * edge))
            length = (.10 - .06 * k) * rng.uniform(.85, 1.2)
            lift = .28 * (1 - .7 * k) * (1 - .6 * inner[i]) + rng.uniform(-.04, .04)
            if edge > 0:
                length = max(length, (P[i, 2] - SEAM) * rng.uniform(.95, 2.0))     # uneven tips, not a hem
                lift = .08 + rng.uniform(0, .04)
            V, Q, UV = feather(P[i] - N[i] * .002, d, N[i], length, length * .6, cell[rng.integers(len(cell))], lift=lift)
            B.piece(V, Q, UV, W[i])
    out = f'{PARTS}/{body}_harpy_thighs.npz'
    B.write(out)
    return out


if __name__ == '__main__':
    make(*(sys.argv[1:] or ['female']))
