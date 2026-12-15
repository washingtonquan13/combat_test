"""Bake a summoning seal into one rune sheet for summon_circle.gdshader.

Reads the five layer PNGs in assets/vfx/summon_seals/ (white on transparent)
and writes <seal>_rune.png:
  red   = reveal order, 0 first .. 1 last: centre outward, with a slow
          wander so the burn front is ragged, not a clean circle
  green = the crisp line shape
  blue  = the same shape blurred wide: the dark halo under the lines

usage: python -I tools/vfx/bake_seal_rune.py assets/vfx/summon_seals mars_7
"""
import sys, numpy as np, cv2

d, seal = sys.argv[1], sys.argv[2]
mask = None
for layer in ["border", "band", "star", "sigils", "centre"]:
    a = cv2.imread(f"{d}/{seal}_{layer}.png", cv2.IMREAD_UNCHANGED)[..., 3]
    mask = a if mask is None else np.maximum(mask, a)
N = mask.shape[0]
yy, xx = np.mgrid[:N, :N].astype(np.float32)
r = np.hypot(xx - N / 2, yy - N / 2) / (N / 2)
rng = np.random.default_rng(7)
wander = cv2.GaussianBlur(rng.random((N, N)).astype(np.float32), (0, 0), 28)
wander = (wander - wander.min()) / (wander.max() - wander.min())
order = np.clip(r * 0.8 + wander * 0.2, 0, 1)
halo = cv2.GaussianBlur(mask.astype(np.float32), (0, 0), 9)
halo = np.clip(halo / halo.max() * 1.4, 0, 1)
out = np.dstack([halo * 255, mask, order * 255]).astype(np.uint8)  # BGR
cv2.imwrite(f"{d}/{seal}_rune.png", out)
print("wrote", f"{d}/{seal}_rune.png")
