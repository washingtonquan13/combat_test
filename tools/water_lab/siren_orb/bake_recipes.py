"""Bake the siren orb's own noise textures by recipe.

Each PoE2 texture the mats name is matched by the same kind of generator
(Worley F2-F1 caustics, Worley domes, domain-warped / ridged / low-frequency
fbm, Poisson dots, marble, radial rings, vector distortion fields, normal maps
from height, ...). The generator's output is then pulled toward the measured
statistics in recipe_targets.json (33 quantiles, 48-bin radial power spectrum,
18-bin spectral orientation histogram, radial / row profiles) by a few rounds
of alternating projection: spectrum amplitude (phases kept) then histogram.
Reads only recipe_targets.json; no PoE2 file is opened here.

    python -I bake_recipes.py            -> textures/<key>.png, textures/liquid08.r16
"""
import json, sys
from pathlib import Path
import numpy as np
from PIL import Image
from scipy.ndimage import map_coordinates, gaussian_filter
from scipy.spatial import cKDTree

sys.stdout.reconfigure(encoding="utf-8")
HERE = Path(__file__).resolve().parent
OUT = HERE / "textures"
T = json.loads((HERE / "recipe_targets.json").read_text(encoding="utf-8"))


# --- statistics helpers ----------------------------------------------------------

def freq_grid(h, w):
    fy = np.fft.fftfreq(h) * h
    fx = np.fft.fftfreq(w) * w
    FX, FY = np.meshgrid(fx, fy)
    return np.hypot(FX, FY), np.mod(np.arctan2(FY, FX), np.pi)


def target_amp(ch, h, w, use_orient=True):
    fr, ang = freq_grid(h, w)
    psd = np.asarray(ch["psd"])
    centres = (np.arange(48) + 0.5) * (min(h, w) / 2) / 48
    p = np.interp(fr, centres, psd, left=psd[0], right=psd[-1] * 0.25)
    if use_orient:
        o = np.asarray(ch["orient"]) * 18
        oi = np.minimum((ang / np.pi * 18).astype(int), 17)
        p = p * o[oi]
    a = np.sqrt(np.maximum(p, 0) * h * w)
    a[0, 0] = 0
    return a


def hist_match(x, q):
    r = np.argsort(np.argsort(x.ravel())).reshape(x.shape) / (x.size - 1)
    return np.interp(r, np.linspace(0, 1, len(q)), q)


def project(x, ch, iters=4, alpha=0.8, psd=True):
    h, w = x.shape
    a_t = target_amp(ch, h, w) if psd and "psd" in ch else None
    for _ in range(iters):
        if a_t is not None:
            X = np.fft.fft2(x - x.mean())
            m = np.abs(X) + 1e-9
            X = X / m * np.exp((1 - alpha) * np.log(m) + alpha * np.log(a_t + 1e-9))
            x = np.real(np.fft.ifft2(X))
        x = hist_match(x, ch["q"])
    return x


def fit_err(x, ch):
    """(quantile max abs error, radial PSD log10 RMS error over the populated band)."""
    qe = float(np.abs(np.quantile(x, np.linspace(0, 1, 33)) - np.asarray(ch["q"])).max())
    if "psd" not in ch:
        return qe, 0.0
    h, w = x.shape
    F = np.abs(np.fft.fft2(x - x.mean())) ** 2 / (h * w)
    fr, _ = freq_grid(h, w)
    idx = np.digitize(fr, np.linspace(0, min(h, w) / 2, 49)) - 1
    p = np.array([F[idx == i].mean() if (idx == i).any() else 0 for i in range(48)])
    t = np.asarray(ch["psd"])
    ok = t > t.max() * 1e-6
    return qe, float(np.sqrt(np.mean((np.log10(p[ok] + 1e-12) - np.log10(t[ok] + 1e-12)) ** 2)))


# --- generators (all tile) ---------------------------------------------------------

def spectral(ch, h, w, rng):
    ph = np.exp(2j * np.pi * rng.random((h, w)))
    return np.real(np.fft.ifft2(target_amp(ch, h, w) * ph))


def uv(h, w):
    y, x = np.mgrid[:h, :w]
    return (x + 0.5) / w, (y + 0.5) / h


