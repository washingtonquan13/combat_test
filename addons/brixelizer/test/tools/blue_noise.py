"""16 frames of 128x128 two-channel blue noise (void and cluster), shifted by the golden ratio per frame."""
import numpy as np, sys
N = 128
def vac(seed):
    r = np.random.default_rng(seed)
    y, x = np.meshgrid(np.minimum(np.arange(N), N-np.arange(N)), np.minimum(np.arange(N), N-np.arange(N)), indexing="ij")
    g = np.exp(-(x*x+y*y)/(2*1.9**2))
    big = np.tile(g, (2, 2))
    def add(e, i, s): a, b = divmod(i, N); e += s*big[N-a:2*N-a, N-b:2*N-b]
    n1 = N*N//10; m = np.zeros(N*N, bool); m[r.choice(N*N, n1, False)] = True
    e = np.zeros((N, N))
    for i in np.flatnonzero(m): add(e, i, 1)
    f = e.ravel()
    while True:
        c = np.argmax(np.where(m, f, -1)); m[c] = False; add(e, c, -1)
        v = np.argmin(np.where(m, 1e9, f)); m[v] = True; add(e, v, 1)
        if v == c: break
    rank = np.zeros(N*N, int); mm = m.copy(); ee = e.copy()
    for k in range(n1-1, -1, -1):
        c = np.argmax(np.where(mm, ee.ravel(), -1)); mm[c] = False; add(ee, c, -1); rank[c] = k
    for k in range(n1, N*N):
        v = np.argmin(np.where(m, 1e9, f)); m[v] = True; add(e, v, 1); rank[v] = k
    return (rank.reshape(N, N)+.5)/(N*N)
a, b = vac(1), vac(2)
out = b""
for i in range(16):
    out += (np.stack([(a+i*0.61803399) % 1, (b+i*0.7548776662) % 1], -1)*255.999).astype(np.uint8).tobytes()
open(sys.argv[1], "wb").write(out)
