extends "res://tools/aoe_shell_demo.gd"
## Recorded showcase of the three breaths cast on level ground, to see
## their volumes come down to the floor - NOT a test.


func _run() -> void:
	await _wait(1.0)
	await _boot_into_arena()
	_hero = PartyManager.leader
	SelectionManager.select(_hero)
	var fwd: Vector3 = _spot(-7.0, 0.0) - _hero.global_position
	fwd.y = 0.0
	fwd = fwd.normalized()
	var enemy: Unit = _nearest_enemy()
	if enemy:
		enemy.global_position = _hero.global_position + fwd * 5.0
	_frame(_hero.global_position + fwd * 3.5, 9.0)
	await _wait(1.5)
	for path: String in ["fire_breath", "frost_breath", "lightning_breath"]:
		var breath: Ability = load("res://data/abilities/%s.tres" % path)
		_say(breath.ability_name)
		print("cast ", path, " ", await _hero.use_ability(breath, _hero.global_position + fwd * 6.0))
		await _wait(4.0)
	get_tree().quit()