def worley(n, h, w, rng, k=2):
    pts = rng.random((n, 2))
    tree = cKDTree(pts, boxsize=[1.0, 1.0])
    u, v = uv(h, w)
    d, i = tree.query(np.stack([u.ravel() % 1.0, v.ravel() % 1.0], -1), k=k)
    return d.reshape(h, w, k), i.reshape(h, w, k)


def warp(x, field_u, field_v, amount):
    h, w = x.shape
    y, xx = np.mgrid[:h, :w].astype(float)
    return map_coordinates(x, [y + field_v * amount * h, xx + field_u * amount * w], order=1, mode="grid-wrap")


def norm01(x):
    return (x - x.min()) / max(np.ptp(x), 1e-12)


def best_n(make, ch, h, w, seed, ns=(8, 16, 32, 64, 128, 256)):
    best = None
    for n in ns:
        x = hist_match(make(n, np.random.default_rng(seed)), ch["q"])
        e = fit_err(x, ch)[1]
        if best is None or e < best[0]:
            best = (e, n)
    return best[1]


def gen(recipe, ch, h, w, seed):
    x = structured(recipe, ch, h, w, seed)
    if x is not None:
        return x
    rng = np.random.default_rng(seed)
    if recipe == "caustic":        # Worley F2 - F1: bright webs on cell borders
        mk = lambda n, r: -np.diff(worley(n, h, w, r)[0], axis=-1)[..., 0]
        return project(mk(best_n(mk, ch, h, w, seed), rng), ch, iters=2, alpha=0.5)
    if recipe == "crack":          # caustic web plus ridged filaments
        mk = lambda n, r: -np.diff(worley(n, h, w, r)[0], axis=-1)[..., 0]
        c = norm01(mk(best_n(mk, ch, h, w, seed), rng))
        f = 1 - np.abs(spectral(ch, h, w, rng))
        return project(0.7 * c + 0.3 * norm01(f), ch, iters=2, alpha=0.5)
    if recipe == "domes":          # Worley F1 inverted: soft domes
        mk = lambda n, r: -worley(n, h, w, r, k=1)[0][..., 0]
        return project(mk(best_n(mk, ch, h, w, seed), rng), ch, iters=2, alpha=0.5)
    if recipe == "cell_soft":
        mk = lambda n, r: gaussian_filter(-worley(n, h, w, r, k=1)[0][..., 0], 2, mode="wrap")
        return project(mk(best_n(mk, ch, h, w, seed), rng), ch, iters=2, alpha=0.5)
    if recipe == "cell_warp":
        mk = lambda n, r: warp(-worley(n, h, w, r, k=1)[0][..., 0], *(norm01(spectral(ch, h, w, r)) - 0.5 for _ in range(2)), 0.08)
        return project(mk(best_n(mk, ch, h, w, seed), rng), ch, iters=2, alpha=0.5)
    if recipe == "dots":           # Poisson dots
        def mk(n, r):
            pts = r.random((n * 8, 2))
            d = cKDTree(pts, boxsize=[1, 1]).query(np.stack([c.ravel() for c in uv(h, w)], -1))[0].reshape(h, w)
            rad = 0.35 / np.sqrt(n * 8)
            return np.clip(1 - d / rad, 0, 1)
        return project(mk(best_n(mk, ch, h, w, seed), rng), ch, iters=2, alpha=0.4)
    if recipe == "ridged":
        return project(1 - np.abs(spectral(ch, h, w, rng)), ch)
    if recipe == "warped":
        b = spectral(ch, h, w, rng)
        wu, wv = (norm01(spectral(ch, h, w, rng)) - 0.5 for _ in range(2))
        return project(warp(b, wu, wv, 0.12), ch, iters=3, alpha=0.6)
    if recipe == "marble":
        u, v = uv(h, w)
        a = np.argmax(ch["orient"]) * np.pi / 18
        k = 4
        f = norm01(spectral(ch, h, w, rng))
        return project(np.sin(2 * np.pi * (k * (np.round(np.cos(a) * 2) * u + np.round(np.sin(a) * 2) * v)) + 6 * f), ch, iters=3, alpha=0.6)
    if recipe == "posterize":
        f = hist_match(spectral(ch, h, w, rng), np.linspace(0, 1, 33))
        return project(gaussian_filter(np.floor(f * 5) / 5, 1.5, mode="wrap"), ch, iters=2, alpha=0.5)
    if recipe == "threshold":
        f = hist_match(spectral(ch, h, w, rng), np.linspace(0, 1, 33))
        return project(np.clip((f - 0.55) / 0.25, 0, 1), ch, iters=2, alpha=0.5)
    if recipe == "radial":         # radial profile with angular breakup
        u, v = uv(h, w)
        r = np.hypot(u - 0.5, v - 0.5)
        prof = np.interp(r, (np.arange(32) + 0.5) / 32 * 0.7072, ch["radial"])
        n = spectral(ch, h, w, rng)
        n = n / max(n.std(), 1e-9)
        return hist_match(prof * (1 + 0.45 * n), ch["q"])
    if recipe == "band":           # row profile (along v) with breakup along u
        u, v = uv(h, w)
        prof = np.interp(v, (np.arange(32) + 0.5) / 32, ch["row"])
        n = spectral(ch, h, w, rng)
        return hist_match(prof + 0.25 * np.ptp(ch["row"]) * n / max(n.std(), 1e-9), ch["q"])
    if recipe == "radial_smooth":  # pure radial gradient profile
        u, v = uv(h, w)
        r = np.hypot(u - 0.5, v - 0.5)
        return hist_match(np.interp(r, (np.arange(32) + 0.5) / 32 * 0.7072, ch["radial"]) + 1e-4 * rng.random((h, w)), ch["q"])
    if recipe == "streaks":        # zoom starburst: fine angular noise x radial profile
        u, v = uv(h, w)
        r = np.hypot(u - 0.5, v - 0.5)
        th = np.arctan2(v - 0.5, u - 0.5)
        line = gaussian_filter(rng.standard_normal(2048), 1.2, mode="wrap")
        wob = gaussian_filter(rng.standard_normal(256), 6, mode="wrap")
        idx = ((th / (2 * np.pi) + 0.5) * 2048 + 40 * np.interp(r, np.linspace(0, 0.71, 256), wob)) % 2048
        n = np.interp(idx, np.arange(2049), np.append(line, line[0]))
        prof = np.interp(r, (np.arange(32) + 0.5) / 32 * 0.7072, ch["radial"]) if "radial" in ch else np.ones_like(r)
        return hist_match(prof * (1 + 0.8 * n / n.std()) + 0.3 * n / n.std() * prof.std(), ch["q"])
    if recipe == "blobs":          # posterised large blobs
        f = gaussian_filter(rng.standard_normal((h, w)), max(h, w) / 28, mode="wrap")
        f = hist_match(f, np.linspace(0, 1, 33))
        return hist_match(gaussian_filter(np.floor(f * 4) / 4, 1.2, mode="wrap") + 1e-4 * rng.random((h, w)), ch["q"])
    if recipe == "caustic_soft":   # few wide cells, soft-edged web
        c = -np.diff(worley(10, h, w, rng)[0], axis=-1)[..., 0]
        return hist_match(gaussian_filter(c, max(h, w) / 120, mode="wrap"), ch["q"])
    if recipe == "const":
        return np.full((h, w), ch["mean"])
    return project(spectral(ch, h, w, rng), ch)   # "fbm": spectral synthesis


