"""step1.py -- build the harpy_legs part, assemble it on the female, and compare with the approved harpy.npz."""
import _quiet
import numpy as np
from _quiet import REPORTS
import assemble, build, harpy_legs

harpy_legs.make('female')
plain = build.get('female')
none = assemble.get('female', [])
same = (none.V == plain.V).all() and (none.Q == plain.Q).all() and (none.W == plain.W).all() and none.bones == plain.bones \
    and all((none.H[b] == plain.H[b]).all() and (none.T[b] == plain.T[b]).all() for b in plain.bones)
assert same
print('no parts == today\'s female:', same, '| bones', len(none.bones))

r = assemble.get('female', ['harpy_legs'])
nk = r.n_keep
print('kept vertices moved', abs(r.V[:nk] - plain.V[r.keep]).max(), '| kept weights changed', abs(r.W[:nk, :len(plain.bones)] - plain.W[r.keep]).max(),
      '| kept weight on new bones', r.W[:nk, len(plain.bones):].max())
h = np.load(f'{REPORTS}/harpy_leg_b/harpy.npz')
assert (h['human'] == r.keep).all()
dv = abs(r.V - h['V']).max(1)
print('vs harpy.npz: same vertex count', len(r.V) == len(h['V']), '| same quads', (r.Q == h['Q']).all())
print('  new foot vertices max difference', dv[nk:].max())
print('  kept vertices max difference', dv[:nk].max(), 'at', (dv[:nk] > 0).sum(), 'vertices, lowest z of those',
      r.V[:nk][dv[:nk] > 0, 2].min().round(3) if (dv[:nk] > 0).any() else '-', '(the face layer: harpy.npz used the raw base)')
print('bones', len(r.bones), r.bones[72:86])
print('moved', {b: (plain.H[b].round(3), r.H[b].round(3)) for b in r.moved})
print('rest pose moves', abs(r.pose({}) - r.V).max(), '| max weights per vertex', (r.W > 0).sum(1).max())
