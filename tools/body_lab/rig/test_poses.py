"""test_poses.py BODY OUT pose,pose [views] [pct] [BONE:size] -- skin the body into each pose and render one sheet per body."""
import os, subprocess, sys
import numpy as np
from PIL import Image, ImageDraw
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from build import get
import dress
import fixes
import poses
body, out, names = sys.argv[1], os.path.abspath(sys.argv[2]), sys.argv[3].split(',')
views = sys.argv[4] if len(sys.argv) > 4 else 'q,qb'
pct = sys.argv[5] if len(sys.argv) > 5 else '45'
os.makedirs(out, exist_ok=True)
rig = get(body)
where = dress.cut(rig)
data = {'Q': dress.bare(rig), 'D_Q': where[3]}
A = fixes.smoother(rig)[0]
for n in names:
    P = poses.make(rig, n)
    data[n] = rig.pose(P)
    data['D_' + n] = dress.shell(rig, data[n], A, where)
    if len(sys.argv) > 6:                # BONE:size -- a close-up that follows that joint
        b, size = sys.argv[6].split(':')
        R, t = rig.solve(P)[b]
        data['C_' + n] = np.r_[R @ rig.H[b] + t, float(size)]
f = f'{out}/{body}_posed.npz'
np.savez(f, **data)
cmd = [sys.executable, os.path.join(HERE, '..', 'sculpt', 'run_blender.py'), '../rig/show.py', '--in', f, '--out', f'{out}/{body}', '--views', views, '--pct', pct]
r = subprocess.run(cmd, capture_output=True, text=True)
if 'Traceback' in r.stdout + r.stderr:
    sys.exit((r.stdout + r.stderr)[-1500:])
vs = views.split(',')
ims = [[Image.open(f'{out}/{body}/{n}_{v}.png').convert('RGB') for n in names] for v in vs]
w, h = ims[0][0].size
S = Image.new('RGB', (w * len(names), h * len(vs)))
for y, row in enumerate(ims):
    for x, im in enumerate(row):
        S.paste(im, (x * w, y * h))
        ImageDraw.Draw(S).text((x * w + 6, y * h + 4), names[x], fill=(255, 255, 0))
S.save(f'{out}/{body}_sheet.png')
print('ok', S.size)
