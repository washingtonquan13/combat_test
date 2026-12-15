"""LAB ONLY: reads fire height off a lab still.

Usage: python -I measure_height.py <round_dir> [view ...]
Uses <round_dir>/projection.json (screen points of the wall line at x -4..4,
heights 0..5 m) and <view>.png. For each x, walks up the projected vertical
from the ground and reports the highest height (m) where the fire is still
bright (crest), and the fraction of 0..2 m that is bright (base fill).
"""
import json
import os
import sys

import numpy as np
from PIL import Image


def lum(img, x, y):
    h, w, _ = img.shape
    xi, yi = int(round(x)), int(round(y))
    if not (2 <= xi < w - 2 and 2 <= yi < h - 2):
        return 0.0
    patch = img[yi - 2:yi + 3, xi - 2:xi + 3]
    return float((patch[..., 0] * 0.5 + patch[..., 1] * 0.4 + patch[..., 2] * 0.1).max())


def main():
    root = sys.argv[1]
    views = sys.argv[2:] or ["game", "game_1", "game_2", "high"]
    proj = json.load(open(os.path.join(root, "projection.json")))
    for view in views:
        key = view.split("_")[0] if view.startswith(("game", "seq")) else view
        if view.startswith("seq"):
            key = "game"
        path = os.path.join(root, view + ".png")
        if not os.path.exists(path) or key not in proj:
            continue
        img = np.asarray(Image.open(path).convert("RGB")).astype(np.float64)
        pts = proj[key]["points"]
        crests, fills = [], []
        for xs in sorted(pts, key=float):
            col = np.array(pts[xs])  # 11 points, h = 0, 0.5 .. 5
            hs = np.arange(0.0, 5.0001, 0.05)
            sx = np.interp(hs, np.arange(11) * 0.5, col[:, 0])
            sy = np.interp(hs, np.arange(11) * 0.5, col[:, 1])
            bright = np.array([lum(img, a, b) > 110 for a, b in zip(sx, sy)])
            crest = hs[bright].max() if bright.any() else 0.0
            crests.append(crest)
            fills.append(bright[hs <= 2.0].mean())
        xs = [float(x) for x in sorted(pts, key=float)]
        print(f"{view}: crest m " + " ".join(f"{c:.1f}" for c in crests))
        print(f"{view}: fill0-2m " + " ".join(f"{f:.2f}" for f in fills))
        inner = [c for x, c in zip(xs, crests) if abs(x) <= 3.0]
        print(f"{view}: inner crest min {min(inner):.2f} median {np.median(inner):.2f} max {max(crests):.2f}")


if __name__ == "__main__":
    main()
