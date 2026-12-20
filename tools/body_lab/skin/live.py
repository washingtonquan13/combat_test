"""live.py -- run inside the open Blender (MCP): exec(compile(open(path).read(), path, 'exec')). Builds or refreshes a separate scene 'Skin'.
Nothing outside that scene is touched. Set TONE / BODY before exec to change them."""
import os
import bpy, numpy as np
from mathutils import Vector, Matrix
OUT = r'C:\Godot Projects\combat_test\reports\body_lab\skin'
body, tone = globals().get('BODY', 'male'), globals().get('TONE', 'light')
z = np.load(f'{OUT}/{body}_mesh.npz')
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


T = np.floor(z['UV'].mean(1)[:, 0]).astype(int)
uv = z['UV'].copy(); uv[:, :, 0] -= T[:, None]
m = (T == 2) & (z['V'][z['Q']].mean(1)[:, 0] > 0)
tiles = np.unique(T)
ob, hand_only, cl = mesh('Skin body', z['V'], z['Q'], uv), mesh('Skin hand', z['V'], z['Q'][m], uv[m]), mesh('Skin clothes', z['D'], z['DT'])
if not ob.data.materials:
    for t in tiles: ob.data.materials.append(None)
    ob.data.polygons.foreach_set('material_index', np.searchsorted(tiles, T))
    hand_only.data.materials.append(None)
    cm = bpy.data.materials.new('Skin cloth'); cm.use_nodes = True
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


def view(v):
    """Aim the camera and lights, and show the user's viewport through the same camera."""
    c, d, size = VIEWS[v]
    solo = v != 'shoulder'
    for o, hide in ((cl, solo), (ob, solo), (hand_only, not solo)): o.hide_render = hide; o.hide_set(hide)
    d = d.normalized(); up = Vector((0, 0, 1)) if v in ('arm', 'inner', 'shoulder') else along
    x = up.cross(d).normalized(); y = d.cross(x)
    cam.rotation_quaternion = Matrix((x, y, d)).transposed().to_quaternion(); cam.location = c + d * size * 85 / 36
    for l, pos, e, s in ((key, d * .6 - x * .9 + y * .8, 1.0, .35), (rim, d * -.2 + x * 1.1 + y * .3, .55, .3)):
        r = size * 3.2
        l.location = c + pos.normalized() * r; l.rotation_quaternion = (l.location - c).to_track_quat('Z', 'Y')
        l.data.size = s * r; l.data.energy = 11 * e * r * r
    sc.render.resolution_x = sc.render.resolution_y = 1000
    for a in bpy.context.window.screen.areas:
        if a.type == 'VIEW_3D':
            a.spaces[0].region_3d.view_perspective = 'CAMERA'; a.spaces[0].shading.type = 'MATERIAL'
            a.spaces[0].shading.use_scene_lights = a.spaces[0].shading.use_scene_world = True


view(globals().get('VIEW', 'palm'))
print('ready', [o.name for o in sc.objects])
