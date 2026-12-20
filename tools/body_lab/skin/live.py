"""live.py -- run inside the open Blender (MCP): exec(compile(open(path).read(), path, 'exec')). Builds or refreshes a separate scene 'Skin'.
Nothing outside that scene is touched. Set TONE / BODY before exec to change them."""
import os
import bpy, numpy as np
from mathutils import Vector, Matrix
OUT = r'C:\Godot Projects\combat_test\reports\body_lab\skin'
body, tone = globals().get('BODY', 'male'), globals().get('TONE', 'light')
z = np.load(f'{OUT}/{body}_mesh.npz')
lids = np.load(f'{OUT}/{body}_lids.npz')                        # lid edges, clear covers and the under-eye fill: separate layers from lids.py
skinV = z['V'] + lids['fill']
sc = bpy.data.scenes.get('Skin') or bpy.data.scenes.new('Skin')
bpy.context.window.scene = sc


def mesh(name, V, F, uv=None):
    if name in bpy.data.objects: return bpy.data.objects[name]
    me = bpy.data.meshes.new(name); me.from_pydata(V.tolist(), [], F.tolist())
    me.polygons.foreach_set('use_smooth', [True] * len(F))
    if uv is not None: me.uv_layers.new(name='uv').data.foreach_set('uv', uv.reshape(-1))
    ob = bpy.data.objects.new(name, me); sc.collection.objects.link(ob)
    return ob


def picture(name, data):
    path = f'{OUT}/{name}.png'
    im = bpy.data.images.get(name)
    if im: im.reload()
    else: im = bpy.data.images.load(path); im.name = name
    if data: im.colorspace_settings.name = 'Non-Color'
    return im


def skin(tile):
    m = bpy.data.materials.get(f'skin_{body}_{tile}') or bpy.data.materials.new(f'skin_{body}_{tile}')
    m.use_nodes = True; nt = m.node_tree; nt.nodes.clear()
    o, b = nt.nodes.new('ShaderNodeOutputMaterial'), nt.nodes.new('ShaderNodeBsdfPrincipled')
    nt.links.new(b.outputs[0], o.inputs[0])
    b.inputs['Specular IOR Level'].default_value = .45
    b.inputs['Roughness'].default_value = .5
    b.inputs['Base Color'].default_value = (.60, .37, .29, 1)
    if os.path.exists(f'{OUT}/{body}_{tile}_colour_{tone}.png'):
        def img(n, data):
            t = nt.nodes.new('ShaderNodeTexImage'); t.image = picture(f'{body}_{tile}_{n}', data); t.interpolation = 'Cubic'
            return t.outputs[0]
        nt.links.new(img(f'colour_{tone}', False), b.inputs['Base Color'])
        nt.links.new(img('rough', True), b.inputs['Roughness'])
        nm = nt.nodes.new('ShaderNodeNormalMap'); nt.links.new(img('normal', True), nm.inputs['Color'])
        nt.links.new(nm.outputs[0], b.inputs['Normal'])
    b.inputs['Subsurface Weight'].default_value = 1
    b.inputs['Subsurface Radius'].default_value = (1, .35, .2)
    b.inputs['Subsurface Scale'].default_value = .0015
    return m


def eye(clear):
    m = bpy.data.materials.get(f'eye_{body}_{clear}') or bpy.data.materials.new(f'eye_{body}_{clear}')
    m.use_nodes = True; nt = m.node_tree; nt.nodes.clear(); N = nt.nodes.new; L = nt.links.new
    o = N('ShaderNodeOutputMaterial')
    if clear:                                                    # the wet, clear cover: only its reflections show
        t, g, x, f = N('ShaderNodeBsdfTransparent'), N('ShaderNodeBsdfGlossy'), N('ShaderNodeMixShader'), N('ShaderNodeFresnel')
        g.inputs['Roughness'].default_value = .06; f.inputs['IOR'].default_value = 1.38
        d = N('ShaderNodeAttribute'); d.attribute_name = 'shade'; L(d.outputs['Color'], t.inputs['Color'])      # soft shadow of the lids, strongest under the upper one
        L(f.outputs[0], x.inputs[0]); L(t.outputs[0], x.inputs[1]); L(g.outputs[0], x.inputs[2]); L(x.outputs[0], o.inputs[0])
        m.surface_render_method = 'BLENDED'
        return m
    b = N('ShaderNodeBsdfPrincipled'); L(b.outputs[0], o.inputs[0]); t = N('ShaderNodeTexImage')
    t.image = picture(body + '_4_colour_' + globals().get('EYES', {'male': 'hazel', 'female': 'brown'}[body]), False); t.interpolation = 'Cubic'
    L(t.outputs[0], b.inputs['Base Color'])
    b.inputs['Roughness'].default_value = .08; b.inputs['Subsurface Weight'].default_value = .25
    b.inputs['Subsurface Radius'].default_value = (1, .4, .25); b.inputs['Subsurface Scale'].default_value = .001
    return m


