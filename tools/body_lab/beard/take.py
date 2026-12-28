"""Takes a beard off a generated head model and lays it out in the face picture every head shares.
  blender --background --factory-startup --python take.py -- MODEL.glb HEAD.glb OUT_DIR
Lines the model up with the finished head by the bare face, then looks from every dot of the picture window straight in at the model.
Writes raw_colour.exr and raw_place.exr (where the look landed, in the head's own space, metres) and on_skin.exr (where it left)."""
import bpy, sys, os, time, json, struct
import numpy as np
SRC, HEAD, OUT = sys.argv[sys.argv.index('--') + 1:][:3]
WINDOW = (.14, .28, .72, .68); SIZE = (3072, 2880); t0 = time.time(); os.makedirs(OUT, exist_ok=True)
say = lambda *a: print('TAKE', round(time.time() - t0, 1), *a, flush=True)


def part(path):
    b = open(path, 'rb').read(); n = struct.unpack('<I', b[12:16])[0]; j = json.loads(b[20:20 + n]); d = b[28 + n:]
    def get(i):
        a = j['accessors'][i]; v = j['bufferViews'][a['bufferView']]; c = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3}[a['type']]
        return np.frombuffer(d, {5126: '<f4', 5125: '<u4', 5123: '<u2'}[a['componentType']], a['count'] * c, v.get('byteOffset', 0) + a.get('byteOffset', 0)).reshape(-1, c)
    p = next(p for p in j['meshes'][0]['primitives'] if j['materials'][p['material']]['name'] == 'skin_0'); A = p['attributes']
    return get(A['POSITION']).astype(float), get(A['NORMAL']).astype(float), get(A['TEXCOORD_0']).astype(float), get(p['indices']).reshape(-1, 3).astype(int)


# everything in the head's axes: x to his left, y up, z to the front, metres
V, N, UV, T = part(HEAD)
bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=SRC)
o = [x for x in bpy.data.objects if x.type == 'MESH'][0]; m = o.data; X = np.empty(len(m.vertices) * 3, 'f4'); m.vertices.foreach_get('co', X)
MW = np.array(o.matrix_world); X = X.reshape(-1, 3) @ MW[:3, :3].T + MW[:3, 3]; S = np.stack([X[:, 1], X[:, 2], X[:, 0]], 1)          # it faces +x with z up
say('model', len(S), S.min(0).round(3), S.max(0).round(3))

# line up by the parts of the face without beard or hair: nose, cheeks, brow
x, y = np.abs(UV[:, 0] - .5), UV[:, 1]; bare = (x < .20) & (y > .30) & (y < .53) & (N[:, 2] > .2)
eye = (np.abs(x - .115) < .075) & (np.abs(y - .375) < .035); bare &= ~eye
F, FN = V[bare], N[bare]; nose = F[F[:, 2].argmax()]; mid = S[(np.abs(S[:, 0]) < .04) & (np.abs(S[:, 1]) < .2)]; sn = mid[mid[:, 2].argmax()]
from mathutils.kdtree import KDTree
near = S[(S[:, 2] > 0) & (np.abs(S[:, 0] - sn[0]) < .32) & (np.abs(S[:, 1] - sn[1]) < .35)]; near = near[np.random.default_rng(0).permutation(len(near))[:250000]]
kd = KDTree(len(near)); [kd.insert(p, i) for i, p in enumerate(near)]; kd.balance(); pick = np.random.default_rng(1).permutation(len(F))[:2500]; F = F[pick]
best = None
for s0 in (.27, .32, .37):
    s, R, t = s0, np.eye(3), nose - s0 * sn
    for it in range(45):
        q = (F - t) @ R / s; hit = [kd.find(p)[1:] for p in q]; j = np.array([h[0] for h in hit]); d = np.array([h[1] for h in hit]); ok = d <= np.quantile(d, .85)
        A, B = near[j[ok]], F[ok]; a, b = A.mean(0), B.mean(0); u, g, vt = np.linalg.svd((B - b).T @ (A - a)); D = np.diag([1, 1, np.linalg.det(u @ vt)]); R = u @ D @ vt; s = (g * np.diag(D)).sum() / ((A - a) ** 2).sum(); t = b - s * R @ a
    e = np.median(d) * s * 1000
    if best is None or e < best[0]: best = (e, s, R, t)
