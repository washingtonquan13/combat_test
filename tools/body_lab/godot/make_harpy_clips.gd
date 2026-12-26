extends SceneTree
## The harpy's own clips, made on her own skeleton: assets/harpy_animations.tres ("Harpy" on her body) and
## data/locomotion/harpy.tres. Stand is her crouch (harpy_stance.gd). Walk is the people's walk with her feet set down
## where they land: her foot is long and her ankle high, so the people's own feet would sink and tip on her.
## Run bake_harpy.gd first.
##
## godot --headless --path . -s res://tools/body_lab/godot/make_harpy_clips.gd

const BODY := "res://assets/characters/vitruvian/harpy/body.scn"
const PLANS := "res://reports/body_lab/harpy_body/versions/unfitted/coat/"
const PATH := "%GeneralSkeleton"
## Degrees the upper arms go further out than in the people's clips, so that her hands clear her hips.
const ARMS := {"idle": 7.0, "walk": 4.0}

var _bones: Skeleton3D
var _player: AnimationPlayer


func _init() -> void:
	_make.call_deferred()


func _make() -> void:
	var body: Node3D = (load(BODY) as PackedScene).instantiate()
	root.add_child(body)
	_bones = body.get_node("GeneralSkeleton")
	_player = AnimationPlayer.new()
	body.add_child(_player)
	_player.root_node = ^".."
	_player.add_animation_library("Locomotion", load("res://assets/locomotion_animations.tres"))
	var clips := AnimationLibrary.new()
	var idle: Array = JSON.parse_string(FileAccess.get_file_as_string(PLANS + "plan_idle.json")).frames
	_show("idle", 0.0, idle[0])
	clips.add_animation("Stand", load("res://tools/body_lab/godot/harpy_stance.gd").new().build(_bones, PATH))
	var people: LocomotionSet = load("res://data/locomotion/humanoid.tres")
	var walk: Array = JSON.parse_string(FileAccess.get_file_as_string(PLANS + "plan_walk.json")).frames
	clips.add_animation("Walk", _planted("walk", people.walk.length, walk))
	print("Walk: %d moments planned for %.3f s" % [walk.size(), people.walk.length])
	ResourceSaver.save(clips, "res://assets/harpy_animations.tres")

	var hers := LocomotionSet.new()
	hers.idle = LocomotionClip.new()
	hers.idle.clip = &"Harpy/Stand"
	hers.idle.loops = true
	hers.idle.length = clips.get_animation("Stand").length
	var frames := roundi(hers.idle.length * LocomotionClip.FPS) + 1
	hers.idle.root_positions.resize(frames)
	hers.idle.root_yaws.resize(frames)
	hers.idle.left_plant.resize(frames)
	hers.idle.left_plant.fill(1.0)
	hers.idle.right_plant = hers.idle.left_plant.duplicate()
	hers.walk = people.walk.duplicate(true)
	hers.walk.clip = &"Harpy/Walk"
	hers.jog = people.jog
	hers.run = people.run
	ResourceSaver.save(hers, "res://data/locomotion/harpy.tres")
	quit()


## Her skeleton in one of the people's clips, with the plan's hips and legs.
func _show(clip: String, at: float, plan: Dictionary) -> void:
	_player.play("Locomotion/" + clip)
	_player.seek(at, true)
	_player.pause()
	for side: String in ["Left", "Right"]:
		var arm := _bones.find_bone(side + "UpperArm")
		var up := _bones.get_bone_global_rest(_bones.get_bone_parent(arm)).basis.get_rotation_quaternion()
		var out := up.inverse() * Quaternion(Vector3.BACK, deg_to_rad(ARMS[clip]) * (1.0 if side == "Left" else -1.0)) * up
		_bones.set_bone_pose_rotation(arm, out * _bones.get_bone_pose_rotation(arm))
	var hips := _bones.find_bone("Hips")
	_bones.set_bone_pose_position(hips, _bones.get_bone_pose_position(hips) + Vector3(0, plan.hips, 0))
	for bone: String in plan.rot:
		var i := _bones.find_bone(bone)
		var r: Array = plan.rot[bone]
		_bones.set_bone_pose_rotation(i, _bones.get_bone_global_pose(_bones.get_bone_parent(i)).basis.get_rotation_quaternion().inverse()
				* Quaternion(r[0], r[1], r[2], r[3]).normalized())


func _planted(clip: String, seconds: float, plan: Array) -> Animation:
	var out := Animation.new()
	out.length = seconds
	out.loop_mode = Animation.LOOP_LINEAR
	var tracks := {}
	for i in _bones.get_bone_count():
		var bone := _bones.get_bone_name(i)
		if bone.contains("Twist") or bone.ends_with("Half") or bone.ends_with("Tip"):
			continue
		tracks[i] = out.add_track(Animation.TYPE_ROTATION_3D)
		out.track_set_path(tracks[i], NodePath(PATH + ":" + bone))
	var hips := _bones.find_bone("Hips")
	var place := out.add_track(Animation.TYPE_POSITION_3D)
	out.track_set_path(place, NodePath(PATH + ":Hips"))
	var last := {}
	for f in plan.size() + 1:
		var at := seconds * f / plan.size()
		_show(clip, seconds * (f % plan.size()) / plan.size(), plan[f % plan.size()])
		for i: int in tracks:
			var q := _bones.get_bone_pose_rotation(i)
			if last.has(i) and q.dot(last[i]) < 0.0:
				q = -q
			last[i] = q
			out.rotation_track_insert_key(tracks[i], at, q)
		out.position_track_insert_key(place, at, _bones.get_bone_pose_position(hips) / _bones.motion_scale)
	return out