T = np.floor(z['UV'].mean(1)[:, 0]).astype(int)
uv = z['UV'].copy(); uv[:, :, 0] -= T[:, None]
m = (T == 2) & (z['V'][z['Q']].mean(1)[:, 0] > 0)
tiles = np.unique(T)
tag = '' if body == 'male' else ' ' + body
def drop(name):
    o = bpy.data.objects.get(name)
    if o: me = o.data; bpy.data.objects.remove(o); bpy.data.meshes.remove(me)


def tris(F):
    F = np.concatenate([F[:, [0, 1, 2]], F[:, [0, 2, 3]]]) if F.shape[1] == 4 else F
    return F[(F[:, 0] != F[:, 1]) & (F[:, 1] != F[:, 2]) & (F[:, 0] != F[:, 2])]


def outward(V, F, mid):                                          # make every face look away from the eyeball
    n = np.cross(V[F[:, 1]] - V[F[:, 0]], V[F[:, 2]] - V[F[:, 0]]); flip = (n * (V[F].mean(1) - mid)).sum(1) < 0
    F = F.copy(); F[flip] = F[flip][:, ::-1]
    return F


def colours(o, name, c):
    if name in o.data.attributes: o.data.attributes.remove(o.data.attributes[name])
    c = np.concatenate([np.asarray(c, float)[:, :3], np.ones((len(c), 1))], 1)
    o.data.attributes.new(name, 'FLOAT_COLOR', 'POINT').data.foreach_set('color', c.ravel())


def wet():
    m = bpy.data.materials.get(f'lid_{body}') or bpy.data.materials.new(f'lid_{body}')
    m.use_nodes = True; nt = m.node_tree; nt.nodes.clear(); N = nt.nodes.new
    o, b, a = N('ShaderNodeOutputMaterial'), N('ShaderNodeBsdfPrincipled'), N('ShaderNodeAttribute'); a.attribute_name = 'tint'
    nt.links.new(a.outputs['Color'], b.inputs['Base Color']); nt.links.new(b.outputs[0], o.inputs[0])
    b.inputs['Roughness'].default_value = .34; b.inputs['Subsurface Weight'].default_value = 1
    b.inputs['Subsurface Radius'].default_value = (1, .35, .2); b.inputs['Subsurface Scale'].default_value = .0008
    return m


B = (T != 4) & (T != 8)
drop('Skin body' + tag)
ob, hand_only, cl = mesh('Skin body' + tag, skinV, z['Q'][B], uv[B]), mesh('Skin hand' + tag, z['V'], z['Q'][m], uv[m]), mesh('Skin clothes' + tag, z['D'], z['DT'])
eyes = []
for sd, sg in (('left', 1), ('right', -1)):
    f = (T == 4) & (z['V'][z['Q']].mean(1)[:, 0] * sg > 0)
    ids, q = np.unique(z['Q'][f], return_inverse=True); mid = (z['V'][ids].min(0) + z['V'][ids].max(0)) / 2
    e = mesh(f'Skin eye {sd}{tag}', z['V'][ids] - mid, q.reshape(-1, 4), uv[f])
    parts = [(e, eye(False))]
    for nm, k, mat, at in (('eye cover', 'cover', eye(True), 'shade'), ('eye lid edge', 'rim', wet(), 'tint')):
        drop(f'Skin {nm} {sd}{tag}')
        V = lids[f'{sd}_{k}']; F = lids[f'{sd}_{k}_f']
        F = outward(V, tris(F), mid) if k == 'cover' else F
        o = mesh(f'Skin {nm} {sd}{tag}', V - mid, F); colours(o, at, lids[f'{sd}_{k}_c']); parts.append((o, mat))
    for o, mat in parts:
        o.location = mid; o.data.materials.clear(); o.data.materials.append(mat); o.parent = ob; eyes.append(o)
for o in sc.objects:
    if o.type == 'MESH' and o not in (ob, hand_only, cl, *eyes): o.hide_set(True); o.hide_render = True
if not ob.data.materials:
    for t in tiles: ob.data.materials.append(None)
    ob.data.polygons.foreach_set('material_index', np.searchsorted(tiles, T[B]))
    hand_only.data.materials.append(None)
    cm = bpy.data.materials.get('Skin cloth') or bpy.data.materials.new('Skin cloth'); cm.use_nodes = True
    b = next(n for n in cm.node_tree.nodes if n.type == 'BSDF_PRINCIPLED'); b.inputs['Base Color'].default_value = (.03, .04, .06, 1); b.inputs['Roughness'].default_value = .8
    cl.data.materials.append(cm)
for i, t in enumerate(tiles): ob.data.materials[i] = skin(t)
hand_only.data.materials[0] = skin(2)
try: sc.render.engine = 'BLENDER_EEVEE'
except TypeError: sc.render.engine = 'BLENDER_EEVEE_NEXT'
sc.view_settings.view_transform = 'Standard'
w = bpy.data.worlds.get('Skin world') or bpy.data.worlds.new('Skin world'); sc.world = w; w.use_nodes = True
bg = next(n for n in w.node_tree.nodes if n.type == 'BACKGROUND'); bg.inputs[0].default_value = (.62, .68, .78, 1); bg.inputs[1].default_value = .35


def thing(name, data):
    o = bpy.data.objects.get(name)
    if not o: o = bpy.data.objects.new(name, data()); sc.collection.objects.link(o)
    o.rotation_mode = 'QUATERNION'
    return o


cam = thing('Skin camera', lambda: bpy.data.cameras.new('Skin camera')); sc.camera = cam
cam.data.lens = 85; cam.data.clip_start = .01
key, rim = [thing(n, lambda: bpy.data.lights.new(n, 'AREA')) for n in ('Skin key', 'Skin rim')]
pn = Vector(z['palm']); hand, wrist, elbow, sh = [Vector(z[k]) for k in ('hand', 'wrist', 'elbow', 'shoulder')]
along = (hand - elbow).normalized()
VIEWS = {'back': (hand + along * .02, -pn, .23), 'palm': (hand + along * .02, pn, .23), 'knuckle': (hand + along * .025, -pn, .085),
         'crease': (hand - along * .02, pn, .11), 'wristfold': (wrist, pn, .08), 'pads': (hand + along * .075, pn, .07),
         'arm': ((wrist + elbow) / 2, -pn + Vector((0, -.4, 0)), .34), 'inner': ((wrist + elbow) / 2, pn + Vector((0, -.5, 0)), .34),
         'nails': (hand + along * .075, -pn, .07), 'shoulder': (sh + Vector((.03, 0, -.05)), Vector((.75, -.75, .15)), .36)}
tall = float(z['V'][:, 2].max())
BODY_VIEWS = {'full': (Vector((0, 0, tall * .5)), Vector((.35, -1, .05)), tall * 1.12), 'fullback': (Vector((0, 0, tall * .5)), Vector((-.35, 1, .05)), tall * 1.12),
              'torso': (Vector((0, 0, tall * .74)), Vector((.4, -1, .05)), .62), 'torsoback': (Vector((0, 0, tall * .76)), Vector((-.3, 1, .05)), .62),
              'knees': (Vector((0, 0, tall * .27)), Vector((.4, -1, .05)), .5), 'calves': (Vector((0, 0, tall * .2)), Vector((-.4, 1, .05)), .6),
              'feet': (Vector((0, -.08, .04)), Vector((.4, -1, .9)), .45)}
