"""How the areas of a face and of the arms differ between light and dark skin, learned from our own people, whose
skins share one layout. skin.gdshader adds this to a skin whose tone is changed (SkinTone), beside the change of the
whole: lips and palms go their own way, and pores and freckles stay the person's own.

python -I tone_map.py CAST_DIR OUT_DIR [hero's face without painted hair]
Writes face.png and arms.png (difference in -log colour, light to dark, 0.5 +- RANGE / 2) and people.json (each face's middle colour)."""
import json, os, sys
import numpy as np
import scipy.ndimage as nd
from PIL import Image
CAST, OUT = sys.argv[1:3]; BARE = sys.argv[3] if len(sys.argv) > 3 else None
DARK, LIGHT, RANGE, SIZE = ('m1', 'w4'), ('m2', 'm3', 'w5', 'w6', 'w7'), 3.0, 512
os.makedirs(OUT, exist_ok=True)
lin = lambda a: np.where(a <= .04045, a / 12.92, ((a + .055) / 1.055) ** 2.4)
srgb = lambda a: np.where(a <= .0031308, a * 12.92, 1.055 * a ** (1 / 2.4) - .055)


def density(who, sheet):
    path = f'{CAST}/{who}/stage/{sheet}.png'
    if who == 'm1' and sheet == 'skin0' and BARE: path = BARE
    a = np.asarray(Image.open(path).convert('RGB').resize((SIZE, SIZE), Image.BOX)) / 255.
    return -np.log(np.clip(lin(a), .003, 1))


def middle(d):      # of the cheeks, nose and forehead
    return np.median(d[int(SIZE * .2):int(SIZE * .78), int(SIZE * .25):int(SIZE * .75)].reshape(-1, 3), 0)


face = {w: density(w, 'skin0') for w in DARK + LIGHT}; own = {w: middle(d) for w, d in face.items()}
arms = {w: density(w, 'bskin2') for w in DARK + LIGHT}
for name, sheets in (('face', face), ('arms', arms)):
    # The middle of several: a brow or lid painted on one of them is not how skin differs.
    far = {w: d - (own[w] if name == 'face' else np.median(d.reshape(-1, 3), 0)) for w, d in sheets.items()}
    goes = np.mean([far[w] for w in DARK], 0) - np.median([far[w] for w in LIGHT], 0)
    goes = (goes + goes[:, ::-1]) / 2 if name == 'face' else goes
    goes = np.stack([nd.gaussian_filter(nd.median_filter(goes[..., c], 5), 2.) for c in range(3)], -1)
    if name == 'face':      # nothing at the neck, where the body's skin goes on, and little round the eyes
        y, x = np.mgrid[:SIZE, :SIZE] / SIZE
        edge = np.minimum.reduce([x, 1 - x, y, 1 - y]); fade = np.clip((edge - .02) / .16, 0, 1); fade = fade * fade * (3 - 2 * fade)
        goes *= fade[..., None]
    np.save(f'{OUT}/{name}.npy', goes.astype('f4'))
    Image.fromarray(np.uint8(np.clip(goes / RANGE + .5, 0, 1) * 255 + .5)).save(f'{OUT}/{name}.png')
    print(name, 'least', goes.reshape(-1, 3).min(0).round(2), 'most', goes.reshape(-1, 3).max(0).round(2))
span = float(np.mean([own[w] for w in DARK]) - np.mean([own[w] for w in LIGHT]))
json.dump({'span': round(span, 4), 'own': {w: [round(float(v), 4) for v in srgb(np.exp(-m))] for w, m in own.items()}}, open(f'{OUT}/people.json', 'w'), indent=1)
