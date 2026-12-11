extends AiTestCase
## Character mode (NWN2): V (camera_character_mode) binds a close view to
## the selected unit that a middle-mouse drag can pitch above the horizon;
## the normal view never looks up. Looking up over open ground, the ground
## pulls the camera in instead of lifting it back over the pivot. Leaving
## puts the normal zoom and yaw back. The mode cannot outlive its unit.
##
## In the fixture world, so has_control() is true and the keys and the drag
## go through _unhandled_input as the player's do.


func wants_world() -> bool:
	return true


func run() -> void:
	var saved_camera: Camera3D = CameraDirector._tactical_camera
	var unit := spawn_brute(0.0)
	var camera := CRPGCamera.new()
	WorldManager.spawn_parent().add_child(camera)
	SelectionManager.select(unit)
	camera.target_yaw = 30.0
	var normal_distance := camera.target_distance
	check("the fixture world gives the camera control", CameraDirector.has_control())

	_drag(camera, Vector2(0, -250))
	await _frames(30)
	check("the normal view never looks above the horizon",
		camera.current_pitch >= camera.min_pitch - 0.5, "pitch %.1f" % camera.current_pitch)
	check("V is a rebindable action",
		GameSettings.ACTIONS.any(func(row: Array) -> bool: return row[0] == &"camera_character_mode"))

	var blocker := UIScreen.new()
	blocker.blocks_input_below = true
	_root.add_child(blocker)
	UIStack.push(blocker)
	_press_v(camera)
	check("V is refused while a screen blocks input", not camera.character_mode)
	UIStack.pop(blocker)
	blocker.queue_free()

	_press_v(camera)
	check("V enters character mode on the selected unit",
		camera.character_mode and camera.focus_target == unit)

	# Drag up and to the left: 75 degrees up from the 15 down it starts at,
	# and 30 degrees of yaw.
	_drag(camera, Vector2(-100, -250))
	await _frames(60)
	var look := -camera.global_basis.z
	check("the drag looks up past the horizon, not lifted out of it",
		look.y > 0.7, "look.y %.2f" % look.y)
	check("looking up, the camera stays above the ground",
		camera.global_position.y > camera.collision_shape_radius - 0.01,
		"camera y %.2f" % camera.global_position.y)

	_press_v(camera)
	check("V again restores the normal zoom and the yaw from before the drag",
		not camera.character_mode and camera.target_distance == normal_distance
			and camera.target_yaw == 30.0, "yaw %.1f" % camera.target_yaw)
	await _frames(60)
	check("and the pitch follows the zoom again",
		absf(camera.current_pitch - camera._calculate_pitch_for_distance(camera.current_distance)) < 1.0,
		"pitch %.1f" % camera.current_pitch)

	# The unit freed while in the mode: the mode goes with it, and WASD
	# pans again.
	_press_v(camera)
	SelectionManager.deselect_all()
	remove_spawned(unit)
	await _frames(2)
	check("the bound unit freed leaves character mode",
		not camera.character_mode and camera.focus_target == null)
	var before := camera.target_anchor_offset
	Input.action_press("camera_pan_forward")
	camera._handle_anchor_movement_input(0.1)
	Input.action_release("camera_pan_forward")
	check("and WASD pans again", camera.target_anchor_offset != before)

	camera.queue_free()
	CameraDirector._tactical_camera = saved_camera


func _press_v(camera: CRPGCamera) -> void:
	var press := InputEventKey.new()
	press.physical_keycode = KEY_V
	press.pressed = true
	camera._unhandled_input(press)


func _drag(camera: CRPGCamera, relative: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.button_mask = MOUSE_BUTTON_MASK_MIDDLE
	motion.relative = relative
	camera._unhandled_input(motion)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame
