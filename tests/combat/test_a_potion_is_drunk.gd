extends AiTestCase
## Using a healing potion from the bag casts its ItemDefinition.use on the
## user and spends one copy, only when the cast starts (ItemUse).


func run() -> void:
	var unit: Unit = spawn_unit(&"player", 10, 10, 20, [melee()], Vector3.ZERO)
	await get_tree().process_frame
	unit.set_pool(StatIds.HP, 5)

	var potion: ItemDefinition = load("res://data/items/healing_potion.tres")
	var bag := ItemContainer.new()
	var stack := ItemInstance.new(potion, 2)
	bag.add(stack)

	var done := [false]
	unit.ability_used.connect(func(_a, _t, _r) -> void: done[0] = true)
	var went_off := ItemUse.use(unit, stack, bag)
	check("the potion's use goes off", went_off)
	check("one copy is spent", stack.count == 1, "count %d" % stack.count)
	for i in 300:
		if done[0]:
			break
		await get_tree().process_frame
	check("the cast finishes", done[0])
	check("the drinker is healed", unit.get_pool(StatIds.HP) > 5,
		"HP %d" % unit.get_pool(StatIds.HP))

	check("nobody to drink it: nothing is spent",
		not ItemUse.use(null, stack, bag) and stack.count == 1)
	free_spawned()
