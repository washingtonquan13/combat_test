# One of the game's people as a light copy (people/*.dat): dressed mesh, sampled bone poses. For the reference and the map it can also hand out
# its triangles in the present pose, and a set of capsules that stay inside the body.
class_name Person extends Node3D
static var files := {}
const GROUPS := [["Hips", "Chest", ["Hips", "Spine"]], ["Chest", "Neck", ["Chest", "UpperChest", "LeftShoulder", "RightShoulder"]], ["Neck", "", ["Neck", "Head", "#head"]],
	["LeftUpperArm", "LeftLowerArm", ["LeftUpperArm", "LeftUpperArmHalf", "LeftUpperArmTwist1", "LeftUpperArmTwist2"]], ["RightUpperArm", "RightLowerArm", ["RightUpperArm", "RightUpperArmHalf", "RightUpperArmTwist1", "RightUpperArmTwist2"]],
	["LeftLowerArm", "LeftHand", ["LeftLowerArm", "LeftLowerArmTwist1", "LeftLowerArmTwist2", "LeftLowerArmHalf", "LeftLowerArmTip", "LeftHand"]], ["RightLowerArm", "RightHand", ["RightLowerArm", "RightLowerArmTwist1", "RightLowerArmTwist2", "RightLowerArmHalf", "RightLowerArmTip", "RightHand"]],
	["LeftUpperLeg", "LeftLowerLeg", ["LeftUpperLeg", "LeftUpperLegHalf"]], ["RightUpperLeg", "RightLowerLeg", ["RightUpperLeg", "RightUpperLegHalf"]],
	["LeftLowerLeg", "LeftFoot", ["LeftLowerLeg", "LeftLowerLegHalf", "LeftLowerLegTip"]], ["RightLowerLeg", "RightFoot", ["RightLowerLeg", "RightLowerLegHalf", "RightLowerLegTip"]],
	["LeftFoot", "LeftToes", ["LeftFoot", "LeftToes"]], ["RightFoot", "RightToes", ["RightFoot", "RightToes"]]]
var data: Dictionary; var skel := Skeleton3D.new(); var mats: Array[ShaderMaterial] = []; var matrices := PackedFloat32Array(); var bones := 72
var capsules: Array # {bone, x: placement in rest space (scaled), half, colour (linear)}
var placed_low := -1

static func read(id: String) -> Dictionary:
	if files.has(id): return files[id]
	var d: Dictionary = FileAccess.open_compressed("res://people/%s.dat" % id, FileAccess.READ, FileAccess.COMPRESSION_ZSTD).get_var(); files[id] = d
	d.v = PackedVector3Array(); d.b = PackedInt32Array(); d.w = PackedFloat32Array(); d.i = PackedInt32Array(); d.low_i = PackedInt32Array(); d.c = PackedVector3Array(); d.low_v = PackedVector3Array(); d.low_b = PackedInt32Array(); d.low_w = PackedFloat32Array(); d.vc = PackedVector3Array()
	var low := {}
	for p in d.parts:
		var img := Image.new(); img.load_webp_from_buffer(p.tex); p.img = img; img.generate_mipmaps(); p.texture = ImageTexture.create_from_image(img)
		if p.hair: continue
		var at: int = d.v.size(); d.v.append_array(p.v); d.b.append_array(p.b); d.w.append_array(p.w); var s: Vector2i = img.get_size(); var col := PackedVector3Array()
		for u in p.uv: var c: Color = img.get_pixel(posmod(int(u.x * s.x), s.x), posmod(int(u.y * s.y), s.y)).srgb_to_linear(); col.append(Vector3(c.r, c.g, c.b))
		d.vc.append_array(col)
		for k in p.i: d.i.append(k + at)
		for t in range(0, p.i.size(), 3): d.c.append((col[p.i[t]] + col[p.i[t + 1]] + col[p.i[t + 2]]) / 3.0)
		for k in p.low:
			if not low.has(k + at): low[k + at] = d.low_v.size(); d.low_v.append(p.v[k]); d.low_b.append_array(p.b.slice(k * 4, k * 4 + 4)); d.low_w.append_array(p.w.slice(k * 4, k * 4 + 4))
			d.low_i.append(low[k + at])
	fit(d); return d

static func fit(d: Dictionary) -> void: # one capsule-like body a limb, from the vertices that follow it
	var group := {}; for g in GROUPS.size(): for n in GROUPS[g][2]: group[72 if n == "#head" else d.bones.find(n)] = g
	var pts := []; var cols := []; for g in GROUPS: pts.append([]); cols.append(Vector3())
	for i in d.v.size():
		var g: int = group.get(d.b[i * 4], -1); if g < 0: continue
		pts[g].append(d.pre[d.b[i * 4]] * d.v[i] if d.b[i * 4] < 72 else d.v[i]); cols[g] += d.vc[i]
	d.capsules = []
	for g in GROUPS.size():
		var bone: int = d.bones.find(GROUPS[g][0]); var a: Vector3 = d.origins[bone]; var b: Vector3 = d.origins[d.bones.find(GROUPS[g][1])] if GROUPS[g][1] != "" else a + Vector3(0, 0.25, 0)
		var y := (b - a).normalized(); var x := Vector3.RIGHT if absf(y.x) < 0.8 else Vector3.BACK; var z := x.cross(y).normalized(); x = y.cross(z)
		var lo := Vector3.ONE * 1e9; var hi := -lo; var xs := []; var zs := []; var ys := []
		for p: Vector3 in pts[g]: var q := p - a; xs.append(q.dot(x)); ys.append(q.dot(y)); zs.append(q.dot(z))
		xs.sort(); ys.sort(); zs.sort(); var n := xs.size(); if n < 10: continue
		lo = Vector3(xs[n * 6 / 100], ys[n * 4 / 100], zs[n * 6 / 100]); hi = Vector3(xs[n * 94 / 100], ys[n * 96 / 100], zs[n * 94 / 100])
		d.capsules.append({"bone": bone if g != 2 else d.bones.find("Head"), "x": Transform3D(Basis(x, y, z), a + Basis(x, y, z) * ((lo + hi) * 0.5)), "half": (hi - lo) * 0.5, "colour": cols[g] / n})

