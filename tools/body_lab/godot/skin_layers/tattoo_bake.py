"""tattoo_bake.py HEAD_DIR MODEL.glb PLAN.json OUT_DIR -- wraps flat designs round the 3D body and bakes them into its skin sheets.
Writes tattoo_0.png (face and upper neck, 2048), tattoo_1.png (torso), tattoo_2.png (arms), tattoo_3.png (legs), 4096 each, only
where there is ink. Every sheet asks the same 3D placement, so a design runs on across the neck without a break.
PLAN.json is a list, painted in order (later ones on top). Each has "design": a picture whose alpha is the ink, and one of
  "wrap": {"from": [bone|xyz, ...], "to": ..., "face": [x,y,z], "size": [round, along] in metres, "shift": [round, along]}
      rolled round a limb or neck: picture up runs from `from` to `to`, and its middle faces `face`; "reach" limits the distance from the axis.
      "round": "full" makes the picture's width go exactly once round.
  "flat": {"at": xyz, "face": [x,y,z], "up": [x,y,z], "size": [wide, tall], "depth": metres}: pressed on straight, like a stamp.
A bone name means that joint; "Bone:0.4:Other" is the point 0.4 of the way from Bone to Other. Lengths are in the pose the skin was modelled in."""
import json, os, struct, sys
import numpy as np
from PIL import Image
from scipy import ndimage as nd
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import surface
Image.MAX_IMAGE_PIXELS = None
unit = lambda v: np.asarray(v, float) / np.linalg.norm(v)
smooth = lambda x, a, b: np.clip((x - a) / (b - a), 0, 1) ** 2 * (3 - 2 * np.clip((x - a) / (b - a), 0, 1))


def joints(path):
    """Where every bone sits while the skin lies as modelled (the bind pose; the bones' own resting pose has the arms out)."""
    raw = open(path, 'rb').read(); n = struct.unpack('<I', raw[12:16])[0]; j = json.loads(raw[20:20 + n]); skin = j['skins'][0]
    acc = j['accessors'][skin['inverseBindMatrices']]; view = j['bufferViews'][acc['bufferView']]
    m = np.frombuffer(raw, '<f4', 16 * acc['count'], 28 + n + view.get('byteOffset', 0) + acc.get('byteOffset', 0)).reshape(-1, 4, 4).transpose(0, 2, 1)
    return {j['nodes'][i]['name']: np.linalg.inv(k)[:3, 3] for i, k in zip(skin['joints'], m)}


def point(p, bones):
    if not isinstance(p, str):
        return np.array(p, float)
    if ':' in p:
        a, t, b = p.split(':'); return bones[a] * (1 - float(t)) + bones[b] * float(t)
    return bones[p]


def coords(P, N, plan, bones):
    """Where each skin point falls on the design (0..1 across, 0..1 down) and how much ink it may take."""
    if 'wrap' in plan:
        w = plan['wrap']; a, b = point(w['from'], bones), point(w['to'], bones); ax = unit(b - a)
        face = np.array(w['face'], float); face = unit(face - ax * (face @ ax)); side = np.cross(ax, face)
        q = P - a; s = q @ ax; r = q - s[..., None] * ax; far = np.linalg.norm(r, axis=-1)
        angle = np.arctan2(r @ side, r @ face); reach = w.get('reach', .09); near = (far < reach) & (s > -.05) & (s < np.linalg.norm(b - a) + .05)
        length = np.linalg.norm(b - a) if 'along' not in w else w['along']
        if w.get('round') == 'full':
            u = angle / (2 * np.pi) + .5
        else:
            u = (angle * w.get('radius', .05) + w.get('shift', [0, 0])[0]) / w['size'][0] + .5
        v = 1 - (s - w.get('shift', [0, 0])[1]) / (w['size'][1] if 'size' in w else length)
        return u, v, near * 1.
    f = plan['flat']; at, face, up = np.array(f['at'], float), unit(f['face']), np.array(f['up'], float)
    up = unit(up - face * (up @ face)); side = np.cross(up, face); q = P - at
    return q @ side / f['size'][0] + .5, .5 - q @ up / f['size'][1], (np.abs(q @ face) < f.get('depth', .03)) * smooth(N @ face, .1, .4)


def ink(design, u, v, near):
    """The design sampled at u, v, first shrunk to about the sheet's own fineness so thin lines do not break up."""
    h, w = design.shape[:2]; on = (near > 0) & (u > 0) & (u < 1) & (v > 0) & (v < 1)
    if not on.any():
        return None
    du = np.minimum(np.abs(np.diff(u, axis=1, append=u[:, -1:])), .5)[on]; dv = np.abs(np.diff(v, axis=0, append=v[-1:]))[on]
    du2 = np.minimum(np.abs(np.diff(u, axis=0, append=u[-1:])), .5)[on]; dv2 = np.abs(np.diff(v, axis=1, append=v[:, -1:]))[on]
    step = max(np.median(np.maximum(du, du2)) * w, np.median(np.maximum(dv, dv2)) * h)
    pre = np.dstack([design[..., :3] * design[..., 3:], design[..., 3:]])
    if step > 1:
        pre = nd.gaussian_filter(pre, (step * .45, step * .45, 0))
    out = np.zeros(u.shape + (4,), 'f4')
    for k in range(4):
        out[..., k][on] = nd.map_coordinates(pre[..., k], [v[on] * h - .5, u[on] * w - .5], order=1, mode='nearest')
    return out * near[..., None]


def main():
    folder, model, plan_file, out = sys.argv[1:]; os.makedirs(out, exist_ok=True)
    plans, bones = json.load(open(plan_file)), joints(model)
    head, body = surface.load(folder + '/head4.glb'), surface.load(folder + '/body.glb')
    place = json.load(open(folder + '/body.json'))
    skins = {'0': (surface.placed(head['skin_0'], place), 2048)} | {n: (body['body_' + n], 4096) for n in '123'}
    here = os.path.dirname(os.path.abspath(plan_file))
    art = [np.asarray(Image.open(os.path.join(here, p['design'])).convert('RGBA')).astype('f4') / 255 for p in plans]
    for n, (part, size) in skins.items():
        P, N, on = surface.sheet(part, size); total = np.zeros((size, size, 4), 'f4')
        for p, a in zip(plans, art):
            new = ink(a, *coords(P, N, p, bones))
            if new is not None:
                new *= on[..., None]; total = new + total * (1 - new[..., 3:])
        if total[..., 3].max() < .02:
            continue
        cover = total[..., 3]; colour = np.zeros((size, size, 3), 'f4'); has = cover > .02
        colour[has] = total[..., :3][has] / cover[has, None]
        i = nd.distance_transform_edt(~has, return_distances=False, return_indices=True)
        colour = colour[i[0], i[1]]                                          # ink colour runs on under clear pixels, so small sizes get no dark rim
        Image.fromarray((np.dstack([colour, cover]).clip(0, 1) * 255 + .5).astype('u1'), 'RGBA').save(f'{out}/tattoo_{n}.png')
        print('sheet', n, 'inked %.2f%%' % (100 * (cover > .1).mean()))


main()
