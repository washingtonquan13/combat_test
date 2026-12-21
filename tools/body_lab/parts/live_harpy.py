"""live_harpy.py -- run inside the open Blender (MCP): exec(compile(open(path).read(), path, 'exec')).
Builds or refreshes its own scene 'Harpy' from parts/female_harpy_mesh.npz (export_harpy.py).  Nothing outside that scene is changed:
the female skin materials, eyes, clothes and lights of the 'Skin' scene are only linked in.  VIEW = 'front' | 'side' | 'back' sets the camera."""
import os
import bpy, numpy as np
from math import radians
PARTS = r'C:\Godot Projects\combat_test\reports\body_lab\parts'
SHEETS = PARTS + r'\sheets'
z = np.load(PARTS + '\\' + globals().get('MESH', 'female_harpy_mesh') + '.npz')   # MESH: e.g. 'female_harpy_mesh_spread'
skin_sc = bpy.data.scenes['Skin']
sc = bpy.data.scenes.get('Harpy') or bpy.data.scenes.new('Harpy')
bpy.context.window.scene = sc
sc.world = skin_sc.world


def picture(name, data):
    im = bpy.data.images.get(name)
    if im: im.reload()
    else: im = bpy.data.images.load(f'{SHEETS}/{name}.png'); im.name = name
    im.colorspace_settings.name = 'Non-Color' if data else 'sRGB'
    return im


def material(name, sheet, sss=0., spec=.45, alpha=False):
    m = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    m.use_nodes = True; nt = m.node_tree; nt.nodes.clear(); N, L = nt.nodes.new, nt.links.new
    o, b = N('ShaderNodeOutputMaterial'), N('ShaderNodeBsdfPrincipled'); L(b.outputs[0], o.inputs[0])
    b.inputs['Specular IOR Level'].default_value = spec
    def img(n, data):
        t = N('ShaderNodeTexImage'); t.image = picture(f'{sheet}_{n}', data); t.interpolation = 'Cubic'
        return t
    if alpha:
        t = img('feather', False); L(t.outputs['Color'], b.inputs['Base Color']); L(t.outputs['Alpha'], b.inputs['Alpha'])
        b.inputs['Roughness'].default_value = .7; b.inputs['Specular IOR Level'].default_value = .25
        m.surface_render_method = 'DITHERED'; m.use_backface_culling = False
        try: m.use_transparency_overlap = True
        except AttributeError: pass
        return m
    L(img('colour', False).outputs[0], b.inputs['Base Color'])
    L(img('rough', True).outputs[0], b.inputs['Roughness'])
    nm = N('ShaderNodeNormalMap'); L(img('normal', True).outputs[0], nm.inputs['Color']); L(nm.outputs[0], b.inputs['Normal'])
    if sss:
        b.inputs['Subsurface Weight'].default_value = sss
        b.inputs['Subsurface Radius'].default_value = (1, .35, .2); b.inputs['Subsurface Scale'].default_value = .0015
    return m


T = np.floor(z['UV'].mean(1)[:, 0]).astype(int)
keep = (T != 4) & (T != 8)                                    # the eyes come from the Skin scene
uv = z['UV'][keep].copy(); uv[:, :, 0] -= T[keep, None]
Q, Tk = z['Q'][keep], T[keep]
old = bpy.data.objects.get('Harpy body')
if old: me = old.data; bpy.data.objects.remove(old); bpy.data.meshes.remove(me)
me = bpy.data.meshes.new('Harpy body'); me.from_pydata(z['V'].tolist(), [], Q.tolist())
me.polygons.foreach_set('use_smooth', [True] * len(Q))
me.uv_layers.new(name='uv').data.foreach_set('uv', uv.reshape(-1))
ob = bpy.data.objects.new('Harpy body', me); sc.collection.objects.link(ob)
tiles = list(np.unique(Tk))
mats = {0: bpy.data.materials['skin_female_0'], 1: material('harpy_skin_1', 'female_1_harpy', sss=1), 7: bpy.data.materials['skin_female_7'],
        2: material('harpy_skin_2', 'female_2_harpy', sss=1), 3: material('harpy_skin_3', 'female_3_harpy', sss=1),
        10: material('harpy_legs_10', 'harpy_10', spec=.5), 11: material('harpy_feather_11', 'harpy_11', alpha=True),
        12: material('harpy_talon_12', 'harpy_12', spec=.6),
        13: material('harpy_wing_13', 'harpy_13', sss=.5)}
for t in tiles: me.materials.append(mats[t])
me.polygons.foreach_set('material_index', np.searchsorted(tiles, Tk))
me.update()
for n in ('Skin eye left female', 'Skin eye right female', 'Skin eye cover left female', 'Skin eye lid edge left female',
          'Skin eye cover right female', 'Skin eye lid edge right female', 'Skin key', 'Skin rim'):
    o = bpy.data.objects[n]
    if o.name not in sc.collection.objects: sc.collection.objects.link(o)
assert bpy.data.objects['Skin body female'].matrix_world.is_identity     # the eyes' parent sits at the origin, so they need nothing more
cl = bpy.data.objects.get('Harpy clothes')                      # its own object on the female's cloth mesh: the Skin scene's one may be hidden
if not cl:
    cl = bpy.data.objects.new('Harpy clothes', bpy.data.objects['Skin clothes female'].data); sc.collection.objects.link(cl)
