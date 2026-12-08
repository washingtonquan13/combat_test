extends AiTestCase
## Throw: one of the picked stack leaves the bag whether it hits or not,
## and lies where the throw was aimed; how far and how hard come from the
## thrower's ST and the item's weight.

const SWORD: ItemDefinition = preload("res://data/items/iron_sword.tres")


func run() -> void:
	var ada: Unit = spawn_unit(&"player", 10, 10, 20, [melee()], Vector3.ZERO)
	var foe: Unit = spawn_unit(&"enemy", 10, 10, 20, [melee()], Vector3(4, 0, 0))
	var bag := ItemContainer.new()
	var stack := ItemInstance.new(SWORD)
	stack.count = 2
	bag.add(stack)

	var throw: ThrowAbility = ThrowAbility.bound(ada, stack, bag)
	var row: AttackRow = throw.effects[0].row
	check("range is the thrower's ST against the weight", is_equal_approx(row.max_range,
			MovableProp.throw_distance(10, ada.basic_lift(), ThrowAbility.weight_of(stack)))
			and throw.targeting.max_range == row.max_range, str(row.max_range))
	check("a heavier thing hits harder", ThrowAbility.per_die(20.0, 20.0) > ThrowAbility.per_die(1.0, 20.0))
	check("the template itself is left alone", ThrowAbility.template().payload == null)

	var spot := Vector3(2, 0, 2)
	await ada.use_ability(throw, spot)
	check("one left the bag", stack.count == 1 and bag.items().has(stack), str(stack.count))
	var lying: Array = ada.get_parent().get_children().filter(func(n): return n is GroundItem)
	check("thrown at the ground, it lies on the spot", lying.size() == 1 and lying[0].instance.count == 1
			and not lying[0].in_flight and lying[0].visible
			and lying[0].global_position.distance_to(spot) < 0.1,
			str(lying.map(func(n): return n.global_position)))

	# The swing's recovery still holds the thrower for a moment.
	for _frame in 600:
		if ada.can_act():
			break
		await ada.get_tree().process_frame
	await ada.use_ability(ThrowAbility.bound(ada, stack, bag), foe)
	check("the last one empties the bag", not bag.items().has(stack))
	lying = ada.get_parent().get_children().filter(func(n): return n is GroundItem)
	check("thrown at a body, hit or miss, it lies by its feet", lying.size() == 2
			and lying[1].global_position.distance_to(foe.global_position) < 1.5)
	for item in lying:
		item.queue_free()
