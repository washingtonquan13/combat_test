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
WAIST = 1.075                     # top of the feather coat that replaces the bottoms (the shorts' waistband height)
Y0 = .035                         # front-to-back centre of the hips


def waist_edge(P):
    """Height of the feather coat's top edge at points P: low under the navel, high over the hip bones, a point down the spine."""
    ang = np.arctan2(P[:, 0], -(P[:, 1] - Y0))                       # 0 at the navel, +-pi at the spine
    a = np.abs(ang)
    return (WAIST - .015 - .035 * np.exp(-(ang / .45) ** 2) + .025 * np.exp(-((a - 1.45) / .45) ** 2)
            - .055 * np.exp(-((a - np.pi) / .30) ** 2) + .008 * np.sin(P[:, 0] * 90 + P[:, 1] * 70))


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
    # the bottoms are feathers: a coat from the waist down over the hips, seat and crotch into the thigh band.  Its top edge is
    # not a waistband: it dips under the navel, rises over the hip bones and runs down to a point at the spine, and small
    # down feathers scatter a few cm above it onto the skin
    cols = [i for i, b in enumerate(base.bones) if b in ('Hips', 'Spine') or 'UpperLeg' in b]
    mask = (Wq[:, cols].sum(1) > .5) & (C[:, 2] > TOP - .03) & (C[:, 2] < WAIST + .07) & (np.abs(C[:, 0]) < .24) & ~drop[base.Q].any(1)
    P, N = roots(base, mask, .012, 31)
    W = surface_W(base, P)
    cell = KINDS['body']
    e = waist_edge(P)
    for i in range(len(P)):
        above = P[i, 2] - e[i]                                       # > 0: on the skin above the coat's edge
        if above > 0 and rng.random() < min(above / .055, 1) ** .7 + .25:
            continue                                                 # sparse down, thinning out ~5 cm up
        back = P[i, 1] > Y0
        top = np.clip((P[i, 2] - (e[i] - .05)) / .05, 0, 1)         # shorter toward the edge, so the coat starts softly
        out_ = unit(np.array((P[i, 0], 0, 0.)) + 1e-6)
        d = unit(np.array((0, 0, -1.)) + .25 * out_ * min(abs(P[i, 0]) / .1, 1) + rng.normal(size=3) * .15)
        if above > 0:
            length, lift = rng.uniform(.018, .035), .10 + rng.uniform(0, .05)
        else:
            length = ((.10 if back else .085) - .035 * top) * rng.uniform(.85, 1.25)    # seat: thigh-sized contour feathers
            lift = (.24 if back else .15) + rng.uniform(-.04, .04)
        V, Q, UV = feather(P[i] - N[i] * .002, d, N[i], length, length * .6, cell[rng.integers(len(cell))], lift=lift)
        B.piece(V, Q, UV, W[i])
    out = f'{PARTS}/{body}_harpy_thighs.npz'
    B.write(out)
    return out


if __name__ == '__main__':
    make(*(sys.argv[1:] or ['female']))
