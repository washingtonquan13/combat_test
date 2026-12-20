"""make_leg.py FEMALE.npz OUT.npz -- our female with clean bird shins and feet, as one continuous all-quad skin.
Her own file is only read.  Every kept vertex is copied unmoved (human[i] = its number in FEMALE.npz); the new ones come after.
The foot is a hand-built cage swept along the toes and subdivided twice, so loops run round every joint and the bone weights
come out of the same cage (W over NAMES; human weights are left to the pose script).  Run with python -X utf8."""
import sys
from collections import defaultdict
import numpy as np
SRC, OUT = sys.argv[1:3]
CUT, GAP_ROWS = .400, 14
z = np.load(SRC, allow_pickle=False)
H, HQ = z['V'], z['Q']
A = lambda *v: np.array(v, float)
unit = lambda v: v / np.linalg.norm(v)
TOES = ('In', 'Mid', 'Out', 'Back')
SEG = dict(In=2, Mid=3, Out=3, Back=2)
NAMES = ['Shin', 'Foot'] + [f'{t}{i + 1}' for t in TOES for i in range(SEG[t] + 1)]      # + 1: the claw's own bone
w = lambda **k: np.array([k.get(n, 0.) for n in NAMES])


def cage():
    P, F, W = [], [], []

    def add(pts, weight):
        i = len(P)
        P.extend(pts)
        W.extend([weight] * len(pts))
        return list(range(i, i + len(pts)))

    # shank and palm: rings of 8, four in front (later on top), four behind (later underneath)
    # the shin sweeps back to a raised heel, then the long foot bone runs forward and down to the toes
    ANK = A(.1845, .1060, .2080)
    #        centre                  direction down the leg   half width, front, back   weight
    rings = [(A(.1725, .0850, .282), A(.08, .28, -1),    .0255, .0260, .0285, w(Shin=1)),
             (A(.1765, .0945, .254), A(.10, .28, -1),    .0240, .0240, .0265, w(Shin=1)),
             (A(.1810, .1025, .231), A(.10, .24, -1),    .0265, .0245, .0300, w(Shin=.85, Foot=.15)),
             (A(.1845, .1070, .209), A(.10, -.10, -1),   .0295, .0250, .0365, w(Shin=.5, Foot=.5)),
             (A(.1870, .1005, .186), A(.10, -.52, -1),   .0285, .0235, .0340, w(Shin=.15, Foot=.85)),
             (A(.1895, .0830, .158), A(.10, -.72, -1),   .0235, .0205, .0255, w(Foot=1)),
             (A(.1930, .0600, .126), A(.10, -.75, -1),   .0225, .0200, .0240, w(Foot=1)),
             (A(.1955, .0390, .099), A(.12, -.85, -1),   .0255, .0215, .0270, w(Foot=1)),
             (A(.1980, .0160, .072), A(.13, -1.0, -1),   .0330, .0225, .0280, w(Foot=1)),
             (A(.2010, -.0030, .0560), A(.16, -1.3, -1), .0375, .0200, .0260, w(Foot=1))]
    ids = []
    for k, (c, d, hw, f, b, wt) in enumerate(rings):
        d = unit(d)
        right = unit(A(1, 0, 0) - d * d[0])
        front = unit(np.cross(right, d))
        front = front if front[1] < 0 else -front
        flat = np.interp(k, (6, 9), (0, 1))
        pts = []
        for j in range(8):
            a = np.radians(-67.5 + 45 * j)
            r, u = np.sin(a) * 1.08, np.cos(a) * 1.08
            row = (-1, -.36, .36, 1)[j if j < 4 else 7 - j]
            r, u = r + (row - r) * flat, u + ((.8 if abs(row) == 1 else 1.1) * np.sign(u) - u) * flat
            pts.append(c + right * r * hw + front * u * (f if u > 0 else b))
        ids.append(add(pts, wt))
    HALLUX = 7                               # the rear toe leaves the back between this ring and the next
    for k in range(len(ids) - 1):
        for j in range(8):
            if not (k == HALLUX and j == 5):
                F.append((ids[k][j], ids[k][(j + 1) % 8], ids[k + 1][(j + 1) % 8], ids[k + 1][j]))
    e = ids[-1]
    h0, h1 = ids[HALLUX], ids[HALLUX + 1]

    def toe(name, root, path, size, claw, start, bones):
        """root: 4 cage vertices (top left, top right, bottom right, bottom left).  path: centre points of the joints,
        size: half width at the joints.  Each bone gets a narrow ring at its joints and a full pad between."""
        path = [A(*p) for p in path]
        bones.append((name, path, claw))
        seq = []                             # centre, direction, half width, half height above, below, weight
        n = len(path) - 1
        for i in range(n):
            a, b = path[i], path[i + 1]
            here, prev = f'{name}{i + 1}', f'{name}{i}' if i else 'Foot'
            d = b - a
            s = lambda t: size[i] + (size[i + 1] - size[i]) * t
            if i or start:
                into = unit(d) + unit(a - path[i - 1]) if i else d
                seq.append((a, into, s(0) * .90, s(0) * 1.16, s(0) * .66, w(**{here: .5, prev: .5})))
            seq.append((a + d * .30, d, s(.3) * 1.04, s(.3) * .92, s(.3) * 1.22, w(**{here: .95, prev: .05})))
            seq.append((a + d * .68, d, s(.68) * 1.12, s(.68) * .90, s(.68) * 1.36, w(**{here: 1})))
        last, d = path[-1], unit(path[-1] - path[-2])
        q, cw = size[-1], w(**{f'{name}{n + 1}': 1})
        half = w(**{f'{name}{n}': .5, f'{name}{n + 1}': .5})
        up = unit(A(0, 0, 1) - d * d[2])
        seq.append((last, d, q * 1.02, q * 1.12, q * .92, half))
        seq.append((last + d * q * .62, d, q * .84, q * .98, q * .70, cw))     # the skin ends in a lip round the claw
        c0 = last + d * q * .66
        R0 = q * .74
        L = claw
        for t, r in ((0, 1.), (.10, 1.0), (.32, .86), (.55, .64), (.77, .38), (.93, .23), (1., .15)):
            a0, a1 = -.45, 1.30              # an arc: out and a little up, then over and down
            ang = a0 + t * (a1 - a0)
            c = c0 + (d * (np.sin(ang) - np.sin(a0)) + up * (np.cos(ang) - np.cos(a0))) * L / (a1 - a0) + up * q * .18
            seq.append((c, d * np.cos(ang) - up * np.sin(ang), R0 * r * .82, R0 * r * 1.12, R0 * r * 1.0, cw))
        before = root
        for c, d, hw, hu, hd, wt in seq:
            d = unit(d)
            right = unit(np.cross(A(0, 0, 1), d))
            upv = np.cross(d, right)
            k = 1 / .917
            now = add([c - right * hw * k + upv * hu * k, c + right * hw * k + upv * hu * k,
                       c + right * hw * k - upv * hd * k, c - right * hw * k - upv * hd * k], wt)
            for j in range(4):
                F.append((before[j], before[(j + 1) % 4], now[(j + 1) % 4], now[j]))
            before = now
        F.append(tuple(before))

    bones = []
    toe('In', [e[0], e[1], e[6], e[7]],
        [(.172, -.026, .0400), (.150, -.068, .0200), (.133, -.106, .0185)], (.0160, .0152, .0142), .054, True, bones)
    toe('Mid', [e[1], e[2], e[5], e[6]],
        [(.204, -.034, .0420), (.211, -.080, .0215), (.2165, -.122, .0185), (.2215, -.160, .0178)], (.0162, .0156, .0148, .0140), .058, True, bones)
    toe('Out', [e[2], e[3], e[4], e[5]],
        [(.233, -.022, .0400), (.265, -.056, .0205), (.291, -.086, .0180), (.313, -.113, .0172)], (.0158, .0150, .0142, .0134), .052, True, bones)
    toe('Back', [h0[5], h0[6], h1[6], h1[5]],
        [(.190, .062, .0480), (.183, .094, .0255), (.177, .126, .0245)], (.0178, .0172, .0160), .062, True, bones)
    return np.array(P), np.array(F), np.array(W), ids[0], ANK, bones


