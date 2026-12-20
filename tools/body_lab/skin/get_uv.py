"""get_uv.py -- --blend base_humans.blend --out uv.npy : the body's own many-sheet UV map (whole part of u, v = the sheet), one pair per quad corner, in our quad order."""
import os, sys
import bpy, numpy as np
arg = lambda k: os.path.abspath(sys.argv[sys.argv.index(k) + 1])
H = os.path.dirname(arg('--blend'))
me = bpy.data.objects['Male'].data
keep = np.load(f'{H}/male_layers.npz')['keep']
Q = np.load(f'{H}/male.npz')['Q']
new = np.cumsum(keep) - 1
lv = np.empty(len(me.loops), int); me.loops.foreach_get('vertex_index', lv)
uv = np.empty(len(me.loops) * 2, np.float32); me.uv_layers['VitruvianUV.UDIM'].data.foreach_get('uv', uv); uv = uv.reshape(-1, 2)
at = {}
for p in me.polygons:
    L = list(p.loop_indices)
    if keep[lv[L]].all():
        at[frozenset(new[lv[L]])] = {int(new[lv[l]]): uv[l] for l in L}
out = np.array([[at[frozenset(q)][int(v)] for v in q] for q in Q], np.float32)
np.save(arg('--out'), out)
print('[uv]', out.shape)
