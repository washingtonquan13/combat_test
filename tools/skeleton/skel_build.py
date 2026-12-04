# Build the skeleton skin on the CC male rig: move the mesh into CC rest
# proportions bone by bone (LBS with per-bone maps, so joints stay whole),
# then skin it rigidly to CC bones, one bone per island where it can.
import bpy, sys, bmesh, math
from mathutils import Matrix, Vector
a = sys.argv[sys.argv.index('--') + 1:]
CC_FBX, SK_FBX, TEX, OUT = a
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.fbx(filepath=CC_FBX)
cc = next(o for o in bpy.data.objects if o.type == 'ARMATURE')
print('cc anim', cc.animation_data and cc.animation_data.action, cc.parent)
cc.animation_data_clear()
for pbn in cc.pose.bones:
    pbn.matrix_basis.identity()
for o in list(bpy.data.objects):
    if o is not cc:
        bpy.data.objects.remove(o)
# CC imports Y-down; turn it Z-up, -Y forward, like the skeleton.
cc.matrix_world = Matrix.Rotation(-math.pi / 2, 4, 'X') @ cc.matrix_world
bpy.context.view_layer.update()
bpy.ops.object.select_all(action='DESELECT'); cc.select_set(True); bpy.context.view_layer.objects.active = cc
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
have = set(bpy.data.objects)
bpy.ops.import_scene.fbx(filepath=SK_FBX)
bip = bpy.data.objects['Bip01']; sk = bpy.data.objects['SM_Skeleton_Base']
for o in list(bpy.data.objects):
    if o not in have and o not in (bip, sk):
        bpy.data.objects.remove(o)
bip.data.pose_position = 'REST'
bpy.context.view_layer.update()


def H(arm, n):
    return arm.matrix_world @ arm.data.bones[n].head_local


def C(n): return H(cc, 'CC_Base_' + n)
def B(n): return H(bip, 'Bip01_' + n)


UP = Vector((0, 0, 1)); FWD = Vector((0, -1, 0))
k = (C('Head').z - C('L_Foot').z) / (B('Head1').z - B('L_Foot').z)
print('global k', round(k, 4), 'cc up check head z', round(C('Head').z, 3), 'toe y', round(C('L_ToeBase').y, 3))


def frame(u, use_up):
    r = UP if use_up else FWD
    r = (r - u * r.dot(u)).normalized(); t = u.cross(r)
    return Matrix((u, r, t)).transposed()


def seg(b0, b1, c0, c1, axial=True):
    ub = (b1 - b0); uc = (c1 - c0)
    sa = uc.length / ub.length if axial else k
    ub.normalize(); uc.normalize()
    use_up = abs(ub.dot(FWD)) > 0.7
    return frame(uc, use_up) @ Matrix.Diagonal((sa, k, k)) @ frame(ub, use_up).transposed()


def aff(R, b0, c0):
    M = R.to_4x4(); M.translation = c0 - R @ b0
    return M


def rot_only(R):
    return R.to_quaternion().to_matrix() * k


M = {}; CCB = {}
M['Pelvis'] = aff(Matrix.Diagonal((k, k, k)), B('Pelvis'), C('Pelvis')); CCB['Pelvis'] = 'Pelvis'
Rs = seg(B('Spine'), B('Neck1'), C('Waist'), C('NeckTwist01'))
for n, c in (('Spine', 'Waist'), ('Spine1', 'Spine01'), ('Spine2', 'Spine02'), ('Spine4', 'Spine02')):
    M[n] = aff(Rs, B('Spine'), C('Waist')); CCB[n] = c
Rn = seg(B('Neck1'), B('Head1'), C('NeckTwist01'), C('Head'))
M['Neck1'] = aff(Rn, B('Neck1'), C('NeckTwist01')); CCB['Neck1'] = 'NeckTwist01'
M['Head1'] = aff(Matrix.Diagonal((k, k, k)), B('Head1'), C('Head')); CCB['Head1'] = 'Head'
# The skeleton's ankle sits higher above its sole than CC's: lift the ankle
# target by the difference so the foot stands on the ground, not in it.
LIFT = B('L_Foot').z * k - C('L_Foot').z
print('ankle lift', round(LIFT, 3))


