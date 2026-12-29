extends SceneTree
## Step 1: the skin and shirt round a person's hair as the person stands, arms down, for body_shape.py. Step 3: its numbers into volumes.
## godot --headless --path P -s body_shape.gd -- dump res://.../body.scn OUT_DIR Skin0,Body1,Body2,Shirt idle.json
## godot --path P -s body_shape.gd -- pack OUT_DIR STAGE   (not headless: Godot reads the volumes back from the graphics card to save them)
## idle.json: bone -> turn against its parent (quaternion), one moment of the standing clip. It is this pose, with all that the body's own
## helper bones and correction shapes do in it, that the volumes are true to; from there they are carried along by six bones.

const CARRY := ["Head", "Neck", "UpperChest", "LeftShoulder", "RightShoulder", "LeftUpperArm", "RightUpperArm"]
const HALF := 9

var _poses: Array[Transform3D] = []


func _init() -> void:
	var a := OS.get_cmdline_user_args()
	if a[0] == "dump":
		await _dump(a[1], a[2], a[3].split(","), a[4])
	else:
		_pack(a[1], a[2])
	quit()


func _dump(scene: String, to: String, parts: PackedStringArray, pose: String) -> void:
	var body: Node3D = load(scene).instantiate()
	root.add_child(body)
	var bones: Skeleton3D = body.get_node("GeneralSkeleton")
	await process_frame
	bones.skeleton_updated.connect(func() -> void: # the helper bones are only turned while the skeleton is being updated
		_poses.clear()
		for i in bones.get_bone_count():
			_poses.append(bones.get_bone_global_pose(i)))
	var idle: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(pose))
	for named: String in idle:
		var v: Array = idle[named]
		if bones.find_bone(named) >= 0 and v.size() == 4:
			bones.set_bone_pose_rotation(bones.find_bone(named), Quaternion(v[0], v[1], v[2], v[3]))
	for i in 4:
		await process_frame
	assert(_poses)
	var swing := bones.find_child("HairSwing", true, false)
	var hair: Node3D = swing.get_parent() if swing else bones.get_node(^"HeadMount/Head") # a body baked without hair hangs its own there
	var under := Transform3D.IDENTITY # from the head bone to the hair
	var n: Node3D = hair
	while not n is BoneAttachment3D:
		under = n.transform * under
		n = n.get_parent()
	var place := _poses[bones.find_bone("Head")] * under
	var back := place.affine_inverse()
	var stands := {}
	for named: String in CARRY: # from the hair's space to the bone's, as she stands
		var t := _poses[bones.find_bone(named)].affine_inverse() * place
		stands[named] = [t.basis.x.x, t.basis.x.y, t.basis.x.z, t.basis.y.x, t.basis.y.y, t.basis.y.z, t.basis.z.x, t.basis.z.y, t.basis.z.z, t.origin.x, t.origin.y, t.origin.z]
	FileAccess.open(to + "/body_stands.json", FileAccess.WRITE).store_string(JSON.stringify(stands))
	var f := FileAccess.open(to + "/body_shape.bin", FileAccess.WRITE)
	for named in parts:
		var part: MeshInstance3D = bones.get_node(named)
		if part.mesh.get_blend_shape_count():
			print(named, " correction shapes at work: ", range(part.mesh.get_blend_shape_count()).filter(func(i: int) -> bool: return part.get_blend_shape_value(i) > 0.01).size())
		for s in part.mesh.get_surface_count():
			var m := part.mesh.surface_get_arrays(s)
			var points: PackedVector3Array = bent(part, s)
			var index: PackedInt32Array = m[Mesh.ARRAY_INDEX]
			var which: PackedInt32Array = m[Mesh.ARRAY_BONES]
			var much: PackedFloat32Array = m[Mesh.ARRAY_WEIGHTS]
			var per := which.size() / points.size()
			var go: Array[Transform3D] = []
			var to_part := PackedInt32Array()
			for i in part.skin.get_bind_count():
				var bone := part.skin.get_bind_bone(i)
				if part.skin.get_bind_name(i):
					bone = bones.find_bone(part.skin.get_bind_name(i))
				go.append(back * _poses[bone] * part.skin.get_bind_pose(i))
				to_part.append(_part_of(bones, bone))
			var out := PackedVector3Array()
			var weights := PackedFloat32Array()
			weights.resize(points.size() * 4)
			for i in points.size():
				var at := Vector3.ZERO
				for k in per:
					var w := much[i * per + k]
					if w <= 0.0:
						continue
					at += go[which[i * per + k]] * points[i] * w
					var on := to_part[which[i * per + k]]
					if on == HALF: # turns half as far as the arm
						weights[i * 4 + 2] += w * 0.5
						weights[i * 4 + 3] += w * 0.5
					elif on >= 0:
						weights[i * 4 + on] += w
				out.append(at)
			f.store_32(out.size())
			f.store_32(index.size())
			f.store_buffer(out.to_byte_array())
			f.store_buffer(weights.to_byte_array())
			f.store_buffer(index.to_byte_array())
			print(named, " ", out.size(), " corners")


## The corners with the correction shapes of the moment, before the bones.
static func bent(part: MeshInstance3D, s: int) -> PackedVector3Array:
	var points: PackedVector3Array = part.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
	var mesh := part.mesh as ArrayMesh
	if not mesh or not mesh.get_blend_shape_count():
		return points
	var normal := mesh.blend_shape_mode == Mesh.BLEND_SHAPE_MODE_NORMALIZED
	var plain := points.duplicate()
	var shapes := mesh.surface_get_blend_shape_arrays(s)
	for b in shapes.size():
		var much := part.get_blend_shape_value(b)
		if much < 0.0001:
			continue
		var there: PackedVector3Array = shapes[b][Mesh.ARRAY_VERTEX]
		for i in points.size():
			points[i] += ((there[i] - plain[i]) if normal else there[i]) * much
	return points


## Which of the four weights a bone counts to: neck 0, trunk 1, shoulder 2, arm and what hangs on it 3; the head and what hangs on it none.
func _part_of(bones: Skeleton3D, bone: int) -> int:
	while bone >= 0:
		var named := bones.get_bone_name(bone)
		if named == "Head":
			return -1
		if named == "Neck":
			return 0
		if named.ends_with("UpperArmHalf"):
			return HALF
		if named.ends_with("UpperArm"):
			return 3
		if named in ["LeftShoulder", "RightShoulder"]:
			return 2
		bone = bones.get_bone_parent(bone)
	return 1


func _pack(from: String, stage: String) -> void:
	var said: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(from + "/body_shape.json"))
	for what: String in ["shape", "goes"]:
		var size: Array = said[what]
		var raw := FileAccess.get_file_as_bytes(from + "/body_%s.raw" % what)
		var slices: Array[Image] = []
		var each := int(size[0] * size[1] * 4)
		for z in int(size[2]):
			slices.append(Image.create_from_data(int(size[0]), int(size[1]), false, Image.FORMAT_RGBA8, raw.slice(z * each, (z + 1) * each)))
		var picture := ImageTexture3D.new()
		picture.create(Image.FORMAT_RGBA8, int(size[0]), int(size[1]), int(size[2]), false, slices)
		print(what, " ", size, " ", ResourceSaver.save(picture, stage + "/body_%s.res" % what, ResourceSaver.FLAG_COMPRESS))
