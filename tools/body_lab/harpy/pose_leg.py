"""pose_leg.py -- bend test for the harpy: the original woman's bones and automatic weights, plus bird foot and toe bones.
   -- --woman female.npz --harpy harpy.npz --out DIR [--blend X.blend] [--poses rest,crouch,..] [--shots ..]
   The original woman is only read. Plain weights, no corrective shapes."""
import sys, os
import numpy as np
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', 'sculpt'))
import bpy
from math import radians as rd
from mathutils import Matrix, Vector
import render as R
bo, arg = R.bo, R.arg
cam = bo.setup_scene()
K = 1.68 / 1.80                          # landmarks were read off the man, 1.80 m tall
w0, hz = np.load(arg('--woman')), np.load(arg('--harpy'))
V = w0['V']
ob = R.mesh_object('Woman', V, w0['Q'])
mid = lambda m: Vector((V[m].min(0) + V[m].max(0)) / 2)
X, Z = V[:, 0], V[:, 2]
arm_at = lambda x: mid((abs(X - x * K) < .006) & (Z > 1.0))
sh = Vector((.185 * K, arm_at(.2).y, 1.43 * K))
wr, el, hand = arm_at(.50), arm_at(.345), mid(X > .56 * K)
hip = Vector((.095 * K, .01, .93 * K))
kn = mid((abs(Z - .467) < .006) & (X > 0))
an = mid((abs(Z - .09 * K) < .006) & (X > 0))
P = lambda *p: tuple(c * K for c in p)
B = {'Hips': (P(0, .02, .95), P(0, .02, 1.08), None), 'Spine': (P(0, .02, 1.08), P(0, .02, 1.25), 'Hips'),
     'Chest': (P(0, .02, 1.25), P(0, .03, 1.47), 'Spine'), 'Neck': (P(0, .03, 1.47), P(0, 0, 1.58), 'Chest'),
     'Head': (P(0, 0, 1.58), P(0, 0, 1.78), 'Neck')}
for s, n in ((1, 'Left'), (-1, 'Right')):
    f = lambda v: (v[0] * s, v[1], v[2])
    B.update({n + 'Shoulder': (f(P(.02, -.02, 1.46)), f(sh), 'Chest'), n + 'UpperArm': (f(sh), f(el), n + 'Shoulder'),
              n + 'LowerArm': (f(el), f(wr), n + 'UpperArm'), n + 'Hand': (f(wr), f(hand), n + 'LowerArm'),
              n + 'UpperLeg': (f(hip), f(kn), 'Hips'), n + 'LowerLeg': (f(kn), f(an), n + 'UpperLeg')})
arm = bpy.data.objects.new('Rig', bpy.data.armatures.new('Rig'))
bpy.context.scene.collection.objects.link(arm)
bpy.context.view_layer.objects.active = arm
bpy.ops.object.mode_set(mode='EDIT')
for k, (h, t, p) in B.items():
    e = arm.data.edit_bones.new(k)
    e.head, e.tail = h, t
    e.parent = arm.data.edit_bones[p] if p else None
bpy.ops.object.mode_set(mode='OBJECT')
# the automatic weights need one closed, simple surface: solve them on a sealed copy, then copy them across
px = ob.copy()
px.data = ob.data.copy()
px.modifiers.clear()
bpy.context.scene.collection.objects.link(px)
m = px.modifiers.new('seal', 'REMESH')
m.mode, m.voxel_size = 'VOXEL', .007
bpy.context.view_layer.update()
me = bpy.data.meshes.new_from_object(px.evaluated_get(bpy.context.evaluated_depsgraph_get()))
px.modifiers.clear()
px.data = me
for o in (px, arm):                      # solved at 10x size: the solver is unreliable on small models
    o.scale = (10, 10, 10)
bpy.ops.object.select_all(action='DESELECT')
px.select_set(True)
arm.select_set(True)
bpy.context.view_layer.objects.active = arm
bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
bpy.ops.object.parent_set(type='ARMATURE_AUTO')
pw = np.zeros((len(px.data.vertices), len(B)))
names = [g.name for g in px.vertex_groups]
for v in px.data.vertices:
    for g in v.groups:
        pw[v.index, list(B).index(names[g.group])] = g.weight
print('[pose] sealed copy', len(pw), 'unweighted', int((pw.sum(1) < .01).sum()))
from mathutils.kdtree import KDTree
kd = KDTree(len(pw))
for v in px.data.vertices:
    kd.insert(v.co / 10, v.index)
kd.balance()
W = np.zeros((len(V), len(B)))
for i, p in enumerate(V):
    for _, j, d in kd.find_n(p, 6):
        W[i] += pw[j] / (d + 1e-4)