# --- structured recipes: build the look's structure, then match the histogram only ---

def band(h, w, rng, k, width=0.35):
    """Tileable noise concentrated around k cycles per tile, unit std."""
    fr, _ = freq_grid(h, w)
    amp = np.exp(-0.5 * (np.log(np.maximum(fr, 0.5) / k) / width) ** 2)
    amp[0, 0] = 0
    x = np.real(np.fft.ifft2(np.fft.fft2(rng.standard_normal((h, w))) * amp))
    return x / max(x.std(), 1e-9)


def fbm_oct(h, w, rng, k0, octaves=5, gain=0.5):
    return sum(gain ** o * band(h, w, rng, k0 * 2 ** o) for o in range(octaves))


def prof128(ch, r):
    p = ch.get("radial128") or ch["radial"]
    return np.interp(r, (np.arange(len(p)) + 0.5) / len(p) * 0.7072, p)


def polar(h, w):
    u, v = uv(h, w)
    return np.hypot(u - 0.5, v - 0.5), np.arctan2(v - 0.5, u - 0.5)


def ang_noise(th, rng, cycles, n=4096, extra=None):
    """Periodic 1D noise around the circle with energy near `cycles`."""
    k = np.fft.rfftfreq(n) * n
    amp = np.exp(-0.5 * (np.log(np.maximum(k, 0.5) / cycles) / 0.5) ** 2)
    amp[0] = 0
    line = np.fft.irfft(np.fft.rfft(rng.standard_normal(n)) * amp, n)
    line /= max(line.std(), 1e-9)
    t = (th / (2 * np.pi) + 0.5) * n
    if extra is not None:
        t = t + extra
    return np.interp(t % n, np.arange(n + 1), np.append(line, line[0]))


