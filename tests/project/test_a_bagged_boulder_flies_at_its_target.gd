extends AiTestCase
## A boulder thrown out of the bag by a strong thrower with Super Throw
## flies to the enemy it is thrown at and drops there, and its aim arc ends
## where it meets them.

const BOULDER: PackedScene = preload("res://systems/interaction_system/props/boulder.tscn")


func wants_world() -> bool:
	return true


func run() -> void:
	var world: Node = _spawn_parent()
	var bag: ItemContainer = PartyManager.inventory
	var ada: Unit = spawn_unit(&"player", 20, 18, 20, [melee()], Vector3(4, 0, 4))
	ada.set_advantage_level(AdvantageDatabase.find(&"super_throw"), 2)
	var gob: Unit = spawn_unit(&"enemy", 10, 10, 30, [melee()], Vector3(4, 0, 10))
	var boulder: MovableProp = BOULDER.instantiate()
	world.add_child(boulder)
	boulder.place_at(ada.global_position + Vector3(-1.5, 0, 0))
	while boulder.is_moving():
		await get_tree().physics_frame
	(load(GroundItem.PICK_UP_PATH) as InteractionOption).execute(ada, boulder)
	var item: ItemInstance = null
	for held in bag.items():
		if held.carried:
			item = held
	if item == null:
		check("a boulder picked up to throw", false)
		return
	var out: Array[MovableProp] = []
	var seen := func(node: Node) -> void:
		if node is MovableProp:
			out.append(node)
	world.child_entered_tree.connect(seen)
	for _frame in 600:
		if ada.can_act():
			break
		await get_tree().process_frame
	ada.has_attacked = false
	var throw: ThrowAbility = ThrowAbility.bound(ada, item, bag)
	var path: Dictionary = throw.flight_path(ada, gob)
	var last: Vector3 = path.points[path.points.size() - 1]
	check("the aim arc ends where it meets the enemy, not past or below them", not path.stopped
			and last.y > 0.5 and absf(last.z - gob.global_position.z) < 0.6, str(last))
	ada.use_ability(throw, gob)
	for _frame in 300:
		await get_tree().physics_frame
		if out.size() > 0 and is_instance_valid(out[0]) and not out[0].is_moving() and not out[0].in_flight:
			break
	world.child_entered_tree.disconnect(seen)
	var at: Vector3 = out[0].global_position if out.size() > 0 and is_instance_valid(out[0]) else ada.global_position
	var flat: float = Vector2(at.x - gob.global_position.x, at.z - gob.global_position.z).length()
	check("thrown, it flies to the enemy and drops by them, not at the thrower's feet or past them",
			out.size() == 1 and flat < 1.5 and at.z > ada.global_position.z + 4.0,
			"rests at %s, %.2f from the enemy" % [at, flat])
	# Nothing of it stays in the world for the next suite.
	for prop in out:
		if is_instance_valid(prop):
			prop.queue_free()