BODY_VIEWS.update({'knee': (Vector((.13 * tall / 1.8, 0, tall * .305)), Vector((.35, -1, .1)), .24), 'kneeback': (Vector((.13 * tall / 1.8, 0, tall * .305)), Vector((-.2, 1, .1)), .24),
                   'foot': (Vector((.205 * tall / 1.8, -.04, .04)), Vector((.6, -1, .8)), .3), 'toes': (Vector((.222 * tall / 1.8, -.125, .02)), Vector((.1, -.8, 1)), .13),
                   'sole': (Vector((.205 * tall / 1.8, -.02, 0)), Vector((.02, -.25, -1)), .34)})
ey = z['V'][z['Q'][T == 8]].reshape(-1, 3); ey = Vector(ey[ey[:, 0] > 0].mean(0))                   # middle of the left eye
hd = Vector((0, -.04, tall * .925))
BODY_VIEWS.update({'face': (hd, Vector((0, -1, .03)), .32), 'face34': (hd, Vector((.7, -1, .05)), .32), 'side': (hd, Vector((1, -.02, .02)), .32),
                   'eye': (ey, Vector((.1, -1, .03)), .055), 'eyeside': (ey, Vector((.9, -1, .25)), .045), 'mouth': (Vector((0, ey.y, ey.z - .066 * tall / 1.8)), Vector((.15, -1, .05)), .10)})
VIEWS.update(BODY_VIEWS)


def view(v):
    """Aim the camera and lights, and show the user's viewport through the same camera."""
    c, d, size = VIEWS[v]
    solo = v != 'shoulder' and v not in BODY_VIEWS
    for o, hide in ((cl, solo), (ob, solo), (hand_only, not solo), *[(e, solo) for e in eyes]): o.hide_render = hide; o.hide_set(hide)
    d = d.normalized(); up = Vector((0, 0, 1)) if v in ('arm', 'inner', 'shoulder') or v in BODY_VIEWS else along
    x = up.cross(d).normalized(); y = d.cross(x)
    cam.rotation_quaternion = Matrix((x, y, d)).transposed().to_quaternion(); cam.location = c + d * size * 85 / 36
    for l, pos, e, s in ((key, d * .6 - x * .9 + y * .8, 1.0, .35), (rim, d * -.2 + x * 1.1 + y * .3, .55, .3)):
        r = size * 3.2
        l.location = c + pos.normalized() * r; l.rotation_quaternion = (l.location - c).to_track_quat('Z', 'Y')
        l.data.shape = 'DISK'; l.data.size = s * r; l.data.energy = 11 * e * r * r
    sc.render.resolution_x = sc.render.resolution_y = 1000
    for a in bpy.context.window.screen.areas:
        if a.type == 'VIEW_3D':
            a.spaces[0].region_3d.view_perspective = 'CAMERA'; a.spaces[0].shading.type = 'MATERIAL'
            a.spaces[0].shading.use_scene_lights = a.spaces[0].shading.use_scene_world = True


view(globals().get('VIEW', 'palm'))
print('ready', [o.name for o in sc.objects])


def shoot(names, folder, size=900):
    """Save views exactly as the live viewport shows them."""
    win = bpy.context.window; area = next(a for a in win.screen.areas if a.type == 'VIEW_3D')
    region = next(r for r in area.regions if r.type == 'WINDOW'); area.spaces[0].overlay.show_overlays = False
    r = win.scene.render; old = r.filepath, r.resolution_x, r.resolution_y, r.resolution_percentage
    for v in names:
        view(v); r.resolution_x = r.resolution_y = size; r.resolution_percentage = 100
        bpy.context.view_layer.update(); r.filepath = folder + '/' + globals().get('BODY', 'male') + '_' + v + '.png'
        with bpy.context.temp_override(window=win, area=area, region=region): bpy.ops.render.opengl(write_still=True, view_context=True)
    r.filepath, r.resolution_x, r.resolution_y, r.resolution_percentage = old
