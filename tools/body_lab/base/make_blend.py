"""make_blend.py -- --src vitruvian_src --humans DIR : both base humans as one editable file, DIR/base_humans.blend.
The mesh is the source's own, complete and untouched (all parts, UV maps, vertex order); every change is a shape key on top,
the neutral smoothing included, so any of it can be turned down or off.  All keys at 0 = the original.
The source .blend is opened with its scripts disabled, and its scripts and hair are not carried over."""
import os, sys
import bpy
import numpy as np
arg = lambda k: os.path.abspath(sys.argv[sys.argv.index(k) + 1])
SRC, OUT = arg('--src'), arg('--humans')
bpy.ops.wm.open_mainfile(filepath=os.path.join(SRC, 'char.blend'), use_scripts=False, load_ui=False)
src = next(o for o in bpy.data.objects if o.type == 'MESH')


def coords(data):
    v = np.empty(len(data) * 3, np.float32)
    data.foreach_get('co', v)
    return v.reshape(-1, 3).astype(float)


orig = coords(src.data.vertices)
scene = bpy.data.scenes.new('BaseHumans')
for k, name in enumerate(('male', 'female')):
    z = np.load(f'{OUT}/{name}_layers.npz', allow_pickle=False)
    ob = bpy.data.objects.new(name.capitalize(), src.data.copy())
    ob.data.name = ob.name
    scene.collection.objects.link(ob)
    ob.shape_key_add(name='Original', from_mix=False)

    def layer(key, delta, value):
        b = ob.shape_key_add(name=key, from_mix=False)
        b.data.foreach_set('co', (orig + delta).astype(np.float32).ravel())
        b.slider_min, b.slider_max, b.value = -1, 2, value

    layer('Source_Default', np.load(SRC + '/Default.npy', allow_pickle=False) - orig, 1)
    for key, w in zip(z['names'], z['weights']):
        m = np.load(f'{SRC}/shapes/{key}.npz', allow_pickle=False)
        d = np.zeros_like(orig)
        d[m['idx']] = m['delta']
        layer(str(key), d, float(w))
    layer('SMOOTHING', z['smoothing'], 1)
    face = np.load(f'{OUT}/{name}_face.npz', allow_pickle=False)
    layer('FACE', face['face'], 1)
    s = float(z['scale'])
    ob.scale = (s, s, s)
    ob.location = (k * 1.6, 0, -float(z['floor']) * s)
    # check: as saved it is the body already shown, and with every key at 0 it is the source mesh
    keys = ob.data.shape_keys.key_blocks
    for label, values, want in (('as saved', [b.value for b in keys], None), ('all off', [0] * len(keys), orig)):
        kept = [b.value for b in keys]
        for b, v in zip(keys, values):
            b.value = v
        got = orig + sum(b.value * (coords(b.data) - orig) for b in keys[1:])
        if want is None:
            got = got[z['keep']] * s + np.array((0, 0, -float(z['floor']) * s))
            want = np.load(f'{OUT}/{name}.npz', allow_pickle=False)['V'] + face['move']
        print(f'[blend] {name} {label}: largest difference {abs(got - want).max() * 1000:.4f} mm')
        for b, v in zip(keys, kept):
            b.value = v
    d = np.linalg.norm(z['smoothing'], axis=1) * s * 1000
    print(f'[blend] {name} smoothing moves {(d > .01).sum()} of {len(d)} points ({100 * (d > .01).mean():.1f}%), keys', [b.name for b in keys])
bpy.context.window.scene = scene
for sc in [x for x in bpy.data.scenes if x != scene]:
    bpy.data.scenes.remove(sc)
for group in (bpy.data.objects, bpy.data.texts):
    for x in [x for x in group if group is bpy.data.texts or x.name not in scene.objects]:
        group.remove(x)
bpy.data.orphans_purge(do_recursive=True)
bpy.ops.wm.save_as_mainfile(filepath=OUT + '/base_humans.blend', compress=True)
print('[blend] saved', [o.name for o in bpy.data.objects], len(bpy.data.texts), 'scripts')
