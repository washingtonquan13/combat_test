class_name CharacterDoll
extends SubViewportContainer
## The shown member in 3D on the character sheet, as in BG3 and WotR: their
## own body in what they wear, the active weapon set in hand and the other
## carried. Dragging turns them, the wheel goes in to the face.
##
## It copies nothing from the world and needs no Unit: the figure is made
## from the Character (Character.make_body), so it is there on the overworld
## too, in a small world of its own (character_doll.tscn).
##
## The body loads on another thread; until it is ready, and for a character
## with no body to make, `picture` shows their portrait instead.

## Turns for a drag across one pixel.
@export var turn_per_pixel: float = 0.01
@export var wheel_step: float = 0.25
@export var move_seconds: float = 0.4
## How much of the height the picture shows, in shares of the body's own.
@export var whole_height: float = 1.16
@export var close_height: float = 0.42
## Shows the portrait when there is no figure.
@export var picture: TextureRect

@onready var _mount: Node3D = %Mount
@onready var _camera: Camera3D = %Camera

var _character: Character = null
var _coming: PackedStringArray = []
var _loading: bool = false
## Keeps what was loaded while the figure stands; the body may share it with
## nobody else.
var _files: Array[Resource] = []
var _body: CharacterModel = null
var _weapons := BodyWeapons.new(_light)
## 0 is the whole figure, 1 the face.
var _close: float = 0.0
var _wanted_close: float = 0.0


func _ready() -> void:
	# Behind another tab it stands still.
	visibility_changed.connect(func() -> void:
		_mount.process_mode = Node.PROCESS_MODE_INHERIT if is_visible_in_tree() else Node.PROCESS_MODE_DISABLED)


## Stands `character` here, or nobody for null.
func show_character(character: Character) -> void:
	if character == _character and (_body or _loading):
		_dress()
		return
	clear()
	_character = character
	if character == null:
		return
	picture.texture = character.portrait_texture
	character.equipment_changed.connect(_dress)
	character.loadout_changed.connect(_dress)
	_coming = character.body_files()
	_loading = not _coming.is_empty()
	for file in _coming:
		ResourceLoader.load_threaded_request(file)


## Lets the figure and its files go.
func clear() -> void:
	if is_instance_valid(_character):
		_character.equipment_changed.disconnect(_dress)
		_character.loadout_changed.disconnect(_dress)
	_character = null
	_loading = false
	_weapons.clear()
	if _body:
		_body.queue_free()
		_body = null
	_files.clear()
	_mount.rotation.y = 0.0
	_close = 0.0
	_wanted_close = 0.0
	picture.visible = true


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	if _loading:
		_take_up()
	if _body:
		# Most of the way in move_seconds, whatever the frame rate.
		_close = lerpf(_close, _wanted_close, 1.0 - exp(-delta * 4.0 / move_seconds))
		_place_camera()


func _take_up() -> void:
	for file in _coming:
		if ResourceLoader.load_threaded_get_status(file) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			return
	_loading = false
	for file in _coming:
		_files.append(ResourceLoader.load_threaded_get(file))
	_body = _character.make_body() if is_instance_valid(_character) else null
	if _body == null:
		return
	# The ring at its feet is for play.
	if _body.highlight_mesh:
		_body.highlight_mesh.visible = false
	_light(_body)
	_mount.add_child(_body)
	picture.visible = false
	_stand()
	_dress()
	_place_camera()


## What they wear and hold, as it is now.
func _dress() -> void:
	if _body == null:
		return
	var worn: UnitEquipment = _character.equipment()
	for part in UnitWearables.dress(_body, UnitWearables.worn_items(worn)):
		_light(part)
	_weapons.put_on(_body, worn, _character.active_weapon_set, false)


## Upright and at ease, as BG3's stands: the armed guard is for a fight, and
## too wide for the picture.
func _stand() -> void:
	var clips: AnimationPlayer = _body.animation_player
	if clips and clips.has_animation(_body.standing_clip()):
		clips.play(_body.standing_clip())
		clips.advance(0.0)


func _light(part: Node) -> void:
	Unit.wear_render_layer(part)
	CharacterModel.leave_out_of_bounce(part)


func _place_camera() -> void:
	var face: float = _mount.to_local(_body.anchor_position(CharacterModel.Anchor.HEAD)).y
	var tall: float = _body.height * lerpf(whole_height, close_height, _close)
	var aim: float = lerpf(_body.height * 0.5, face, _close)
	_camera.position = Vector3(0.0, aim, tall * 0.5 / tan(deg_to_rad(_camera.fov) * 0.5))


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		_mount.rotate_y(event.relative.x * turn_per_pixel)
		accept_event()
	elif event is InputEventMouseButton and event.pressed:
		var step: float = {MOUSE_BUTTON_WHEEL_UP: wheel_step, MOUSE_BUTTON_WHEEL_DOWN: -wheel_step}.get(event.button_index, 0.0)
		if step != 0.0:
			_wanted_close = clampf(_wanted_close + step, 0.0, 1.0)
			accept_event()