static func capsule_mesh(h: Vector3) -> Array: # rounded: an oval with straight middle, 12 around
	var v := PackedVector3Array(); var idx := PackedInt32Array(); var r := minf(minf(h.x, h.z), h.y); var rows := [[-1.0, 0.0], [-0.92, 0.4], [-0.7, 0.72], [-0.38, 0.93], [0.0, 1.0]]
	var prof := []; for q in rows: prof.append([-(h.y - r) + q[0] * r, q[1]])
	for k in range(rows.size() - 1, -1, -1): prof.append([(h.y - r) - rows[k][0] * r, rows[k][1]])
	for q in prof: for k in 12: v.append(Vector3(cos(k * TAU / 12) * h.x * q[1], q[0], sin(k * TAU / 12) * h.z * q[1]))
	for j in prof.size() - 1: for k in 12: var a := j * 12 + k; var b := j * 12 + (k + 1) % 12; idx.append_array([a, b, a + 12, b, b + 12, a + 12])
	return [v, idx]

func _init(id: String) -> void:
	data = read(id); capsules = data.capsules; add_child(skel)
	var skin := Skin.new()
	for b in 73: skel.add_bone("b%d" % b); skin.add_bind(b, data.pre[b] if b < 72 else Transform3D())
	for p in data.parts: part(p.v, p.n, p.uv, p.b, p.w, p.i, p.texture, p.tint if id != "w5" or not p.hair else Color(0.09, 0.055, 0.04), p.hair, false, skin)
	for e in data.eyes:
		var s := SphereMesh.new(); s.radius = e[1]; s.height = 2.0 * e[1]; s.radial_segments = 24; s.rings = 12; var a := s.surface_get_arrays(0)
		var v := PackedVector3Array(); var n := PackedVector3Array(); var uv := PackedVector2Array(); var b := PackedInt32Array(); var w := PackedFloat32Array()
		for i in a[0].size(): v.append(e[0] * a[0][i]); n.append(a[1][i]); uv.append(Vector2(a[1][i].z, 0)); b.append_array([72, 0, 0, 0]); w.append_array([1.0, 0.0, 0.0, 0.0])
		part(v, n, uv, b, w, a[12], null, Color.WHITE, false, true, skin)

func part(v: PackedVector3Array, n: PackedVector3Array, uv: PackedVector2Array, b: PackedInt32Array, w: PackedFloat32Array, i: PackedInt32Array, tex: Texture2D, tint: Color, hair: bool, eye: bool, skin: Skin) -> void:
	var a := []; a.resize(Mesh.ARRAY_MAX); a[0] = v; a[1] = n; a[4] = uv; a[10] = b; a[11] = w; a[12] = i
	var m := ArrayMesh.new(); m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a); m.custom_aabb = AABB(Vector3(-1.2, -0.3, -1.2), Vector3(2.4, 2.6, 2.4))
	var s := ShaderMaterial.new(); s.shader = preload("res://room/person.gdshader"); s.set_shader_parameter("strands" if hair else "picture", tex); s.set_shader_parameter("tint", tint); s.set_shader_parameter("hair", float(hair)); s.set_shader_parameter("eye", float(eye)); mats.append(s)
	var mi := MeshInstance3D.new(); mi.mesh = m; mi.skin = skin; mi.material_override = s; mi.gi_mode = GeometryInstance3D.GI_MODE_DYNAMIC; skel.add_child(mi); mi.skeleton = NodePath("..")

func pose(clip: String, t: float, x: Transform3D) -> void:
	transform = x; var c: Dictionary = data.clips[clip]; var u: float = fposmod(t / c.len, 1.0) * c.frames; var k := int(u) % int(c.frames); var k2: int = (k + 1) % int(c.frames); var f := u - floorf(u); var m: PackedFloat32Array = c.m
	matrices.resize(73 * 12)
	for b in 73:
		var s: int = b if b < 72 else data.bones.find("Head"); var o: int = (k * 72 + s) * 12; var o2: int = (k2 * 72 + s) * 12; var q := []
		for j in 12: q.append(lerpf(m[o + j], m[o2 + j], f))
		var p := Transform3D(Vector3(q[0], q[4], q[8]), Vector3(q[1], q[5], q[9]), Vector3(q[2], q[6], q[10]), Vector3(q[3], q[7], q[11])); skel.set_bone_pose(b, p)
		if b < 72: p = p * data.pre[b]
		for r in 3: for j in 4: matrices[b * 12 + r * 4 + j] = p.basis[j][r] if j < 3 else p.origin[r]

func rel(b: int) -> Transform3D: return transform * skel.get_bone_pose(b)
func triangles(h: Object) -> PackedVector3Array: return h.skin(data.v, data.b, data.w, matrices, transform)
func triangles_low(h: Object) -> PackedVector3Array: return h.skin(data.low_v, data.low_b, data.low_w, matrices, transform)
