extends "res://tools/oil_barrel_demo.gd"
## Recorded showcase - NOT a test. A thrown crate is carried by physics
## from the release and stopped by what is in its way; a thrown healing
## potion breaks as an authored area heal; a fireball throws crates
## back; a fire bolt sets off a row of oil barrels, and the stranger the
## last blast catches holds the caster to account.

const POTION: ItemDefinition = preload("res://data/items/healing_potion.tres")

var _origin: Vector3
var _ahead: Vector3
var _right: Vector3


func _run() -> void:
	await _wait(1.0)
	await _boot_into_arena()
	_hero = PartyManager.leader
	_hero.set_base_stat(StatIds.DX, 16)
	_hero.set_base_stat(StatIds.ST, 16)
	SelectionManager.select(_hero)
	_origin = _hero.global_position
	_ahead = _hero.visual_forward()
	_right = _ahead.cross(Vector3.UP)

	# Everything is laid out before anything moves.
	var first: MovableProp = _prop(CRATE_PROP, _clear(_at(-1.2, 0.8)))
	var second: MovableProp = _prop(CRATE_PROP, _clear(_at(-1.2, -0.8)))
	var stack: Array[MovableProp] = [_prop(CRATE_PROP, _at(-6.0, -3.5)), _prop(CRATE_PROP, _at(-6.0, -3.5) + Vector3.UP * 1.5)]
	for big in stack:
		big.scale = Vector3.ONE * 1.4
		big.weight_lb = 600.0
		Breakable.of(big).hp = 999
	for crate: MovableProp in [first, second]:
		Breakable.of(crate).hp = 999
	await _wait(1.5)

	_look(_at(-4.0, 2.5), 9.0)
	_say("A thrown crate is let go at the speed that takes it to the aim point. Physics does the rest")
	await _wait(2.5)
	await _throw(first, _at(-7.0, 5.0))
	await _still(first, 8.0)
	await _wait(1.0)

	_look(_at(-4.5, -2.5), 9.0)
	_say("Thrown at the top of two heavy crates: it lands there and goes where physics takes it")
	await _wait(2.5)
	var top: AABB = stack[1].grid_aabb()
	await _throw(second, top.get_center() + Vector3.UP * (top.size.y * 0.5 + 0.1))
	await _still(second, 8.0)
	await _wait(1.5)

	var friend: Unit = _dummy(0.0, 0.0)
	friend.global_position = _at(-5.0, 0.5)
	friend.set_base_stat(StatIds.HP, 20)
	friend.set_pool(StatIds.HP, 6)
	_look(_at(-3.5, 0.3), 7.0)
	_say("A wounded friend: %d of 20 HP. A healing potion thrown at their feet" % friend.get_pool(StatIds.HP))
	await _wait(3.0)
	var bag := ItemContainer.new()
	var potions := ItemInstance.new(POTION)
	bag.add(potions)
	_hero.reset_turn_actions()
	await _hero.use_ability(ThrowAbility.bound(_hero, potions, bag), friend.global_position)
	await _until_idle(6.0)
	await _wait(1.0)
	_say("It breaks as an area heal, the same effect a spell uses: now %d of 20 HP" % friend.get_pool(StatIds.HP))
	await _wait(3.5)

	var middle: Vector3 = _at(-10.0, 4.0)
	var crates: Array[MovableProp] = []
	for offset: Vector2 in [Vector2(-1.2, 0.0), Vector2(1.2, 0.3), Vector2(0.1, 1.3), Vector2(0.2, -1.2)]:
		var crate: MovableProp = _prop(CRATE_PROP, middle + _ahead * offset.x + _right * offset.y)
		Breakable.of(crate).hp = 999
		crates.append(crate)
	_look(middle, 8.0)
	_say("A fireball into a pile of crates")
	await _wait(3.0)
	_hero.reset_turn_actions()
	_hero.set_pool(StatIds.FP, 30)
	await _hero.use_ability(FIREBALL, middle)
	_say("The blast throws them back. The shove is one more effect on the spell")
	await _wait(1.0)
	for crate in crates:
		await _still(crate, 6.0)
	await _wait(2.0)

	var row: Array[Breakable] = []
	for forward: float in [-8.0, -10.0, -12.0]:
		row.append(_barrel(_at(forward, -1.5)))
	var stranger: Unit = _dummy(0.0, 0.0)
	stranger.name = "Stranger"
	stranger.faction = &"neutral"
	stranger.set_base_stat(StatIds.HP, 60)
	stranger.set_pool(StatIds.HP, 60)
	stranger.global_position = _at(-13.3, -1.5)
	_look(_at(-10.5, -1.5), 8.0)
	_say("Three oil barrels and a stranger by the last. The stranger is not hostile")
	await _wait(3.5)
	_say("A fire bolt into the first barrel only")
	var tries := 0
	while is_instance_valid(row[0]) and row[0].is_alive() and tries < 3:
		tries += 1
		_hero.reset_turn_actions()
		_hero.set_pool(StatIds.FP, 30)
		await _hero.use_ability(FIRE_BOLT, row[0])
		await _hold(_at(-10.5, -1.5), 8.0, 0.4)
	if is_instance_valid(row[0]) and row[0].is_alive():
		print("== NOTE: three bolts missed; lit by hand in the hero's name")
		row[0].ignite(_hero)
	_say("Each blast is the barrel's own ability, and lights the fuse of the next")
	await _hold(_at(-10.5, -1.5), 8.0, 3.5)
	print("== (stranger hostile: %s, fighting: %s)" % [stranger.is_hostile_to(_hero), stranger.in_combat()])
	_say("The third blast caught the stranger. It counts as the caster's act: they are hostile now")
	await _hold(_at(-11.5, -1.5), 7.0, 5.0)
	get_tree().quit()


