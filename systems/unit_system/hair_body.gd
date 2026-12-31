extends RefCounted
## What hair hangs on and what it may not swing into, made when a person is baked, from two files of the person's own: hair_shapes.json
## (capsules fitted to the skin and shirt, the room every joint keeps from them, and how she stood then) and hair_swing.json (how stiff the hair is).

const MOST_ROOM := 0.014 ## a lock blown against the throat comes this near, however far off it hangs when still
const KEEP := 0.9 ## of the room it has when still, so that hair at rest touches nothing


## Springs for every chain of the hair's skeleton (bones named ..._0, ..._1).
static func springs(hair: Skeleton3D, swing: Dictionary, shapes: Dictionary) -> SpringBoneSimulator3D:
	hair.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_PHYSICS
	var made := SpringBoneSimulator3D.new()
	made.name = "HairSwing"
	hair.add_child(made)
	var softer := Curve.new() # holds its shape near the scalp, loose at the tip
	softer.add_point(Vector2(0.0, 1.0))
	softer.add_point(Vector2(1.0, swing.get("tip_softness", 0.8)))
	var chains := []
	for bone in hair.get_bone_count():
		if hair.get_bone_name(bone).ends_with("_0"):
			chains.append(bone)
	made.setting_count = chains.size()
	for i in chains.size():
		var tip: int = chains[i]
		while not hair.get_bone_children(tip).is_empty():
			tip = hair.get_bone_children(tip)[0]
		made.set_root_bone(i, chains[i])
		made.set_end_bone(i, tip)
		# "differs": how much stiffer or softer than another a braid may be, so that they do not swing as one
		made.set_stiffness(i, swing.get("stiffness", 0.7) * (1.0 + swing.get("differs", 0.0) * (fposmod(i * 0.618034, 1.0) - 0.5)))
		made.set_stiffness_damping_curve(i, softer)
		made.set_drag(i, swing.get("drag", 0.38))
		made.set_radius(i, MOST_ROOM)
		made.set_radius_damping_curve(i, _room(shapes.room[i]))
	return made


## A joint's thickness is felt at the far end of its piece: the next joint's room.
static func _room(room: Array) -> Curve:
	var curve := Curve.new()
	var last := room.size() - 1
	for j in room.size():
		var here := clampf(float(room[mini(j + 1, last)]) * KEEP / MOST_ROOM, 0.02, 1.0)
		curve.add_point(Vector2(float(j) / last, here), 0.0, 0.0, Curve.TANGENT_LINEAR, Curve.TANGENT_LINEAR)
	return curve


## The capsules. Those of the head turn with the hair; each of the others is carried by its bone of the body.
static func capsules(on: SpringBoneSimulator3D, shapes: Dictionary, body: Skeleton3D) -> void:
	var stands := {}
	for named: String in shapes.stands:
		stands[named] = to_bone(shapes.stands[named])
	on.set_meta(&"stands", stands) # for the strands, see hair_strands_wind.gd follow
	var mounts := {}
	for one: Array in shapes.capsules:
		var a := Vector3(one[1], one[2], one[3])
		var b := Vector3(one[4], one[5], one[6])
		var along := (b - a).normalized() if a.distance_to(b) > 0.0001 else Vector3.UP
		var side := along.cross(Vector3.RIGHT if absf(along.x) < 0.7 else Vector3.BACK).normalized()
		var at := Transform3D(Basis(side, along, side.cross(along)), (a + b) / 2.0)
		var shape := SpringBoneCollisionCapsule3D.new()
		shape.name = "Body%d" % on.get_child_count()
		shape.radius = one[7]
		shape.height = a.distance_to(b) + 2.0 * float(one[7])
		on.add_child(shape)
		shape.transform = at
		if one[0] == "Head":
			continue
		if not mounts.has(one[0]):
			var mount := BoneAttachment3D.new()
			mount.name = "HairOff" + one[0]
			body.add_child(mount)
			mount.bone_name = one[0]
			mounts[one[0]] = mount
		var carry := RemoteTransform3D.new()
		carry.name = shape.name
		mounts[one[0]].add_child(carry)
		carry.transform = stands[one[0]] * at
		carry.remote_path = carry.get_path_to(shape)


## Hands the locks and capsules of `from` to a HairSprings (addons/hair_springs), which swings them the same way for a small part of the
## cost, and puts `from` to rest. It stays as the record of how the hair was baked: a copy of the body is made from it again.
static func take_over(from: SpringBoneSimulator3D, body: Skeleton3D) -> HairSprings:
	from.active = false
	var springs := HairSprings.new()
	springs.name = "Springs"
	var hair := from.get_parent() as Skeleton3D
	hair.add_child(springs)
	for named in from.get_meta_list():
		springs.set_meta(named, from.get_meta(named))
	for i in from.setting_count:
		var bones := PackedInt32Array()
		var bone := from.get_end_bone(i) # it has no joints of its own before it is in the world
		while bone != from.get_root_bone(i):
			bones.append(bone)
			bone = hair.get_bone_parent(bone)
		bones.append(bone)
		bones.reverse()
		springs.add_lock(bones, _along(from.get_radius(i), from.get_radius_damping_curve(i), bones.size()),
				_along(from.get_stiffness(i), from.get_stiffness_damping_curve(i), bones.size()),
				_along(from.get_drag(i), from.get_drag_damping_curve(i), bones.size()), from.get_stiffness(i))
	var carried := _carried(from, body)
	for shape in from.get_children():
		if shape is SpringBoneCollisionSphere3D or shape is SpringBoneCollisionCapsule3D:
			var on: Array = carried.get(shape.name, ["", shape.transform])
			springs.add_capsule(body.find_bone(on[0]) if on[0] else -1, on[1], shape.radius,
					shape.height if shape is SpringBoneCollisionCapsule3D else 0.0)
	springs.set_body(body)
	return springs


static func _along(value: float, curve: Curve, joints: int) -> PackedFloat32Array:
	var all := PackedFloat32Array()
	for joint in joints:
		all.append(value * curve.sample_baked(float(joint) / (joints - 1)) if curve else value)
	return all


## Which bone of the body carries a shape, and where on it, by the shape's name. The nodes that carried them go.
static func _carried(from: SpringBoneSimulator3D, body: Skeleton3D) -> Dictionary:
	if from.has_meta(&"carried"):
		return from.get_meta(&"carried")
	var all := {}
	for mount in body.get_children():
		if not mount is BoneAttachment3D:
			continue
		var carries := false
		for carry in mount.get_children():
			var shape := carry.get_node_or_null(carry.remote_path) if carry is RemoteTransform3D else null
			if shape and shape.get_parent() == from:
				all[shape.name] = [mount.bone_name, carry.transform]
				carries = true
		if carries:
			mount.queue_free()
	from.set_meta(&"carried", all)
	return all


## From the hair's space to a bone's, as the person stood when the shapes were made.
static func to_bone(n: Array) -> Transform3D:
	return Transform3D(Vector3(n[0], n[1], n[2]), Vector3(n[3], n[4], n[5]), Vector3(n[6], n[7], n[8]), Vector3(n[9], n[10], n[11]))


## Where the hair sits under the head bone.
static func under_head(hair: Node3D) -> Transform3D:
	var under := Transform3D.IDENTITY
	while not hair is BoneAttachment3D:
		under = hair.transform * under
		hair = hair.get_parent()
	return under
