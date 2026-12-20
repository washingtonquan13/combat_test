"""flesh.py -- where skin goes when there is solid flesh under it.
The body round a joint is filled with points 14 mm apart, each tied to its neighbours.  Points at the bones move with the bones;
the rest settle where every small lump is bent and stretched as little as possible.  So flesh is pulled tight on the outside of
a bend and pushed out on the inside, which plain weights cannot do."""
import numpy as np
from scipy.sparse import coo_matrix, diags
from scipy.sparse.linalg import splu
from scipy.spatial import cKDTree
from skin import smooth01
STEP = .014


class Flesh:
    def __init__(s, rig, bone, N, reach):
        c = rig.H[bone]
        k = int(np.ceil(reach / STEP))
        g = np.stack(np.meshgrid(*[np.arange(-k, k + 1) * STEP] * 3, indexing='ij'), -1).reshape(-1, 3) + c
        g = g[np.linalg.norm(g - c, axis=1) < reach]
        tree = cKDTree(rig.V)
        d, i = tree.query(g, k=6)
        side = ((g[:, None] - rig.V[i]) * N[i]).sum(2).mean(1)   # below the skin?
        inside = side < .002
        g, d, i = g[inside], d[inside], i[inside]
        depth = -side[inside]
        s.p, s.rig, s.bone = g, rig, bone
        w = 1 / (d + .004) ** 2
        s.W = np.einsum('nk,nkb->nb', w / w.sum(1, keepdims=True), rig.W[i])
        # springs to the 26 neighbours, but never across air
        pairs = cKDTree(g).query_pairs(STEP * 1.75, output_type='ndarray')
        mid = (g[pairs[:, 0]] + g[pairs[:, 1]]) / 2
        j = tree.query(mid)[1]
        pairs = pairs[((mid - rig.V[j]) * N[j]).sum(1) < .004]
        s.a, s.b = np.r_[pairs[:, 0], pairs[:, 1]], np.r_[pairs[:, 1], pairs[:, 0]]
        s.k = 1 / np.linalg.norm(g[s.a] - g[s.b], axis=1) ** 2 * STEP ** 2
        # what is bone: near a limb bone's own line; deep inside the trunk; and everything at the edge of the region
        S = 'Left' if bone.startswith('Left') else 'Right'
        own = np.full(len(g), -1)
        arm = 'Arm' in bone
        for b, r in (((S + 'UpperArm', .016), (S + 'LowerArm', .012)) if arm else ((S + 'UpperLeg', .022), (S + 'LowerLeg', .018))):
            A, B = rig.H[b], rig.T[b]
            t = np.clip(((g - A) @ (B - A)) / ((B - A) @ (B - A)), 0, 1)
            own[np.linalg.norm(g - A - t[:, None] * (B - A), axis=1) < r] = rig.col(b)
        trunk = [rig.col(b) for b in rig.bones if b.split('Left')[-1].split('Right')[-1] in ('Hips', 'Spine', 'Chest', 'UpperChest', 'Neck') or b == S + 'Shoulder']
        far = np.linalg.norm(g - c, axis=1) > reach - 2.2 * STEP
        tw = s.W[:, trunk].sum(1)
        core = (own < 0) & (tw > .8) & (depth > (.035 if arm else .045)) & (np.linalg.norm(g - c, axis=1) > (.05 if arm else .06))
        s.own, s.soft = own, (own < 0) & (far | core)            # `soft` pins follow the plain weights
        s.pin = (own >= 0) | s.soft
        n = len(g)
        K = coo_matrix((s.k, (s.a, s.b)), shape=(n, n)).tocsr()
        L = diags(np.asarray(K.sum(1)).ravel()) - K
        s.free = ~s.pin
        # a lump tied to nothing would float off
        s.L = L
        s.lu = splu((L[s.free][:, s.free] + 1e-6 * diags(np.ones(s.free.sum()))).tocsc())
        s.Lfp = L[s.free][:, s.pin]
        # each skin point rides on the lumps nearest to it
        near = np.linalg.norm(rig.V - c, axis=1) < reach - STEP
        s.v = np.nonzero(near)[0]
        dd, s.vi = cKDTree(g).query(rig.V[s.v], k=12)
        ww = np.exp(-(dd / (1.5 * STEP)) ** 2) + 1e-9
        s.vw = ww / ww.sum(1, keepdims=True)

    def settle(s, path, rounds=60):
        """Skin points s.v at the end of a path of poses.  Each step starts from the last one: jumping straight to a deep bend
        lets the flesh lock into a wrong fold."""
        q = s.p
        for G in path:
            q, T, move = s.step(G, q, rounds)
        d = s.rig.V[s.v][:, None] - s.p[s.vi]
        return np.einsum('nk,nki->ni', s.vw, np.einsum('nkij,nkj->nki', T[s.vi], d) + q[s.vi]), move

    def step(s, G, last, rounds):
        r = s.rig
        R = np.array([G[n][0] for n in r.bones]); t = np.array([G[n][1] for n in r.bones])
        q = np.einsum('nk,kij,nj->ni', s.W, R, s.p) + s.W @ t
        q[s.free] = last[s.free]
        o = s.own >= 0
        q[o] = np.einsum('nij,nj->ni', R[s.own[o]], s.p[o]) + t[s.own[o]]
        e0 = s.p[s.b] - s.p[s.a]
        n = len(s.p)
        sums = coo_matrix((np.ones(len(s.a)), (s.a, np.arange(len(s.a)))), shape=(n, len(s.a))).tocsr()
        for _ in range(rounds):
            e = q[s.b] - q[s.a]
            C = (sums @ (s.k[:, None, None] * e[:, :, None] * e0[:, None, :]).reshape(-1, 9)).reshape(-1, 3, 3)
            U, S, Vt = np.linalg.svd(C)
            U[:, :, 2] *= np.sign(np.linalg.det(U @ Vt))[:, None]
            T = U @ Vt
            T[o] = R[s.own[o]]
            f = -.5 * s.k[:, None] * np.einsum('nij,nj->ni', T[s.a] + T[s.b], e0)
            rhs = (sums @ f)[s.free] - s.Lfp @ q[s.pin]
            new = s.lu.solve(rhs + 1e-6 * q[s.free])
            move = np.abs(new - q[s.free]).max()
            q[s.free] = new
            if move < 2e-4:
                break
        return q, T, move
