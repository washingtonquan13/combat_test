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
import cards
from cards import unit, feather, KINDS, Builder
SIDES = ((1, 'Left'), (-1, 'Right'))
LIMB_TILE = 13
CHAIN = np.array([(.065, .130, 1.32), (.200, .225, 1.84), (.250, .270, 1.98), (.400, .330, 1.52)])   # root, elbow, wrist peak, tip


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



NT, NS, NP = 5, 9, 10


def _aim(a, b, amount=1.):
    """The shortest turn taking direction a to b, `amount` of the way."""
    a, b = unit(np.asarray(a, float)), unit(np.asarray(b, float))
    c = np.cross(a, b); sn = np.linalg.norm(c)
    if sn < 1e-9:
        return np.eye(3)
    k = c / sn
    K = np.array([[0, -k[2], k[1]], [k[2], 0, -k[0]], [-k[1], k[0], 0]])
    ang = np.arctan2(sn, a @ b) * amount
    return np.eye(3) + np.sin(ang) * K + (1 - np.cos(ang)) * K @ K


def spread_pose(r, amount=1.):
    """The open wing, for the assembled rig r: arm straight out to the side, secondaries hanging down behind it,
    primaries fanning from straight down (innermost) to 15 degrees under the horizon (outermost).  Returns the pose
    dict r.solve takes (bone -> turn relative to its parent, in rest world axes).  `amount` 0..1 opens part way."""
    P = {}
    for s, S in SIDES:
        g = {}
        for k, aim_to in enumerate(((.80, .25, .55), (.97, .15, .18), (.98, .10, -.05))):
            b = f'{S}Wing{k + 1}'
            g[b] = _aim(r.T[b] - r.H[b], np.array(aim_to) * (s, 1, 1), amount)
            P[b] = (g[f'{S}Wing{k}'].T if k else np.eye(3)) @ g[b]
        for code, n, parent in (('T', NT, 'Wing1'), ('S', NS, 'Wing2'), ('P', NP, 'Wing3')):
            for i in range(n):
                b = f'{S}Wing{code}{i}'
                f = i / (n - 1)
                a = np.radians({'T': -5, 'S': 2 + 12 * f, 'P': 18 + 44 * f ** 1.2}[code])
                to = np.array((np.sin(a) * s, .3 if code != 'P' else .15, -np.cos(a)))
                P[b] = g[f'{S}{parent}'].T @ _aim(r.T[b] - r.H[b], to, amount)
    return P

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

        # the wing limb: a fleshy tube along the chain that starts inside the back and swells out of the shoulder blade,
        # thick at the root and tapering to the tip, so the feathers grow from a limb and not from the air
        up = col_up = B.col('UpperChest')
        K, NR = 14, 44
        ts = np.r_[np.linspace(-.4, 0, 6)[:-1], np.linspace(0, 3, NR - 5)]
        inward = np.array((-.005, -.07, -.06))
        def centre(t):
            if t < 0:
                return CHAIN[0] * m + inward * m * (-t / .4)
            return along(t)[0] * m
        rad = lambda t: np.interp(t, (-.4, 0, .4, 1, 2, 2.7, 3), (.11, .085, .058, .045, .032, .02, .006))
        nw0 = unit(np.array((.45 * s, 1, 0)))
        LV, LW = [], []
        for t in ts:
            c = centre(t)
            T = unit(centre(min(t + .02, 3)) - centre(max(t - .02, -.4)))
            a = unit(nw0 - (nw0 @ T) * T)                  # thickness across the wing plane
            b = unit(np.cross(T, a))                       # depth within the wing plane
            r = rad(t)
            for j in range(K):
                ang = 2 * np.pi * j / K
                LV.append(c + a * np.cos(ang) * r * .7 + b * np.sin(ang) * r)
            w = np.zeros(len(B.bones)); _, ww = along(max(t, 0)); w[cols] = ww
            k = np.clip((t + .4) / .7, 0, 1); w *= k; w[up] += 1 - k
            LW += [w] * K
        LQ, LUV = [], []
        u0 = .02 if s > 0 else .52
        for i in range(NR - 1):
            for j in range(K):
                j1 = (j + 1) % K
                LQ.append((i * K + j, i * K + j1, (i + 1) * K + j1, (i + 1) * K + j))
                uu = lambda jj: LIMB_TILE + u0 + .46 * jj / K
                vv = lambda ii: .02 + .96 * ii / (NR - 1)
                LUV.append([(uu(j), vv(i)), (uu(j + 1), vv(i)), (uu(j + 1), vv(i + 1)), (uu(j), vv(i + 1))])
        nb_ = len(B.bones)
        B.piece(np.array(LV), np.array(LQ), np.array(LUV), np.array([np.pad(w, (0, nb_ - len(w))) for w in LW]))
        cols = [B.col(nm) for nm in names]

        # ---- feathers, laid out like a real wing so it can open: every flight feather has its own bone at its root
        # (tertials on Wing1, secondaries on Wing2, primaries on Wing3), so opening turns each feather about its own
        # root and the feathers fan instead of stretching.  Coverts sit on top in rows; each covert's root rides the
        # limb and its tip rides the flight feather under it.  Folded (the rest pose) is concept B.
        nwp = unit(np.array((.45 * s, 1, 0)))
        flights = []                                   # (t, bone column) of every flight feather, for the coverts

        def put(p, tip, n, width, cell, rows, lift, curl, cup, Wv, flip):
            d = tip - p
            L = np.linalg.norm(d)
            V, Q, UV = feather(p, d / L, n, L, width, cell, rows=rows, lift=lift, curl=curl, cup=cup)
            side = unit(np.cross(n, d / L))
            if (side[0] * s > 0) != flip:              # the narrow (leading) vane faces out along the wing
                x0, cw = cell[0], cell[2]
                UV = UV.copy(); UV[..., 0] = 2 * (cards.FEATHER_TILE + x0) + cw - UV[..., 0]
            B.piece(V, Q, UV, Wv)

        def stack_tip(tip, layer, t):
            tip = np.array(tip, float) * m
            tip[1] = max(tip[1], back_y(tip[2]) + .022 * layer + .03 * max(t - 1, 0))
            return tip

        def flight(code, k, t, tip, width, cellk, layer):
            p, w = along(t); p = p * m
            tip = stack_tip(tip, layer, t)
            d = tip - p
            n = unit(nwp - (nwp @ unit(d)) * unit(d))
            p = p - n * rad(t) * .25                   # rooted on the underside of the limb, the coverts hide the roots
            nm = f'{S}Wing{code}{k}'
            parent = names[0 if code == 'T' else 1 if code == 'S' else 2]
            B.add.append((nm, parent, p.copy(), tip.copy()))
            c = B.col(nm)
            row = np.zeros(len(B.bones)); row[c] = 1
            put(p, tip, n, width, KINDS['flight'][cellk + rng.integers(2)], 9, .03, .07, .16, row, False)
            flights.append((t, c))

        for k, t in enumerate(np.linspace(2.02, 2.95, NP)):          # primaries: hand, tips stepping down to the calf
            f = k / (NP - 1); p, _ = along(t)
            flight('P', k, t, (p[0] + .02 + .06 * f, 0, .72 - .26 * f ** .8), .22 - .03 * f, 2, 1 + .3 * f)
        for k, t in enumerate(np.linspace(1.02, 1.95, NS)):          # secondaries: forearm, tips at the hips
            f = k / (NS - 1); p, _ = along(t)
            flight('S', k, t, (p[0] + .02 + .03 * f, 0, .88 - .05 * f), .18, 0, 2 + .1 * f)
        for k, t in enumerate(np.linspace(.40, .95, NT)):            # tertials: inner arm, over the secondaries' roots
            f = k / (NT - 1); p, _ = along(t)
            flight('T', k, t, (p[0] + .005, 0, 1.0 - .03 * f), .16, 0, 3 + .1 * f)
        ft = np.array([a for a, _ in flights]); fc = [c for _, c in flights]

        def covert(t, L, width, kind, layer, up, lift, follow=True):
            p, w = along(t); p = p * m
            tip = stack_tip((p[0] / m[0] + .01, 0, p[2] - L), 2 + .3 * layer, t)   # coverts lie close over the flight feathers
            d = tip - p
            n = unit(nwp - (nwp @ unit(d)) * unit(d))
            p = p + n * rad(t) * up
            rows = 5
            root = np.zeros(len(B.bones)); root[cols] = w
            if follow:                                 # root on the limb, tip on the flight feather below
                tip_row = np.zeros(len(B.bones)); tip_row[fc[int(np.argmin(np.abs(ft - t)))]] = 1
                k = np.clip(np.repeat(np.arange(rows + 1) / rows, 3) / .6, 0, 1)[:, None]
                Wv = root * (1 - k) + tip_row * k
            else:
                Wv = root
            put(p, tip, n, width, KINDS[kind][rng.integers(len(KINDS[kind]))], rows, lift * .4, .1, .1, Wv, False)

        for t in np.linspace(.35, 1.95, 15):                          # greater coverts over tertials + secondaries
            covert(t, .30 * rng.uniform(.95, 1.05), .11, 'covert', 4, .2, .08)
        for t in np.linspace(2.0, 2.9, 9):                            # primary coverts over the hand
            covert(t, .24 * rng.uniform(.95, 1.05), .09, 'covert', 4, .2, .08)
        for t in np.linspace(.3, 2.75, 17):                           # median coverts
            covert(t, .16 * rng.uniform(.9, 1.1), .085, 'covert', 5, .45, .12)
        for t in np.linspace(.2, 2.8, 23):                            # lesser coverts, small and soft
            covert(t, .09 * rng.uniform(.85, 1.15), .06, 'body', 6, .65, .16)
        for t in np.linspace(.1, 2.9, 27):                            # marginal coverts along the leading edge
            covert(t, .05 * rng.uniform(.8, 1.2), .04, 'body', 7, .85, .2)
        for t in (2.0, 2.06, 2.12):                                   # alula: the thumb feathers at the wrist
            covert(t, .14, .045, 'covert', 7.5, .7, .05)
        for t in np.linspace(0, .8, 8):                               # scapulars over the wing roots
            covert(t, .13, .06, 'body', 8, .9, .12)
    # short body feathers spilling from the wing roots onto the shoulder blades and down beside the spine, thinning out
    Nq = cards.quad_normals(base.V, base.Q)
    Cq = base.V[base.Q].mean(1)
    for s, S in SIDES:
        r0 = CHAIN[0] * np.array((s, 1, 1.))
        # a patch over the shoulder blade, from the wing root down, never up onto the neck
        rel = (Cq - r0) * (1, 1, .8)
        dq = np.linalg.norm(rel, axis=1)
        mask = (dq < .11) & (Nq[:, 1] > .25) & (Cq[:, 2] < r0[2] + .015) & (Cq[:, 0] * s > .015)
        P, N = cards.roots(base, mask, .008, 40 + s)
        dist = np.linalg.norm((P - r0) * (1, 1, .8), axis=1)
        keep = rng.random(len(P)) < np.clip(2.2 - dist / .055, 0, 1)
        P, N, dist = P[keep], N[keep], dist[keep]
        Wb = cards.surface_W(base, P)
        Wb = np.pad(Wb, ((0, 0), (0, len(B.bones) - Wb.shape[1])))
        for p, n, dd, w in zip(P, N, dist, Wb):
            d = np.array((s * .25, 0, -1.)) + rng.normal(0, .15, 3)
            L = (.07 - .03 * dd / .11) * rng.uniform(.85, 1.15)
            cell = KINDS['body'][rng.integers(len(KINDS['body']))]
            V, Q, UV = feather(p + n * .002, unit(d), n, L, L * .55, cell, rows=4, lift=.18, curl=.05, cup=.08)
            B.piece(V, Q, UV, w)
    out = f'{PARTS}/{body}_harpy_wings.npz'
    B.write(out)
    return out


if __name__ == '__main__':
    make(*(sys.argv[1:] or ['female']))
