class_name CreationStage
extends SubViewportContainer
## The person being made, standing on a small lit set in a world of its own
## (creation_stage.tscn), as BG3's creator stands yours. It only shows: who
## stands there is told through show_person(), how they are framed through
## frame().
##
## BG3's creator has two views and moves between them with the page: the
## whole figure, and close on the face for the appearance page, each moved
## aside to stand clear of the panel. The wheel goes between the two by hand;
## dragging turns the person.
##
## Its camera has Emberlight's OWN_LIGHT_LAYER, or the set would be lit by the
## bounced light of the level behind the screen when levelling up.
##
## A body is about 70 MB on disk, so it loads on another thread and the one
## standing there stays until the next is ready. Bodies seen during a visit
## are kept until the screen closes (clear()), so going back to one is quick.

## The picture of the person as they are now, taken once they have stood
## still in a new look for a moment (portrait_after).
signal portrait_taken(picture: ImageTexture)

## How much of the height the picture shows, in metres.
@export var overview_height: float = 2.5
@export var close_height: float = 0.68
## What the whole-figure view looks at, above the floor.
@export var overview_aim: float = 0.8
## The face's middle, above the head bone.
@export var face_above_bone: float = 0.045
@export var move_seconds: float = 0.6
## Turns for a drag across one pixel.
@export var turn_per_pixel: float = 0.008
@export var wheel_step: float = 0.2
@export_group("Portrait")
## Long enough for hair to come to rest.
@export var portrait_after: float = 0.6
## How much of the person the portrait shows, in metres, and how far below the face's middle it looks.
@export var portrait_height: float = 0.5
@export var portrait_below: float = 0.03
@export var portrait_background := Color(0.13, 0.125, 0.12)

@onready var _mount: Node3D = %Mount
@onready var _camera: Camera3D = %Camera

## 0 is the whole figure, 1 the face.
var _close: float = 0.0
var _wanted_close: float = 0.0
## How far right of the picture's middle the person stands, in a share of
## the picture's height.
var _aside: float = 0.0
var _wanted_aside: float = 0.0

var _shown: CharacterPreset = null
var _coming: CharacterPreset = null
var _body: CharacterModel = null
## The beard on the one standing there, and the one asked for.
var _beard: BeardStyle = null
var _wanted_beard: BeardStyle = null
## The hairstyle on them, and the one asked for; null is their own.
var _hair: HairStyle = null
var _wanted_hair: HairStyle = null
var _tone: Color = Color.WHITE
var _colours: LookColours = null
## Loaded files of beards and hair seen during a visit.
var _seen_hair: Dictionary[String, Resource] = {}
var _seen: Dictionary[String, PackedScene] = {}
var _head: Vector3 = Vector3(0.0, 1.6, 0.0)
var _skeleton: Skeleton3D = null
var _head_bone: int = -1
## Null while the person looks different from it.
var portrait: ImageTexture = null
## Seconds since the look last changed; below 0 the picture is taken.
var _still: float = -1.0


func _ready() -> void:
	var surroundings: Environment = (%Camera as Camera3D).get_world_3d().environment
	if surroundings == null:
		surroundings = ($View/Environment as WorldEnvironment).environment
	surroundings = surroundings.duplicate()
	surroundings.background_mode = Environment.BG_COLOR
	surroundings.background_color = portrait_background
	(%PortraitCamera as Camera3D).environment = surroundings


## Stands `preset`'s body on the set, once it has loaded.
func show_person(preset: CharacterPreset) -> void:
	if preset == null or preset == _shown and _coming == null:
		return
	_coming = preset
	if not _seen.has(preset.body_scene) and preset.is_available():
		ResourceLoader.load_threaded_request(preset.body_scene, "", true)


## The beard or stubble whoever stands there wears; null is none.
func show_beard(style: BeardStyle) -> void:
	_wanted_beard = style
	_ask_for(_files_of(style))


## The hairstyle whoever stands there wears; null is their own.
func show_hair(style: HairStyle) -> void:
	_wanted_hair = style
	_ask_for(_files_of_hair(style))


## The skin tone of whoever stands there; white is their own.
func show_tone(tone: Color) -> void:
	if tone == _tone:
		return
	_tone = tone
	if _body:
		CharacterPreset.give_tone(_body, tone)
		_looks_new()