def zlines(n, sigma):
    """Thin lines along the zero crossings of n, sigma pixels wide everywhere."""
    gy, gx = np.gradient(n)
    d = np.abs(n) / np.maximum(np.hypot(gx, gy), 1e-6)
    return np.exp(-(d / sigma) ** 2)


RING_WEB = {"seam_w": 0.012, "seam_blur": 0.8, "crack": 0.25, "glow": 0.25, "glow_sig": 3.0, "glow_pow": 1.0, "coarse": 1.0, "gain": 1.3, "sd_mul": 1.0, "coarse_cyc": 3.0, "coarse_sig": 6.0}


def structured(recipe, ch, h, w, seed):
    rng = np.random.default_rng(seed)
    if recipe == "billow":         # soft clouds with bright crease edges (clouds + difference clouds)
        wu, wv = band(h, w, rng, 2), band(h, w, rng, 2)
        base = warp(fbm_oct(h, w, rng, 2, 6), wu, wv, 0.02)
        rid = 1 - np.abs(warp(fbm_oct(h, w, rng, 2, 6, 0.55), wv, wu, 0.02))
        return hist_match(norm01(base) + 0.5 * norm01(rid) ** 3, ch["q"])
    if recipe == "veins":          # fine bright branching veins over a cloudy body
        wu, wv = band(h, w, rng, 2), band(h, w, rng, 2)
        body = fbm_oct(h, w, rng, 3, 6)
        vl = zlines(warp(fbm_oct(h, w, rng, 5, 4, 0.6), wu, wv, 0.015), 1.3)
        vein = 0.45 * vl + 1.5 * gaussian_filter(vl, 2.5, mode="wrap")
        vein = vein * np.clip(norm01(fbm_oct(h, w, rng, 3, 3)) * 1.6 - 0.3, 0, 1)
        return hist_match(norm01(body) + 0.8 * vein, ch["q"])
    if recipe == "ring_thin":      # crisp rim from the fine radial profile, gentle breakup, thin cracks
        r, th = polar(h, w)
        jit = 0.006 * ang_noise(th, rng, 6)
        rim = prof128(ch, r + jit) * (1 + 0.2 * ang_noise(th, rng, 10))
        crack = zlines(fbm_oct(h, w, rng, 6, 3), 0.8) * (band(h, w, rng, 3) > 0.6)
        inner = np.clip((r - 0.33) / 0.1, 0, 1) * np.clip((0.47 - r) / 0.03, 0, 1)
        return hist_match(rim + 0.35 * np.ptp(rim) * crack * inner, ch["q"])
    if recipe == "ring_web":       # thin rim + crackled web of thin bright seams, radial mean from the profile
        r, th = polar(h, w)
        wu, wv = band(h, w, rng, 3), band(h, w, rng, 3)
        y, x = np.mgrid[:h, :w].astype(float)
        u = (x + wu * 0.02 * w) / w
        v = (y + wv * 0.02 * h) / h
        # Seams on a polar grid: cells stretched along the circle, so the web reads
        # as swirling concentric arcs (PoE's) rather than a cartesian cell net.
        uu, vv = u - 0.5, v - 0.5
        pr, pt = np.hypot(uu, vv), np.arctan2(vv, uu)
        pt = pt + 0.6 * ang_noise(pt, rng, 3) + 2.5 * pr
        d, _ = cKDTree(rng.random((40, 2)), boxsize=[1.0, 1.0]).query(
            np.stack([(pt / (2 * np.pi) + 0.5).ravel() % 1, (pr * 3.2).ravel() % 1], -1), k=2)
        d = d.reshape(h, w, 2)
        P = RING_WEB
        seam = gaussian_filter(np.exp(-(d[..., 1] - d[..., 0]) / P["seam_w"]), P["seam_blur"], mode="wrap")
        crack = zlines(warp(fbm_oct(h, w, rng, 5, 3), wu, wv, 0.02), 0.7)
        web = np.maximum(seam, P["crack"] * crack) * np.clip(0.3 + norm01(fbm_oct(h, w, rng, 2, 3)), 0, 1)
        # Broad bright patches (PoE's light sits in wide strokes that survive the mips).
        web = web + P["glow"] * norm01(gaussian_filter(web, P["glow_sig"], mode="wrap")) ** P["glow_pow"]
        # Per radius: mean and spread across angle both taken from the measured
        # profiles, so a continuous rim stays continuous and the web stays sparse.
        ri = np.minimum((r / 0.7072 * 128).astype(int), 127)
        cnt = np.maximum(np.bincount(ri.ravel(), None, 128), 1)

        def per_radius_z(f):
            m = np.bincount(ri.ravel(), f.ravel(), 128) / cnt
            sv = np.sqrt(np.maximum(np.bincount(ri.ravel(), (f ** 2).ravel(), 128) / cnt - m ** 2, 1e-8))
            return (f - m[ri]) / sv[ri]
        # Coarse part: slow along the circle and across radius, so the bright rim
        # survives the low mips the grazing ground view samples (PoE's does).
        coarse = ang_noise(th, rng, P["coarse_cyc"]) + 0.6 * gaussian_filter(rng.standard_normal((h, w)), P["coarse_sig"], mode="wrap") * P["coarse_sig"]
        z = P["coarse"] * per_radius_z(coarse) + (1 - P["coarse"]) * per_radius_z(web)
        sd = np.interp(r, (np.arange(128) + 0.5) / 128 * 0.7072, ch["radial128_std"])
        x = P["gain"] * prof128(ch, r) + P["sd_mul"] * sd * per_radius_z(z)
        return np.clip(x, 0, 1)
    if recipe == "tendrils":       # ring of wispy strands running outward, curling
        NT, NR = 1024, 256                       # polar grid: angle (tiles) x radius
        kt = np.fft.fftfreq(NT) * NT
        kr = np.fft.fftfreq(NR) * NR
        KT, KR = np.meshgrid(kt, kr)
        def pband(ct, cr):
            amp = np.exp(-0.5 * ((np.abs(KT) - ct) / (0.4 * ct)) ** 2) * np.exp(-0.5 * (KR / cr) ** 2)
            x = np.real(np.fft.ifft2(np.fft.fft2(rng.standard_normal((NR, NT))) * amp))
            return x / max(x.std(), 1e-9)
        curl = np.cumsum(rng.standard_normal(NR)) * 1.5
        curl = gaussian_filter(curl - curl.mean(), 8)
        P = pband(40, 4) + 0.5 * pband(90, 8)
        P = np.stack([np.roll(P[i], int(curl[i])) for i in range(NR)])
        wisp = gaussian_filter(np.maximum(P, 0), 0.6) ** 1.5 + 0.8 * zlines(P, 1.2)
        r, th = polar(h, w)
        ti = (th / (2 * np.pi) + 0.5) * NT
        ri = np.clip(r / 0.7072 * NR, 0, NR - 1)
        m = map_coordinates(np.concatenate([wisp, wisp[:, :1]], 1), [ri, ti], order=1)
        env = prof128(ch, r * (1 + 0.12 * ang_noise(th, rng, 6)))
        clump = np.clip(0.6 + 0.5 * ang_noise(th, rng, 7) + 0.4 * band(h, w, rng, 6), 0.05, None)
        hole = np.clip((r - 0.07) / 0.08, 0, 1)
        return hist_match(env * m * clump * hole, ch["q"])
    if recipe == "strands":        # soft fibrous web: ridged warped noise, two layers
        acc = 0
        for o, k in enumerate((3, 6)):
            wu, wv = band(h, w, rng, 2), band(h, w, rng, 2)
            acc = acc + 0.7 ** o * (1 - np.abs(warp(fbm_oct(h, w, rng, k, 3), wu, wv, 0.03))) ** 2
        return hist_match(gaussian_filter(acc, 2.5, mode="wrap"), ch["q"])
    if recipe == "soft_cells":     # warped Worley cells: bright soft seams, shaded interiors
        wu, wv = band(h, w, rng, 2), band(h, w, rng, 2)
        y, x = np.mgrid[:h, :w].astype(float)
        u = (x + wu * 0.03 * w) / w
        v = (y + wv * 0.03 * h) / h
        pts = rng.random((10, 2))
        d, _ = cKDTree(pts, boxsize=[1.0, 1.0]).query(np.stack([u.ravel() % 1, v.ravel() % 1], -1), k=2)
        d = d.reshape(h, w, 2)
        seam = np.exp(-(d[..., 1] - d[..., 0]) / 0.07)
        return hist_match(seam + 0.6 * norm01(d[..., 0]), ch["q"])
    return None


