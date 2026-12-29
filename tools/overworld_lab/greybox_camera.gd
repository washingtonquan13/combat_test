extends OverworldCamera
## The overworld's camera for the greybox bench, which is no world of WorldManager's, so no game mode is asked.

func _physics_process(delta: float) -> void:
	if not target:
		return
	_yaw += deg_to_rad(rotate_speed_degrees) * delta * Input.get_axis(&"camera_rotate_right", &"camera_rotate_left")
	frame()


func frame() -> void:
	global_position = _desired_position()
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
