extends "res://tools/body_lab/godot/full_stage.gd"
## A finished head on the shared body, on the game's skeleton: model.glb + model.json from skinned.py, beside the usual head folder.
## --model=DIR --head=DIR --out=DIR [--check] [--poses=walk:0.3,Swing:0.5] [--turns=35,215]

const Helpers := preload("res://tools/body_lab/godot/body_helpers.gd")
const BodyStage := preload("res://tools/body_lab/godot/body_stage.gd")
const SETS := ["locomotion", "weapon", "unarmed", "scene", "getup", "ladder"]

var _her: Node3D
var _bones: Skeleton3D
var _helpers: SkeletonModifier3D
var _player: AnimationPlayer
var _data: Dictionary


func _load_head() -> bool:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(_opt["model"] + "/model.glb", state, 8) != OK:
		push_error("No model in " + _opt["model"])
		return false
	_data = JSON.parse_string(FileAccess.get_file_as_string(_opt["model"] + "/model.json"))
	_her = doc.generate_scene(state)
	_her.name = "Her"
	_view.add_child(_her)
	_bones = _her.find_children("*", "Skeleton3D", true, false)[0]
	_bones.motion_scale = _data.hips
	var hold := BoneAttachment3D.new()
	_bones.add_child(hold)
	hold.bone_name = "Head"
	_head = Node3D.new() # what moves with the skull: hair and eyes, in the head file's own space
	_head.transform = _placed(_data.head_basis, _data.head_origin)
	hold.add_child(_head)
	var place: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(_dir + "/body.json"))
	var back := _placed(place.basis, place.origin).affine_inverse()
	var round_eyes := ResourceLoader.exists(ROUND_EYE)
	for mesh: MeshInstance3D in _her.find_children("*", "MeshInstance3D", true, false):
		mesh.extra_cull_margin = 0.5
		for i in mesh.mesh.get_surface_count():
			var part := mesh.mesh.surface_get_material(i).resource_name
			if part.begins_with("body_") or part.begins_with("cover_"):
				mesh.set_surface_override_material(i, _body_material(part))
				continue
			mesh.set_surface_override_material(i, _material(part, round_eyes))
			if round_eyes and part.begins_with("eye_"):
				var shell := mesh.mesh.surface_get_arrays(i)
				shell[Mesh.ARRAY_VERTEX] = back * (shell[Mesh.ARRAY_VERTEX] as PackedVector3Array)
				_round_eye(shell, 0.0 if part.begins_with("eye_L") else 0.37, "Left" if part.begins_with("eye_L") else "Right")
		if mesh.mesh.get_blend_shape_count() == 20:
			_helpers = Helpers.new()
			_bones.add_child(_helpers)
			_helpers.setup(_data, mesh)
	_load_hair()
	_load_clips()
	return true


func _placed(b: Array, o: Array) -> Transform3D:
	return Transform3D(Basis(Vector3(b[0], b[1], b[2]), Vector3(b[3], b[4], b[5]), Vector3(b[6], b[7], b[8])), Vector3(o[0], o[1], o[2]))


func _load_clips() -> void:
	_player = AnimationPlayer.new()
	_her.add_child(_player)
	var library := AnimationLibrary.new()
	for s: String in SETS:
		var source: AnimationLibrary = load("res://assets/%s_animations.tres" % s)
		for clip in source.get_animation_list():
			if library.has_animation(clip):
				continue
			var anim: Animation = source.get_animation(clip).duplicate()
			for t in range(anim.get_track_count() - 1, -1, -1):
				var bone := anim.track_get_path(t).get_concatenated_subnames()
				if _bones.find_bone(bone) < 0 or anim.track_get_type(t) == Animation.TYPE_SCALE_3D:
					anim.remove_track(t)
				else:
					anim.track_set_path(t, NodePath(str(_her.get_path_to(_bones)) + ":" + bone))
			library.add_animation(clip, anim)
	_player.add_animation_library("", library)


func _look() -> void:
	if _opt.has("check"):
		var judge := BodyStage.new()
		judge._check({name = "her", skeleton = _bones, mesh = _helpers.mesh, helpers = _helpers, data = _data})
		judge.free()
	for want: String in _opt.get("poses", "").split(",", false):
		var clip := want.get_slice(":", 0)
		if not _player.has_animation(clip):
			print("no clip ", clip)
			continue
		_player.play(clip)
		_player.seek(float(want.get_slice(":", 1)), true)
		_player.pause()
		await _wait(3)
		var hips := _bones.get_bone_global_pose(_bones.find_bone("Hips")).origin
		_her.position = Vector3(-hips.x, 0, -hips.z)
		for turn: String in _opt.get("turns", "35,215").split(","):
			for sun: DirectionalLight3D in _view.find_children("*", "DirectionalLight3D", true, false):
				if not sun.has_meta("turn"):
					sun.set_meta("turn", sun.rotation_degrees.y)
				sun.rotation_degrees.y = sun.get_meta("turn") + float(turn)
			_frame(float(turn), float(_opt.get("tall", "2.1")), Vector3(0, float(_opt.get("at", "0.92")), 0))
			await _wait(12)
			await _shot("%s_%s_%s" % [clip, want.get_slice(":", 1), turn])