def vector_field(e, rng, axis_ch):
    """Distortion maps: R/G = 0.5 + amp(r) * (x, y)/r, amp shaped by the mask (A) profile."""
    w, h = e["size"]
    u, v = uv(h, w)
    dx, dy = u - 0.5, v - 0.5
    r = np.hypot(dx, dy) + 1e-6
    a_ch = e["channels"][3]
    shape = np.interp(r, (np.arange(32) + 0.5) / 32 * 0.7072, a_ch["radial"]) if "radial" in a_ch else np.clip(1 - 2 * r, 0, 1)
    out = []
    for ci, comp in ((0, dx / r), (1, dy / r)):
        ch = e["channels"][ci]
        n = spectral(ch, h, w, rng)
        x = comp * shape * (1 + 0.3 * n / max(n.std(), 1e-9))
        out.append(hist_match(x, ch["q"]))
    return out


def normal_from_height(hgt, k):
    gy, gx = np.gradient(hgt)
    n = np.stack([-gx * k, -gy * k, np.ones_like(hgt)], -1)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    return n * 0.5 + 0.5


def normal_map(e, hgt):
    """Scale the slope so R's spread matches, then match each channel's quantiles."""
    rs = e["channels"][0]["std"]
    k = 1.0
    for _ in range(12):
        s = normal_from_height(hgt, k)[..., 0].std()
        k *= (rs / max(s, 1e-6)) ** 1.2
    n = normal_from_height(hgt, k)
    return [hist_match(n[..., c], e["channels"][c]["q"]) for c in range(3)]


