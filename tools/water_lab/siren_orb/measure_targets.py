"""Measure small statistics of the PoE2 textures the siren mats name, as targets
for bake_recipes.py. Stores only 1D numbers per channel (33 quantiles, a 48-bin
radial power spectrum, an 18-bin spectral orientation histogram, 32-bin radial /
row / column mean profiles, a 128-bin radial profile, autocorrelation half-width). No pixels and no 2D
spectrum leave this script.

    python -I measure_targets.py      (reads D:/poe2_study/extracted, writes recipe_targets.json)
"""
import json, struct, sys
from pathlib import Path
import numpy as np
from PIL import Image

sys.stdout.reconfigure(encoding="utf-8")
ROOT = "D:/poe2_study/extracted/"
HERE = Path(__file__).resolve().parent
# key -> path, parsed from siren_orb.gd's POE_TEX table (one source).
src = (HERE / "siren_orb.gd").read_text(encoding="utf-8")
block = src[src.index("const POE_TEX := {"):]
block = block[:block.index("}")]
PATHS = {}
for line in block.splitlines()[1:]:
    line = line.strip().rstrip(",")
    if ":" in line:
        k, v = line.split(":", 1)
        PATHS[k.strip().strip('"')] = v.strip().strip('"')


def load(rel):
    p = ROOT + rel
    raw = open(p, "rb").read()
    h, w = struct.unpack("<II", raw[12:20])
    if raw[84:88] == b"DX10" and struct.unpack("<I", raw[128:132])[0] == 56:
        a = np.frombuffer(raw, np.uint16, w * h, 148).reshape(h, w) / 65535.0
        return a[..., None]
    im = Image.open(p)
    im.load()
    return np.asarray(im.convert("RGBA"), np.float64) / 255.0


def radial_psd(x, bins=48):
    h, w = x.shape
    F = np.abs(np.fft.fft2(x - x.mean())) ** 2 / (h * w)
    fy = np.fft.fftfreq(h) * h
    fx = np.fft.fftfreq(w) * w
    fr = np.hypot(*np.meshgrid(fx, fy))   # cycles per image
    edges = np.linspace(0, min(h, w) / 2, bins + 1)
    idx = np.digitize(fr, edges) - 1
    p = np.array([F[idx == i].mean() if (idx == i).any() else 0.0 for i in range(bins)])
    ang = np.mod(np.arctan2(*np.meshgrid(fx, fy)[::-1]), np.pi)
    sel = (fr > 2) & (fr < min(h, w) / 2)
    oi = np.minimum((ang[sel] / np.pi * 18).astype(int), 17)
    o = np.bincount(oi, F[sel], 18)
    return p, o / max(o.sum(), 1e-12)


def profiles(x, bins=32):
    h, w = x.shape
    y, xx = np.mgrid[:h, :w]
    r = np.hypot((xx + 0.5) / w - 0.5, (y + 0.5) / h - 0.5)
    ri = np.minimum((r / 0.7072 * bins).astype(int), bins - 1)
    rad = np.array([x[ri == i].mean() if (ri == i).any() else 0.0 for i in range(bins)])
    row = x.reshape(bins, h // bins, w).mean(axis=(1, 2)) if h % bins == 0 else x.mean(1)[:: max(1, h // bins)][:bins]
    col = x.reshape(h, bins, w // bins).mean(axis=(0, 2)) if w % bins == 0 else x.mean(0)[:: max(1, w // bins)][:bins]
    if bins != 32:
        return rad, None, None
    return rad, row, col


def radial_std(x, bins):
    h, w = x.shape
    y, xx = np.mgrid[:h, :w]
    r = np.hypot((xx + 0.5) / w - 0.5, (y + 0.5) / h - 0.5)
    ri = np.minimum((r / 0.7072 * bins).astype(int), bins - 1)
    return [float(x[ri == i].std()) if (ri == i).any() else 0.0 for i in range(bins)]


def acorr_half(x):
    F = np.fft.fft2(x - x.mean())
    ac = np.real(np.fft.ifft2(np.abs(F) ** 2))
    ac /= max(ac[0, 0], 1e-12)
    line = ac[0, : x.shape[1] // 2]
    below = np.nonzero(line < 0.5)[0]
    return int(below[0]) if below.size else x.shape[1] // 2


out = {}
for key, rel in PATHS.items():
    if key == "scattering":
        continue
    a = load(rel)
    h, w = a.shape[:2]
    ent = {"size": [w, h], "channels": []}
    for c in range(a.shape[2]):
        x = a[..., c]
        ch = {"mean": float(x.mean()), "std": float(x.std()),
              "q": [float(v) for v in np.quantile(x, np.linspace(0, 1, 33))]}
        if x.std() > 0.004:
            p, o = radial_psd(x)
            rad, row, col = profiles(x)
            ch.update({"psd": [float(v) for v in p], "orient": [float(v) for v in o],
                       "radial": [float(v) for v in rad], "row": [float(v) for v in row],
                       "col": [float(v) for v in col], "acorr_half": acorr_half(x),
                       "radial128": [float(v) for v in profiles(x, 128)[0]],
                       "radial128_std": radial_std(x, 128)})
        ent["channels"].append(ch)
    if a.shape[2] >= 3:
        ent["grey"] = bool(np.allclose(a[..., 0], a[..., 1], atol=0.03) and np.allclose(a[..., 0], a[..., 2], atol=0.03))
        ent["corr_rgb_a"] = float(np.corrcoef(a[..., 0].ravel(), a[..., 3].ravel())[0, 1]) if a[..., 3].std() > 0.004 and a[..., 0].std() > 0.004 else 0.0
    if key in ("zoom_radial", "zoom_2") and a.shape[2] >= 2:
        # Distortion vector field: offset (R - 0.5, G - 0.5) split into its radial
        # (outward, R +cos / G -sin) and tangential parts, profiled over radius,
        # plus the fraction of zeroed texels (outside the burst).
        yy, xx = np.mgrid[:h, :w]
        du, dv = (xx + 0.5) / w - 0.5, (yy + 0.5) / h - 0.5
        rr, th = np.hypot(du, dv), np.arctan2(dv, du)
        R, G = a[..., 0] - 0.5, a[..., 1] - 0.5
        on = (a[..., 0] + a[..., 1]) > 0.03
        rad = R * np.cos(th) - G * np.sin(th)
        tan = -R * np.sin(th) - G * np.cos(th)
        ri = np.minimum((rr / 0.7072 * 128).astype(int), 127)
        vf = {"rad_mean": [], "rad_std": [], "tan_std": [], "on": []}
        for i in range(128):
            m = ri == i
            mo = m & on
            vf["on"].append(float(on[m].mean()) if m.any() else 0.0)
            vf["rad_mean"].append(float(rad[mo].mean()) if mo.any() else 0.0)
            vf["rad_std"].append(float(rad[mo].std()) if mo.any() else 0.0)
            vf["tan_std"].append(float(tan[mo].std()) if mo.any() else 0.0)
        ent["vec_radial"] = vf
    out[key] = ent
    print(f"{key:18s} {w}x{h} ch={a.shape[2]}")
(HERE / "recipe_targets.json").write_text(json.dumps(out, separators=(",", ":")), encoding="utf-8")
print("wrote", HERE / "recipe_targets.json")
