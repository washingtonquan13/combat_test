extends Node3D
## Standalone demo, NOT a test. The CC male rests on a raised bed in a
## shelter room, sits up, swings his legs over the edge and steps down. Two shots: a high three-quarter
## view drifting in while he rests, then a cut, as he sits up, to a low
## side camera that follows him up. Loops.
##
## The motion is Kimodo take tools/kimodo/takes/bed_raised (one 6 s take,
## lying on a bed 0.4 m high to standing), cleaned against that bed top by
## clean_take.py --surface and carried onto the model by soma_retarget. The
## bed is built from the posed body: its top under the first frame's back,
## its near edge just past where he sits on it.
##
##   Godot res://tools/bed_raised_demo.tscn

const Retarget := preload("res://tools/kimodo/soma_retarget.gd")
const MODEL: PackedScene = preload("res://scenes/character_models/cc_male_model.tscn")
const TAKE := "res://tools/kimodo/takes/bed_raised_clean"
## Seconds held on the take's first frame: the rest before he stirs.
const REST := 1.0
## Take time the clip starts at: before it he lies still for 1.4 s.
const START := 0.9
## Seconds held on the last frame, standing, before it loops.
const STAND := 0.8
## Take time where the clip ends: he has settled on his feet by then, and
## the rest of the take is him standing still.
const END := 5.6
## Take time at which the cut comes: mid sit-up (it runs 1.4 s to 3 s), so
## the cut is on the action and both shots see part of it.
const CUT := 2.6

var _player: AnimationPlayer
var _skeleton: Skeleton3D
var _model: Node3D
var _high: Camera3D
var _low: Camera3D
var _clock := 0.0
var _length := 0.0
var _head0 := Vector3.ZERO
var _feet0 := Vector3.ZERO
## Towards the side he gets off, flat.
var _exit := Vector3.ZERO
var _seated := Vector3.ZERO
## Take time he sits on the edge, feet down: frame 100.
const SEATED := 3.33
var _hips0 := Vector3.ZERO


func _ready() -> void:
	_build_room()
	_model = MODEL.instantiate()
	add_child(_model)
	_model.get_node("HighlightMesh").hide()
	_player = _model.find_child("AnimationPlayer", true, false)
	_skeleton = _model.find_child("GeneralSkeleton", true, false)
	var take := Retarget.new()
	take.read(TAKE)
	var clip: Animation = take.animation(_skeleton, 0, -1, take.squared(0))
	_length = minf(clip.length, END)
	var library := AnimationLibrary.new()
	library.add_animation(&"getup", clip)
	_player.add_animation_library(&"demo", library)
	_player.play(&"demo/getup")
	_player.pause()
	_player.seek(0.0, true)
	_lift()
	_head0 = _bone("Head")
	_feet0 = (_bone("LeftFoot") + _bone("RightFoot")) / 2.0
	_hips0 = _bone("Hips")
	_player.seek(SEATED, true)
	_lift()
	_seated = _bone("Hips")
	_exit = ((_seated - _hips0) * Vector3(1, 0, 1)).normalized()
	_player.seek(0.0, true)
	_lift()
	_build_bed()
	_build_key()
	_high = _camera(45.0)
	_low = _camera(62.0)
	_high.make_current()


func _process(delta: float) -> void:
	_clock += delta
	if _clock > REST + _length - START + STAND:
		_clock = 0.0
	var t: float = clampf(_clock - REST + START, START, _length)
	_player.seek(t, true)
	_lift()
	var middle: Vector3 = (_head0 + _feet0) / 2.0
	var along: Vector3 = (_head0 - _feet0).normalized()
	var side: Vector3 = -_exit
	if t < CUT:
		if not _high.current:
			_high.make_current()
		# High three-quarter from his side and the foot end; drifts in.
		var push: float = smoothstep(0.0, 1.0, clampf(_clock / (REST + CUT - START), 0.0, 1.0))
		var at: Vector3 = middle - side * lerpf(2.1, 1.7, push) - along * 0.9 + Vector3.UP * lerpf(2.3, 2.0, push)
		_high.look_at_from_position(at, middle + along * 0.15 + Vector3.UP * 0.15)
	else:
		if not _low.current:
			_low.make_current()
		# Low, same side as shot 1, square on; tilts up with him.
		var hips: Vector3 = _bone("Hips")
		var head: Vector3 = _bone("Head")
		var at: Vector3 = _seated * Vector3(1, 0, 1) - side * 2.4 - along * 0.6
		at.y = 1.05
		_low.look_at_from_position(at, Vector3(hips.x, lerpf(hips.y, head.y, 0.35), hips.z))


# soma_retarget sets the hips by a fixed lift made for a standing body;
# lying down that leaves him LYING_SINK in the floor. Raised by that while
# low, fading out as the hips come up to standing height.
const LYING_SINK := 0.09

