extends AiTestCase
## Outside a fight the camera follows the selected unit (BG3). WASD lets
## go; a move order from that unit, or a new selection, picks it up again.
## A unit in another world never pulls it.


func run() -> void:
	var saved_camera: Camera3D = CameraDirector._tactical_camera
	var first := spawn_brute(0.0)
	var second := spawn_brute(6.0)
	var camera := CRPGCamera.new()
	_root.add_child(camera)

	SelectionManager.select(first)
	check("selecting a unit makes the camera follow it", camera.focus_target == first)

	Input.action_press("camera_pan_forward")
	camera._handle_anchor_movement_input(0.1)
	Input.action_release("camera_pan_forward")
	check("panning outside a fight lets go of it", camera.focus_target == null)
	first.movement_started.emit(first)
	check("a move order from the selected unit picks it up again", camera.focus_target == first)
	check("centred on it, with the pan dropped",
		camera.target_anchor_offset == Vector3.ZERO and camera.current_anchor_offset == Vector3.ZERO)

	SelectionManager.select(second)
	check("a new selection moves the camera to it", camera.focus_target == second)
	camera.focus_target = null
	first.movement_started.emit(first)
	check("a unit no longer selected does not pull the camera", camera.focus_target == null)

	# In a fight here turn order owns the camera; a selection does not
	# take it, and only this world's fight ending lets go.
	camera._on_turn_started(second)
	check("a turn here binds the camera to that unit", camera.focus_target == second)
	SelectionManager.select(first)
	check("a selection in a fight here does not take the camera", camera.focus_target == second)
	CombatManager.combat_ended_in_world.emit(World3D.new())
	check("a fight ending in another world does not let go", camera.focus_target == second)
	CombatManager.combat_ended_in_world.emit(camera.get_world_3d())
	await get_tree().process_frame
	check("this world's fight ending goes back to the selection", camera.focus_target == first)

	# A unit in another World3D is not this camera's to follow.
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	add_child(viewport)
	var elsewhere := spawn_brute(12.0)
	elsewhere.reparent(viewport)
	camera.focus_target = null
	SelectionManager.select(elsewhere)
	check("a selection in another world does not pull the camera", camera.focus_target == null)

	# A followed unit freed (travel, death) is let go where it stood.
	SelectionManager.select(second)
	SelectionManager.deselect_all()
	remove_spawned(second)
	await get_tree().process_frame
	check("a followed unit freed is let go where it stood",
		camera.focus_target == null and is_equal_approx(camera.current_anchor_offset.x, 6.0),
		"anchor %s" % camera.current_anchor_offset)

	viewport.queue_free()
	camera.queue_free()
	CameraDirector._tactical_camera = saved_camera
