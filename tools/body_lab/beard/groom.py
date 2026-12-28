"""Grows a beard, hair by hair, inside the shape read.py took from a model.
  python -I groom.py STYLE.npz TAKE_DIR GROOMS.json TYPE OUT_DIR [key=value ...]     only_stubble=1: a few days' stubble by itself, no hairs
Everything follows one map of density: the painted stubble under the beard, the hairs, and how long and thick they are near its borders.
stubble.png: r cover, g one number per hair, b how closed the beard over the skin is (skin.gdshader).
groom.bin + groom.json: one ribbon a hair, in the order they may be left out from afar. Each corner is kept as a place in the face picture and
a height over the skin, so the same beard fits every head (field.py) and moves with its face shapes (groom.gdshader)."""
import sys, os, json, numpy as np, cv2
from scipy.spatial import cKDTree
STYLE, TAKE, GROOMS, TYPE, OUT = sys.argv[1:6]; os.makedirs(OUT, exist_ok=True)
J = json.load(open(GROOMS, encoding='utf8')); K = {**J['any'], **J[TYPE]}; K.update({a.split('=')[0]: json.loads(a.split('=')[1]) for a in sys.argv[6:]})
if K.get('only_stubble'): K.update(J['stubble'])
WINDOW = (.14, .28, .72, .68); rng = np.random.default_rng(int(K['seed'])); U = rng.uniform
nz = lambda a: a / np.maximum(np.linalg.norm(a, axis=-1, keepdims=True), 1e-9)
ss = lambda x, a, b: (lambda t: t * t * (3 - 2 * t))(np.clip((x - a) / (b - a), 0, 1))
dot = lambda a, b: (a * b).sum(-1, keepdims=True)
z = np.load(STYLE); C, Hm, WAY, MAY = z['cover'], z['height'], z['way'], z['may']; H, W = C.shape
near4 = lambda n: cv2.resize(np.load(f'{TAKE}/{n}.npy')[..., :4].astype('f4'), (W, H), interpolation=cv2.INTER_AREA)
S4, N4 = near4('on_skin'), near4('skin_way'); bad = (S4[..., 3] < .999)
def close(a):                                                                          # holes of the lips and the picture's edge: from the nearest skin
    i = cv2.distanceTransformWithLabels(bad.astype('u1'), cv2.DIST_L2, 5, labelType=cv2.DIST_LABEL_PIXEL)[1]; back = np.zeros(i.max() + 1, int); back[i[~bad]] = np.flatnonzero(~bad.ravel()); return a.reshape(-1, a.shape[-1])[back[i]]
S = close(S4)[..., :3] * 1000; N = close(N4)[..., :3]; blur = lambda a, s: cv2.GaussianBlur(a.astype('f4'), (0, 0), s); S = blur(S, 1.2); N = nz(blur(N, 2.5))
Su, Sv = np.gradient(S, axis=1) * W / WINDOW[2], np.gradient(S, axis=0) * H / WINDOW[3]; mm = float(np.median(np.linalg.norm(Su, axis=-1)[MAY > .5])) * WINDOW[2] / W
v, u = np.mgrid[0:H, 0:W].astype('f4'); u = WINDOW[0] + (u + .5) / W * WINDOW[2]; v = WINDOW[1] + (v + .5) / H * WINDOW[3]; x = np.abs(u - .5)


def noise(P, size, seed):
    r = np.random.default_rng(seed); k = nz(r.normal(size=(18, 3))) * r.uniform(.6, 1.5, 18)[:, None] / size * 2.2
    return np.cos(P @ k.T + r.uniform(0, 6.28, 18)).sum(-1) / 3.


