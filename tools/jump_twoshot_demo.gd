extends Node3D
## Standalone demo, NOT a test. Plays Cutscene/jump_twoshot on the CC male
## with the two shots it was framed for in Blender: an overhead camera above
## his head while he looks down off the ledge and jumps, then a cut at 4.5 s
## to a low camera on the floor that follows the fall. Loops.
##
## The clip carries the whole path (added with `travel metres lower=0.87`), so
## the model sits at the origin: the ledge top is y = 0, the floor y = -4.62,
## and the drop is toward +z.
##
##   Godot res://tools/jump_twoshot_demo.tscn

const MODEL: PackedScene = preload("res://scenes/character_models/cc_male_model.tscn")
const CLIP := &"Cutscene/jump_twoshot"
const CUT := 4.5
const FLOOR_Y := -4.62

var _player: AnimationPlayer
var _skeleton: Skeleton3D
var _over: Camera3D
var _low: Camera3D


func _ready() -> void:
	_build_set()
	var model: Node3D = MODEL.instantiate()
	add_child(model)
	_player = model.find_child("AnimationPlayer", true, false)
	_skeleton = model.find_child("GeneralSkeleton", true, false)
	model.get_node("HighlightMesh").hide()  # the selection ring stays at the origin while the clip carries him off the ledge
	_over = _camera(Vector3(0.35, 3.43, -1.3), 49.4)
	_over.look_at_from_position(_over.position, Vector3(0.0, -2.47, 1.6))
	_low = _camera(Vector3(3.8, -4.17, 7.5), 42.6)
	_play()


func _play() -> void:
	_player.play(CLIP)
	_player.seek(0.0, true)
	_over.make_current()


func _process(_delta: float) -> void:
	if _player.current_animation_position >= CUT and _over.current:
		_low.make_current()
	if _low.current:
		var hips: Vector3 = _skeleton.global_transform * _skeleton.get_bone_global_pose(_skeleton.find_bone("Hips")).origin
		_low.look_at(hips)
	if not _player.is_playing():
		_play()


func _camera(at: Vector3, fov: float) -> Camera3D:
	var camera := Camera3D.new()
	camera.fov = fov
	camera.position = at
	add_child(camera)
	return camera


func _build_set() -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.55, 0.6, 0.68)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.6, 0.62, 0.68)
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55.0, 35.0, 0.0)
	sun.shadow_enabled = true
	add_child(sun)
	# Ledge: Blender x -1.5..1.5, y -0.6..2.4 -> Godot z -2.4..0.6, top at y 0.
	_box(Vector3(3.0, -FLOOR_Y, 3.0), Vector3(0.0, FLOOR_Y / 2.0, -0.9), Color(0.42, 0.4, 0.38))
	_box(Vector3(60.0, 0.2, 60.0), Vector3(0.0, FLOOR_Y - 0.1, 0.0), Color(0.18, 0.2, 0.24))


func _box(size: Vector3, at: Vector3, colour: Color) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var material := StandardMaterial3D.new()
	material.albedo_color = colour
	mesh.material = material
	var box := MeshInstance3D.new()
	box.mesh = mesh
	box.position = at
	add_child(box)
