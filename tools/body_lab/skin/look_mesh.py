"""look_mesh.py BODY -- the dressed rest body with its UVs, for look.py."""
import os, sys
import numpy as np
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', 'rig'))
os.environ['RIG_PLAIN'] = '1'
import dress, fixes
from build import get
OUT = os.path.join(HERE, '..', '..', '..', 'reports', 'body_lab', 'skin')
rig = get(sys.argv[1])
uv = np.load(OUT + '/uv.npy')
keep = ~(dress.cover(rig)[rig.Q] > .008).all(1)
where = dress.cut(rig)
H = rig.H
f = H['LeftMiddleProximal'] - H['LeftHand']; a = H['LeftIndexProximal'] - H['LeftLittleProximal']
pn = np.cross(f, a); pn /= np.linalg.norm(pn); pn *= np.sign(pn @ (H['LeftThumbProximal'] - H['LeftHand']))
np.savez(f'{OUT}/{sys.argv[1]}_mesh.npz', V=rig.V, Q=rig.Q[keep], UV=uv[keep], D=dress.shell(rig, rig.V, fixes.smoother(rig)[0], where), DT=where[3],
         hand=H['LeftMiddleProximal'], wrist=H['LeftHand'], elbow=H['LeftLowerArm'], shoulder=H['LeftUpperArm'], palm=pn)