# ---- the map of density. The model's border is cut hard: here it thins out over some millimetres, and unevenly
LIP_X = [0, .03, .06, .09, .118]; LIP_TOP = [.590, .583, .587, .601, .622]
lipzone = (v < .625) & (x < .135) & (v > .5)
soft = blur(C, K['feather'] / mm); wide = blur(C, 2.2 * K['feather'] / mm); tip = blur(C, .5 / mm)
upper = lipzone * ss(np.interp(x, LIP_X, LIP_TOP) - v, .004, .02)                        # the upper border of the moustache thins out further
reach = soft * (1 - .5 * upper) + wide * .5 * upper; n1, n2 = noise(S, 7., 1), noise(S, 2.6, 2)
D = ss(reach + K['ragged'] * (.07 * n1 + .07 * n2) * 4 * reach * (1 - reach), .05, .92) * np.clip(1 + K['patchy'] * (.5 * n1 + .4 * n2), .1, 1.4)
phil = np.exp(-((x + .003 * n2) / K['gap_wide']) ** 2) * lipzone; D = np.maximum(D, phil * ss(v, .545, .572) * K['gap_fill'] * ss(blur(C, 5 / mm), .02, .14)) * ss(MAY, .02, .5); D *= 1 - .45 * phil * ss(-v, -.572, -.548)
thin = np.clip(1 + .12 * n1 + .22 * n2, .4, 1.5)                                    # what a model leaves out: thin hair up towards the nose, and beside the tuft under the lip
D = np.maximum(D, K['lip_fill'] * ss(v + .0012 * n1 - .10 * np.maximum(x - .05, 0), .533, .572) * (1 - ss(x + .002 * n1, .075, .125)) * ss(np.interp(x, LIP_X, LIP_TOP) - v, .001, .006) * thin * (v < .625))
D = np.maximum(D, K['chin_fill'] * (.45 * ss(v, .668, .70) + .55 * ss(v, .69, .735)) * (1 - ss(v, .76, .80)) * (1 - .55 * ss(x, .025, .06)) * (1 - ss(x + .003 * n1, .10, .16)) * thin * ss(MAY, .3, 1))
# the cheek: one soft slanting line from the ear to the corner of the moustache. It ends beside the ear, with bare skin up to the hair of the head (burn_top)
CX, CY = [.13, .15, .185, .225, .262, .285, .297, .303], [.618, .605, .580, .550, .500, .450, .400, .340]; BV, BX = [.34, .50, .56, .60, .65], [.316, .320, .311, .303, .292]
line = blur(np.interp(x, CX, CY) + K['cheek_line'] * (1 - ss(x, .235, .275)), 2 / mm) + .004 * n1 * K['ragged']; soft_ = K['cheek_soft']; back = np.interp(v, BV, BX) + .0015 * n2; below = ss(v - line, -.35 * soft_, .65 * soft_)
cheek = ss(x, .135, .16) * (1 - ss(x - back, -.006, .003)); rises = ss(v + .012 * n1 + .010 * n2, K['burn_top'], K['burn_top'] + K['burn_fade']) ** 2.2; side_ = ss(x, .135, .16) * (v < .60)
D = D * (1 - side_ * (1 - ss(v - line, -.5 * soft_, .25 * soft_))) * (1 - side_ * (1 - rises)) * (1 - ss(x - back, -.004, .005) * (v < .56))
D = np.maximum(D, cheek * below * rises * (1 - ss(v, .70, .77)) * (1 - ss(v - np.interp(x, [.14, .20, .26, .30], [.80, .78, .70, .66]), -.03, .02)) * K['cheek_fill'] * np.clip(1 + K['patchy'] * (.5 * n1 + .5 * n2), .3, 1.3))
round_ = ss(blur(D, 6. / mm), .03, .45) * ss(MAY, .3, 1) * np.clip(1 + .5 * n1 + .5 * n2, 0, 2)              # single hairs that grow beyond the border
D = np.maximum(D, K['beyond'] * round_)
D = np.where(D > .4, .4 + (K['most_dense'] - .4) * np.tanh((D - .4) / max(K['most_dense'] - .4, .05)), D)
FAINT = ss(blur(D, K['shadow_out'] / mm) + .02 * n2, .02, .75) * ss(MAY, .02, .5); FAINT = np.maximum(FAINT, .5 * round_)       # the shadow of shaved hair, a little further out than the beard
full = K['least_high'] * ss(blur(D, 2.5 / mm), .35, .95) * np.where(lipzone, .6, 1); HT = Hm * K['volume']; HT = np.sqrt(HT ** 2 + blur(full, 1.5 / mm) ** 2); grown = ss(blur((v - line) * (x > .13) + .2 * (x <= .13), 4 / mm), .0, .12); HT = np.minimum(HT, np.interp(v, [.34, .46, .56, .62], [1.3, 2.2, 7, 20]) + 20 * (x < .15))
HT = HT * (1 - grown) + np.maximum(HT, K['body'] * ss(blur(D, 3 / mm), .3, .9) * np.interp(x, [0, .13, .25, .30], [1, 1, .9, .7]) * ~lipzone) * grown; HT = blur(HT, 2.5 / mm)       # short at the line, full at the jaw and the chin
HT = np.maximum(HT, lipzone * K['lip_body'] * ss(blur(D, 1.5 / mm), .25, .9)); HT *= 1 - side_ * (1 - (.12 + .88 * rises)); HT *= np.clip(1 + K['regions'] * noise(S, 17., 21), .6, 1.4); SMOOTH = blur(HT * (.2 + .8 * ss(D, .15, .85)), 2.5 / mm); HT *= np.clip(1 + K['lumps'] * (.55 * noise(S, 6., 11) + .45 * noise(S, 2.8, 12)), .45, 1.5); HT = blur(HT, 1.) * (.2 + .8 * ss(D, .15, .85));      # the models are thin where a full beard is not
full_ = 1 + K['chin_full'] * ss(v, .69, .75) * (1 - ss(x, .1, .17)); HT *= full_; SMOOTH = np.maximum(SMOOTH * full_ * 1.1, HT)