## The colours of whoever stands there; null, or any part of it, is their own.
func show_colours(colours: LookColours) -> void:
	_colours = colours.duplicate() if colours else null
	if _body:
		CharacterPreset.give_colours(_body, _colours)
		_looks_new()


func _ask_for(files: Array) -> void:
	for file: String in files:
		if not _seen_hair.has(file):
			ResourceLoader.load_threaded_request(file)


## Moves to the face (`close`) or the whole figure, with the person `aside`
## of the middle (a share of the picture's height, right is positive).
func frame(close: bool, aside: float) -> void:
	_wanted_close = 1.0 if close else 0.0
	_wanted_aside = aside


## Lets the person and every loaded body go.
func clear() -> void:
	_coming = null
	_shown = null
	_body = null
	_skeleton = null
	portrait = null
	_still = -1.0
	_beard = null
	_wanted_beard = null
	_hair = null
	_wanted_hair = null
	_tone = Color.WHITE
	_colours = null
	_seen.clear()
	_seen_hair.clear()
	for child in _mount.get_children():
		child.queue_free()
	_mount.rotation.y = 0.0
	_close = 0.0
	_wanted_close = 0.0


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	if _coming:
		_take_up_the_next()
	if _body and _beard != _wanted_beard:
		_grow_the_next()
	if _body and _hair != _wanted_hair:
		_cut_the_next()
	if _still >= 0.0 and _coming == null and _beard == _wanted_beard and _hair == _wanted_hair:
		_still += delta
		if _still > portrait_after and _eyes_open():
			_still = -1.0
			_take_portrait()
	# Most of the way in move_seconds, slowing down, whatever the frame rate.
	var step: float = 1.0 - exp(-delta * 4.0 / move_seconds)
	_close = lerpf(_close, _wanted_close, step)
	_aside = lerpf(_aside, _wanted_aside, step)
	_place_camera()


func _files_of(style: BeardStyle) -> Array:
	if style == null or not style.is_available():
		return []
	return [style.stubble, style.hairs].filter(func(file: String) -> bool: return file != "")


func _files_of_hair(style: HairStyle) -> Array:
	return [] if style == null or style.is_shaved() or not ResourceLoader.exists(style.cut_path()) else [style.cut_path()]


## Whether all of them are there; takes up those that have come.
func _have_come(files: Array) -> bool:
	for file: String in files:
		if _seen_hair.has(file):
			continue
		if ResourceLoader.load_threaded_get_status(file) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			return false
		_seen_hair[file] = ResourceLoader.load_threaded_get(file)
	return true


## A beard is tens of megabytes too, and comes the same way.
func _grow_the_next() -> void:
	if not _have_come(_files_of(_wanted_beard)):
		return
	_beard = _wanted_beard
	CharacterPreset.give_beard(_body, _beard)
	Unit.wear_render_layer(_body)
	_looks_new()


func _cut_the_next() -> void:
	var style: HairStyle = _wanted_hair if _wanted_hair else _shown.hair
	if style == null:
		# What is baked with a body does not grow back, so the body comes anew.
		_coming = _shown
		return
	_ask_for(_files_of_hair(style))
	if not _have_come(_files_of_hair(style)):
		return
	_hair = _wanted_hair
	CharacterPreset.give_hair(_body, style)
	Unit.wear_render_layer(_body)
	_looks_new()


