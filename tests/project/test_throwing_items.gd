extends AiTestCase
## Throw: one of the picked stack leaves the bag whether it hits or not,
## and lies where the throw was aimed; how far and how hard come from the
## thrower's ST and the item's weight.

const SWORD: ItemDefinition = preload("res://data/items/iron_sword.tres")
const POTION: ItemDefinition = preload("res://data/items/healing_potion.tres")
const AXE: ItemDefinition = preload("res://data/items/throwing_axe.tres")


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

	await _free_to_act(ada)
	await ada.use_ability(ThrowAbility.bound(ada, stack, bag), foe)
	check("the last one empties the bag", not bag.items().has(stack))
	lying = ada.get_parent().get_children().filter(func(n): return n is GroundItem)
	check("thrown at a body, hit or miss, it lies by its feet", lying.size() == 2
			and lying[1].global_position.distance_to(foe.global_position) < 1.5)
	for item in lying:
		item.queue_free()

	# A weapon made for throwing: its own row, out of the hand.
	var main: EquipSlot.Slot = EquipSlot.hand_slot(ada.active_weapon_set, false)
	var axe := ItemInstance.new(AXE)
	ada.equip_item(main, axe)
	check("its Throw is no attack of its own", ada.combat_abilities().all(
			func(a): return CharacterCombatMath.gear_effect(a) == null or CharacterCombatMath.gear_effect(a).row.label != "Throw"))
	check("in hand comes first in the picker", ThrowAbility.in_hand(ada) == [axe])
	var hurl: ThrowAbility = ThrowAbility.bound(ada, axe, null)
	var own: AttackRow = hurl.effects[0].row
	check("it is thrown with its own numbers", own.max_range == 20.0 and own.acc == 2
			and own.to_hit_bonus == 0 and own.wound_type == DamageResolver.WoundType.CUTTING, str(own.max_range))
	check("the AI is offered the same throw each time", ThrowAbility.held(ada).size() == 1
			and ThrowAbility.held(ada)[0] == ThrowAbility.held(ada)[0])
	await _free_to_act(ada)
	await ada.use_ability(hurl, foe)
	lying = ada.get_parent().get_children().filter(func(n): return n is GroundItem and not n.is_queued_for_deletion())
	check("thrown, it leaves the hand and lies there", ada.get_equipped_item(main) == null
			and lying.size() == 1 and lying[0].instance == axe)
	for item in lying:
		item.queue_free()

	# One that breaks: its use goes off on whoever stands where it lands.
	var friend: Unit = spawn_unit(&"player", 10, 10, 20, [melee()], Vector3(0, 0, 4))
	var far: Unit = spawn_unit(&"player", 10, 10, 20, [melee()], Vector3(0, 0, 9))
	for hurt in [friend, far, foe]:
		hurt.set_pool(StatIds.HP, 5)
	var potions := ItemInstance.new(POTION)
	potions.count = 2
	bag.add(potions)
	var lob: ThrowAbility = ThrowAbility.bound(ada, potions, bag)
	check("a potion is aimed at the ground and rolls nothing", lob.targeting is AreaTargeting
			and not lob.requires_to_hit and not lob.targeting.is_valid_target(ada, friend))
	await _free_to_act(ada)
	await ada.use_ability(lob, friend.global_position)
	check("it heals who it lands on and no one further off", friend.get_pool(StatIds.HP) > 5
			and far.get_pool(StatIds.HP) == 5, "%d / %d" % [friend.get_pool(StatIds.HP), far.get_pool(StatIds.HP)])
	await ada.get_tree().process_frame
	lying = ada.get_parent().get_children().filter(func(n): return n is GroundItem and not n.is_queued_for_deletion())
	check("one is spent and nothing is left lying", potions.count == 1 and lying.is_empty())
	await _free_to_act(ada)
	await ada.use_ability(ThrowAbility.bound(ada, potions, bag), foe.global_position)
	check("a foe it lands on is healed as well", foe.get_pool(StatIds.HP) > 5, str(foe.get_pool(StatIds.HP)))
	# The throws at the foe started a fight; the next suite must not inherit it.
	CombatManager.end_combat(&"")


## Waits out the last throw's recovery and, in the fight a throw at the
## foe starts, for the thrower's turn with its attack unspent.
func _free_to_act(unit: Unit) -> void:
	for _frame in 1200:
		if unit.can_act() and (not unit.in_combat() or unit.is_my_turn()):
			break
		await unit.get_tree().process_frame
	unit.has_attacked = false
