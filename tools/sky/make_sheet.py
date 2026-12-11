"""Contact sheets and cloud metrics for tools/sky/cloud_shape_ab.gd output.

  python -I tools/sky/make_sheet.py <dir> [--small-px N] [--rows N]

Reads <dir>/settings.json (config names, in order) and the <config>_<view>_t<clock>.png
stills. Writes sheet_<n>_t<clock>.jpg (one row per config, one column per view,
--rows configs per sheet, default 6) and <dir>/metrics.json.

Metrics, per still and averaged per config (numpy; scipy only if installed):
  cloud mask   |image - clear_<view>.png| summed over RGB > 0.06 (the same test
               cloud_shape_ab.gd uses for cover). Needs the clear_*.png stills.
  edge_width_px  cloud alpha = diff / contrast, contrast = 95th percentile of the
               diff inside the mask. Mean width of the 10%..90% alpha band =
               (band pixel count) / (length of the 50% alpha contour in pixels).
               Soft, wide transitions give a large value, crisp edges a small one.
  small_components  connected (8-neighbour) mask blobs under --small-px area (default
               200 px at the 960x540 still size); also small_fraction of all blobs.
"""
import json
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFont

try:
    from scipy import ndimage
except ImportError:  # numpy-only fallback below
    ndimage = None

VIEWS = ["a", "b", "c", "up"]
CLOCKS = [0, 1800]
W, H = 480, 270
MASK_THRESHOLD = 0.06


def label(mask):
    """8-connected component labels; returns (labels, count)."""
    if ndimage is not None:
        return ndimage.label(mask, structure=np.ones((3, 3), int))
    labels = np.zeros(mask.shape, np.int32)
    n = 0
    h, w = mask.shape
    for y0, x0 in zip(*np.nonzero(mask)):
        if labels[y0, x0]:
            continue
        n += 1
        labels[y0, x0] = n
        stack = [(y0, x0)]
        while stack:
            y, x = stack.pop()
            for dy in (-1, 0, 1):
                for dx in (-1, 0, 1):
                    yy, xx = y + dy, x + dx
                    if 0 <= yy < h and 0 <= xx < w and mask[yy, xx] and not labels[yy, xx]:
                        labels[yy, xx] = n
                        stack.append((yy, xx))
    return labels, n


def metrics(img_path, clear_path, small_px):
    img = np.asarray(Image.open(img_path).convert("RGB"), np.float32) / 255.0
    clear = np.asarray(Image.open(clear_path).convert("RGB"), np.float32) / 255.0
    diff = np.abs(img - clear).sum(axis=2)
    mask = diff > MASK_THRESHOLD
    out = {"cover": float(mask.mean())}
    if mask.sum() < 50:
        out.update(edge_width_px=0.0, components=0, small_components=0)
        return out
    contrast = float(np.percentile(diff[mask], 95))
    alpha = np.clip(diff / contrast, 0.0, 1.0)
    band = (alpha > 0.1) & (alpha < 0.9)
    core = alpha > 0.5
    pad = np.pad(core, 1)
    edge = core & ~(pad[:-2, 1:-1] & pad[2:, 1:-1] & pad[1:-1, :-2] & pad[1:-1, 2:])
    out["edge_width_px"] = float(band.sum() / max(1, edge.sum()))
    labels, n = label(mask)
    areas = np.bincount(labels.ravel(), minlength=n + 1)[1:]
    out["components"] = int(n)
    out["small_components"] = int((areas < small_px).sum())
    return out


def main():
    args = sys.argv[1:]
    d = args[0]
    small_px = int(args[args.index("--small-px") + 1]) if "--small-px" in args else 200
    per_sheet = int(args[args.index("--rows") + 1]) if "--rows" in args else 6
    names = list(json.load(open(os.path.join(d, "settings.json"))).keys())
    try:
        font = ImageFont.truetype("arial.ttf", 16)
    except OSError:
        font = ImageFont.load_default()
    for s in range(0, len(names), per_sheet):
        chunk = names[s:s + per_sheet]
        for t in CLOCKS:
            sheet = Image.new("RGB", (W * len(VIEWS), (H + 22) * len(chunk)), (20, 20, 20))
            dr = ImageDraw.Draw(sheet)
            for r, n in enumerate(chunk):
                for c, v in enumerate(VIEWS):
                    im = Image.open(os.path.join(d, f"{n}_{v}_t{t}.png")).convert("RGB").resize((W, H), Image.LANCZOS)
                    sheet.paste(im, (c * W, r * (H + 22) + 22))
                dr.text((6, r * (H + 22) + 3), n, fill=(255, 255, 255), font=font)
            sheet.save(os.path.join(d, f"sheet_{s // per_sheet + 1}_t{t}.jpg"), quality=88)
    result = {}
    if all(os.path.exists(os.path.join(d, f"clear_{v}.png")) for v in VIEWS):
        for n in names:
            per = {}
            for v in VIEWS:
                for t in CLOCKS:
                    per[f"{v}_t{t}"] = metrics(os.path.join(d, f"{n}_{v}_t{t}.png"),
                                               os.path.join(d, f"clear_{v}.png"), small_px)
            keys = ["cover", "edge_width_px", "components", "small_components"]
            mean = {k: float(np.mean([m[k] for m in per.values()])) for k in keys}
            result[n] = {"mean": mean, "stills": per}
            print("%-22s edge_width_px %.2f  small_components %.1f  cover %.3f" % (
                n, mean["edge_width_px"], mean["small_components"], mean["cover"]))
        with open(os.path.join(d, "metrics.json"), "w") as f:
            json.dump({"small_px": small_px, "configs": result}, f, indent=2)
    else:
        print("no clear_*.png in", d, "- sheets only, no metrics")
    print("ok")


if __name__ == "__main__":
    main()
