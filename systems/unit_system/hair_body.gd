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
