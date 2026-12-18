extends AiTestCase
## Prone lasts until the unit stands, which it does by itself at the start
## of its next turn for half its move (ProneBehavior), BG3's rule. Lying in
## ice it isn't knocked straight back down on that turn start - it gets
## up and can walk out - but a later turn start in the ice rolls again.


func wants_world() -> bool:
	return true


func run() -> void:
	var prone: StatusEffect = load("res://data/statuses/knocked_prone.tres")
	var ice: Surface = load("res://data/surfaces/ice.tres")

	# Out of a fight: RoundClock's quiet rounds are its turns. DX 3 fails
	# almost every roll to keep its feet.
	var clumsy: Unit = spawn_unit(&"player", 10, 3, 20, [melee()], Vector3(20.0, 0.0, 0.0))
	SurfaceManager.spawn(ice, clumsy.global_position, 2.0, clumsy)
	for i in 4:
		await get_tree().physics_frame
	var slipped: StatusEffect = _slipped(clumsy)
	check("stepping onto ice knocks a clumsy unit down", slipped != null)
	if slipped:
		RoundClock.tick()
		check("it is up after one quiet round, not re-rolled on it", not clumsy.has_status(slipped))
		var down_again: bool = false
		for i in 3:
			RoundClock.tick()
			down_again = down_again or clumsy.has_status(slipped)
		check("still in the ice, a later round can knock it down again", down_again)
	remove_spawned(clumsy)

	# In a fight: standing costs half the move.
	var saved_ai: Array[StringName] = CombatAi.ai_factions.duplicate()
	CombatAi.ai_factions = [] as Array[StringName]
	var a: Unit = spawn_unit(&"player", 12, 12, 20, [melee()], Vector3.ZERO)
	var foe: Unit = spawn_unit(&"enemy", 12, 12, 20, [melee()], Vector3(3.0, 0.0, 0.0))
	var fight: Encounter = CombatManager.start_combat([a, foe] as Array[Unit])
	await get_tree().process_frame
	await get_tree().process_frame
	var first: Unit = fight.current_unit
	var other: Unit = foe if first == a else a
	other.apply_status(prone)
	check("prone has no countdown", other.has_status(prone))
	CombatManager.end_turn(first)
	await get_tree().process_frame
	check("on its turn it gets up", fight.current_unit == other and not other.has_status(prone))
	check_equalf("for half its move", other.move_remaining, other.move_per_turn() * 0.5)
	check("and can act", not other.status_prevents_turn())

	CombatManager.end_combat(&"", fight)
	CombatAi.ai_factions = saved_ai
	free_spawned()


func _slipped(unit: Unit) -> StatusEffect:
	for effect in unit.active_statuses():
		if effect.status_name == "Slipped":
			return effect
	return null
