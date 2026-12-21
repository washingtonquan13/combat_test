"""harpy_hands.py [female] -- the 'harpy_hands' part (concept B): her own hand reshaped into a raptor hand, after the Tripo
shape reference (D:/BrowserDownloads/harpy_hand_1220/hand.glb, looked at only, never copied): longer fingers that are thin
between the joints, round knobbly knuckles, and low scute steps along the back of each finger.
The base is never changed.  The part drops every base vertex the reshape moves and adds a moved copy of each, with the same
quads, the same skin UVs (tile 2, so the harpy hand paint stays) and the same weights; quads that cross the edge of the
moved area keep their unmoved base corners, and the move fades to nothing there, so there is no seam.  No ring.
The finger bones are lengthened with the fingers (moved heads and tails, same directions).
shaped(base) returns the moved vertices and bones; harpy_arms.py sets its talons on them."""
import _quiet
import sys
import numpy as np
from _quiet import REPORTS, PARTS
import build
from cards import unit
FINGERS = ('Thumb', 'Index', 'Middle', 'Ring', 'Little')
SIDES = ((1, 'Left'), (-1, 'Right'))
LONGER = 1.28            # every finger segment, measured off the reference: fingers as long as the palm, the claw extra
LONGER_THUMB = 1.38      # the raptor thumb is long and thrown wide
SPLAY = {'Thumb': 24, 'Index': 8, 'Middle': 0, 'Ring': 7, 'Little': 14}   # degrees fanned away from the middle finger
THIN = .56               # finger girth between the joints, of hers
KNOB = .85               # extra girth at a knuckle (back of the finger most)
KNOB_W = .0065           # knuckle half width along the finger, metres
SCUTE = .0009           # height of one scute step on the back of a finger
SCUTE_L = .0055          # scute spacing


def chain(S, f):
    return [S + f + s for s in (('Metacarpal', 'Proximal', 'Distal') if f == 'Thumb' else ('Proximal', 'Intermediate', 'Distal'))]


def ax_tip(base, b):
    return unit(base.T[b] - base.H[b])


def dorsal_of(base, S, f, pc):
    """The back of a finger: away from where it curls (toward the palm), across its last bone."""
    b = chain(S, f)[-1]
    on = base.W[:, base.bones.index(b)] > .6
    P = base.V[on]
    ax = ax_tip(base, b)
    tip = P[((P - base.H[b]) @ ax).argmax()]
    curl = pc - tip
    return -unit(curl - (curl @ ax) * ax)