def CL(n):
    return C(n) + UP * LIFT if n.endswith('_Foot') else C(n)


for s in 'LR':
    for bn, cn, bn1, cn1 in (('Thigh', 'Thigh', 'Calf', 'Calf'), ('Calf', 'Calf', 'Foot', 'Foot'), ('Foot', 'Foot', 'Toe0', 'ToeBase')):
        R = seg(B(f'{s}_{bn}'), B(f'{s}_{bn1}'), CL(f'{s}_{cn}'), CL(f'{s}_{cn1}'))
        M[f'{s}_{bn}'] = aff(R, B(f'{s}_{bn}'), CL(f'{s}_{cn}')); CCB[f'{s}_{bn}'] = f'{s}_{cn}'
    M[f'{s}_Toe0'] = aff(rot_only(R), B(f'{s}_Toe0'), C(f'{s}_ToeBase')); CCB[f'{s}_Toe0'] = f'{s}_ToeBase'
    others = sorted(range(1, 5), key=lambda i: (B(f'{s}_Finger{i}') - B(f'{s}_Finger0')).length)
    names = {0: 'Thumb'}
    names.update({i: nm for i, nm in zip(others, ('Index', 'Mid', 'Ring', 'Pinky'))})
    print(s, 'fingers', names)
    mid = [i for i in names if names[i] == 'Mid'][0]
    for bn, cn, bn1, cn1 in (('Clavicle', 'Clavicle', 'UpperArm', 'Upperarm'), ('UpperArm', 'Upperarm', 'Forearm', 'Forearm'),
                             ('Forearm', 'Forearm', 'Hand', 'Hand'), ('Hand', 'Hand', f'Finger{mid}', 'Mid1')):
        R = seg(B(f'{s}_{bn}'), B(f'{s}_{bn1}'), C(f'{s}_{cn}'), C(f'{s}_{cn1}'))
        M[f'{s}_{bn}'] = aff(R, B(f'{s}_{bn}'), C(f'{s}_{cn}')); CCB[f'{s}_{bn}'] = f'{s}_{cn}'
    for i, nm in names.items():
        ch = [f'{s}_Finger{i}' + suf for suf in ('', '1', '2') if f'Bip01_{s}_Finger{i}' + suf in bip.data.bones]
        R = seg(B(ch[0]), B(ch[-1]), C(f'{s}_{nm}1'), C(f'{s}_{nm}{len(ch)}'))
        for j, bn in enumerate(ch):
            M[bn] = aff(R, B(ch[0]), C(f'{s}_{nm}1')); CCB[bn] = f'{s}_{nm}{j + 1}'

me = sk.data; W = sk.matrix_world
gname = {g.index: g.name[6:] for g in sk.vertex_groups}
missing = set(); newco = []; dom = []; soft = []
for v in me.vertices:
    p = W @ v.co; acc = Vector((0, 0, 0)); tw = 0.0; best = (0, None); sw = {}
    for g in v.groups:
        n = gname[g.group]
        if g.weight <= 0 or n not in M:
            if g.weight > 0:
                missing.add(n)
            continue
        acc += g.weight * (M[n] @ p); tw += g.weight
        sw[CCB[n]] = sw.get(CCB[n], 0.0) + g.weight
        if g.weight > best[0]:
            best = (g.weight, n)
    assert tw > 0.5, ('unweighted vertex', v.index, tw)
    newco.append(acc / tw); dom.append(CCB[best[1]]); soft.append({b: w / tw for b, w in sw.items()})
print('unmapped groups', missing)

