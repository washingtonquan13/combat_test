extends "res://tools/item_layer_demo.gd"
## Recorded walkthrough of a talking NPC on the map - NOT a test. Boots a
## new game, leaves the quarry for the overworld, walks the party's icon
## from the quarry door to the Placeholder, presses Space, and talks
## through the band with the same keys a player uses (1-9, Space).

## Menu rows to pick, in order, by their text: asked rows drop off the
## menu, so a row's number moves.
const PICKS: Array[String] = ["Who are you", "What's in the quarry", "unfinished",
	"walk through you", "full release"]
const WHEEL: String = "res://systems/dialogue_system/skill_check_wheel_popup.gd"


func _run() -> void:
	await _wait(1.0)
	await _boot_into_arena()
	_say("Leave the quarry for the map")
	WorldManager.travel_area(&"overworld")
	await WorldManager.world_focused
	await _wait(2.5)
	var npc: OverworldNpc = get_tree().get_first_node_in_group(OverworldNpc.GROUP)
	var avatar: OverworldAvatar = _active_avatar()
	_check("on the map, with the Placeholder there", npc != null and avatar != null)
	if npc == null or avatar == null:
		_finish()
		return

	_say("Walk over to the green icon by the quarry door")
	var held: StringName = &""
	var t := 0.0
	while _flat(avatar.global_position - npc.global_position).length() > 5.0 and t < 15.0:
		var want := _best_action(avatar, npc.global_position)
		if want != held:
			if held != &"":
				Input.action_release(held)
			Input.action_press(want)
			held = want
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
	if held != &"":
		Input.action_release(held)
	await _wait(1.5)

	_say("Space: talk")
	var press := InputEventAction.new()
	press.action = &"interact"
	press.pressed = true
	Input.parse_input_event(press)
	await get_tree().process_frame
	var release := InputEventAction.new()
	release.action = &"interact"
	Input.parse_input_event(release)
	await _wait(0.5)
	var c: Conversation = Conversations.current
	_check("a talk opened in the map band", c != null and c.presentation == &"map_talk")
	if c == null:
		_finish()
		return
	_say("")

	var panel: MapTalkPanel = get_tree().root.find_child("MapTalkPanel", true, false)
	var picks := PICKS.duplicate()
	var steps := 0
	while not c.ended and steps < 70:
		steps += 1
		await _wait(2.2)
		if c.ended:
			break
		var wheel_button := _wheel_button()
		if wheel_button:
			await _click(_center(wheel_button))
			continue
		var rows: PackedStringArray = (panel.get_node("%ChoicesText") as RichTextLabel) 			.get_parsed_text().split("
", false)
		var row := -1
		if panel._current_ids.size() > 1:
			while row < 0 and not picks.is_empty():
				for i in rows.size():
					if rows[i].contains(picks[0]):
						row = i
						break
				if row < 0:
					picks.pop_front()
		if row >= 0:
			picks.pop_front()
			_key(KEY_1 + row)
		else:
			_key(KEY_SPACE)
	await _wait(1.0)
	_check("the talk ended and the band closed", c.ended and not panel.visible)
	_say("Back on the map")
	await _wait(2.0)
	_finish()


func _finish() -> void:
	print("DEMO DONE: %d passed, %d failed %s" % [_passed, _failed.size(), _failed])
	get_tree().quit()


## The odds wheel's Roll or Continue button, while it is showing.
func _wheel_button() -> Button:
	for n in get_tree().root.find_children("*", "Control", true, false):
		if n.get_script() and n.get_script().resource_path == WHEEL and n.is_visible_in_tree():
			var b: Button = n._continue_button
			if b and b.is_visible_in_tree():
				return b
	return null


func _key(code: Key) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = true
	Input.parse_input_event(e)
	await get_tree().process_frame
	var up := e.duplicate()
	up.pressed = false
	Input.parse_input_event(up)


func _active_avatar() -> OverworldAvatar:
	for n in get_tree().root.find_children("*", "OverworldAvatar", true, false):
		if (n as OverworldAvatar).active:
			return n
	return null


func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)


## The walk key whose camera-relative direction points most at `to`.
func _best_action(avatar: OverworldAvatar, to: Vector3) -> StringName:
	var yaw: float = avatar.camera.get_yaw() if avatar.camera else 0.0
	var basis := Basis(Vector3.UP, yaw)
	var dir := _flat(to - avatar.global_position).normalized()
	var keys := {&"camera_pan_forward": Vector3(0, 0, -1), &"camera_pan_backward": Vector3(0, 0, 1),
		&"camera_pan_left": Vector3(-1, 0, 0), &"camera_pan_right": Vector3(1, 0, 0)}
	var best: StringName = &""
	var best_dot := -2.0
	for k in keys:
		var d: float = (basis * keys[k]).dot(dir)
		if d > best_dot:
			best_dot = d
			best = k
	return best