# ---- which way they lie: down and out over the lip, along the cheek to the jaw, down off the chin; and the model's own way where it is sure
sg = np.sign(S[..., :1]); flow = np.zeros_like(S); flow[..., 1] = -1
m = ss(v, .52, .54) * (1 - ss(v, .60, .64)) * (1 - ss(x, .13, .17)); flow[..., 0] += sg[..., 0] * m * np.interp(x, [0, .02, .1], [.15, .8, 1.15])
under = ss(-N[..., 1], .35, .85); flow[..., 2] -= under * .8; flow[..., 1] *= 1 - .5 * under
flow[..., 2] += ss(x, .14, .2) * (1 - ss(v, .70, .78)) * .28; flow = nz(flow - N * dot(flow, N))
Tx = nz(Su - N * dot(Su, N)); By = np.cross(Tx, N); a = .5 * np.arctan2(WAY[..., 1], WAY[..., 0]); own = Tx * np.cos(a)[..., None] + By * np.sin(a)[..., None]; g = dot(own, flow)
sure = np.hypot(WAY[..., 0], WAY[..., 1])[..., None] * ss(np.abs(g), .55, .85) * K['as_model']; flow = nz(flow * (1 - sure) + own * np.sign(g) * sure)
turn = (K['stray'] * noise(S, 9., 5) + .6 * K['stray'] * noise(S, 3., 6))[..., None]; flow = nz(np.dstack([blur(flow[..., i], 1.5) for i in range(3)])); flow = nz(flow * np.cos(turn) + np.cross(N, flow) * np.sin(turn))

E, F, G = dot(Su, Su), dot(Su, Sv), dot(Sv, Sv); DET = np.maximum(E * G - F * F, 1e-3)
ALL = np.dstack([S, N, flow, Su, Sv, E, F, G, DET, HT, D, SMOOTH]).astype('f4'); AREA = np.sqrt(DET[..., 0]) * WINDOW[2] / W * WINDOW[3] / H
def at(uv):
    q = uv.reshape(-1, 2); r = map_(ALL, q); return r.reshape(uv.shape[:-1] + (-1,))
def map_(A, q):
    X, Y = np.clip((q[:, 0] - WINDOW[0]) / WINDOW[2] * W - .5, 0, W - 1.001), np.clip((q[:, 1] - WINDOW[1]) / WINDOW[3] * H - .5, 0, H - 1.001); i, k = X.astype(int), Y.astype(int); fx, fy = (X - i)[:, None], (Y - k)[:, None]
    return (A[k, i] * (1 - fx) + A[k, i + 1] * fx) * (1 - fy) + (A[k + 1, i] * (1 - fx) + A[k + 1, i + 1] * fx) * fy
def step(r, t):                                                                         # millimetres along the skin -> in the picture
    p, q = dot(t, r[..., 9:12]), dot(t, r[..., 12:15]); E, F, G, d = r[..., 15:16], r[..., 16:17], r[..., 17:18], r[..., 18:19]; return np.concatenate([(G * p - F * q) / d, (E * q - F * p) / d], -1)
