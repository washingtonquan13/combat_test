"""Turns pictures of the quarry, taken from the cave's mouth, into the one
outside_view.gd shows in the cave's way out.

    python tools/cave/outside_pictures.py IN_PREFIX world/spider_cave/outside_pictures.jpg

IN_PREFIX_<hour>_<face>.png are square 90 degree views from 1.6 m over the
ground in front of the mouth: front (straight out, +Z), left (+X), right (-X)
and down (its top edge towards +Z). The picture is one strip an
hour under another, in HOURS' order (Godot imports it as a Texture2DArray):
across, 180 degrees from +X round to -X; down, from UP to straight down.
Prints each hour's average light, for the Outside node in spider_cave.tscn.
"""
import sys

import numpy as np
from PIL import Image
from scipy import ndimage

HOURS = ["0", "5", "6.5", "8", "12", "16", "18", "19.5", "21"]
SIZE = (1536, 1024)
UP = 40.0


def main(prefix, out):
    w, h = SIZE
    turn = np.radians(90 - (np.arange(w) + 0.5) / w * 180)
    tip = np.radians(UP - (np.arange(h) + 0.5) / h * (UP + 90))
    turn, tip = np.meshgrid(turn, tip)
    x, y, z = np.cos(tip) * np.sin(turn), np.sin(tip), np.cos(tip) * np.cos(turn)
    # For each face: how far along its own forward, its right and its up.
    faces = {"front": (z, -x, y), "left": (x, z, y), "right": (-x, -z, y), "down": (-y, -x, z)}
    ahead = np.stack([f[0] for f in faces.values()])
    best = ahead.argmax(0)
    strips = []
    for hour in HOURS:
        strip = np.zeros((h, w, 3))
        for k, (name, (fwd, right, up)) in enumerate(faces.items()):
            face = np.asarray(Image.open("%s_%s_%s.png" % (prefix, hour, name)).convert("RGB"), float)
            m, n = best == k, face.shape[0]
            at = [(0.5 - up[m] / fwd[m] / 2) * n - 0.5, (0.5 + right[m] / fwd[m] / 2) * n - 0.5]
            for c in range(3):
                strip[..., c][m] = ndimage.map_coordinates(face[..., c], at, order=1, mode="nearest")
        strips.append(strip.round().astype(np.uint8))
        lit = (strip / 255.0) ** 2.2
        print(hour, "average light", (lit[: int(h * 0.75)] * np.cos(tip)[: int(h * 0.75), :, None]).mean((0, 1)).round(3))

    Image.fromarray(np.concatenate(strips)).save(out, quality=93, subsampling=0)


main(*sys.argv[1:3])