func _lift() -> void:
	_model.position.y = 0.0
	var hips: float = _bone("Hips").y
	# Gone by the time he sits on his planted feet (hips ~0.45 m), so the
	# heels never float once they carry him.
	_model.position.y = LYING_SINK * (1.0 - smoothstep(0.1, 0.45, hips))


func _bone(bone: String) -> Vector3:
	return _skeleton.global_transform * _skeleton.get_bone_global_pose(_skeleton.find_bone(bone)).origin


func _camera(fov: float) -> Camera3D:
	var camera := Camera3D.new()
	camera.fov = fov
	add_child(camera)
	return camera


func _build_room() -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.03, 0.03, 0.035)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.35, 0.4, 0.5)
	environment.ambient_light_energy = 0.35
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)
	_box(Vector3(10.0, 0.2, 10.0), Vector3(0.0, -0.1, 0.0), Color(0.32, 0.31, 0.3))  # concrete floor
	_box(Vector3(10.0, 3.0, 0.2), Vector3(0.0, 1.5, -2.2), Color(0.38, 0.4, 0.38))  # back wall
	_box(Vector3(0.2, 3.0, 10.0), Vector3(-2.6, 1.5, 0.0), Color(0.36, 0.38, 0.36))  # side wall
	_box(Vector3(10.0, 0.2, 10.0), Vector3(0.0, 3.1, 0.0), Color(0.2, 0.2, 0.2))  # ceiling
	var lamp := OmniLight3D.new()
	lamp.light_color = Color(1.0, 0.78, 0.55)
	lamp.light_energy = 1.2
	lamp.omni_range = 7.0
	lamp.shadow_enabled = true
	lamp.position = Vector3(-1.6, 2.2, -1.4)
	add_child(lamp)
	var fill := DirectionalLight3D.new()
	fill.light_color = Color(0.55, 0.65, 0.85)
	fill.light_energy = 0.25
	fill.rotation_degrees = Vector3(-60.0, -140.0, 0.0)
	add_child(fill)


# Warm key on the camera side, in front of him, so he isn't a silhouette
# against the lamp-lit wall.
func _build_key() -> void:
	var along: Vector3 = (_head0 - _feet0) * Vector3(1, 0, 1)
	var side: Vector3 = -_exit
	var key := OmniLight3D.new()
	key.light_color = Color(1.0, 0.82, 0.62)
	key.light_energy = 1.6
	key.omni_range = 6.0
	key.shadow_enabled = true
	key.position = (_head0 + _feet0) / 2.0 * Vector3(1, 0, 1) - side * 1.6 + along.normalized() * 0.8 + Vector3.UP * 2.1
	add_child(key)


# The bed, laid along the body as the take's first frame has it: its top
# just under his back (the take cleaned his hands to that top), its near
# edge EDGE past the hips where he sits on it.
const EDGE := 0.2
const TOP_UNDER_HIPS := 0.07

func _build_bed() -> void:
	var along: Vector3 = _head0 - _feet0
	along.y = 0.0
	along = along.normalized()
	var turn := Basis(Vector3.UP, atan2(along.x, along.z))
	var top: float = _hips0.y - TOP_UNDER_HIPS
	var width := 0.95
	var near: Vector3 = _seated * Vector3(1, 0, 1) + _exit * EDGE
	var middle: Vector3 = (_head0 + _feet0) / 2.0 * Vector3(1, 0, 1)
	middle += _exit * (_exit.dot(near - middle) - width / 2.0)
	var mattress := _box(Vector3(width, 0.16, 2.05), middle + Vector3.UP * (top - 0.08), Color(0.62, 0.6, 0.52))
	mattress.basis = turn
	var frame := _box(Vector3(width + 0.06, 0.12, 2.11), middle + Vector3.UP * (top - 0.22), Color(0.22, 0.2, 0.18))
	frame.basis = turn
	var right: Vector3 = along.cross(Vector3.UP)
	for a in [-1.0, 1.0]:
		for b in [-1.0, 1.0]:
			var leg := _box(Vector3(0.06, top - 0.28, 0.06), middle + right * a * (width / 2.0) + along * b * 1.0 + Vector3.UP * (top - 0.28) / 2.0, Color(0.22, 0.2, 0.18))
			leg.basis = turn
	var blanket := _box(Vector3(width + 0.02, 0.03, 1.0), middle - along * 0.5 + Vector3.UP * top, Color(0.3, 0.36, 0.42))
	blanket.basis = turn
	var pillow := _box(Vector3(0.5, 0.1, 0.32), Vector3.ZERO, Color(0.78, 0.76, 0.7))
	pillow.basis = turn
	pillow.position = Vector3(_head0.x, top + 0.04, _head0.z) + along * 0.12


func _box(size: Vector3, at: Vector3, colour: Color) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var material := StandardMaterial3D.new()
	material.albedo_color = colour
	material.roughness = 0.9
	mesh.material = material
	var box := MeshInstance3D.new()
	box.mesh = mesh
	box.position = at
	add_child(box)
	return box