# --- recipes per texture -------------------------------------------------------------

GREY = {
    "caustic03_col": "caustic", "wave_2_1": "caustic", "caustic_021": "soft_cells", "caustic_04": "caustic",
    "caustic_02": "caustic", "crack_4_2": "crack", "noise_017": "ridged", "smoke_4_2": "warped", "smoke_4": "billow",
    "smoke_1": "fbm", "cloud_noise07": "fbm", "smoke_21": "fbm", "cloudy_02": "fbm", "smoke_24": "ridged",
    "smoke_23": "ridged", "dots_3": "dots", "cell_2": "cell_soft", "cell_10_1": "cell_warp",
    "radial_01": "radial_smooth", "ring_3_10": "ring_web", "aoe_ring": "ring_thin", "shockwave": "tendrils", "wall2_1": "band",
    "liquid_color": "cell_soft", "noise_031": "domes", "noise_028": "blobs", "marble_1_1": "veins",
    "perlin03": "threshold", "splash_goo": "fbm", "liquid08": "strands",
}
INDEP = {"turb_flow": "fbm", "caustics": "fbm", "muddle": "fbm", "muddle_double": "fbm"}
NORMALS = {"tip_wave_nrm": "warped", "sewage_nrm": "fbm", "blacksand_nrm": "fbm", "djinn_blood_nrm": "warped"}
SEEDS = {k: 9100 + i for i, k in enumerate(sorted(T))}


