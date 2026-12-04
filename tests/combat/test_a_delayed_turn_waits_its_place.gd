extends AiTestCase
## Delay turn, Wrath of the Righteous style: before acting, a unit picks
## somebody later in the round and acts right after them, from then on.
## Not an extra turn, not a second status tick, not open to the last unit.


func wants_world() -> bool:
	return true


func run() -> void:
	var saved_ai: Array[StringName] = CombatAi.ai_factions.duplicate()
	CombatAi.ai_factions = [] as Array[StringName]

	var a: Unit = spawn_unit(&"player", 12, 12, 20, [melee()], Vector3.ZERO)
	var b: Unit = spawn_unit(&"player", 12, 12, 20, [melee()], Vector3(1.5, 0.0, 0.0))
	var foe: Unit = spawn_unit(&"enemy", 12, 12, 20, [melee()], Vector3(3.0, 0.0, 0.0))
	var roster: Array[Unit] = [a, b, foe]
	var fight: Encounter = CombatManager.start_combat(roster)
	await get_tree().process_frame
	await get_tree().process_frame

	var order: Array[Unit] = fight.turn_order.duplicate()
	var first: Unit = order[0]
	var second: Unit = order[1]
	var last: Unit = order[2]
	first.persistent_id = &"delay_test_first"
	var ticks: Array[int] = [0]
	first.status_ticked.connect(func(_u, _e): ticks[0] += 1)
	first.apply_status(load("res://data/statuses/weakened.tres"))

	first.spend_move(1.0)
	check("a unit that has moved cannot delay", not CombatManager.can_delay(first))
	first.reset_turn_actions()
	check("before acting it can wait for anyone after it",
		CombatManager.delay_targets(first) == ([second, last] as Array[Unit]))

	check("delaying behind the next unit is accepted", CombatManager.delay_turn(first, second))
	check("the wait is saved", fight.save_state()["waiting"] == ["delay_test_first"])
	await get_tree().process_frame
	check("the unit it waits for acts now", fight.current_unit == second)
	check("and it now stands right after them", fight.turn_order == ([second, first, last] as Array[Unit]))
	check("delaying out of the first slot is not a new round", fight.round_number == 1)

	CombatManager.end_turn(second)
	await get_tree().process_frame
	check("its turn comes right after", fight.current_unit == first)
	check("without a second status tick", ticks[0] == 0)

	CombatManager.end_turn(first)
	await get_tree().process_frame
	check("the last unit has nobody to wait for", not CombatManager.can_delay(last))

	CombatManager.end_turn(last)
	await get_tree().process_frame
	check("next round keeps the new order", fight.round_number == 2 and fight.current_unit == second)
	CombatManager.end_turn(second)
	await get_tree().process_frame
	check("and its next turn ticks once", fight.current_unit == first and ticks[0] == 1)

	if fight.is_running:
		fight.finish(&"")
	await get_tree().process_frame
	free_spawned()
	CombatAi.ai_factions = saved_ai
