"""shade.py BODY [SIZE] -- the head's crease shadow sheet ({body}_0_shade.png): how much light reaches each place past the shape around it.
Two reaches: near (nostrils, lid folds, lip line, ear) and wide (eye socket, under the cheekbone, lip and jaw). Run after any change of shape, before the stills."""
import os, sys
import numpy as np
from PIL import Image
from scipy.ndimage import distance_transform_edt
import paint
from build import get

body, S = sys.argv[1], int(sys.argv[2]) if len(sys.argv) > 2 else 1024
rig = get(body); uv = np.load(paint.OUT + '/uv.npy').astype(float)
near = paint.open_sky(body, rig, uv)
wide = paint.open_sky(body, rig, uv, reach=.075, rays=96, tag='_wide')
tri, ba, C, _ = paint.sheet(rig, uv, 0, S)
on = tri >= 0; c, (u, v) = C[tri[on]], ba[on].T
at = lambda A: A[c[:, 0]] * (1 - u - v) + A[c[:, 1]] * u + A[c[:, 2]] * v
out = np.ones((S, S), np.float32)
out[on] = np.clip(at(wide) / .97, 0, 1) ** 1.25 * (.35 + .65 * paint.step(at(near), .12, .80))
i = distance_transform_edt(~on, return_distances=False, return_indices=True); out = out[tuple(i)]
Image.fromarray((out * 255 + .5).astype(np.uint8)).save(f'{paint.OUT}/{body}_0_shade.png')
print(f'[shade] {body} darkest 5% {np.percentile(out[on], 5):.2f} middle {np.median(out[on]):.2f}')
