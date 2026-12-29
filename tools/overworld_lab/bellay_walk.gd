extends "res://tools/overworld_lab/greybox_walk.gd"
## Walk Bellay, as bellay.py builds it. 1 is 2052 and 2 is 1999, on the spot you stand. Space takes the ferry at either stage.
## 5 swaps the trial camera and the game's own, 6 the size of the icon, 7 sends an enemy, 8 puts the lettering away,
## 9 changes what the camera does about the way ahead (greybox_camera.gd).
## After `--`: route=bellay_2052 walks the loop by itself, line=back the other way, camera=still, turn or ahead; stills, measure and cost as in greybox_walk.gd.

const YEARS := {KEY_1: "bellay_2052", KEY_2: "bellay_1999"}
const BOARDS_WITHIN := 22.0
const CROSSING_TIME := 5.0
const FOLLOWS: Array[String] = ["still", "turn", "ahead"]
const FOLLOW_NAMES: Array[String] = ["1  camera as now", "2  camera turns with you", "3  camera looks ahead"]

var _ferry: Array[Vector2] = []
var _berths: Array[Vector2] = []
var _boats := {}
var _ferry_at := -1
var _aboard := -1.0
var _toward := 1
var _title: Label
## For the walk by itself: at each tick, how many metres of the way ahead are in the picture.
var _in_view := PackedFloat32Array()


func _init() -> void:
	_first = "bellay_2052"


func _ready() -> void:
	_title = Label.new()
	_title.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_title.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_title.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_title.offset_bottom = -48.0
	_title.add_theme_font_size_override(&"font_size", 28)
	_title.add_theme_constant_override(&"outline_size", 8)
	var layer := CanvasLayer.new()
	layer.add_child(_title)
	add_child(layer)
	await super()
	_avatar.icon_scale = 6.5
	_avatar.set_view_scale(1.0)
	if "line=back" in OS.get_cmdline_user_args():
		_route.reverse()
		_ferry_at = _route.size() - _ferry_at
		_at = 0
		_put(0.0)
	for told in OS.get_cmdline_user_args():
		if told.begins_with("camera="):
			_follow(FOLLOWS.find(told.trim_prefix("camera=")))
		if told.begins_with("leg="):      # one stretch of the way, from a point of it to another
			var ends := told.trim_prefix("leg=").split("-")
			_route = _route.slice(int(ends[0]), int(ends[1]))
			_ferry_at -= int(ends[0])
			_at = 0
			_avatar.global_position = Vector3(_route[0].x, _ground(_route[0].x, _route[0].y) + 0.5, _route[0].y)


func _show(style: String) -> void:
	super(style)
	_caption()


func _caption() -> void:
	_label.text = "%s   %s%s" % [_style.get_slice("_", 1), FOLLOW_NAMES[_camera.follow], "" if _view == &"trial" else "   the game's tilt"]


func _follow(how: int) -> void:
	_camera.follow = how
	_caption()


## How far along the way, up to 500 m, everything still lies in the picture; whatever stands before it is not asked.
func _way_in_view() -> float:
	var metres := 0.0
	var from := Vector2(_avatar.global_position.x, _avatar.global_position.z)
	for i in range(_at, _route.size()):
		if not _camera.is_position_in_frustum(Vector3(_route[i].x, _avatar.global_position.y, _route[i].y)):
			break
		metres += from.distance_to(_route[i])
		from = _route[i]
		if metres > 500.0:
			break
	return minf(metres, 500.0)


func _build(style: String) -> Node3D:
	var world := super(style)
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(BUILT + style + "/route.json"))
	_ferry_at = int(data.ferry_at)
	_ferry.clear()
	_berths.clear()
	for i in 2:
		_ferry.append(Vector2(data.ferry[i][0], data.ferry[i][1]))
		_berths.append(Vector2(data.boat[i][0], data.boat[i][1]))
	var shore := _shapes(BUILT + style + "/wall.bin", SHORE)
	shore.mesh = null
	world.add_child(shore)
	_avatar.collision_mask |= SHORE
	_boats[style] = _boat()
	world.add_child(_boats[style])
	_moor(_boats[style], 0)
	return world


func _boat() -> Node3D:
	var boat := Node3D.new()
	for part: Array in [[Vector3(13, 3, 26), Vector3(0, 0.4, 0), Color(0.42, 0.24, 0.16)], [Vector3(11, 0.6, 24), Vector3(0, 2.0, 0), Color(0.62, 0.50, 0.36)],
			[Vector3(9, 0.7, 13), Vector3(0, 9.0, -4), Color(0.86, 0.84, 0.76)], [Vector3(6, 5, 5), Vector3(0, 4.6, -8), Color(0.80, 0.78, 0.70)],
			[Vector3(0.6, 7, 0.6), Vector3(4, 5.4, 2), Color(0.35, 0.30, 0.25)], [Vector3(0.6, 7, 0.6), Vector3(-4, 5.4, 2), Color(0.35, 0.30, 0.25)]]:
		var piece := MeshInstance3D.new()
		var form := BoxMesh.new()
		form.size = part[0]
		var clay := StandardMaterial3D.new()
		clay.albedo_color = part[2]
		clay.roughness = 1.0
		form.material = clay
		piece.mesh = form
		piece.position = part[1]
		boat.add_child(piece)
	return boat


