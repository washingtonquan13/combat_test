extends AiTestCase
## A walk begun outside a fight stops where the walker stands once it is in
## one, and costs nothing: it was never a turn's move. A walk begun in the
## fight is still billed.


func run() -> void:
	var walker: Unit = spawn_unit(&"player", 10, 10, 10, [], Vector3.ZERO)
	var enemy: Unit = spawn_unit(&"enemy", 10, 10, 10, [], Vector3(0, 0, 12))
	var ordered: bool = walker.move_to(Vector3(8.0, 0.0, 0.0))
	for i in 5:
		await get_tree().physics_frame
	check("SETUP: walking before the fight", ordered and walker.is_moving())
	var roster: Array[Unit] = [walker, enemy]
	CombatManager.start_combat(roster)
	walker.reset_turn_actions()
	var budget: float = walker.move_remaining
	for i in 3:
		await get_tree().physics_frame
	check("the fight stops the walk", not walker.is_moving())
	check("and bills none of it", is_equal_approx(walker.move_remaining, budget),
		"%.2f of %.2f left" % [walker.move_remaining, budget])

	# Control: a walk ordered in the fight is billed.
	walker.move_to(walker.global_position + Vector3(2.0, 0.0, 0.0))
	for i in 10:
		await get_tree().physics_frame
	walker.stop_moving()
	check("a walk in the fight is billed", walker.move_remaining < budget - 0.1,
		"%.2f of %.2f left" % [walker.move_remaining, budget])
	enemy.take_damage(50)
	free_spawned()