func _at(forward: float, side: float) -> Vector3:
	return _origin + _ahead * forward + _right * side


## Moves the camera's aim without turning it.
func _look(point: Vector3, distance: float) -> void:
	var camera: CRPGCamera = get_tree().root.find_children("*", "CRPGCamera", true, false)[0]
	if not _marker.is_inside_tree():
		WorldManager.spawn_parent().add_child(_marker)
	_marker.global_position = point
	camera.focus_target = _marker
	camera.target_anchor_offset = Vector3.ZERO
	camera.target_distance = distance


## Keeps the camera on a spot while something else (a fight starting)
## would take it.
func _hold(point: Vector3, distance: float, seconds: float) -> void:
	var left := seconds
	while left > 0.0:
		_look(point, distance)
		await get_tree().process_frame
		left -= get_process_delta_time()


## The nearest spot to `want` with no other prop within 1.6 m, searched
## outward in rings around the hero's start.
func _clear(want: Vector3) -> Vector3:
	var others: Array[Vector3] = []
	for node in get_tree().root.find_children("*", "Node3D", true, false):
		if node is MovableProp or Breakable.of(node) != null:
			others.append(node.global_position)
	var best: Vector3 = want
	for ring in range(0, 8):
		for step in range(0, 12):
			var spot: Vector3 = want + Vector3(cos(step * TAU / 12.0), 0.0, sin(step * TAU / 12.0)) * (ring * 0.5)
			if spot.distance_to(_origin) < 1.2:
				continue
			var free := true
			for other in others:
				if Vector2(other.x - spot.x, other.z - spot.z).length() < 1.6:
					free = false
			if free:
				print("== (crate put %.1f m from where it was asked)" % spot.distance_to(want))
				return spot
	return best


func _throw(prop: MovableProp, at: Vector3) -> void:
	_hero.reset_turn_actions()
	await _hero.use_ability(ThrowAbility.bound_thing(_hero, prop), at)
	await _until_idle(6.0)
	if not prop.is_moving() and prop.global_position.distance_to(at) > 3.0 and prop.global_position.distance_to(_origin) < 2.5:
		print("== NOTE: the throw was refused; let go by hand")
		prop.fly_to(at, prop.global_basis, _hero)


func _barrel(at: Vector3) -> Breakable:
	var prop: Node3D = OIL.instantiate()
	WorldManager.spawn_parent().add_child(prop)
	prop.global_position = at
	var breakable: Breakable = Breakable.of(prop)
	NavigationGrid.invalidate_region(prop, breakable.box())
	return breakable


func _prop(scene: PackedScene, at: Vector3) -> MovableProp:
	var prop: MovableProp = scene.instantiate()
	WorldManager.spawn_parent().add_child(prop)
	prop.global_position = at
	return prop


func _still(prop: MovableProp, limit: float) -> void:
	var waited := 0.0
	await get_tree().physics_frame
	while waited < limit and is_instance_valid(prop) and prop.is_moving():
		await get_tree().physics_frame
		waited += 1.0 / 60.0
