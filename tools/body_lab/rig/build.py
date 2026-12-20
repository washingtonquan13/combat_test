"""build.py -- get('male' | 'female') -> the finished rig: joints, twist bones, weights."""
import hashlib, os, pickle
import numpy as np
from skin import Rig, smooth01
HUMANS = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', '..', 'reports', 'body_lab', 'humans'))


def saved(r, body, fixes):
    """The corrections take a minute to work out; keep them until the rig or the method changes."""
    h = hashlib.sha1(r.V.tobytes() + r.W.tobytes() + repr([(b, r.H[b].tolist()) for b in r.bones]).encode())
    for f in ('fixes.py', 'flesh.py', 'skin.py', 'poses.py'):
        h.update(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), f), 'rb').read())
    path = f'{HUMANS}/{body}_fixes.pkl'
    if os.path.exists(path):
        with open(path, 'rb') as f:
            key, fix = pickle.load(f)        # our own file, written below
        if key == h.hexdigest():
            r.fix = fix
            return
    fixes.add(r)
    with open(path + f'.{os.getpid()}', 'wb') as f:
        pickle.dump((h.hexdigest(), r.fix), f)
    os.replace(path + f'.{os.getpid()}', path)


def get(body):
    base = dict(np.load(f'{HUMANS}/{body}.npz', allow_pickle=False)); face = f'{HUMANS}/{body}_face.npz'
    if os.path.exists(face) and not os.environ.get('NO_FACE'):   # the face layer (base/face.py) sits on top; the base file stays as it is
        base['V'] = base['V'] + np.load(face, allow_pickle=False)['move']
    r = Rig(f'{HUMANS}/{body}_rig.npz', base)
    if not os.environ.get('RIG_PLAIN'):  # RIG_PLAIN=1 shows the source weights alone, for comparison
        r.move_pivots()
        near = lambda b, a, z: 1 - smooth01(np.linalg.norm(r.V - r.H[b], axis=1), a, z)
        seat = (r.H['LeftUpperLeg'] + r.H['RightUpperLeg']) / 2 + (0, .06, -.06)
        r.even_weights(60, 1 - smooth01(np.linalg.norm(r.V - seat, axis=1), .10, .17))
        r.even_weights(35, np.maximum(near('LeftUpperArm', .10, .16), near('RightUpperArm', .10, .16)))
        r.add_halves()
        for j, a, z in (('LowerLeg', .09, .13), ('LowerArm', .06, .09), ('UpperLeg', .15, .21)):
            r.even_weights({'LowerLeg': 8, 'LowerArm': 3, 'UpperLeg': 30}[j], np.maximum(near('Left' + j, a, z), near('Right' + j, a, z)))
        r.add_tips()
    r.add_twists()
    r.finish()
    r.pose = lambda P: r.skin(r.solve(P))
    if not (os.environ.get('RIG_PLAIN') or os.environ.get('NO_FIXES')):
        import fixes
        saved(r, body, fixes)
        r.pose = lambda P: fixes.pose(r, P)
    return r
