"""The hair strips.py wrote, small enough for the game: every hair and every place along it once, in a picture the shader builds the ribbons from.
  python -I pack.py DIR OUT
DIR: hair.bin, hair.json, guides.bin. OUT: cards.bin (the picture, RGBA8, then each group's indices) and cards.json. Hairs of about as many corners make a
group, a mesh with nothing in it but indices: corner number = (hair x rows + row) x 2 + side. hair_strips.gdshaderinc, PACKED, reads it."""
import sys, os, json, numpy as np
DIR, OUT = sys.argv[1:3]; os.makedirs(OUT, exist_ok=True); j = json.load(open(DIR + '/hair.json')); n = j['points']; f = np.memmap(DIR + '/hair.bin', '<f4', 'r'); at = 0
def take(k):
    global at; v = np.array(f[at:at + n * k]).reshape(n, k); at += n * k; return v
V, N, T, C0, C1, C, C2 = [take(k) for k in (3, 3, 4, 4, 4, 4, 4)]; V, N, T, C0, C1, C, C2 = V[::2], N[::2], T[::2, :3], C0[::2], C1[::2], C[::2], C2[::2]; n //= 2
s = np.flatnonzero(C1[:, 2] == 0); rows = np.diff(np.r_[s, n]); H = len(s); long_ = C2[s, 3] * 1000; soft = s >= j['soft_from'] // 2
SOLID, SOFT, WIDE = [4, 9, 14, 22], [3, 6, 14], 4096
want = np.where(soft & (rows <= 6), np.where(long_ < 3.5, 3, 6), rows); of = np.zeros(H, int)
for flag, sizes in ((False, SOLID), (True, SOFT)): k = soft == flag; of[k] = np.array(sizes)[np.minimum(np.searchsorted(sizes, want[k]), len(sizes) - 1)]
lo, hi = V.min(0) - 1e-4, V.max(0) + 1e-4; nz = lambda a: a / np.maximum(np.linalg.norm(a, axis=-1, keepdims=True), 1e-9)
def byte(x): return (np.clip(x, 0, 1) * 255).round().astype('u1')
def pair(x): x = np.clip(x, 0, 65535).round().astype(int); return (x >> 8).astype('u1'), (x & 255).astype('u1')
def oct_(v): v = nz(v); v = v / np.abs(v).sum(-1, keepdims=True); a = v[..., :2]; b = (1 - np.abs(a[..., ::-1])) * np.where(a >= 0, 1, -1); a = np.where(v[..., 2:] < 0, b, a); return byte(a[..., 0] * .5 + .5), byte(a[..., 1] * .5 + .5)
wide, rank = C[s, 3] * .5, C1[s, 1]; groups, sheet, index, base = [], [], [], 0
for flag, sizes in ((False, SOLID), (True, SOFT)):
    for R in sizes:
        h = np.flatnonzero((of == R) & (soft == flag))
        if not len(h): continue
        gone = wide[h] / ((.25 if flag else .5) * np.maximum(rank[h] - 1 / 24, 1e-3)); o = np.argsort(-gone, kind='stable'); h, gone = h[o], gone[o]     # longest seen first
        x = np.linspace(0, 1, R)[None] * (rows[h] - 1)[:, None]; a = np.minimum(x.astype(int), (rows[h] - 2)[:, None]); u = (x - a)[..., None]; a = a + s[h][:, None]; mix = lambda A: A[a] * (1 - u) + A[a + 1] * u
        X = mix(V); p16 = [pair((X[..., k] - lo[k]) / (hi[k] - lo[k]) * 65535) for k in range(3)]; out, way = oct_(mix(N)), oct_(mix(T)); half = np.abs(mix(C1[:, :1])[..., 0]); block = byte(mix(C0) / 12.8 + .5)
        point = np.stack([*p16[0], *p16[1], *p16[2], *out, *(block[..., k] for k in range(4)), *way, byte(half / .5), np.zeros(half.shape, 'u1')], -1)
        i = s[h]; e = i + rows[h] - 1; twist = C2[i, 2] > 1.5; share = np.where(twist, 0, C2[i, 2]); g2 = np.where(twist, 0, C2[i, 1]); r16 = pair(rank[h] * 65535); ga, gb = pair(C2[i, 0]), pair(g2)
        hair = np.stack([*(byte(C[i, k]) for k in range(4)), *r16, byte(share), byte(C2[i, 3] / .5), *ga, *gb, byte(np.where(twist, C2[i, 1], 0)), byte(np.where(twist, C2[e, 1], 0)), byte(twist * 1.), np.zeros(len(h), 'u1')], -1)
        q = (np.arange(len(h))[:, None] * R + np.arange(R - 1)[None]) * 2; I = np.stack([q, q + 1, q + 2, q + 1, q + 3, q + 2], -1).astype('<i4'); one = (R - 1) * 6
        cast = np.zeros(0, '<i4') if flag else I[rank[h] < j['cast'] / 2 / max(j['triangles'], 1)].ravel()
        groups.append(dict(rows=R, soft=flag, hairs=len(h), hairs_at=base, points_at=base + len(h) * 4, index=int(I.size), cast=int(cast.size), fewer={str(px): int((gone > px).sum()) * one for px in (.8, 2., 5.)}))
        sheet += [hair.reshape(-1, 4), point.reshape(-1, 4)]; base += len(h) * 4 + len(h) * R * 4; index += [I.ravel(), cast]
S = np.concatenate(sheet); high = -(-len(S) // WIDE); S = np.r_[S, np.zeros((high * WIDE - len(S), 4), 'u1')]
with open(OUT + '/cards.bin', 'wb') as w: w.write(S.tobytes()); [w.write(i.astype('<i4').tobytes()) for i in index]
json.dump(dict(size=[WIDE, high], low=lo.tolist(), high=hi.tolist(), groups=groups), open(OUT + '/cards.json', 'w'))
print('hairs', H, 'picture %.1f MB' % (S.size / 1e6), 'indices %.1f MB' % (sum(i.size for i in index) * 4 / 1e6), [(g['rows'], g['soft'], g['hairs']) for g in groups])
