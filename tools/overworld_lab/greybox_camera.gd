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