e, s, R, t = best; say('lined up, middle distance mm %.2f' % e, 'size %.4f' % s, 'turn', np.degrees(np.arccos(np.clip((np.trace(R) - 1) / 2, -1, 1))).round(2))
S = s * S @ R.T + t; m.vertices.foreach_set('co', S.astype('f4').ravel()); o.matrix_world = __import__('mathutils').Matrix(); m.update()
np.savez(OUT + '/fit.npz', s=s, R=R, t=t)

# the head's patch, with the window as its picture; loose vertices are smoothed so neighbours look the same way
c = UV[T].mean(1); T = T[(c[:, 0] > .13) & (c[:, 0] < .87) & (c[:, 1] > .27) & (c[:, 1] < .97)]
use = np.unique(T); new = np.full(len(V), -1); new[use] = np.arange(len(use)); me = bpy.data.meshes.new('patch'); me.from_pydata(V[use].tolist(), [], new[T].tolist())
lay = me.uv_layers.new(name='w'); w = np.stack([(UV[T.ravel(), 0] - WINDOW[0]) / WINDOW[2], 1 - (UV[T.ravel(), 1] - WINDOW[1]) / WINDOW[3]], 1); lay.data.foreach_set('uv', w.astype('f4').ravel())
me.polygons.foreach_set('use_smooth', np.ones(len(T), bool)); me.normals_split_custom_set_from_vertices(N[use].tolist()); p = bpy.data.objects.new('patch', me); sc = bpy.context.scene; sc.collection.objects.link(p)

nt = o.active_material.node_tree; texs = [n for n in nt.nodes if n.type == 'TEX_IMAGE']
bsdf = next(n for n in nt.nodes if n.type == 'BSDF_PRINCIPLED'); base = bsdf.inputs['Base Color'].links[0].from_node
while base.type != 'TEX_IMAGE': base = next(l.from_node for i in base.inputs for l in i.links)
base.image.colorspace_settings.name = 'Non-Color'                       # keep the picture's numbers as they are
em = nt.nodes.new('ShaderNodeEmission'); geo = nt.nodes.new('ShaderNodeNewGeometry'); out = next(n for n in nt.nodes if n.type == 'OUTPUT_MATERIAL'); nt.links.new(em.outputs[0], out.inputs['Surface'])
pm = bpy.data.materials.new('p'); pm.use_nodes = True; pn = pm.node_tree; me.materials.append(pm); target = pn.nodes.new('ShaderNodeTexImage'); pn.nodes.active = target
pe = pn.nodes.new('ShaderNodeEmission'); pg = pn.nodes.new('ShaderNodeNewGeometry'); pn.links.new(pe.outputs[0], next(n for n in pn.nodes if n.type == 'OUTPUT_MATERIAL').inputs['Surface'])
sc.render.engine = 'CYCLES'; sc.cycles.samples = 1; sc.cycles.use_denoising = False; sc.cycles.device = 'CPU'; sc.render.threads_mode = 'FIXED'; sc.render.threads = 8


def bake(name, onto):
    im = bpy.data.images.new(name, *SIZE, alpha=True, float_buffer=True, is_data=True); im.generated_color = (0, 0, 0, 0); target.image = im; bpy.ops.object.select_all(action='DESELECT')
    if onto: o.select_set(True)
    p.select_set(True); bpy.context.view_layer.objects.active = p
    bpy.ops.object.bake(type='EMIT', use_selected_to_active=onto, cage_extrusion=.022 if onto else 0, max_ray_distance=.034 if onto else 0, margin=0, use_clear=False)
    a = np.empty(SIZE[0] * SIZE[1] * 4, 'f4'); im.pixels.foreach_get(a); np.save(f'{OUT}/{name}.npy', a.reshape(SIZE[1], SIZE[0], 4)[::-1].astype('f4')); say(name, 'filled %.3f' % (a[3::4] > .5).mean()); bpy.data.images.remove(im)


nt.links.new(base.outputs['Color'], em.inputs['Color']); bake('raw_colour', True)
nt.links.new(geo.outputs['Position'], em.inputs['Color']); bake('raw_place', True)
pn.links.new(pg.outputs['Position'], pe.inputs['Color']); bake('on_skin', False)
pn.links.new(pg.outputs['Normal'], pe.inputs['Color']); bake('skin_way', False)