def subdivide(P, F):                         # Catmull-Clark on any columns (positions and weights alike)
    n = len(P)
    E = defaultdict(list)
    for f, q in enumerate(F):
        for a, b in zip(q, np.roll(q, -1)):
            E[(min(a, b), max(a, b))].append(f)
    fp = P[F].mean(1)
    key = {e: n + len(F) + i for i, e in enumerate(E)}
    ep = np.array([(P[a] + P[b] + sum(fp[f] for f in fs)) / 4 if len(fs) == 2 else (P[a] + P[b]) / 2 for (a, b), fs in E.items()])
    nf, ne = defaultdict(list), defaultdict(list)
    for f, q in enumerate(F):
        for a in q:
            nf[a].append(f)
    rim = defaultdict(list)
    for (a, b), fs in E.items():
        ne[a].append(b), ne[b].append(a)
        if len(fs) == 1:
            rim[a].append(b), rim[b].append(a)
    new = np.empty_like(P)
    for i in range(n):
        if i in rim:
            new[i] = P[i] * .75 + sum(P[j] for j in rim[i]) / 8
        else:
            k = len(nf[i])
            new[i] = (fp[nf[i]].mean(0) + np.mean([(P[i] + P[j]) / 2 for j in ne[i]], 0) * 2 + P[i] * (k - 3)) / k
    e = lambda a, b: key[(min(a, b), max(a, b))]
    Q = [(q[j], e(q[j], q[(j + 1) % 4]), n + f, e(q[j - 1], q[j])) for f, q in enumerate(F) for j in range(4)]
    return np.concatenate([new, fp, ep]), np.array(Q)


