"""harpy_arms.py [female] -- the 'harpy_arms' part (concept B): black hooked talons on all ten fingertips and shaggy brown
feathers from elbow to wrist.  Nothing of the base is cut: the part lies on the skin (no ring, see assemble.py).
  talons     curved, side-flattened cones from inside each fingertip, bending toward the palm; rigid on the Distal bone
  feathers   cards rooted on the forearm skin, pointing toward the hand; each card takes the skin's weights at its root
UVs: talons are packed into tile 12 (box_uv), feathers point into the feather sheet (tile 11).  The hand's shape is
harpy_hands.py (the talons sit on it); its scales are the skin's own sheet (the harpy variant of tile 2, paint_parts.py)."""
import _quiet
import sys
import numpy as np
from _quiet import REPORTS, PARTS
import build
import cards
from cards import unit, feather, KINDS, Builder, roots, surface_W
TILE = 12
FINGERS = ('Thumb', 'Index', 'Middle', 'Ring', 'Little')
SIDES = ((1, 'Left'), (-1, 'Right'))


def talon(root, ax, curl, radius, length, bend=1.9, rings=9, sides=8):
    """A claw: a ring path that starts along `ax` and swings `bend` radians toward `curl`; narrower side to side."""
    side = unit(np.cross(ax, curl))
    V = []
    for i in range(rings + 1):
        t = i / rings
        a = bend * t
        # arc of length `length`: position by integrating the turning direction
        R = length / bend
        c = root + R * (np.sin(a) * ax + (1 - np.cos(a)) * curl)
        fwd = unit(np.cos(a) * ax + np.sin(a) * curl)
        up = unit(np.cross(side, fwd))                       # in the bend plane, pointing out of the curl (the claw's back)
        r = radius * (1 - t) ** .85 + .00015
        for j in range(sides):
            th = 2 * np.pi * j / sides
            V.append(c + up * np.cos(th) * r + side * np.sin(th) * r * .72)
    V = np.array(V)
    Q = np.array([(i * sides + j, i * sides + (j + 1) % sides, (i + 1) * sides + (j + 1) % sides, (i + 1) * sides + j)
                  for i in range(rings) for j in range(sides)])
    return V, Q


def make(body='female'):
    assert body == 'female', 'female first; the male comes after approval'
    base = build.get(body)
    palm = np.load(f'{REPORTS}/skin/female_mesh.npz')['palm']
    B = Builder(base)
    import harpy_hands                                       # the talons sit on the reshaped raptor hand
    HV, HH, HT = harpy_hands.shaped(base)
    rng = np.random.default_rng(3)
    tal_V, tal_Q = [], []
    for s, S in SIDES:
        pc = palm * (s, 1, 1)
        for f in FINGERS:
            b = f'{S}{f}Distal'
            ax = unit(HT[b] - HH[b])
            on = base.W[:, base.bones.index(b)] > .6
            P = HV[on]
            tip = P[((P - HH[b]) @ ax).argmax()]
            across = P - HH[b] - np.outer((P - HH[b]) @ ax, ax)
            thick = np.linalg.norm(across, axis=1).max()
            curl = pc - tip
            curl = unit(curl - (curl @ ax) * ax)
            root = tip - ax * thick * 1.1 - curl * thick * .15
            V, Q = talon(root, unit(ax - curl * .25), curl, thick * (.8 if f != 'Little' else .74),
                         .046 if f in ('Index', 'Middle') else .040 if f != 'Little' else .033)
            w = np.zeros(len(base.bones)); w[base.bones.index(b)] = 1
            o = sum(len(v) for v in tal_V)
            tal_V.append(V); tal_Q.append(Q + o)
            B.piece(V, Q, np.zeros((len(Q), 4, 2)), w, claw=True)
    # talon UVs: one packed chart set in tile 12 for all ten
    uv, _ = cards.box_uv(np.concatenate(tal_V), np.concatenate(tal_Q), TILE, S=1024)
    k = 0
    for i, q in enumerate(B.Q):
        B.UV[i] = uv[k:k + len(q)]; k += len(q)
    # forearm feathers: elbow to wrist, all round
    arm = {b: base.bones.index(b) for b in base.bones}
    for s, S in SIDES:
        e, w_ = base.H[S + 'LowerArm'], base.H[S + 'Hand']
        ax = unit(w_ - e)
        L = np.linalg.norm(w_ - e)
        cols = [arm[b] for b in base.bones if b.startswith(S + 'LowerArm')]
        C = base.V[base.Q].mean(1)
        t = (C - e) @ ax / L
        mask = (base.W[base.Q].mean(1)[:, cols].sum(1) > .5) & (t > .10) & (t < .93)
        P, N = roots(base, mask, .016, 10 + s)
        tp = (P - e) @ ax / L
        W = surface_W(base, P)
        cell = KINDS['body']
        for i in range(len(P)):
            k = np.clip((tp[i] - .45) / .5, 0, 1) ** 1.3          # taper toward the wrist: fewer, shorter, flatter feathers
            edge = np.clip((tp[i] - .80) / .10, 0, 1)              # the last row: a full cuff that lies over the wrist,
            if rng.random() < .8 * k * (1 - edge):                 # so the feathers cover where skin turns to scales
                continue
            d = unit(ax + rng.normal(size=3) * .18 * (1 - .6 * edge))
            length = (.08 - .05 * k) * rng.uniform(.85, 1.15)
            lift = .30 * (1 - .7 * k) + rng.uniform(-.05, .05)
            if edge > 0:
                length = max(length, ((1 - tp[i]) * L + .035) * rng.uniform(.9, 1.7))   # tips 3-5 cm onto the back of the hand
                lift = .12 + rng.uniform(0, .05)     # rides over the hand instead of sinking into it
            V, Q, UV = feather(P[i] - N[i] * .002, d, N[i], length, length * .55, cell[rng.integers(len(cell))], lift=lift)
            B.piece(V, Q, UV, W[i])
    out = f'{PARTS}/{body}_harpy_arms.npz'
    B.write(out)
    return out


if __name__ == '__main__':
    make(*(sys.argv[1:] or ['female']))
