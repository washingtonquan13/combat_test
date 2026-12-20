extends SkeletonModifier3D
## Turns the body lab's helper bones (twist, half bend, elbow and knee points)
## and mixes its correction shapes, after the animation has posed the 52
## humanoid bones. Clips never need to know these exist.
## Same maths as tools/body_lab/rig/skin.py `solve` and fixes.py `amounts`;
## the numbers come from the .json that make_glb.py writes beside the body.

var mesh: MeshInstance3D
var _helpers: Array[Dictionary] = []
var _fixes: Array[Dictionary] = []
var _width := 1.0


func setup(data: Dictionary, body_mesh: MeshInstance3D) -> void:
	mesh = body_mesh
	_width = data.width
	var skeleton := get_skeleton()
	var bind := {}
	for i in mesh.skin.get_bind_count():
		var bone_name := mesh.skin.get_bind_name(i)
		var bone := skeleton.find_bone(bone_name) if bone_name else mesh.skin.get_bind_bone(i)
		bind[bone] = mesh.skin.get_bind_pose(i)
	for h: Dictionary in data.helpers:
		var bone := skeleton.find_bone(h.bone)
		var source := skeleton.find_bone(h.source)
		var parent := skeleton.find_bone(h.parent)
		var above := skeleton.get_bone_parent(source)
		_helpers.append({bone = bone, parent = parent, source = source, above = above,
				bind = bind[bone], unbind = (bind[bone] as Transform3D).affine_inverse(), parent_bind = bind[parent],
				source_bind = bind[source], above_bind = bind[above],
				half = h.half, swing = h.swing, twist = h.twist,
				axis = _v(h.axis), head = _v(h.head), push = _v(h.push)})
	for f: Dictionary in data.fixes:
		var source := skeleton.find_bone(f.source)
		var above := skeleton.get_bone_parent(source)
		_fixes.append({source = source, above = above, source_bind = bind[source], above_bind = bind[above],
				axis = _v(f.axis), dirs = f.dirs.map(_v), inverse = f.inverse,
				shapes = f.shapes.map(func(n: String) -> int: return mesh.find_blend_shape_by_name(n))})


func _process_modification() -> void:
	apply()


func apply() -> void:
	var skeleton := get_skeleton()
	if not skeleton or not active:
		return
	for h in _helpers:
		# Turns are measured from the pose the body was made in, seen from the parent.
		var parent: Transform3D = skeleton.get_bone_global_pose(h.parent) * (h.parent_bind as Transform3D)
		var turn := _turn(skeleton, h)
		var twist := _twist(turn, h.axis)
		var r: Basis
		var push := Vector3.ZERO
		if h.half:
			var q := (turn * Basis(h.axis, -twist)).orthonormalized().get_rotation_quaternion()
			if q.w < 0.0:
				q = -q
			r = Basis(Quaternion.IDENTITY.slerp(q, 0.5))
			push = h.push * sin(minf(q.get_angle(), deg_to_rad(150.0)) / 2.0)
		elif h.swing:
			r = turn * Basis(h.axis, -twist * (1.0 - h.twist))
		else:
			r = Basis(h.axis, twist * h.twist)
		var head: Vector3 = h.head
		var moved := parent * Transform3D(r, head + r * (push - head))
		var at := skeleton.get_bone_global_pose(skeleton.get_bone_parent(h.bone))
		skeleton.set_bone_pose(h.bone, at.affine_inverse() * moved * (h.unbind as Transform3D))
	for f in _fixes:
		var amounts := shape_amounts(f, _turn(skeleton, f) * (f.axis as Vector3))
		for i in amounts.size():
			mesh.set_blend_shape_value(f.shapes[i], amounts[i])


## How much of each correction shape, by how near the limb points to the
## direction that shape was made for. All zero in the rest pose.
func shape_amounts(f: Dictionary, direction: Vector3) -> PackedFloat64Array:
	var near := PackedFloat64Array()
	for d: Vector3 in f.dirs:
		near.append(exp(-pow(direction.angle_to(d) / _width, 2.0)))
	var out := PackedFloat64Array()
	for i in range(1, near.size()):
		var sum := 0.0
		for k in near.size():
			sum += near[k] * f.inverse[k][i]
		out.append(clampf(sum, 0.0, 1.1))
	return out


func _turn(skeleton: Skeleton3D, d: Dictionary) -> Basis:
	var above := (skeleton.get_bone_global_pose(d.above) * (d.above_bind as Transform3D)).basis.orthonormalized()
	var own := (skeleton.get_bone_global_pose(d.source) * (d.source_bind as Transform3D)).basis.orthonormalized()
	return above.transposed() * own


## The part of a turn that goes round `axis`.
static func _twist(turn: Basis, axis: Vector3) -> float:
	var q := turn.orthonormalized().get_rotation_quaternion()
	return wrapf(2.0 * atan2(Vector3(q.x, q.y, q.z).dot(axis), q.w), -PI, PI)


static func _v(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])