def topology(Q):
    ef, nb, vf = defaultdict(list), defaultdict(set), defaultdict(list)
    for f, q in enumerate(Q):
        for a, b in zip(q, np.roll(q, -1)):
            ef[(min(a, b), max(a, b))].append(f)
            nb[a].add(b), nb[b].add(a)
        for a in q:
            vf[a].append(f)
    return ef, nb, vf


def loop_at(V, Q, ef, nb, height):
    m = np.nonzero((V[:, 0] > 0) & (V[:, 0] < .3) & (abs(V[:, 2] - height) < .008))[0]
    s = m[V[m, 1].argmin()]
    b = max(nb[s], key=lambda x: (V[x] - V[s])[0] / np.linalg.norm(V[x] - V[s]))
    loop = [s, b]
    while True:
        a, b = loop[-2:]
        bad = {v for f in ef[(min(a, b), max(a, b))] for v in Q[f]}
        nxt = [x for x in nb[b] if x not in bad]
        assert len(nb[b]) == 4 and len(nxt) == 1, 'the cut ring is not a clean loop'
        if nxt[0] == s:
            return np.array(loop)
        loop.append(nxt[0])


P, F, W, top, ANK, bones = cage()
PW = np.c_[P, W]
for _ in range(2):
    PW, F = subdivide(PW, F)
FP, FW = PW[:, :3], PW[:, 3:]
cnt = defaultdict(int)
follow = {}
for q in F:
    for a, b in zip(q, np.roll(q, -1)):
        cnt[(min(a, b), max(a, b))] += 1
for q in F:
    for a, b in zip(q, np.roll(q, -1)):
        if cnt[(min(a, b), max(a, b))] == 1:
            follow[a] = b
rim = [next(iter(follow))]
while follow[rim[-1]] != rim[0]:
    rim.append(follow[rim[-1]])
assert len(rim) == len(follow) == 32
ring_dir = follow

drop = np.zeros(len(H), bool)
newV, newW, newQ, joints = [], [], [], {}
base_n = None
sides = []
ef, nb, vf = topology(HQ)
for s in (1, -1):
    V = H * A(s, 1, 1)
    loop = loop_at(V, HQ, ef, nb, CUT)
    # everything of this leg below the loop goes
    seen = set(loop)
    below = [x for x in nb[loop[0]] if x not in seen and V[x, 2] < V[loop[0], 2]]
    stack, gone = [min(below, key=lambda x: V[x, 2])], set()
    while stack:
        x = stack.pop()
        if x in gone or x in seen:
            continue
        gone.add(x)
        stack += nb[x]
    assert len(gone) < 8000
    drop[list(gone)] = True
    above = np.array([min((x for x in nb[v] if x not in gone and x not in seen), key=lambda x: -V[x, 2]) for v in loop])
    sides.append((s, V, loop, above))