def bake(key):
    e = T[key]
    w, h = e["size"]
    chs = e["channels"]
    seed = SEEDS[key]
    rng = np.random.default_rng(seed + 1)
    rgba = [np.full((h, w), c["mean"]) for c in chs] + [np.ones((h, w))] * (4 - len(chs))
    if key in GREY:
        g = gen(GREY[key], chs[0], h, w, seed)
        rgba[:3] = [g, g, g] if len(chs) >= 3 else [g, g, g]
        if key == "caustic03_col":
            rgba[3] = g                                   # A carries the same pattern
        elif key == "splash_goo":                         # 2x2 atlas of splats in A
            rgba[3] = splat_atlas(chs[3], h, w, rng)
        elif key == "perlin03":
            rgba[3] = gen("fbm", chs[3], h, w, seed + 7)
    elif key in INDEP:
        for c, ch in enumerate(chs):
            rgba[c] = gen("fbm", ch, h, w, seed + 13 * c) if "psd" in ch else np.full((h, w), ch["mean"])
    elif key in NORMALS:
        hgt = gen(NORMALS[key], {**chs[0], "q": list(np.linspace(0, 1, 33))}, h, w, seed)
        hgt = gaussian_filter(np.cumsum(np.cumsum(hgt * 0 + 0, 0), 1) + hgt, 0.7, mode="wrap")
        rgba[:3] = normal_map(e, hgt)
        if len(chs) > 3 and "psd" in chs[3]:
            rgba[3] = gen("fbm", chs[3], h, w, seed + 5)
    elif key == "caustic03_nag":
        col = gen("caustic", T["caustic03_col"]["channels"][0], h, w, SEEDS["caustic03_col"])
        hgt = gaussian_filter(col, 1.0, mode="wrap")
        rgba[:2] = normal_map(e, hgt)[:2]
        rgba[2] = hist_match(-gaussian_filter(col, 6, mode="wrap") * 0 + col, chs[2]["q"])   # AO follows the web
        rgba[3] = hist_match(col, chs[3]["q"])                                             # gloss follows the web
    elif key == "zoom_radial" and "vec_radial" in e:
        rgba = zoom_field(e, h, w, rng)
    elif key in ("zoom_radial", "zoom_2"):
        for c in range(3):
            if "psd" in chs[c] and chs[c]["std"] > 0.08:
                rgba[c] = gen("streaks", chs[c], h, w, seed + 3 + c)
        rgba[3] = gen("streaks" if key == "zoom_radial" else "radial_smooth", chs[3], h, w, seed + 7)
    elif key == "warp_circle":
        rgba[0], rgba[1] = vector_field(e, rng, 0)
        rgba[2] = gen("radial", chs[2], h, w, seed + 3)
        rgba[3] = gen("radial_smooth", chs[3], h, w, seed + 4)
    elif key == "djinn_cloud_mask":
        rgba[3] = gen("radial", chs[3], h, w, seed)
    elif key == "silverback_nmlao":
        rgba[3] = gen("fbm", chs[3], h, w, seed)
    # djinn_grd: constants from the means (black, A 1)
    return e, [np.clip(c, 0, 1) for c in rgba]


