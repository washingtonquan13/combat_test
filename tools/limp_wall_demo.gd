extends "res://tools/limp_throw_demo.gd"
## Recorded showcase - NOT a test. A living unit thrown at a wall by a
## thrower with ST 100: it flies limp to the wall, stops there, drops and
## gets up.


func _run() -> void:
	await _wait(1.0)
	await _boot_into_arena()
	_hero = PartyManager.leader
	_hero.set_base_stat(StatIds.DX, 16)
	_hero.set_base_stat(StatIds.ST, 100)
	SelectionManager.select(_hero)
	_origin = _hero.global_position
	_ahead = _hero.visual_forward()
	_right = _ahead.cross(Vector3.UP)

	# The arena's own props by the hero would stop a flight at its start.
	for prop in get_tree().get_nodes_in_group(MovableProp.GROUP):
		if prop.global_position.distance_to(_origin) < 5.0:
			prop.queue_free()
	var wall := CSGBox3D.new()
	wall.size = Vector3(7.0, 4.0, 0.5)
	wall.use_collision = true
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.45, 0.42, 0.38)
	wall.material = material
	WorldManager.spawn_parent().add_child(wall)
	wall.global_position = _at(-6.0, 0.0) + Vector3.UP * 2.0
	wall.look_at(wall.global_position + _ahead, Vector3.UP)
	await get_tree().physics_frame
	NavigationGrid.invalidate()

	var first: Unit = _friend(_at(-1.1, 0.5), 2000)
	var second: Unit = _friend(_at(-1.1, -0.5), 2000)
	second.definition.model_scene = MALE
	var third: Unit = _friend(_at(-1.1, 1.5), 2000)
	await _wait(1.5)

	var mid: Vector3 = _at(-3.5, 0.0) + Vector3.UP
	_say("ST 100. A friend thrown at the wall itself, chest high")
	_look(mid, 9.0)
	await _wait(2.5)
	_toss(first, _at(-5.75, 0.5) + Vector3.UP * 1.5)
	await _hold(mid, 9.0, 2.5)
	_say("The wall stops it; it drops and gets up")
	await _stood(first)
	await _watch(first, 1.0)

	_say("Higher up the wall, closer in")
	_look(mid, 6.5)
	await _wait(2.0)
	_toss(second, _at(-5.75, -0.5) + Vector3.UP * 3.0)
	await _hold(mid, 6.5, 2.5)
	await _stood(second)
	await _watch(second, 1.0)

	_say("At the wall from an angle")
	_look(mid, 9.0)
	await _wait(2.0)
	_toss(third, _at(-5.75, -2.5) + Vector3.UP * 1.5)
	await _hold(mid, 9.0, 2.5)
	await _stood(third)
	await _watch(third, 1.5)
	get_tree().quit()


func _hold(point: Vector3, distance: float, seconds: float) -> void:
	var left := seconds
	while left > 0.0:
		_look(point, distance)
		await get_tree().process_frame
		left -= get_process_delta_time()


## Aimed at a point on the wall's near face, as the cursor gives it.
func _toss(unit: Unit, at: Vector3) -> void:
	_hero.reset_turn_actions()
	var ability: ThrowAbility = ThrowAbility.bound_thing(_hero, unit)
	var result: Dictionary = await _hero.use_ability(ability, at)
	print("== in range %s, hit %s" % [result.in_range, result.hit])
