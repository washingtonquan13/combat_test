"""What a generated model says about a beard, without its hairs, which are five times too thick: where it grows, how far it stands
off the skin, which way it lies and its colour. groom.py grows real hairs from that.
  python -I read.py TAKE_DIR OUT.npz [burn=.30]
Maps over WINDOW of the face picture, one dot about half a millimetre: cover 0..1, height mm, way (twice the angle, as long as it is sure), colour."""
import sys, numpy as np, cv2
SRC, OUT = sys.argv[1:3]; K = dict(burn=.30); K.update({a.split('=')[0]: float(a.split('=')[1]) for a in sys.argv[3:]})
WINDOW = (.14, .28, .72, .68); HIGH = 16.; ss = lambda x, a, b: (lambda t: t * t * (3 - 2 * t))(np.clip((x - a) / (b - a), 0, 1)); nz = lambda a: a / np.maximum(np.linalg.norm(a, axis=-1, keepdims=True), 1e-9)
L = lambda n: np.load(f'{SRC}/{n}.npy'); C, P, S, N = L('raw_colour'), L('raw_place'), L('on_skin'), L('skin_way'); H, W = C.shape[:2]; ok = (P[..., 3] > .5) & (S[..., 3] > .5); N = nz(N[..., :3])
raw = ((P - S)[..., :3] * N).sum(-1) * 1000; side = np.linalg.norm((P - S)[..., :3], axis=-1) * 1000; raw[~ok] = 0; C = C[..., :3].clip(0, 1); lum = C @ np.float32([.3, .59, .11])
v, u = np.mgrid[0:H, 0:W].astype('f4'); u = WINDOW[0] + (u + .5) / W * WINDOW[2]; v = WINDOW[1] + (v + .5) / H * WINDOW[3]; x = np.abs(u - .5)
blur = lambda a, s: cv2.GaussianBlur(a.astype('f4'), (0, 0), s) if s < 25 else cv2.resize(cv2.GaussianBlur(cv2.resize(a.astype('f4'), (W // 8, H // 8), interpolation=cv2.INTER_AREA), (0, 0), s / 8), (W, H), interpolation=cv2.INTER_CUBIC)

# ---- where a beard may be at all
lx = [0, .03, .06, .09, .118]; top, low = np.interp(x, lx, [.590, .583, .587, .601, .622]), np.interp(x, lx, [.668, .666, .658, .643, .624])
lip = np.where(x > .118, np.hypot(x - .118, v - .623), np.where(v < .623, top - v, v - low))                                        # how far off the lips
may = ss(v, .528, .538) * (x < .16) + (x >= .16) * ss(v, np.interp(x, [.16, .23, .262, .3], [.53, .45, K['burn'], K['burn']]), np.interp(x, [.16, .23, .262, .3], [.56, .48, K['burn'] + .05, K['burn'] + .05]))
may = may * (1 - ss(x, .295, .31)) * (1 - ss(v, .885, .915)) * ss(lip, .002, .008) * ss(np.hypot(x - .112, v - .624), .015, .021) * (1 - ss(v, np.interp(x, [.12, .18, .24, .30], [.90, .86, .79, .70]), np.interp(x, [.12, .18, .24, .30], [.93, .89, .82, .74])))

# ---- skin colour under the hair, filled in from the bare skin round it
face = ok & (lip > .012) & (v > .47) & (v < .87) & (x < .27); tone = np.median(lum[face & (v < .53) & (x < .2)]); bare = face & (blur(lum, 5) > tone * .80) & (blur(lum, 14) > tone * .74)
def fill(a, w):
    out = np.zeros_like(a, 'f4'); got = np.zeros_like(lum, 'f4')
    for s in (24, 60, 140, 320, 800):
        k = blur(w.astype('f4'), s); r = np.dstack([blur(a[..., i] * w, s) for i in range(a.shape[2])]) / np.maximum(k, 1e-5)[..., None]; g = (1 - got) * np.clip(k * 6, 0, 1); out += r * g[..., None]; got += g
    return out / np.maximum(got, 1e-4)[..., None]
SK = fill(C, bare); hairy = ok & (blur(lum, 10) < tone * .45) & (may > .5) & (v > .6); dark = np.percentile(C[hairy], 30, axis=0) if hairy.sum() > 5000 else np.percentile(C[ok & (may > .5)], 3, axis=0)
d = SK - dark; a = ((SK - C) * d).sum(-1) / np.maximum((d * d).sum(-1), 1e-4); cover = ss(a, .16, .62) * may; cover[~ok] = 0
_, lab, st, mid = cv2.connectedComponentsWithStats((cover > .3).astype('u1'), connectivity=8)                 # a loose tuft on the mouth is the lips' own shadow
for i in range(1, len(st)):
    mx, my_ = abs(WINDOW[0] + mid[i][0] / W * WINDOW[2] - .5), WINDOW[1] + mid[i][1] / H * WINDOW[3]
    if mx < .135 and .595 < my_ < .665 and 40 < st[i][4] < 20000 and mx > .05: cover[cv2.dilate((lab == i).astype('u1'), np.ones((9, 9))) > 0] = 0; print('tuft off the mouth', round(mx, 3), round(my_, 3), st[i][4])
print('skin', tone.round(3), 'hair', dark.round(3), 'dense', round(float(hairy.mean()), 3), 'covered', round(float((cover > .5).mean()), 3))

# ---- height over the skin: the two faces differ a little, which the bare skin shows
flat = (ok & (cover < .1) & (blur(cover, 12) < .05) & (np.abs(raw) < 9) & (v > .5) & (lip > .0)); off = fill(raw[..., None], flat)[..., 0]
thick = blur(cover, 14); deep = ss(blur((thick > .5).astype('f4'), 90), .55, .95)      # well inside the beard the model's own outline counts
h = np.clip(raw - off * (1 - deep), 0, HIGH - .5); h = h * ss(thick, .12, .55); h[side > 16] = 0; h = np.where(ok, h, blur(h, 6)); h = cv2.medianBlur(h.astype('f4'), 3)
step = np.linalg.norm(np.gradient(S[..., :3], axis=1), axis=-1) * 1000; mm = float(np.median(step[(may > .5) & ok])); print('mm a dot %.4f' % mm); hs = blur(h, 1.3 / mm); print('height mm, 50/90/99%', np.percentile(h[cover > .5], [50, 90, 99]).round(1))

# ---- the way the hairs lie: across the steepest change, averaged over a lock. Short where the model shows no one way
my = float(np.median(np.linalg.norm(np.gradient(S[..., :3], axis=0), axis=-1)[(may > .5) & ok]) * 1000)
g = blur(lum, 1.2) + .05 * blur(h, 1.2); dx, dy = cv2.Sobel(g, cv2.CV_32F, 1, 0) / mm, cv2.Sobel(g, cv2.CV_32F, 0, 1) / my; q = .3 / mm; xx, yy, xy = blur(dx * dx, q), blur(dy * dy, q), blur(dx * dy, q); m = np.sqrt((xx - yy) ** 2 + 4 * xy * xy) + 1e-9
w = cover + 1e-3; q = 1.3 / mm; c2, s2 = blur(-(xx - yy) / m * w, q) / blur(w, q), blur(-2 * xy / m * w, q) / blur(w, q)
pure = (ss(a, .62, .92) * may).astype('f4'); q = 1.5 / mm; k = np.maximum(blur(pure, q), 1e-3)[..., None]; kn = np.clip(blur(pure, q) * 20, 0, 1)[..., None]; near = np.dstack([blur(C[..., i] * pure, q) for i in range(3)]) / k * kn + dark * (1 - kn)
hs = blur(h * cover, .8 / mm) / np.maximum(blur(cover, .8 / mm), .05); top_ = cv2.dilate(blur(h, .25 / mm), np.ones((9, 9))); hs = np.maximum(hs, .75 * blur(top_, .8 / mm))      # hairs reach the outline, not the average between them
small = lambda a: cv2.resize(a.astype('f4'), (W // 4, H // 4), interpolation=cv2.INTER_AREA)
np.savez_compressed(OUT, cover=small(cover), height=small(hs), way=np.dstack([small(c2), small(s2)]), colour=small(near), may=small(may), window=WINDOW)
