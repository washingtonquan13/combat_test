extends OverworldCamera
## The overworld's camera for the greybox bench, which is no world of WorldManager's, so no game mode is asked.
## `follow` is what it does about the way ahead: STILL holds its direction, as the game's does; TURN comes round to face the way
## one walks; AHEAD holds its direction and looks past the party, the more so the nearer one walks to straight at the camera.

enum Follow { STILL, TURN, AHEAD }

## It comes round once the way is this far off its own, in degrees, and until it is this near.
const TURN_FROM := 40.0
const TURN_UNTIL := 4.0
const TURN_SPEED := 75.0
## Seconds it leaves the direction alone after the player has turned it.
const HANDS_OFF := 3.0
## Metres it looks past the party, walking at the camera and across it. Away from it one sees far enough.
const AHEAD_TOWARD := 120.0
const AHEAD_ACROSS := 50.0
const AHEAD_TIME := 0.9
const WALKING := 3.0
const LEAPT := 200.0
const MOVES: Array[StringName] = [&"camera_pan_forward", &"camera_pan_backward", &"camera_pan_left", &"camera_pan_right"]

var follow := Follow.STILL:
	set(value):
		follow = value
		settle()
var _way := Vector2.ZERO
var _was := Vector3.INF
var _turning := false
var _turn_speed := 0.0
var _left_alone := 0.0
var _past := Vector3.ZERO
## The direction the walking keys go by. It stays while a key is held, or a camera coming round would bend the walk into a circle.
var _keys_yaw := 0.0


func _physics_process(delta: float) -> void:
	if not target:
		return
	var by_hand := deg_to_rad(rotate_speed_degrees) * delta * Input.get_axis(&"camera_rotate_right", &"camera_rotate_left")
	_yaw += by_hand
	_keys_yaw += by_hand
	_left_alone = HANDS_OFF if by_hand != 0.0 else maxf(_left_alone - delta, 0.0)
	_take_way(delta)
	if follow == Follow.TURN:
		_come_round(delta)
	elif follow == Follow.AHEAD and _way != Vector2.ZERO:
		var toward := _way.normalized().dot(Vector2(sin(_yaw), cos(_yaw)))
		var metres := lerpf(AHEAD_ACROSS, AHEAD_TOWARD, toward) if toward > 0.0 else lerpf(AHEAD_ACROSS, 0.0, -toward)
		_past = _past.lerp(Vector3(_way.x, 0.0, _way.y).normalized() * metres, 1.0 - exp(-delta / AHEAD_TIME))
	if not MOVES.any(func(move: StringName) -> bool: return Input.is_action_pressed(move)):
		_keys_yaw = _yaw
	frame()


## Which way the party goes, evened out over a third of a second. Standing still, it stays what it was.
func _take_way(delta: float) -> void:
	var here := target.global_position
	if _was.is_finite():
		var step := Vector2(here.x - _was.x, here.z - _was.z) / delta
		if step.length() > WALKING and step.length() < LEAPT:
			_way = step.normalized() if _way == Vector2.ZERO else _way.lerp(step.normalized(), 1.0 - exp(-delta / 0.33))
	_was = here


func _come_round(delta: float) -> void:
	var off := angle_difference(_yaw, atan2(-_way.x, -_way.y)) if _way != Vector2.ZERO else 0.0
	if absf(off) > deg_to_rad(TURN_FROM):
		_turning = true
	elif absf(off) < deg_to_rad(TURN_UNTIL):
		_turning = false
	var wanted := clampf(off * 2.0, -deg_to_rad(TURN_SPEED), deg_to_rad(TURN_SPEED)) if _turning and _left_alone <= 0.0 else 0.0
	_turn_speed = move_toward(_turn_speed, wanted, deg_to_rad(TURN_SPEED) * 2.0 * delta)
	_yaw += _turn_speed * delta


func settle() -> void:
	_way = Vector2.ZERO
	_was = Vector3.INF
	_turning = false
	_turn_speed = 0.0
	_past = Vector3.ZERO
	_keys_yaw = _yaw


func get_yaw() -> float:
	return _keys_yaw


func frame() -> void:
	global_position = _desired_position() + _past
	rotation = Vector3(-deg_to_rad(pitch_degrees), _yaw, 0.0)


func _unhandled_input(event: InputEvent) -> void:
	var step := int(event.is_action_pressed(&"camera_zoom_out")) - int(event.is_action_pressed(&"camera_zoom_in"))
	if step != 0:
		zoom_to(distance + step * zoom_step)


func zoom_to(d: float) -> void:
	distance = clampf(d, min_distance, max_distance)
	height = distance * _height_per_distance


## Tilts to this many degrees down, as far from the avatar as before.
func tilt_to(degrees: float) -> void:
	var reach := Vector2(distance, height).length()
	pitch_degrees = degrees
	var flat := cos(deg_to_rad(degrees))
	_height_per_distance = tan(deg_to_rad(degrees))
	min_distance = 80.0 * flat
	max_distance = 260.0 * flat
	zoom_step = 24.0 * flat
	zoom_to(reach * flat)


## Metres from the avatar.
func reach_to(metres: float) -> void:
	zoom_to(metres * cos(deg_to_rad(pitch_degrees)))
