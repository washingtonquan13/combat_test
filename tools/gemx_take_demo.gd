extends Node3D
## Standalone demo, NOT a test. Plays a video-mocap take (GEM-X, recovered
## from one AI-generated video) on the CC male holding a greatsword, filmed
## from a locked side camera like the source video so the two can be laid
## side by side. Loops.
##
## The take is GEM-X SOMA-77 motion cut to the 30 Kimodo joints by
## D:/ai_motion/gemx/tools/gemx_export.py and carried onto the model by
## soma_retarget. Kimodo's 30 joints have no fingers, so the hands stay open
## and the left hand is wherever the video put it, not on the grip.
##
## The blade does not follow the right hand's roll: with no fingers and no
## sword in the solve, the recovered wrists are not holding anything, so a
## blade hung off one hand points wherever that hand flops. A two-handed
## hilt runs through both hands, so the blade is laid along the line from
## the left wrist through the right, set on the right hand's grip.
##
##   Godot res://tools/gemx_take_demo.tscn

const Retarget := preload("res://tools/kimodo/soma_retarget.gd")
const MODEL: PackedScene = preload("res://scenes/character_models/cc_male_model.tscn")
const SWORD: PackedScene = preload("res://scenes/weapons/greatsword.tscn")
const TAKE := "res://tools/kimodo/takes/slash_b_gemx"
## Seconds held on the last frame before it loops.
const HOLD := 0.5

var _player: AnimationPlayer
var _model: CharacterModel
var _clock := 0.0
var _length := 0.0
var _skeleton: Skeleton3D
var _sword: Node3D
## The right-hand grip in the right hand bone's space.
var _grip := Transform3D.IDENTITY
## Which way the blade runs, in the sword's own space.
var _blade := Vector3.UP


func _ready() -> void:
	_build_studio()
	_model = MODEL.instantiate()
	add_child(_model)
	_model.get_node("HighlightMesh").hide()
	_player = _model.find_child("AnimationPlayer", true, false)
	var skeleton: Skeleton3D = _model.find_child("GeneralSkeleton", true, false)
	_skeleton = skeleton
	for s: Skeleton3D in _model.find_children("*", "Skeleton3D", true, false):
		s.notification(Skeleton3D.NOTIFICATION_UPDATE_SKELETON)
	_grip = _hand("RightHand").affine_inverse() * _model.main_hand_grip.global_transform
	_sword = SWORD.instantiate()
	add_child(_sword)
	_sword.top_level = true
	_blade = _blade_axis(_sword)
	var take := Retarget.new()
	take.read(TAKE)
	var clip: Animation = take.animation(skeleton, 0, -1, take.squared(0))
	_length = clip.length
	var library := AnimationLibrary.new()
	library.add_animation(&"take", clip)
	_player.add_animation_library(&"demo", library)
	_player.play(&"demo/take")
	_player.pause()
	# Side camera on his right, so he faces screen right as in the video;
	# locked, framed on where he stands across the whole take.
	var reach := Vector3.ZERO
	for f in [0, take.frames / 2, take.frames - 1]:
		reach += take.squared(0) * take.root(f) / 3.0
	var camera := Camera3D.new()
	camera.fov = 32.0
	add_child(camera)
	camera.look_at_from_position(Vector3(-6.5, 1.0, reach.z), Vector3(0.0, 0.9, reach.z))
	camera.make_current()


func _process(delta: float) -> void:
	_clock += delta
	if _clock > _length + HOLD:
		_clock = 0.0
	_player.seek(minf(_clock, _length), true)
	_place_sword()


func _place_sword() -> void:
	var grip: Transform3D = _hand("RightHand") * _grip
	var along: Vector3 = (_hand("RightHand").origin - _hand("LeftHand").origin).normalized()
	var now: Vector3 = (grip.basis * _blade).normalized()
	var turn := Basis(Quaternion(now, along))
	_sword.global_transform = Transform3D(turn * grip.basis, grip.origin)


func _hand(bone: String) -> Transform3D:
	return _skeleton.global_transform * _skeleton.get_bone_global_pose(_skeleton.find_bone(bone))


## The blade's direction in the sword's space: its longest extent, towards
## the end farther from the hilt origin.
static func _blade_axis(sword: Node3D) -> Vector3:
	var box := AABB()
	var first := true
	for mesh: MeshInstance3D in sword.find_children("*", "MeshInstance3D", true, false):
		var local: AABB = (sword.global_transform.affine_inverse() * mesh.global_transform) * mesh.get_aabb()
		box = local if first else box.merge(local)
		first = false
	var axis: int = box.get_longest_axis_index()
	var low: float = -box.position[axis]
	var high: float = box.end[axis]
	var out := Vector3.ZERO
	out[axis] = 1.0 if high > low else -1.0
	return out


func _build_studio() -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.72, 0.71, 0.69)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.8, 0.8, 0.82)
	environment.ambient_light_energy = 0.6
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)
	var mesh := BoxMesh.new()
	mesh.size = Vector3(30.0, 0.2, 30.0)
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.82, 0.81, 0.79)
	material.roughness = 0.95
	mesh.material = material
	var floor_box := MeshInstance3D.new()
	floor_box.mesh = mesh
	floor_box.position = Vector3(0.0, -0.1, 0.0)
	add_child(floor_box)
	var key := DirectionalLight3D.new()
	key.light_energy = 1.1
	key.shadow_enabled = true
	key.rotation_degrees = Vector3(-50.0, -120.0, 0.0)
	add_child(key)
