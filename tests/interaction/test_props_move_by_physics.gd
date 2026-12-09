extends AiTestCase
## A movable prop is handed to physics once it is set down or shoved
## (MovableProp.let_go): it falls, slides or is blown back, and is a still
## obstacle again only where it truly lies still.

const CRATE: PackedScene = preload("res://systems/interaction_system/props/crate.tscn")


func run() -> void:
	# Set down on the flat it stays, and is solid again once it is still.
	var flat: MovableProp = _crate(Vector3(0, 0, 0))
	check("just set down, physics has it and it is off its layer", flat.is_moving() and flat.collision_layer == 0)
	check("a moving prop can't be picked up", flat.in_flight)
	await _until_still(flat, 3.0)
	check("on the flat it lies still where it was put", not flat.is_moving()
		and Vector2(flat.global_position.x, flat.global_position.z).length() < 0.1, str(flat.global_position))
	check("still, it is a solid obstacle again", flat.collision_layer != 0 and not flat.in_flight)
	var rest_y: float = flat.global_position.y

	# Let go in the air it comes down: it never stops with nothing under it.
	var dropped: MovableProp = _crate(Vector3(6, 4, 0))
	await _until_still(dropped, 5.0)
	check("let go 4 m up, it ends on the floor", not dropped.is_moving()
		and absf(dropped.global_position.y - rest_y) < 0.6, str(dropped.global_position))

	# On a steep ramp it goes to the bottom, however long that takes.
	_ramp(Vector3(20, 0, 0))
	var sliding: MovableProp = _crate(Vector3(20, 3.2, 0))
	await _until_still(sliding, 8.0)
	check("on a steep ramp it ends at the foot, not part way", not sliding.is_moving()
		and sliding.global_position.y < 1.0, str(sliding.global_position))

	# A blast throws it back: a light one far and no faster than the cap,
	# a heavy one hardly at all.
	var light: MovableProp = _crate(Vector3(-10, 0, 0))
	var heavy: MovableProp = _crate(Vector3(-10, 0, 10))
	heavy.weight_lb = 600.0
	await _until_still(light, 3.0)
	await _until_still(heavy, 3.0)
	var light_from: Vector3 = light.global_position
	var heavy_from: Vector3 = heavy.global_position
	# Light enough that only the cap holds it back.
	light.weight_lb = 5.0
	light.shove_from(light_from + Vector3(1.0, 0, 0), 4.0)
	heavy.shove_from(heavy_from + Vector3(1.0, 0, 0), 4.0)
	check("a turn would wait on it", MovableProp.moving_with(light) != null)
	var fastest: float = 0.0
	var last: Vector3 = light.global_position
	for i in 10:
		await get_tree().physics_frame
		fastest = maxf(fastest, light.global_position.distance_to(last) * Engine.physics_ticks_per_second)
		last = light.global_position

	# Saved while it moves, it carries on after loading.
	var saved: Dictionary = light.save_state()
	var loaded: MovableProp = CRATE.instantiate()
	loaded.load_state(saved)
	_root.add_child(loaded)
	loaded.global_position += Vector3(0, 0, -20)
	await get_tree().physics_frame
	await get_tree().physics_frame
	check("saved mid-move, it is still moving after a load", saved.has("moving") and loaded.is_moving(), str(saved.get("moving")))

	await _until_still(light, 6.0)
	await _until_still(heavy, 6.0)
	await _until_still(loaded, 6.0)
	var light_went: float = light_from.x - light.global_position.x
	var heavy_went: float = heavy_from.distance_to(heavy.global_position)
	check("the blast threw the light crate back", light_went > 1.0, "%.2f m" % light_went)
	check("no faster than the shove cap", fastest <= MovableProp.SHOVE_MAX_SPEED + 0.5, "%.2f m/s" % fastest)
	check("the heavy one hardly moved", heavy_went < light_went * 0.25, "%.2f m vs %.2f m" % [heavy_went, light_went])
	check("nothing is left moving", MovableProp.moving_with(light) == null)

	# A fight's turn does not move on while one is still moving.
	var saved_ai: Array[StringName] = CombatAi.ai_factions.duplicate()
	CombatAi.ai_factions = [] as Array[StringName]
	var a: Unit = spawn_unit(&"player", 12, 12, 20, [melee()], Vector3(0, 0, 30))
	var b: Unit = spawn_unit(&"enemy", 12, 12, 20, [melee()], Vector3(3, 0, 30))
	var fight: Encounter = CombatManager.start_combat([a, b] as Array[Unit])
	await get_tree().process_frame
	await get_tree().process_frame
	var acting: Unit = fight.current_unit
	light.shove_from(light.global_position + Vector3(1.0, 0, 0), 4.0)
	fight.end_turn()
	await get_tree().process_frame
	await get_tree().process_frame
	check("the turn waits while a prop is moving", light.is_moving() and fight.current_unit == acting)
	await _until_still(light, 6.0)
	await get_tree().process_frame
	await get_tree().process_frame
	check("and moves on once it lies still", fight.current_unit != acting)
	if fight.is_running:
		fight.finish(&"")
	await get_tree().process_frame
	CombatAi.ai_factions = saved_ai

	# Off the edge of the level it is removed.
	var lost: MovableProp = _crate(Vector3(260, 0, 0))
	await _until_still(lost, 10.0)
	check("one that falls out of the level is removed", not is_instance_valid(lost) or not lost.is_inside_tree())

	for prop in [flat, dropped, sliding, light, heavy, loaded]:
		prop.queue_free()
	free_spawned()


func _crate(at: Vector3) -> MovableProp:
	var crate: MovableProp = CRATE.instantiate()
	crate.position = at
	_root.add_child(crate)
	crate.place_at(at)
	return crate


## A 50 degree ramp, 4 m high, falling toward -x from `at`.
func _ramp(at: Vector3) -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(8.0, 0.4, 3.0)
	shape.shape = box
	body.add_child(shape)
	_root.add_child(body)
	body.global_transform = Transform3D(Basis(Vector3(0, 0, 1), deg_to_rad(50.0)), at + Vector3(-1.5, 1.2, 0))


func _until_still(prop: MovableProp, seconds: float) -> void:
	var frames: int = int(seconds * Engine.physics_ticks_per_second)
	while frames > 0 and is_instance_valid(prop) and prop.is_inside_tree() and prop.is_moving():
		await get_tree().physics_frame
		frames -= 1
