"""look_source.py -- --glb harpy.glb --female female.npz --out DIR : the Tripo harpy's geometry as harpy_src.npz (our axes, our
female's height, textures dropped) and grey pictures of its lower leg next to ours.  Read only: shape guide, never shipped."""
import os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', 'sculpt'))
import bpy, numpy as np
import render as R
bo, arg = R.bo, R.arg
OUT = arg('--out')
cam = bo.setup_scene()
before = set(bpy.data.objects)
bpy.ops.import_scene.gltf(filepath=arg('--glb'))
Vs, Fs, n = [], [], 0
for o in [o for o in bpy.data.objects if o not in before]:
    if o.type == 'MESH':
        M = np.array(o.matrix_world)
        v = np.array([x.co for x in o.data.vertices]) @ M[:3, :3].T + M[:3, 3]
        o.data.calc_loop_triangles()
        Vs.append(v); Fs.append(np.array([t.vertices for t in o.data.loop_triangles]) + n); n += len(v)
        print('[src]', o.name, len(v), [m.name for m in o.modifiers], v.min(0).round(3), v.max(0).round(3))
for o in [o for o in bpy.data.objects if o not in before]:
    bpy.data.objects.remove(o)
V, F = np.concatenate(Vs), np.concatenate(Fs)
# weld the seams the textures cut
_, first, inv = np.unique(V.round(5), axis=0, return_index=True, return_inverse=True)
V, F = V[first], inv.ravel()[F]
F = F[(F[:, 0] != F[:, 1]) & (F[:, 1] != F[:, 2]) & (F[:, 0] != F[:, 2])]
print('[src] welded', V.shape, F.shape, V.min(0).round(3), V.max(0).round(3))
V[:, 2] -= V[:, 2].min()
V *= 1.68 / V[:, 2].max()
np.savez(os.path.join(OUT, 'harpy_src.npz'), V=V, F=F)
me = bpy.data.meshes.new('h'); me.from_pydata(V.tolist(), [], F.tolist()); me.shade_smooth()
h = bpy.data.objects.new('h', me); bpy.context.scene.collection.objects.link(h)
z = np.load(arg('--female'))
f = R.mesh_object('f', z['V'], z['Q'])
t = (0, 0, .3)
bo.shots = lambda: {'front': (t, (0, -1, 0), .75, (800, 900), True), 'side': (t, (1, 0, 0), .75, (800, 900), True),
                    'q': (t, (.7, -.7, .2), .75, (800, 900), True), 'back': (t, (0, 1, 0), .75, (800, 900), True)}
for nm, o, other in (('src', h, f), ('ours', f, h)):
    other.hide_render, o.hide_render = True, False
    bo.render(o, os.path.join(OUT, 'look_' + nm), 'front,side,q,back', cam, ['plain'], 70)