def zoom_field(e, h, w, rng):
    """Radial zoom distortion: RG = 0.5 + outward offset (R +cos, G -sin) with the
    measured radial-offset profile, streaky polar noise on both the radial and the
    tangential part, A = the starburst streaks (anti-correlated with the offset
    noise, as measured), zeroed outside the burst."""
    vf, chs = e["vec_radial"], e["channels"]
    NT, NR, RMAX = 2048, 256, 0.7072
    rows = (np.arange(NR) + 0.5) / NR * RMAX
    bins = (np.arange(128) + 0.5) / 128 * RMAX
    prof = lambda k: np.interp(rows, bins, vf[k])[None, :]

    def streaks(sigs, sig_r):
        # Angular correlation narrows with radius (measured half-widths ~80, ~75,
        # ~40, ~5 of 2048 over r .05/.12/.21/.33): blend fields filtered at each.
        z = rng.standard_normal((NT, NR))
        knots = np.array([0.05, 0.12, 0.21, 0.33])
        fs = []
        for sg in sigs:
            f = gaussian_filter(z, (sg, sig_r), mode=("wrap", "nearest"))
            fs.append(f / f.std(0, keepdims=True))
        n = np.zeros((NT, NR))
        for i in range(NR):
            k = np.interp(rows[i], knots, np.arange(4))
            j = min(int(k), 2)
            t_ = k - j
            n[:, i] = (1 - t_) * fs[j][:, i] + t_ * fs[j + 1][:, i]
        return n / n.std(0, keepdims=True)

    sr = 13
    na, nb = streaks((49, 44, 23, 3), sr), streaks((55, 37, 17, 3.5), sr)
    nc = streaks((25, 20, 11, 2), sr)
    nd = gaussian_filter(rng.standard_normal((NT, NR)), (6, 12), mode=("wrap", "nearest"))
    nd /= nd.std()
    rad = prof("rad_mean") + na * prof("rad_std")
    tan = nb * prof("tan_std")
    on = nd > np.sqrt(2) * erfinv_(1 - 2 * np.clip(prof("on"), 1e-4, 1 - 1e-4))
    th = (np.arange(NT) + 0.5) / NT * 2 * np.pi - np.pi
    c, s_ = np.cos(th)[:, None], np.sin(th)[:, None]
    R = np.where(on, 0.5 + rad * c - tan * s_, 0.0)
    G = np.where(on, 0.5 - rad * s_ - tan * c, 0.0)
    an = -0.3 * na + 0.95 * nc
    cv = np.clip(4.0 * (rows - 0.07), 0.12, 1.4)[None, :]
    A = np.interp(rows, bins, chs[3]["radial128"])[None, :] * np.maximum(1 + cv * an, 0)
    r, t = polar(h, w)
    ti = (t + np.pi) / (2 * np.pi) * NT - 0.5
    ri = r / RMAX * NR - 0.5
    samp = lambda f: map_coordinates(np.concatenate([f, f[:1]], 0), [ti % NT, ri], order=1, mode="nearest")
    out = [samp(R), samp(G), np.zeros((h, w)), samp(A)]
    out[3] = hist_match(out[3], chs[3]["q"])
    return out


def erfinv_(y):
    from scipy.special import erfinv
    return erfinv(y)


def splat_atlas(ch, h, w, rng):
    u, v = uv(h, w)
    out = np.zeros((h, w))
    for qy in range(2):
        for qx in range(2):
            cu, cv = (u - 0.25 - 0.5 * qx) * 2, (v - 0.25 - 0.5 * qy) * 2
            r = np.hypot(cu, cv)
            th = np.arctan2(cv, cu)
            edge = 0.30 + sum(rng.uniform(0.03, 0.10) * np.cos(m * th + rng.uniform(0, 6.3)) for m in (3, 5, 7, 11, 17))
            m = np.clip((edge - r) / 0.05, 0, 1) * ((np.abs(cu) < 1) & (np.abs(cv) < 1))
            out = np.maximum(out, m)
    sp = {**ch}
    return hist_match(out + 1e-3 * rng.random((h, w)), sp["q"])


if __name__ == "__main__":
    OUT.mkdir(exist_ok=True)
    keys = sys.argv[1:] or sorted(T)
    for key in keys:
        e, rgba = bake(key)
        if key == "liquid08":
            (OUT / "liquid08.r16").write_bytes((rgba[0] * 65535 + 0.5).astype("<u2").tobytes())
        else:
            img = np.stack(rgba[:4], -1)
            Image.fromarray((img * 255 + 0.5).astype(np.uint8), "RGBA").save(OUT / f"{key}.png")
        errs = [fit_err(rgba[c], ch) for c, ch in enumerate(e["channels"][:4]) if "psd" in ch]
        es = " ".join(f"q{a:.3f}/psd{b:.2f}" for a, b in errs[:4])
        print(f"{key:18s} {e['size'][0]}x{e['size'][1]} {es}")
