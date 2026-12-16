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
    "caustic03_col": "caustic", "wave_2_1": "caustic", "caustic_021": "caustic_soft", "caustic_04": "caustic",
    "caustic_02": "caustic", "crack_4_2": "crack", "noise_017": "ridged", "smoke_4_2": "warped", "smoke_4": "warped",
    "smoke_1": "fbm", "cloud_noise07": "fbm", "smoke_21": "fbm", "cloudy_02": "fbm", "smoke_24": "ridged",
    "smoke_23": "ridged", "dots_3": "dots", "cell_2": "cell_soft", "cell_10_1": "cell_warp",
    "radial_01": "radial_smooth", "ring_3_10": "radial", "aoe_ring": "radial", "shockwave": "radial", "wall2_1": "band",
    "liquid_color": "cell_soft", "noise_031": "domes", "noise_028": "blobs", "marble_1_1": "marble",
    "perlin03": "threshold", "splash_goo": "fbm", "liquid08": "fbm",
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