keep = np.nonzero(~drop)[0]
num = np.cumsum(~drop) - 1
Q = [num[HQ[(~drop)[HQ].all(1)]]]
n = len(keep)
for s, V, loop, above in sides:
    T = V[loop]
    r = np.array(rim)
    # same way round, same starting column
    turn = lambda p: np.sign(np.cross(p - p.mean(0), np.roll(p, -1, 0) - p.mean(0))[:, 2].sum())
    if turn(FP[r]) != turn(T):
        r = r[::-1]
    flat = lambda p: (p - p.mean(0))[:, :2] / np.linalg.norm((p - p.mean(0))[:, :2], axis=1, keepdims=True)
    r = max((np.roll(r, k) for k in range(32)), key=lambda q: (flat(FP[q]) * flat(T)).sum())
    inward = {a: b for q in F for a, b in zip(q, np.roll(q, -1))}
    fnb = defaultdict(set)
    for q in F:
        for a, b in zip(q, np.roll(q, -1)):
            fnb[a].add(b), fnb[b].add(a)
    R = set(r)
    down = np.array([next(x for x in fnb[a] if x not in R) for a in r])
    B, tb = FP[r], FP[down] - FP[r]
    ta = T - V[above]
    gap = np.linalg.norm(B - T, axis=1).mean()
    ta = ta / np.linalg.norm(ta, axis=1, keepdims=True) * gap * 1.25
    tb = tb / np.linalg.norm(tb, axis=1, keepdims=True) * gap * 1.0
    rows = [num[loop]]
    for k in range(1, GAP_ROWS):
        t = k / GAP_ROWS
        p = (2 * t**3 - 3 * t**2 + 1) * T + (t**3 - 2 * t**2 + t) * ta + (-2 * t**3 + 3 * t**2) * B + (t**3 - t**2) * tb
        rows.append(np.arange(32) + n + len(FP) + (k - 1) * 32)
        newV.append((p * A(s, 1, 1), len(rows)))
    rows.append(r + n)
    gapV = np.concatenate([p for p, _ in newV])
    newV = []
    side_V = np.concatenate([FP * A(s, 1, 1), gapV])
    side_W = np.concatenate([FW, np.tile(w(Shin=1), (len(gapV), 1))])
    quads = [(a[j], a[(j + 1) % 32], b[(j + 1) % 32], b[j]) for a, b in zip(rows, rows[1:]) for j in range(32)]
    foot = F + n
    Q += [np.array(quads), foot if s == 1 else foot[:, ::-1]]
    joints[s] = (side_V, side_W)
    n += len(side_V)
V = np.concatenate([H[keep]] + [joints[s][0] for s in (1, -1)])
Q = np.concatenate(Q)
# one direction for every face: follow the body's
uses = defaultdict(list)
for f, q in enumerate(Q):
    for a, b in zip(q, np.roll(q, -1)):
        uses[(min(a, b), max(a, b))].append((f, a < b))
state = np.zeros(len(Q), int)
for seed in range(len(Q)):
    if state[seed]:
        continue
    state[seed], stack = 1, [seed]
    while stack:
        f = stack.pop()
        q = Q[f]
        for a, b in zip(q, np.roll(q, -1)):
            for g, fwd in uses[(min(a, b), max(a, b))]:
                if g != f and not state[g]:
                    state[g] = state[f] if fwd != next(x for h, x in uses[(min(a, b), max(a, b))] if h == f) else -state[f]
                    stack.append(g)
Q[state < 0] = Q[state < 0][:, ::-1]
u = np.array([len(x) for x in uses.values()])
h_open = sum(len(x) == 1 for x in ef.values())
val = np.bincount(np.concatenate([np.array(list(uses)).ravel()]))
new = np.arange(len(V)) >= len(keep)
print('vertices', len(V), 'kept', len(keep), 'new per leg', len(joints[1][0]), 'faces', len(Q), '(all quads)')
print('open edges', int((u == 1).sum()), 'in her own mesh', h_open, '| edges on 3+ faces', int((u > 2).sum()))
print('kept vertices moved by', abs(V[:len(keep)] - H[keep]).max(), '| most edges at one new vertex', val[new].max(), '| lowest', V[:, 2].min().round(4))
for t in TOES:
    own = FW[:, [k for k, n_ in enumerate(NAMES) if n_.startswith(t)]].sum(1) > .9
    tip = FW[:, NAMES.index(f'{t}{SEG[t] + 1}')] > .9
    print(t, 'lowest: toe', FP[own & ~tip, 2].min().round(4), 'claw', FP[tip, 2].min().round(4))
chains = {f'{t}': np.array([*map(list, p)]) for t, p, _ in bones}
claws = {t: c for t, _, c in bones}
np.savez(OUT, V=V, Q=Q, human=keep, n_leg=len(joints[1][0]), W=joints[1][1], names=NAMES, ankle=ANK,
         **{'chain_' + t: p for t, p in chains.items()}, **{'claw_' + t: c for t, c in claws.items()})
