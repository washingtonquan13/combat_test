"""show.py (background Blender) -- --in MESHES.npz --out DIR --views a,b --pct 45 : renders each posed copy of one body."""
import os, sys
import numpy as np
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', 'sculpt'))
import bpy
import render as R
bo, arg = R.bo, R.arg
VIEW = {'front': (0, -1, 0), 'back': (0, 1, .1), 'side': (1, 0, 0), 'q': (.7, -.75, .1), 'qb': (.7, .75, .15), 'rq': (-.7, -.75, .1), 'rqb': (-.7, .75, .15)}
cam = bo.setup_scene()
z = np.load(arg('--in'))
names = [k for k in z.files if k != 'Q' and k[:2] not in ('C_', 'D_')]
out = arg('--out')
for n in names:
    V = z[n]
    c = (V.min(0) + V.max(0)) / 2
    size = np.ptp(V, 0).max() * 1.06
    if 'C_' + n in z.files:              # close-up on a joint
        c, size = z['C_' + n][:3], float(z['C_' + n][3])
    views = arg('--views', 'q,qb').split(',')
    t = {f'{n}_{v}': (tuple(c), VIEW[v], size, (1000, 1000), True) for v in views}
    bo.shots = lambda t=t: t
    ob = R.mesh_object('B', V, z['Q'])
    me = bpy.data.meshes.new('D')
    me.from_pydata(z['D_' + n].tolist(), [], z['D_Q'].tolist())
    me.polygons.foreach_set('use_smooth', [True] * len(me.polygons))
    cloth = bpy.data.objects.new('D', me)
    bpy.context.scene.collection.objects.link(cloth)
    cloth.color = (.10, .13, .18, 1)
    bo.render(ob, out, ','.join(t), cam, ['plain'], int(arg('--pct', 45)))
    bpy.data.objects.remove(ob)
    bpy.data.objects.remove(cloth)
