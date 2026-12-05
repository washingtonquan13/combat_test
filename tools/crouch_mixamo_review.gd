extends Node3D

# Review reel for the sneak crouch's Mixamo candidates (tools/locomotion/takes/
# mixamo_crouch.glb, made by tools/locomotion/mixamo_retarget.py with
# CROUCH=1): idles side by side, then walks side by side (in place here: the
# hips' straight-line drift is taken out for viewing only, and each label
# gives the speed the landing will use), then the transitions; then quits.
#
#   tools/render_movie.sh res://tools/crouch_mixamo_review.tscn recordings/bg3/crouch_review.avi

const TAKES := "res://tools/locomotion/takes/mixamo_crouch.glb"
const MODEL := "res://scenes/character_models/cc_male_model.tscn"
const SPACING := 2.2
const PLAYS := 3
const MAX_LEN := 6.0

const PAGES := [
	["Crouch idles", ["crouch_idle_a", "crouch_idle_b"]],
	["Crouch walks (in place)", ["crouch_walk_a", "crouch_walk_b", "crouch_walk_c"]],
	["Down and up", ["crouch_down", "crouch_up"]],
]

var _lib: AnimationLibrary
var _title: Label3D
var _cam: Camera3D
var _speed := {}


## Takes the hips' straight-line ground drift out (first key to last), so a
## walk stays on its spot; notes the speed that drift was.
func _in_place(anim: Animation, anim_name: StringName) -> void:
	for t in anim.get_track_count():
		if anim.track_get_type(t) != Animation.TYPE_POSITION_3D or not String(anim.track_get_path(t)).ends_with(":Hips"):
			continue
		var n := anim.track_get_key_count(t)
		var a: Vector3 = anim.track_get_key_value(t, 0)
		var b: Vector3 = anim.track_get_key_value(t, n - 1)
		var end_time := anim.track_get_key_time(t, n - 1)
		var drift := Vector3(b.x - a.x, 0.0, b.z - a.z)
		for k in n:
			var f := anim.track_get_key_time(t, k) / end_time
			anim.track_set_key_value(t, k, anim.track_get_key_value(t, k) - drift * f)
		_speed[anim_name] = drift.length() / end_time


func _ready() -> void:
	var src: Node = (load(TAKES) as PackedScene).instantiate()
	var player: AnimationPlayer = src.find_children("*", "AnimationPlayer", true, false)[0]
	_lib = AnimationLibrary.new()
	for lib_name in player.get_animation_library_list():
		var lib := player.get_animation_library(lib_name)
		for anim_name in lib.get_animation_list():
			var anim: Animation = lib.get_animation(anim_name).duplicate()
			for t in anim.get_track_count():
				var path := String(anim.track_get_path(t))
				anim.track_set_path(t, NodePath("%GeneralSkeleton:" + path.get_slice(":", 1)))
			anim.loop_mode = Animation.LOOP_NONE
			if String(anim_name).begins_with("crouch_walk"):
				_in_place(anim, anim_name)
			_lib.add_animation(anim_name, anim)
	src.free()
	print("REVIEW clips: ", _lib.get_animation_list())

	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.32, 0.34, 0.38)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.6, 0.6, 0.65)
	env.environment.ambient_light_energy = 0.7
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -30, 0)
	sun.shadow_enabled = true
	add_child(sun)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(60, 60)
	ground.mesh = plane
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.45, 0.45, 0.42)
	ground.material_override = mat
	add_child(ground)
	_cam = Camera3D.new()
	_cam.fov = 40
	add_child(_cam)
	_title = Label3D.new()
	_title.font_size = 96
	_title.pixel_size = 0.004
	_title.outline_size = 16
	add_child(_title)

	for page in PAGES:
		await _show(page[0], page[1])
	get_tree().quit()


func _show(title: String, clips: Array) -> void:
	var holder := Node3D.new()
	add_child(holder)
	var width := (clips.size() - 1) * SPACING
	var length := 0.0
	var players: Array[AnimationPlayer] = []
	for i in clips.size():
		var model: Node3D = (load(MODEL) as PackedScene).instantiate()
		holder.add_child(model)
		model.position = Vector3(i * SPACING - width / 2.0, 0, 0)
		var player: AnimationPlayer = model.get_node("Body/AnimationPlayer")
		if not player.has_animation_library("review"):
			player.add_animation_library("review", _lib)
		players.append(player)
		length = maxf(length, minf(_lib.get_animation(clips[i]).length, MAX_LEN))
		var label := Label3D.new()
		label.text = clips[i] + ("\n%.2f m/s" % _speed[clips[i]] if _speed.has(clips[i]) else "")
		label.font_size = 64
		label.pixel_size = 0.004
		label.outline_size = 12
		label.position = model.position + Vector3(0, 2.15, 0)
		holder.add_child(label)
	_title.text = title
	_title.position = Vector3(0, 2.55, 0)
	var dist := maxf(5.0, width * 0.78 + 2.6)
	_cam.position = Vector3(0, 1.6, dist)
	_cam.look_at(Vector3(0, 0.95, 0))
	await get_tree().process_frame
	for _play in PLAYS:
		for i in clips.size():
			players[i].stop()
			players[i].play("review/" + clips[i])
			players[i].seek(0.0, true)
		await get_tree().create_timer(length + 0.6).timeout
	holder.queue_free()
	await get_tree().process_frame