def shaped(base):
    """-> (V, H, T): all base vertices with the hands reshaped, and the finger bones' new heads and tails."""
    V = base.V.copy()
    H, T = dict(base.H), dict(base.T)
    palm = np.load(f'{REPORTS}/skin/female_mesh.npz')['palm']
    for s, S in SIDES:
        pc = palm * (s, 1, 1)
        for f in FINGERS:
            names = chain(S, f)
            names_len = names[1:] if f == 'Thumb' else names      # the thumb's metacarpal sits in the palm
            grow = LONGER_THUMB if f == 'Thumb' else LONGER
            cols = [base.bones.index(b) for b in names]
            Wf = base.W[:, cols]
            on = Wf.sum(1) > 0
            idx = np.nonzero(on)[0]
            P = base.V[idx]
            w = Wf[idx]
            # 1. lengthen: each bone keeps its head where its parent's new tail is; vertices follow their bones' shift
            shift, cum = {}, np.zeros(3)
            newH, newT = {}, {}
            for b in names:
                d = base.T[b] - base.H[b]
                newH[b] = base.H[b] + cum
                if b in names_len:
                    cum = cum + d * (grow - 1)
                newT[b] = base.T[b] + cum
                shift[b] = newH[b] - base.H[b]
            # 2. girth: radial distance from each bone's own cross-section centre, blended by weight
            ax = {b: unit(base.T[b] - base.H[b]) for b in names}
            L = {b: np.linalg.norm(base.T[b] - base.H[b]) for b in names}
            dom = w.argmax(1)
            centre = {}
            for k, b in enumerate(names):
                m = (dom == k) & (w[:, k] > .6)
                q = P[m] - base.H[b]
                rad = q - np.outer(q @ ax[b], ax[b])
                centre[b] = rad.mean(0) if m.any() else np.zeros(3)
            tip = P[((P - base.H[names[-1]]) @ ax[names[-1]]).argmax()]
            curl = pc - tip
            dorsal = -unit(curl - (curl @ ax[names[-1]]) * ax[names[-1]])
            joints = [base.H[b] for b in names[1:]] + ([] if f == 'Thumb' else [base.H[names[0]]])
            joints.append(base.T[names[-1]] - ax_tip(base, names[-1]) * .004)   # a fleshy cuff wraps the claw's root
            D = np.zeros_like(P)
            for k, b in enumerate(names):
                q = P - base.H[b]
                t = np.clip(q @ ax[b], 0, L[b])
                c = base.H[b] + np.outer(t, ax[b]) + centre[b]
                rad = P - c
                r = np.linalg.norm(rad, axis=1) + 1e-9
                up = (rad / r[:, None]) @ dorsal                       # 1 on the back of the finger, -1 under it
                # knuckles: distance along the finger to the nearest joint
                dj = np.min([np.abs((P - j) @ ax[b]) for j in joints], 0)
                knob = KNOB * np.exp(-(dj / KNOB_W) ** 2) * (.55 + .45 * np.clip(up, 0, 1))
                girth = THIN + knob
                # scutes: a sawtooth step every SCUTE_L along the bone, on the back half only, faded at the knuckles
                saw = ((t / SCUTE_L) % 1.)
                step = SCUTE * (saw ** 2) * np.clip(up, 0, 1) ** 1.5 * (1 - np.exp(-(dj / KNOB_W) ** 2))
                newr = r * girth + step
                stretch = np.outer(t * ((grow if b in names_len else 1) - 1), ax[b])     # the segment grows along itself
                moved = c + stretch + rad / r[:, None] * newr[:, None] + shift[b]
                D += w[:, k:k + 1] * (moved - P)
            # a vertex only partly on the finger (the palm at the knuckles) moves by that part only: the Hand share adds nothing
            # 3. splay: turn the whole finger about its root joint, away from the middle finger, by its share of finger weight
            if SPLAY[f]:
                root = base.H[names[1] if f == 'Thumb' else names[0]]
                a = unit(base.T[names[-1]] - root)
                ref = base.H[S + 'IndexProximal'] if f == 'Thumb' else base.H[S + 'MiddleProximal']
                side = root - ref
                side = unit(side - (side @ a) * a)
                k = unit(np.cross(a, side))
                th = np.radians(SPLAY[f])
                K = np.array([[0, -k[2], k[1]], [k[2], 0, -k[0]], [-k[1], k[0], 0]])
                R = np.eye(3) + np.sin(th) * K + (1 - np.cos(th)) * K @ K
                share = np.clip(w.sum(1), 0, 1)
                if f == 'Thumb':                                 # the metacarpal stays in the palm
                    share = np.clip(w[:, 1:].sum(1), 0, 1)
                Pn = P + D
                D += share[:, None] * ((Pn - root) @ R.T + root - Pn)
                for b in names[(1 if f == 'Thumb' else 0):]:
                    newH[b] = (newH[b] - root) @ R.T + root
                    newT[b] = (newT[b] - root) @ R.T + root
            V[idx] += D
            H.update(newH)
            T.update(newT)
    return V, H, T


def make(body='female'):
    assert body == 'female', 'female first; the male comes after approval'
    base = build.get(body)
    n0 = len(base.V)
    V, H, T = shaped(base)
    fcols = [base.bones.index(b) for _, S in SIDES for f in FINGERS for b in chain(S, f)]
    moved = (np.linalg.norm(V - base.V, axis=1) > 1e-7) | (base.W[:, fcols].sum(1) > 0)   # nothing kept may weigh on a moved bone
    drop = np.nonzero(moved)[0]
    new = np.full(n0, -1)
    new[drop] = n0 + np.arange(len(drop))
    qsel = moved[base.Q].any(1)
    Q = np.where(moved[base.Q[qsel]], new[base.Q[qsel]], base.Q[qsel])
    uv0 = np.load(f'{REPORTS}/skin/uv.npy')
    W = base.W[drop]
    used = W.sum(0) > 0
    names = [b for b, u in zip(base.bones, used) if u]
    mv = sorted({b for _, S in SIDES for f in FINGERS for b in chain(S, f) if not (np.allclose(H[b], base.H[b]) and np.allclose(T[b], base.T[b]))})
    out = f'{PARTS}/{body}_harpy_hands.npz'
    np.savez(out, base_n=n0, drop=drop, V=V[drop], Q=Q, W=W[:, used], W_bones=names, uv=uv0[qsel].astype(np.float32),
             claw=np.zeros(len(Q), bool), move_name=mv, move_head=[H[b] for b in mv], move_tail=[T[b] for b in mv])
    print(f'[harpy_hands] {out}: moved vertices {len(drop)}, quads {len(Q)}, moved bones {len(mv)}, '
          f'largest move {np.linalg.norm(V - base.V, axis=1).max() * 1000:.1f} mm')
    return out


if __name__ == '__main__':
    make(*(sys.argv[1:] or ['female']))