cl.hide_render = False; cl.hide_set(False)
BRIEFS_Z = globals().get('BRIEFS_Z', 1.09)                     # 1.09: above the shorts' waistband, so the bottoms go and the feather coat shows
BRIEFS = globals().get('BRIEFS', False)                          # cut the shorts off below BRIEFS_Z (own mesh copy) so the feathers show
src = bpy.data.objects['Skin clothes female'].data
if BRIEFS:
    if cl.data is src or cl.data.name != 'Harpy briefs':
        br = src.copy(); br.name = 'Harpy briefs'
        import bmesh as _bm
        b = _bm.new(); b.from_mesh(br)
        # drop the shorts below BRIEFS_Z; open back: drop the top's back panel so the wing roots show
        cut = [f for f in b.faces if max(v.co.z for v in f.verts) < BRIEFS_Z or
               (f.calc_center_median().z > 1.0 and f.normal.y > .2)]
        _bm.ops.delete(b, geom=cut, context='FACES')
        b.to_mesh(br); b.free(); cl.data = br
elif cl.data is not src:
    cl.data = src
if 'out' not in cl.modifiers:                                    # skin at the crotch pokes through by a hair: push this copy out 3 mm
    m = cl.modifiers.new('out', 'DISPLACE'); m.strength = .003; m.mid_level = 0
# skin that pokes out through the cloth is tucked 4 mm under it, in this display mesh only
from mathutils.bvhtree import BVHTree
dg = bpy.context.evaluated_depsgraph_get(); dg.update()
ce = cl.evaluated_get(dg); cm = ce.to_mesh()
tree = BVHTree.FromPolygons([v.co.copy() for v in cm.vertices], [list(f.vertices) for f in cm.polygons])
ce.to_mesh_clear()
under = np.zeros(len(z['V']), bool); under[Q[np.isin(Tk, (1, 3))].ravel()] = True
tucked = 0
for i in np.nonzero(under)[0]:
    v = me.vertices[i]; loc, nrm, _, dist = tree.find_nearest(v.co, .04)
    if loc is not None and (v.co - loc).dot(nrm) > -.002:
        v.co = loc - nrm * .004; tucked += 1
me.update()
print('[live_harpy] tucked', tucked, 'skin vertices under the cloth')
# thigh feather cards rooted under the shorts poke through in patches: in this display mesh only, drop every card
# (a connected piece on the feather tile, below the waist) that has any vertex inside the cloth
fq = np.nonzero(Tk == 11)[0]
lab = np.arange(len(z['V']))                                     # union-find over the card quads (no scipy in Blender)
def root(a):
    while lab[a] != a:
        lab[a] = lab[lab[a]]; a = lab[a]
    return a
for f in fq:
    r0 = root(Q[f, 0])
    for k in (1, 2, 3):
        lab[root(Q[f, k])] = r0
for i in np.unique(Q[fq].ravel()): lab[i] = root(i)
hem = min(v.co.z for v in cl.data.vertices)
inside = set()
verts = np.unique(Q[fq].ravel())
first = {}
for i in verts: first.setdefault(lab[i], i)                    # a card's vertices are numbered from its root row
for c, i in first.items():
    co = me.vertices[int(i) + 1].co                              # the root of the shaft
    if co.z > 1.0: continue
    loc, nrm, _, dist = tree.find_nearest(co, .05)
    if loc is not None and co.z > hem + .01:                    # the shorts wrap the whole leg above the hem
        inside.add(c)
drop = [int(f) for f in fq if lab[Q[f, 0]] in inside]
import bmesh
bm = bmesh.new(); bm.from_mesh(me); bm.faces.ensure_lookup_table()
bmesh.ops.delete(bm, geom=[bm.faces[f] for f in drop], context='FACES_ONLY')
bm.to_mesh(me); bm.free(); me.update()
print('[live_harpy] hid', len(inside), 'thigh cards under the cloth')
cam = bpy.data.objects.get('Harpy camera')
if not cam:
    cam = bpy.data.objects.new('Harpy camera', bpy.data.cameras.new('Harpy camera')); sc.collection.objects.link(cam)
cam.data.lens = 85
view = globals().get('VIEW', 'front')
d = globals().get('DIST', 6.2)
pos = {'front': ((0, -d, .95), (90, 0, 0)), 'side': ((d, 0, .95), (90, 0, 90)), 'back': ((0, d, .95), (90, 0, 180)),
       'three': ((d * .6, -d * .8, 1.0), (88, 0, 36.87))}[view]
cam.location = pos[0]; cam.rotation_euler = [radians(a) for a in pos[1]]
sc.camera = cam
try: sc.render.engine = 'BLENDER_EEVEE'
except TypeError: sc.render.engine = 'BLENDER_EEVEE_NEXT'
sc.view_settings.view_transform = skin_sc.view_settings.view_transform
sc.render.resolution_x, sc.render.resolution_y, sc.render.resolution_percentage = 900, 1350, 100
sc.render.film_transparent = False