bm = bmesh.new(); bm.from_mesh(me); bm.verts.ensure_lookup_table()
seen = [False] * len(bm.verts); final = [{b: 1.0} for b in dom]; split = 0; nisl = 0
for v in bm.verts:
    if seen[v.index]:
        continue
    st = [v]; seen[v.index] = True; isl = []
    while st:
        x = st.pop(); isl.append(x.index)
        for e in x.link_edges:
            o = e.other_vert(x)
            if not seen[o.index]:
                seen[o.index] = True; st.append(o)
    nisl += 1
    cnt = {}
    for i in isl:
        cnt[dom[i]] = cnt.get(dom[i], 0) + 1
    top, n = max(cnt.items(), key=lambda t: t[1])
    # A long bone (radius, tibia) carries part of the source's weight on the
    # hand or foot below it, and turning that joint would smear it: go by
    # weight, rigid to its main bone when that holds 70% of the island.
    # Hand islands are metacarpal and finger in one piece, so they keep the
    # source's weights and the fingers still curl.
    wsum = {}
    for i in isl:
        for b, w in soft[i].items():
            wsum[b] = wsum.get(b, 0.0) + w
    wtop, wn = max(wsum.items(), key=lambda t: t[1])
    if not wtop.endswith('_Hand') and wn >= 0.7 * len(isl):
        top, n = wtop, len(isl)
    if n >= 0.8 * len(isl):
        for i in isl:
            final[i] = {top: 1.0}
    else:
        # an island across a joint bends with the source's own weights
        for i in isl:
            final[i] = soft[i]
        split += 1; print('split island', len(isl), sorted(cnt.items(), key=lambda t: -t[1])[:4])
print('islands', nisl, 'split', split)

# CC's male body binds its arms in another pose than the skeleton rests them
# in, and binds the twist bones, not the upper arm or forearm themselves; a
# skin on those two is placed through the waist at rest and drifts off the
# hand. The twist bones follow them rigidly, so skin to those instead.
TWIST = {f'{s}_{b}': f'{s}_{b}Twist01' for s in 'LR' for b in ('Upperarm', 'Forearm')}
final = [{TWIST.get(b, b): w for b, w in ws.items()} for ws in final]
me2 = me.copy(); me2.name = 'Skeleton'
for v, p in zip(me2.vertices, newco):
    v.co = p
ob = bpy.data.objects.new('Skeleton', me2); bpy.context.scene.collection.objects.link(ob)
ob.vertex_groups.clear()
for i, ws in enumerate(final):
    for b, w in ws.items():
        g = ob.vertex_groups.get('CC_Base_' + b) or ob.vertex_groups.new(name='CC_Base_' + b)
        g.add([i], w, 'REPLACE')
bad = [g.name for g in ob.vertex_groups if g.name not in cc.data.bones]
assert not bad, bad
ob.parent = cc; mod = ob.modifiers.new('Armature', 'ARMATURE'); mod.object = cc
bpy.data.objects.remove(sk); bpy.data.objects.remove(bip)
for o in list(bpy.data.objects):
    if o not in (cc, ob):
        bpy.data.objects.remove(o)
mat = ob.data.materials[0]; mat.name = 'Skeleton'
for n in mat.node_tree.nodes:
    if n.type == 'TEX_IMAGE':
        n.image = bpy.data.images.load(TEX); print('tex', n.image.name, n.image.size[:])
    if n.type == 'NORMAL_MAP':
        print('normal map node links', [l.from_node.type for l in n.inputs['Color'].links])
zs = [v.co.z for v in me2.vertices]
print('mesh z', round(min(zs), 3), round(max(zs), 3), 'cc toe z', round(C('L_ToeBase').z, 3), 'cc head', round(C('Head').z, 3))
bpy.ops.wm.save_as_mainfile(filepath=OUT.replace('.glb', '.blend'))
bpy.ops.export_scene.gltf(filepath=OUT, export_format='GLB', use_selection=False, export_apply=False, export_skins=True,
                          export_animations=False, export_morph=False, export_yup=True, export_image_format='JPEG', export_jpeg_quality=90)
print('DONE')