head = (Z > 1.56 * K) & (abs(X) < .115)       # mouth lining and eyeballs go with the head
W[head & (Z > 1.60 * K)] = np.eye(len(B))[list(B).index('Head')]
W[np.argsort(np.argsort(-W, 1), 1) > 3] = 0
W /= np.maximum(W.sum(1, keepdims=True), 1e-9)
bpy.data.objects.remove(px)
arm.scale = (.1, .1, .1)
bpy.ops.object.select_all(action='DESELECT')
arm.select_set(True)
bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)

# ---- the harpy: her kept skin takes those weights unchanged, the new leg brings its own
keep, n_leg, NL = hz['human'], int(hz['n_leg']), [str(n) for n in hz['names']]
bpy.data.objects.remove(ob)
V, Q = hz['V'], hz['Q']
ob = R.mesh_object('Harpy', V, Q)
ANK = hz['ankle']
low = {'Shin': 'LowerLeg', 'Foot': 'Foot'}
extra = {}
for s, n in ((1, 'Left'), (-1, 'Right')):
    f = lambda v: (float(v[0]) * s, float(v[1]), float(v[2]))
    mid_root = hz['chain_Mid'][0]
    extra[n + 'Foot'] = (f(ANK), f(mid_root), n + 'LowerLeg')
    for t in ('In', 'Mid', 'Out', 'Back'):
        c = hz['chain_' + t]
        d = c[-1] - c[-2]
        pts = [*c, c[-1] + d / np.linalg.norm(d) * float(hz['claw_' + t])]
        for i in range(len(pts) - 1):
            extra[f'{n}{t}{i + 1}'] = (f(pts[i]), f(pts[i + 1]), n + 'Foot' if i == 0 else f'{n}{t}{i}')
bpy.context.view_layer.objects.active = arm
bpy.ops.object.mode_set(mode='EDIT')
eb = arm.data.edit_bones
for n in ('Left', 'Right'):
    eb[n + 'LowerLeg'].tail = extra[n + 'Foot'][0]
for k, (h, t, p) in extra.items():
    e = eb.new(k)
    e.head, e.tail, e.parent = h, t, eb[p]
bpy.ops.object.mode_set(mode='OBJECT')
human = W[keep]
B.update(extra)
names = list(B)
W = np.zeros((len(V), len(B)))
W[:len(keep), :human.shape[1]] = human
kt = KDTree(len(keep))
for i in range(len(keep)):
    kt.insert(V[i], i)
kt.balance()
top = V[len(keep):, 2].max()
for k, n in enumerate(('Left', 'Right')):
    o = len(keep) + k * n_leg
    for j, nm in enumerate(NL):
        W[o:o + n_leg, names.index(n + low.get(nm, nm))] = hz['W'][:, j]
    for i in range(o, o + n_leg):        # ease her own weights out over the first 12 cm below the join
        t = np.clip((V[i, 2] - (top - .12)) / .12, 0, 1)
        if t > 0:
            t = t * t * (3 - 2 * t)
            W[i] = W[i] * (1 - t) + W[kt.find(V[i])[1]] * t
W[np.argsort(np.argsort(-W, 1), 1) > 3] = 0
W /= np.maximum(W.sum(1, keepdims=True), 1e-9)
for k, nm in enumerate(B):
    g = ob.vertex_groups.new(name=nm)
    for i in np.nonzero(W[:, k])[0]:
        g.add([int(i)], float(W[i, k]), 'REPLACE')
md = ob.modifiers.new('rig', 'ARMATURE')
md.object = arm
while ob.modifiers.find('rig') > 0:
    with bpy.context.temp_override(object=ob):
        bpy.ops.object.modifier_move_up(modifier='rig')
w = np.array([sum(g.weight for g in v.groups) for v in ob.data.vertices])
print('[pose] unweighted vertices', int((w < .01).sum()))
arm.hide_render = True



def turn(name, axis, deg):               # turn about a world axis through the bone's own head
    bpy.context.view_layer.update()
    b = arm.pose.bones[name]
    h = b.matrix.to_translation()
    b.matrix = Matrix.Translation(h) @ Matrix.Rotation(rd(deg), 4, axis) @ Matrix.Translation(-h) @ b.matrix


def own(name, axis, deg):                # the same, about an axis that travels with the bone
    bpy.context.view_layer.update()
    b = arm.pose.bones[name]
    turn(name, (b.matrix.to_3x3() @ b.bone.matrix_local.to_3x3().inverted()) @ Vector(axis), deg)