func _take_up_the_next() -> void:
	var path: String = _coming.body_scene
	if not _seen.has(path):
		if not _coming.is_available():
			push_warning("Character creation: '%s' has files missing." % _coming.resource_path)
			_coming = null
			return
		match ResourceLoader.load_threaded_get_status(path):
			ResourceLoader.THREAD_LOAD_IN_PROGRESS:
				return
			ResourceLoader.THREAD_LOAD_LOADED:
				_seen[path] = ResourceLoader.load_threaded_get(path)
			_:
				push_warning("Character creation: could not load '%s'." % path)
				_coming = null
				return
	var hair: Array = _files_of_hair(_wanted_hair if _wanted_hair else _coming.hair)
	_ask_for(hair)
	if not _have_come(hair):
		return
	var body: CharacterModel = _coming.make_body("", null, _wanted_hair, _tone, _colours)
	_shown = _coming
	_coming = null
	_body = body
	_beard = null
	_hair = _wanted_hair
	if body == null:
		return
	for old in _mount.get_children():
		_mount.remove_child(old)
		old.queue_free()
	# The ring at its feet is for play.
	if body.highlight_mesh:
		body.highlight_mesh.visible = false
	# The set's lights each reach either the person or the wall behind.
	Unit.wear_render_layer(body)
	_mount.add_child(body)
	# How it stands about in play, which is its locomotion's idle.
	var idle: StringName = body.locomotion.idle.clip if body.locomotion and body.locomotion.idle else StringName(body.idle_animation)
	if body.animation_player and body.animation_player.has_animation(idle):
		body.animation_player.play(idle)
		body.animation_player.advance(0.0)
	_skeleton = body.find_children("*", "Skeleton3D", true, false).pop_front()
	_head_bone = _skeleton.find_bone("Head") if _skeleton else -1
	if _head_bone >= 0:
		_head = _mount.to_local(_head_at())
	_looks_new()


func _head_at() -> Vector3:
	return _skeleton.to_global(_skeleton.get_bone_global_pose(_head_bone).origin)


func _looks_new() -> void:
	portrait = null
	_still = 0.0


func _eyes_open() -> bool:
	for part: MeshInstance3D in _skeleton.find_children("*", "MeshInstance3D", false, false) if _skeleton else []:
		var shape: int = part.find_blend_shape_by_name("eyeBlinkLeft")
		if shape >= 0:
			return part.get_blend_shape_value(shape) < 0.05
	return true


## However the person has been turned, the portrait is taken from the front in the set's light. So the lights go round
## to their front for one frame, in which the screen keeps the picture it has.
func _take_portrait() -> void:
	if _head_bone < 0:
		return
	var view := $View as SubViewport
	var turn: Transform3D = Transform3D(Basis(Vector3.UP, _mount.rotation.y), Vector3.ZERO)
	turn = Transform3D(Basis.IDENTITY, _mount.position) * turn * Transform3D(Basis.IDENTITY, -_mount.position)
	var stood: Dictionary[Light3D, Transform3D] = {}
	for light: Light3D in view.find_children("*", "Light3D", false):
		stood[light] = light.transform
		light.transform = turn * light.transform
	var camera := %PortraitCamera as Camera3D
	var aim: Vector3 = _head_at() + Vector3.UP * (face_above_bone - portrait_below)
	camera.global_position = aim + _mount.global_basis.z * portrait_height * 0.5 / tan(deg_to_rad(camera.fov) * 0.5)
	camera.look_at(aim)
	var shown: SubViewport.UpdateMode = view.render_target_update_mode
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	(%Portrait as SubViewport).render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	view.render_target_update_mode = shown
	for light in stood:
		light.transform = stood[light]
	# Changed again, or the screen closed, before it was drawn.
	if _still >= 0.0 or _body == null:
		return
	portrait = PartyMemberData.picture_of((%Portrait as SubViewport).get_texture().get_image())
	portrait_taken.emit(portrait)


func _place_camera() -> void:
	var tall: float = lerpf(overview_height, close_height, _close)
	var away: float = tall * 0.5 / tan(deg_to_rad(_camera.fov) * 0.5)
	var face: Vector3 = _mount.to_global(_head + Vector3.UP * face_above_bone)
	var aim := Vector3(_mount.global_position.x, _mount.global_position.y + overview_aim, _mount.global_position.z)
	aim = aim.lerp(Vector3(aim.x, face.y, aim.z), _close)
	_camera.global_position = aim + Vector3(0.0, 0.0, away)
	_camera.h_offset = -_aside * tall
	var lens := _camera.attributes as CameraAttributesPractical
	if lens:
		lens.dof_blur_far_distance = away + 0.8


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		_mount.rotate_y(event.relative.x * turn_per_pixel)
		accept_event()
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_wanted_close = minf(_wanted_close + wheel_step, 1.0)
			accept_event()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_wanted_close = maxf(_wanted_close - wheel_step, 0.0)
			accept_event()
