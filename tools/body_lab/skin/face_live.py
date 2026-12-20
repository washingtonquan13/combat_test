"""face_live.py -- run inside the open Blender (MCP) after live.py's scene exists: plain grey heads, to judge the face's shape without any skin.
Set BODY, DELTA (metres per point, or None) and OUT_DIR before exec."""
import bpy, numpy as np
from mathutils import Vector, Matrix
ROOT = r'C:\Godot Projects\combat_test\reports\body_lab\skin'


def grey(body, delta, tag, folder, views=('face', 'face34', 'side'), size=800):
    z = np.load(f'{ROOT}/{body}_mesh.npz'); lids = np.load(f'{ROOT}/{body}_lids.npz')
    V = z['V'] + lids['fill']; V = V if delta is None else V + delta
    Q = z['Q']; T = np.floor(z['UV'].mean(1)[:, 0]).astype(int)
    sc = bpy.data.scenes.get('Face shape') or bpy.data.scenes.new('Face shape')
    bpy.context.window.scene = sc
    for o in list(sc.objects):
        if o.name.startswith('Face shape'): me = o.data; bpy.data.objects.remove(o); (bpy.data.meshes if isinstance(me, bpy.types.Mesh) else bpy.data.lights if isinstance(me, bpy.types.Light) else bpy.data.cameras).remove(me)
    def mat(name, c, r):
        m = bpy.data.materials.get(name) or bpy.data.materials.new(name); m.use_nodes = True
        b = next(n for n in m.node_tree.nodes if n.type == 'BSDF_PRINCIPLED'); b.inputs['Base Color'].default_value = (*c, 1); b.inputs['Roughness'].default_value = r
        return m
    tall = float(V[:, 2].max())
    for name, f, m in (('skin', (T != 4) & (T != 8), mat('Face grey', (.42, .40, .38), .55)), ('eyes', T == 4, mat('Face eye', (.75, .75, .75), .2))):
        f = f & (V[Q].mean(1)[:, 2] > tall * .80)
        ids, q = np.unique(Q[f], return_inverse=True)
        me = bpy.data.meshes.new('Face shape ' + name); me.from_pydata(V[ids].tolist(), [], q.reshape(-1, 4).tolist())
        me.polygons.foreach_set('use_smooth', [True] * len(me.polygons)); me.materials.append(m)
        o = bpy.data.objects.new('Face shape ' + name, me); sc.collection.objects.link(o)
        s = o.modifiers.new('round', 'SUBSURF'); s.levels = s.render_levels = 1
    cam = bpy.data.objects.new('Face shape camera', bpy.data.cameras.new('Face shape camera')); sc.collection.objects.link(cam); sc.camera = cam
    cam.data.lens = 85; cam.data.clip_start = .01
    L = []
    for n in ('key', 'rim'):
        l = bpy.data.objects.new('Face shape ' + n, bpy.data.lights.new('Face shape ' + n, 'AREA')); sc.collection.objects.link(l); l.rotation_mode = 'QUATERNION'; L.append(l)
    cam.rotation_mode = 'QUATERNION'
    w = bpy.data.worlds.get('Face shape') or bpy.data.worlds.new('Face shape'); sc.world = w; w.use_nodes = True
    bg = next(n for n in w.node_tree.nodes if n.type == 'BACKGROUND'); bg.inputs[0].default_value = (.5, .55, .65, 1); bg.inputs[1].default_value = .25
    sc.view_settings.view_transform = 'Standard'
    try: sc.render.engine = 'BLENDER_EEVEE'
    except TypeError: sc.render.engine = 'BLENDER_EEVEE_NEXT'
    mid = Vector((0, -.04, tall * .925))
    ey = V[Q[T == 4]].reshape(-1, 3); ey = Vector(ey[ey[:, 0] > 0].mean(0))
    AT = {'face': (mid, (0, -1, .03), .30), 'face34': (mid, (.7, -1, .05), .30), 'side': (mid, (1, -.02, .02), .30),
          'eye': (ey, (.1, -1, .03), .07), 'eye34': (ey, (.9, -1, .25), .07), 'mouth': (Vector((0, ey.y, ey.z - .066 * tall / 1.8)), (.4, -1, .05), .11), 'nose': (Vector((0, ey.y, ey.z - .04 * tall / 1.8)), (.6, -1, -.25), .10)}
    win = bpy.context.window; area = next(a for a in win.screen.areas if a.type == 'VIEW_3D'); sp = area.spaces[0]
    region = next(r for r in area.regions if r.type == 'WINDOW'); sp.overlay.show_overlays = False
    sp.shading.type = 'MATERIAL'; sp.shading.use_scene_lights = sp.shading.use_scene_world = True
    sp.region_3d.view_perspective = 'CAMERA'; sc.render.resolution_x = sc.render.resolution_y = size
    for v in views:
        c, d, s = AT[v]; d = Vector(d).normalized(); up = Vector((0, 0, 1)); x = up.cross(d).normalized(); y = d.cross(x)
        cam.rotation_quaternion = Matrix((x, y, d)).transposed().to_quaternion(); cam.location = c + d * s * 85 / 36
        for l, p, e, r in ((L[0], d * .5 - x * .9 + y * .9, 1.0, .22), (L[1], d * -.2 + x * 1.1 + y * .3, .45, .3)):
            k = .30 * 3.2; l.location = c + p.normalized() * k; l.rotation_quaternion = (l.location - c).to_track_quat('Z', 'Y')
            l.data.shape = 'DISK'; l.data.size = r * k; l.data.energy = 11 * e * k * k
        bpy.context.view_layer.update(); sc.render.filepath = f'{folder}/{tag}_{body}_{v}.png'
        with bpy.context.temp_override(window=win, area=area, region=region): bpy.ops.render.opengl(write_still=True, view_context=True)
