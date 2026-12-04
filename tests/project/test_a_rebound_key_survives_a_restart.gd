extends AiTestCase
## A key rebound in Settings (GameSettings.bind) drives its action at
## once, shows on the hotbar, and comes back from user://settings.cfg on
## the next start.

const TEST_PATH := "user://test_settings.cfg"


func run() -> void:
	var real_path: String = GameSettings._path
	GameSettings._path = TEST_PATH
	var unit: Unit = spawn_unit(&"player", 10, 10, 20, [melee()], Vector3.ZERO)
	var dock: Control = load("res://ui/hotbar/dock.tscn").instantiate()
	add_child(dock)
	await get_tree().process_frame
	dock._show_unit(unit)
	await get_tree().process_frame

	var y := InputEventKey.new()
	y.physical_keycode = KEY_Y
	GameSettings.bind(&"hotbar_1", 0, y)
	check("the new key fires the action", InputMap.event_is_action(y, &"hotbar_1", true))
	var first: DockSlot = dock._hotkey_slots[0] if not dock._hotkey_slots.is_empty() else null
	check("the bar shows it", first != null and first.get_node("KeyLabel").text == "Y",
		"shows %s" % (first.get_node("KeyLabel").text if first else "no slot"))

	# A restart: the map back to project.godot's keys, then the file read.
	for action in GameSettings._defaults:
		GameSettings._set_events(action, GameSettings._defaults[action])
	check("(the restart forgot it)", not InputMap.event_is_action(y, &"hotbar_1", true))
	GameSettings.load_settings()
	check("it comes back from the file", InputMap.event_is_action(y, &"hotbar_1", true))

	GameSettings.reset_bindings()
	GameSettings._path = real_path
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_PATH))
	dock.queue_free()
	free_spawned()