def toes(n, curl, claw=0, spread=0, back=None):     # curl: degrees at each joint, + = down and in
    for t, c, k in (('In', 2, 1), ('Mid', 3, 0), ('Out', 3, -1), ('Back', 2, 0)):
        d = Vector(hz['chain_' + t][-1] - hz['chain_' + t][0])
        d.z = 0
        if n == 'Right':
            d.x = -d.x
        ax = d.normalized().cross(Vector((0, 0, -1)))
        for i in range(1, c + 2):
            if i == 1 and spread and k:
                own(f'{n}{t}1', (0, 0, 1), spread * k * (-1 if n == 'Left' else 1))
            own(f'{n}{t}{i}', ax, claw if i == c + 1 else back if t == 'Back' and back is not None else curl)


def leg(n, thigh, shin, foot):           # each number is how far that part ends up turned from the sculpted shape, + = back
    turn(n + 'UpperLeg', 'X', thigh - lean[0])
    turn(n + 'LowerLeg', 'X', shin - thigh)
    turn(n + 'Foot', 'X', foot - shin)


lean = [0]


def body(deg):                           # lean from the hips, face still looking ahead
    lean[0] = deg
    turn('Hips', 'X', deg)
    turn('Spine', 'X', -deg * .25)
    turn('Neck', 'X', -deg * .5)


def stand():                             # her normal stance: knees a little bent, heels off the ground
    body(6)
    for n in ('Left', 'Right'):
        leg(n, -27, 30, 0)
    drop()


def crouch():
    body(34)
    for n in ('Left', 'Right'):
        leg(n, -56, 52, 0)
    drop()


def step():                              # left leg forward, right leg pushing off on its toes
    body(8)
    leg('Left', -38, 10, 0)
    leg('Right', 4, 44, 26)
    for t in ('In1', 'Mid1', 'Out1'):
        turn('Right' + t, 'X', -26)
    drop()


def grab():                              # one leg raised, talons closed
    body(6)
    leg('Right', -27, 30, 0)
    leg('Left', -84, -2, 22)
    toes('Left', 42, 24, 0, 48)
    drop()


def strike():                            # leg thrown out, toes spread and lifted
    body(-6)
    leg('Right', -18, 26, 0)
    leg('Left', -76, -40, -44)
    toes('Left', -16, 10, 12)
    drop()


def drop():                              # put the lowest point back on the floor
    bpy.context.view_layer.update()
    e = ob.evaluated_get(bpy.context.evaluated_depsgraph_get())
    lo = min((ob.matrix_world @ v.co).z for v in e.data.vertices)
    b = arm.pose.bones['Hips']
    b.matrix = Matrix.Translation((0, 0, -lo)) @ b.matrix


def foot_at():
    bpy.context.view_layer.update()
    return arm.pose.bones['LeftMid1'].head.copy()


POSES = {'sculpt': lambda: None, 'stand': stand, 'crouch': crouch, 'step': step, 'grab': grab, 'strike': strike}
for k, nm in enumerate(arg('--poses', 'sculpt,stand,crouch,step,grab,strike').split(',')):
    for b in arm.pose.bones:
        b.rotation_mode = 'QUATERNION'
        b.matrix_basis = Matrix()
    lean[0] = 0
    POSES[nm]()
    bpy.context.view_layer.update()
    for b in arm.pose.bones:
        for ch in ('location', 'rotation_quaternion'):
            b.keyframe_insert(ch, frame=1 + 20 * k)
    bpy.context.scene.timeline_markers.new(nm, frame=1 + 20 * k)
    bpy.context.scene.frame_set(1 + 20 * k)
    c = foot_at()
    kn = arm.pose.bones['LeftLowerLeg'].head.copy()
    m = (c + kn) / 2
    bo.shots = lambda: {'h_body': ((0, -.05, .84), (.8, -.65, .12), 1.95, (850, 1100), True),
                        'side': ((0, -.1, .45), (1, -.02, .04), 1.0, (850, 1100), True),
                        'leg': (tuple(m), (.85, -.55, .15), .86, (850, 1100), True),
                        'back': (tuple(m), (.75, .7, .1), .86, (850, 1100), True),
                        'h_foot': (tuple(c), (.85, -.6, .25), .40, (850, 1100), True)}
    bo.render(ob, os.path.join(arg('--out'), nm), arg('--shots', 'h_body,side,leg,back,h_foot'), cam, ['plain'], 60)
if arg('--blend', ''):
    bpy.context.scene.frame_set(1)
    arm.hide_render = False
    arm.show_in_front = True
    bpy.context.scene.frame_start, bpy.context.scene.frame_end = 1, 20 * k + 1
    bpy.ops.wm.save_as_mainfile(filepath=arg('--blend'))
