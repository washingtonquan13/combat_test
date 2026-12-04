extends "res://tools/item_layer_demo.gd"
## Recorded walkthrough of delay turn (d0c50829) — NOT a test. The hero
## goes first, clicks WAIT under their portrait, backs out with a right
## click, presses M, slides the ghost between the gaps on the initiative
## row and drops it after the last unit, so the hero acts there this round
## and the next. Then WAIT greys out because nobody is left to wait for.
## Enemy AI is off so the foes' turns are ended by the script and the
## order is easy to follow.
##
##   tools/render_movie.sh res://tools/delay_turn_demo.tscn recordings/delay_turn.avi

var _hero: Unit
var _fight: Encounter


func _run() -> void:
	await _wait(1.0)
	await _boot_into_arena()
	_hero = PartyManager.leader
	SelectionManager.select(_hero)
	var saved_ai: Array[StringName] = CombatAi.ai_factions.duplicate()
	CombatAi.ai_factions = [] as Array[StringName]
	await _wait(1.0)

	await _start_fight()
	if _fight and _fight.current_unit == _hero:
		await _wait_button_and_back_out()
		await _pick_with_m()
		await _play_round_out()
		await _greys_out_after_moving()

	CombatAi.ai_factions = saved_ai
	var total := _passed + _failed.size()
	_say("Done: %d/%d checks passed" % [_passed, total])
	print("DEMO RESULT: %d/%d passed" % [_passed, total])
	for f in _failed:
		print("  FAILED: ", f)
	await _wait(3.0)
	get_tree().quit()


func _start_fight() -> void:
	_say("A fight: the hero is fastest and goes first")
	_hero.set_base_stat(StatIds.DX, 18)
	_hero.set_base_stat(StatIds.HT, 18)
	var a: Unit = _fighter(&"enemy", 11, 7.0, -2.0, "Goblin A")
	var b: Unit = _fighter(&"enemy", 9, 8.0, 2.0, "Goblin B")
	_fight = CombatManager.start_combat([_hero, a, b] as Array[Unit])
	await _wait(2.5)
	_check("the hero is up first", _fight.current_unit == _hero)
	_say("Turn order: " + _order())
	await _wait(3.0)


func _wait_button_and_back_out() -> void:
	var wait_button: Button = _wait_button()
	_check("WAIT is on the HUD and usable", wait_button != null and wait_button.visible and not wait_button.disabled)
	if wait_button == null:
		return
	_say("Click WAIT under the hero's portrait: a ghost of the hero snaps to the gaps it can wait in")
	await _click(_center(wait_button))
	await _wait(2.5)
	_check("the row is picking", _row().is_picking_delay())
	_say("Right click backs out, nothing changes")
	await _click(_mouse + Vector2(0, -200), MOUSE_BUTTON_RIGHT)
	await _wait(1.5)
	_check("backed out, still the hero's turn", not _row().is_picking_delay() and _fight.current_unit == _hero)
	await _wait(1.0)


func _pick_with_m() -> void:
	_say("Press M (the delay_turn key) and pick who to act after")
	var press := InputEventAction.new()
	press.action = &"delay_turn"
	press.pressed = true
	Input.parse_input_event(press)
	await get_tree().process_frame
	var release := InputEventAction.new()
	release.action = &"delay_turn"
	Input.parse_input_event(release)
	await _wait(1.5)
	_check("M opened the pick", _row().is_picking_delay())
	var targets: Array[Unit] = CombatManager.delay_targets(_hero)
	var after: Unit = targets.back() if not targets.is_empty() else null
	if after == null:
		return
	var first: Unit = targets.front()
	_say("Slide along the row: the ghost snaps from gap to gap")
	await _glide(_gap_point(first), 0, 30)
	await _wait(1.5)
	await _glide(_gap_point(after), 0, 30)
	await _wait(1.0)
	_say("Drop it after %s, the last in the round" % _name(after))
	await _click(_gap_point(after))
	await _wait(2.0)
	_check("the hero now stands after them", _fight.turn_order.back() == _hero)
	_say("New order: " + _order())
	await _wait(3.0)


func _play_round_out() -> void:
	while _fight.current_unit != _hero:
		var unit: Unit = _fight.current_unit
		_say("%s's turn (enemy, ended by the script)" % _name(unit))
		await _wait(1.8)
		CombatManager.end_turn(unit)
		await _wait(0.8)
	_check("the hero acts last this round, still round 1", _fight.round_number == 1)
	_say("The hero's delayed turn: still round 1, no extra turn")
	await _wait(2.5)
	CombatManager.end_turn(_hero)
	await _wait(1.0)
	_check("round 2 keeps the new order", _fight.round_number == 2 and _fight.turn_order.back() == _hero)
	_say("Round 2 keeps it: " + _order())
	await _wait(3.0)
	while _fight.current_unit != _hero:
		var unit: Unit = _fight.current_unit
		_say("%s's turn" % _name(unit))
		await _wait(1.2)
		CombatManager.end_turn(unit)
		await _wait(0.8)


func _greys_out_after_moving() -> void:
	_say("Hero's turn again. The hero is last, so nobody is left to wait for")
	await _wait(2.5)
	var wait_button: Button = _wait_button()
	_check("WAIT is greyed for the last unit", wait_button != null and wait_button.disabled)
	await _wait(2.0)


func _order() -> String:
	var names: Array[String] = []
	for unit in _fight.turn_order:
		names.append(_name(unit))
	return " > ".join(names)


## Log names carry BBCode colour tags; the caption is a plain Label.
func _name(unit: Unit) -> String:
	var plain := RegEx.create_from_string("\\[[^\\]]*\\]")
	return plain.sub(LogFormat.unit_name(unit), "", true)


func _say(text: String) -> void:
	super._say(text)
	_caption.get_parent().position = Vector2(20, 360)


## A point in the gap after `unit`, in the strip the ghost hangs in.
func _gap_point(unit: Unit) -> Vector2:
	var slot: Control = _row()._slots[unit]
	var rect: Rect2 = slot.get_global_rect()
	return Vector2(rect.end.x + 2.0, rect.end.y + 30.0)


func _row() -> Node:
	return get_tree().get_first_node_in_group(&"initiative_row")


func _wait_button() -> Button:
	return get_tree().root.find_child("DelayTurnButton", true, false) as Button


func _fighter(faction: StringName, speed_stat: int, forward: float, side: float, label: String) -> Unit:
	var unit: Unit = load("res://systems/unit_system/unit.tscn").instantiate()
	var definition := UnitDefinition.new()
	definition.model_scene = load("res://scenes/character_models/placeholder_model.tscn")
	unit.definition = definition
	WorldManager.spawn_parent().add_child(unit)
	unit.name = label
	unit.faction = faction
	unit.set_base_stat(StatIds.DX, speed_stat)
	unit.set_base_stat(StatIds.HT, speed_stat)
	unit.set_base_stat(StatIds.HP, 60)
	unit.set_pool(StatIds.HP, 60)
	var right: Vector3 = _hero.visual_forward().cross(Vector3.UP)
	unit.global_position = _hero.global_position + _hero.visual_forward() * forward + right * side
	unit.reset_turn_actions()
	return unit