func _moor(boat: Node3D, side: int) -> void:
	boat.position = Vector3(_berths[side].x, 0.0, _berths[side].y)
	var along := _ferry[1] - _ferry[0]
	boat.rotation.y = atan2(along.x, along.y)


func _make_enemy(at: Vector3, clear := true) -> OverworldAvatar:
	var enemy := super(at, clear)
	enemy.collision_mask |= SHORE
	return enemy


## Which stage the party stands on: 0 Ferry Ward's, 1 River Gardens', -1 neither.
func _stage() -> int:
	for i in _ferry.size():
		if Vector2(_avatar.global_position.x, _avatar.global_position.z).distance_to(_ferry[i]) < BOARDS_WITHIN:
			return i
	return -1


func _set_off(from: int) -> void:
	_moor(_boats[_style], from)
	_toward = 1 - from
	_aboard = 0.0
	_avatar.set_physics_process(false)
	_avatar.velocity = Vector3.ZERO
	if is_instance_valid(_enemy):
		_enemy.queue_free()


func _physics_process(delta: float) -> void:
	if _walking and _aboard < 0.0:
		_in_view.append(_way_in_view())
		if _at == _route.size() - 1 and Vector2(_avatar.global_position.x, _avatar.global_position.z).distance_to(_route[_at]) < 7.0:
			var short := 0
			for metres in _in_view:
				short += int(metres < 144.0)
			print("IN VIEW camera ", FOLLOWS[_camera.follow], ": under three seconds of the way ahead for ", snappedf(short / 60.0, 0.1), " s of ", snappedf(_in_view.size() / 60.0, 0.1))
	if _aboard < 0.0:
		var stage := _stage()
		_title.text = "" if stage < 0 else "Space   Take the ferry to " + ["Ferry Ward", "River Gardens"][1 - stage]
		if _walking and _at == _ferry_at and stage >= 0 and _ferry[stage].distance_to(_route[_at]) > BOARDS_WITHIN:
			_set_off(stage)
			return
		super(delta)
		return
	_title.text = ""
	_aboard += delta / CROSSING_TIME
	var t := smoothstep(0.0, 1.0, clampf(_aboard, 0.0, 1.0))
	var here := _berths[1 - _toward].lerp(_berths[_toward], t)
	_boats[_style].position = Vector3(here.x, 0.0, here.y)
	_avatar.global_position = Vector3(here.x, 2.9, here.y)
	if _aboard >= 1.0:
		_aboard = -1.0
		_avatar.global_position = Vector3(_ferry[_toward].x, _ground(_ferry[_toward].x, _ferry[_toward].y) + 0.5, _ferry[_toward].y)
		_avatar.set_physics_process(true)
		_seen_last = Vector2.INF


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return
	if YEARS.has(key.physical_keycode):
		if _aboard < 0.0:
			_show(YEARS[key.physical_keycode])
			await get_tree().physics_frame
			_avatar.global_position.y = _ground(_avatar.global_position.x, _avatar.global_position.z) + 0.5
	elif key.physical_keycode == KEY_SPACE:
		if _aboard < 0.0 and _stage() >= 0:
			_set_off(_stage())
	elif key.physical_keycode == KEY_9:
		_follow((_camera.follow + 1) % FOLLOWS.size())
	elif key.physical_keycode == KEY_8:
		_label.visible = not _label.visible
	elif not key.physical_keycode in [KEY_3, KEY_4]:
		super(event)


## Pictures from the same places in either year: name, x, z, quarter turns to the left, metres off.
func _stills(dir: String) -> void:
	for i in _places.size():
		for turn in 4:
			_camera._yaw = turn * PI / 2.0
			_put(float(_places[i][1]))
			await _shoot("%s/%s_%d_%d.jpg" % [dir, _style, i, turn])
	_camera.set_physics_process(false)
	$WorldEnvironment.environment.fog_enabled = false
	$DirectionalLight3D.directional_shadow_max_distance = 4000.0
	_camera.far = 6000.0
	_camera.global_position = Vector3(0, 1500, 1150)
	_camera.look_at(Vector3(0, 0, 60))
	await _shoot("%s/%s_map.jpg" % [dir, _style])