def roots(want, most):
    """evenly spread: of places drawn too many, the ones with a closer neighbour go first"""
    n = rng.poisson(np.minimum(want * AREA * 2.2, 8)); k = np.repeat(np.arange(H * W), n.ravel()); r = rng.random((len(k), 2)); uv = np.stack([WINDOW[0] + (k % W + r[:, 0]) / W * WINDOW[2], WINDOW[1] + (k // W + r[:, 1]) / H * WINDOW[3]], 1)
    p = map_(S.astype('f4'), uv); d = map_(want[..., None].astype('f4'), uv)[:, 0]; near = cKDTree(p).query(p, k=4, workers=4)[0][:, 1:].mean(1) * np.sqrt(np.maximum(d, 1e-3)); score = near + U(0, .25, len(p)); cell = np.argsort(-score); keep = np.sort(cell[:int(len(p) / 2.2)]) if len(p) else cell
    # the choice must not empty thin places: score is already in units of the wanted spacing
    keep = rng.permutation(keep)[:most]; return uv[keep]


# ---- stubble, painted: every hair a short stroke
def paint():
    PW, PH = 4096, 3840; uv = roots(FAINT * K['stubble_mm2'], int(K['stubble_most'])); m = len(uv); r = at(uv); L = U(.5, 1.6, m) * K['stubble_long'] * (.6 + .4 * r[:, 20]); q = [uv]; ang = rng.normal(0, K['stubble_spread'], m); curl = rng.choice([-1, 1], m) * U(*K['stubble_curl'], m)
    for k in range(6): r = at(q[-1]); f = r[:, 6:9]; b = ang + curl * k / 6; q.append(q[-1] + step(r, (f * np.cos(b)[:, None] + np.cross(r[:, 3:6], f) * np.sin(b)[:, None]) * (L / 6)[:, None]))
    px = np.stack(q, 1); px = np.stack([(px[..., 0] - WINDOW[0]) / WINDOW[2] * PW, (px[..., 1] - WINDOW[1]) / WINDOW[3] * PH], -1) * 2; q_ = np.round(px * 16).astype(np.int32); dmm = 2 * PW / (W * mm)
    cover = np.zeros((PH * 2, PW * 2), 'u1'); num = np.zeros_like(cover); dark = (U(.6, 1, m) * np.interp(map_(FAINT[..., None], uv)[:, 0], [0, .5], [.55, 1]) * 255).astype(int); ids = rng.integers(20, 236, m); th = np.maximum(1, np.round(U(*K['thick'], m) * dmm)).astype(int)
    for i in range(m):
        cv2.polylines(cover, [q_[i, :5, None]], False, int(dark[i]), int(th[i]), cv2.LINE_AA, 4); cv2.polylines(cover, [q_[i, 4:, None]], False, int(dark[i] * .8), max(1, int(th[i]) // 2), cv2.LINE_AA, 4); cv2.polylines(num, [q_[i, :, None]], False, int(ids[i]), int(th[i]) + 2, cv2.LINE_8, 4)
    sm = lambda a: cv2.resize(a, (PW, PH), interpolation=cv2.INTER_AREA); f = sm((num > 0).astype('f4')); w = sm(num.astype('f4')); val = np.where(f > .05, w / np.maximum(f, .05), (blur(w, 6) + .128) / (blur(f, 6) + 1e-3))
    bed = cv2.resize(ss(blur(D * ss(HT, .3, 2.2), 1.1 / mm), .25, 1.05), (PW, PH), interpolation=cv2.INTER_CUBIC); cv2.imwrite(OUT + '/stubble.png', np.dstack([(bed * K['bed'] * 255).clip(0, 255).astype('u1'), val.clip(0, 255).astype('u1'), sm(cover)])); print(TYPE, 'painted', m)


def grow():
    R = int(K['rows']); uv = roots(D * K['hairs_mm2'], int(K['most'])); m = len(uv); r = at(uv); ht, d = r[:, 19], np.clip(r[:, 20], 0, 1); x, y = np.abs(uv[:, 0] - .5), uv[:, 1]; lip = (y < .625) & (x < .135)
    pos = r[:, :3]; fly = rng.random(m) < K['flyaways']; stray = fly & (rng.random(m) < K['long_strays'])
    # locks: neighbours that share a way, a length, a shade, and lie rounded, high in the middle and low at the sides, so there is shadow between them
    size, share = K['lock_mm'], ~fly; along = r[:, 6:9]; heads = rng.choice(m, max(4, int(m / (K['hairs_mm2'] * size * size * .8))), replace=False); near5 = cKDTree(pos[heads]).query(pos, k=6, workers=4)[1]
    off = pos[:, None] - pos[heads][near5]; run = (off * along[heads][near5]).sum(-1); wide = np.sqrt(np.maximum((off ** 2).sum(-1) - run ** 2, 0)); far = np.hypot(wide, run / K['lock_long']) * U(.75, 1.3, len(heads))[near5]; j = far.argmin(1); lock = near5[np.arange(m), j]; edge = np.clip(wide[np.arange(m), j] / (size * .62), 0, 1.3)
    lk = lambda s: rng.normal(0, s, len(heads))[lock] * share; lock_turn, lock_size, lock_tone = lk(K['lock_turn']), np.exp(lk(K['lock_size'])), rng.normal(0, 1, len(heads))[lock]; dome = np.where(fly, 1, 1 - K['lock_round'] * np.minimum(edge, 1) ** 2); layer = np.where(fly, U(.9, 1.3, m), .25 + .75 * rng.random(m) ** .75); layer = layer * dome * lock_size * np.where(stray, U(1.25, 1.8, m), 1); rise = np.radians(np.clip(rng.normal(K['rise'], K['rise_spread'], m), 6, 80)); rise = np.where(lip, rise * .8, rise)
    L = np.clip(ht * layer / np.sin(rise) * K['long'], K['least_long'], K['most_long']) * np.interp(d, [0, .7], [.45, 1]) * U(.7, 1.2, m) * np.where(lip, K['lip_long'], 1); top = np.interp(x, LIP_X, LIP_TOP); f = nz(step(r, r[:, 6:9])); vmm = 1 / np.maximum(np.abs(step(r, r[:, 6:9])[:, 1]), 1e-5)
    over = K['over_lip'] * np.clip(rng.normal(.35, .4, m) + .3 * noise(r[:, :3], 5., 9), -.3, 1.2); L = np.where(lip, np.minimum(L, np.maximum((top - y) * vmm / np.cos(rise) + over, .8)), L)      # to the edge of the lip, some a little over it
    ang = rng.normal(0, K['spread'], m) * np.where(fly, 2.5, 1) + lock_turn; chin = ss(y, .69, .74) * (1 - ss(x, .10, .2)); ds = (L / (R - 1))[:, None]; q = np.linspace(0, 1, R); UVs, hs = [uv], [np.full(m, -.15)]; cap = np.maximum(ht * layer, .25)
    for k in range(1, R):
        r = at(UVs[-1]); n, f = r[:, 3:6], r[:, 6:9]; f = f * np.cos(ang)[:, None] + np.cross(n, f) * np.sin(ang)[:, None]; up = rise * (1 - K['lie'] * q[k]); t = f * np.cos(up)[:, None] + n * np.sin(up)[:, None]
        t = nz(t + (np.array([0, -1, .22]) * chin[:, None] + np.array([0, -.35, 0])) * K['hang'] * q[k]); dh = dot(t, n)[:, 0] * ds[:, 0]; c = np.maximum(np.maximum(r[:, 19] * layer, cap * .6), .2) ; h = hs[-1] + dh; h = np.where(h > c * .7, c * (.7 + .3 * np.tanh((h / c - .7) / .3)), h); hs.append(np.maximum(h, .04 + .03 * k)); UVs.append(UVs[-1] + step(r, (t - n * dot(t, n)) * ds))
    P = np.stack(UVs, 1); h = np.stack(hs, 1); root = pos; phase = rng.uniform(0, 6.28, len(heads))[lock]; shade = K['lock_tone'] * lock_tone; i = heads[lock]
    w = np.clip(K['lock_pull'] * U(.6, 1.15, m) * share, 0, .92)[:, None] * q[None] ** 1.15 * (L / np.maximum(L[i], .1)).clip(.3, 1)[:, None]; P = P + (P[i] - P) * w[..., None]      # the tips of a lock come together
    for size, pull in K['clumps']:                                                       # large locks first, then finer ones inside them
        c2 = rng.choice(m, max(4, int(m / (K['hairs_mm2'] * size * size))), replace=False); i = c2[cKDTree(root[c2]).query(root, workers=4)[1]]; w = (pull * np.where(fly, .15, 1) * U(.5, 1.2, m))[:, None] * q[None] ** 1.3
        near = np.exp(-np.linalg.norm(root - root[i], axis=1) / size)[:, None]; w = np.clip(w * near * 1.5, 0, .9) * (L / np.maximum(L[i], .1)).clip(.3, 1)[:, None]; P = P + (P[i] - P) * w[..., None]; h = h + (h[i] - h) * w * .6; phase = phase + .5 * rng.uniform(0, 6.28, m)[i]; shade += .35 * rng.normal(0, 1, m)[i]
    # waves and curls: neighbours in a lock turn together, loosely
    lam, amp = U(*K['wave_mm'], m), U(*K['swing_mm'], m) * np.minimum(L / K['wave_mm'][0], 1); ph = phase + rng.normal(0, K['loose'], m); s = q[None] * L[:, None]; arg = 6.283 * s / lam[:, None] + ph[:, None]; g = np.minimum(1, q * 2.5)[None] * amp[:, None]
    # a coil turns round the hair's own way, wherever it points; a wave only swings to its side
    r = at(P); n = r[..., 3:6]; way = nz(np.gradient(r[..., :3] + n * h[..., None], axis=1)); way = nz(np.cumsum(way, 1)); side = np.cross(n, way) + 1e-4 * r[..., 6:9]; side = nz(side - way * dot(side, way)); lift = np.cross(way, side)
    curl = side * (g * (np.sin(arg) - np.sin(ph)[:, None] * (1 - q)))[..., None] + lift * (g * K['coil'] * np.cos(arg))[..., None]; out = dot(curl, n); P = P + step(r, curl - n * out); h = np.maximum(h + out[..., 0], np.where(q[None] > 0, .05, -.15))
    r = at(P); X = r[..., :3] + r[..., 3:6] * h[..., None]; way = nz(np.gradient(X, axis=1)); deep = np.maximum(np.maximum(r[..., 21], at(uv)[:, None, 21] * .6) - h, 0)
    thick = U(*K['thick'], m) * np.interp(d, [0, .6], [.6, 1]) * np.where(fly, .8, 1); taper = np.interp(q, [0, .12, .5, .8, 1], [.8, 1, .92, .6, .12]); half = thick[:, None] * taper[None] / 2
    follow = np.where((lip | ((x < .13) & (y < .69)))[:, None], 0., np.linspace(0, .85, R)[None]); two = lambda a: np.repeat(np.asarray(a, 'f4').reshape(m, R, -1)[:, :, None], 2, 2).reshape(m * R * 2, -1); sd = np.tile([-1, 1], m * R)[:, None]
    e = lambda a: np.repeat(np.asarray(a)[:, None], R, 1); tone = np.clip(.5 + .15 * rng.normal(size=m) + .10 * shade + .12 * stray, 0, 1); rank = (np.arange(m) + .5) / m
    blobs = [two(X / 1000), two(way), np.c_[two(P), two(h), two(follow)], np.c_[two(half) * sd, two(e(rank)), two(np.repeat(q[None], m, 0)), two(deep)], np.c_[two(e(uv[:, 0])), two(e(uv[:, 1]))], np.c_[two(e(tone)), two(e(rng.random(m))), two(e(d)), two(e(thick / .25))]]
    i = (np.arange(m)[:, None] * R + np.arange(R - 1)[None]).ravel() * 2; I = np.stack([i, i + 1, i + 2, i + 1, i + 3, i + 2], 1)
    with open(OUT + '/groom.bin', 'wb') as f:
        for b in blobs: f.write(b.astype('<f4').tobytes())
        f.write(I.astype('<i4').tobytes())
    json.dump(dict(points=m * R * 2, hairs=m, rows=R, triangles=len(I)), open(OUT + '/groom.json', 'w')); print(TYPE, 'hairs', m, 'triangles', len(I), 'long mm', np.percentile(L, [10, 50, 90]).round(1), 'high mm at the jaw', np.percentile(h[(y > .62) & (d > .5)].max(1), [50, 90]).round(1), 'area cm2', round(float((AREA * (D > .3)).sum() / 100)))


paint()
if not K.get('only_stubble'): grow()
