extends AiTestCase
## Throw: one of the picked stack leaves the bag whether it hits or not,
## and lies where the throw was aimed; how far and how hard come from the
## thrower's ST and the item's weight.

const SWORD: ItemDefinition = preload("res://data/items/iron_sword.tres")
const POTION: ItemDefinition = preload("res://data/items/healing_potion.tres")
const CRATE: PackedScene = preload("res://systems/interaction_system/props/crate.tscn")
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
			MovableProp.throw_distance(10, ada.basic_lift(), stack.weight()))
			and throw.targeting.max_range == row.max_range, str(row.max_range))
	check("it is thrown at plain skill, no penalty", row.to_hit_bonus == 0, str(row.to_hit_bonus))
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

	# From the world: an item lying there, and a crate, without the bag.
	CombatManager.end_combat(&"")
	await _free_to_act(ada)
	var world: Node = ada.get_parent()
	var near: GroundItem = GroundItem.spawn(ItemInstance.new(SWORD), world, Vector3(1, 0, 0))
	var out: GroundItem = GroundItem.spawn(ItemInstance.new(SWORD), world, Vector3(8, 0, 0))
	var verb: InteractionOption = load(GroundItem.THROW_PATH)
	check("an item on the ground and a crate offer Throw", near.get_interactions(ada).has(verb))
	check("out of arm's reach is refused", ThrowAbility.refusal_for_thing(ada, out) != ""
			and ThrowAbility.bound_thing(ada, out).out_of_ammo(ada)
			and ThrowAbility.refusal_for_thing(ada, near) == "")
	var aim := Vector3(-3, 0, 2)
	var held_before: int = bag.items().size()
	await ada.use_ability(ThrowAbility.bound_thing(ada, near), aim)
	await ada.get_tree().process_frame
	lying = world.get_children().filter(func(n): return n is GroundItem and not n.is_queued_for_deletion() and n != out)
	check("thrown from the ground it lies where aimed, never in the bag", lying.size() == 1
			and lying[0] != near and lying[0].global_position.distance_to(aim) < 0.1 and bag.items().size() == held_before,
			str(lying.size()))
	var crate: MovableProp = CRATE.instantiate()
	world.add_child(crate)
	crate.global_position = Vector3(0, 0, -1.5)
	crate.weight_lb = 10.0
	var heave: ThrowAbility = ThrowAbility.bound_thing(ada, crate)
	var load_lb: float = StashComponent.find_on(crate).weight() if StashComponent.find_on(crate) else 0.0
	check("a crate is thrown at its own weight and what it holds", crate.get_interactions(ada).has(verb)
			and is_equal_approx(crate.weight(), 10.0 + load_lb)
			and is_equal_approx(heave.effects[0].row.max_range, MovableProp.throw_distance(10, ada.basic_lift(), 10.0 + load_lb)))
	var stone := ItemInstance.new(load("res://data/items/greatsword.tres"))
	if StashComponent.find_on(crate) and StashComponent.find_on(crate).put(stone):
		check("what is put in it makes it heavier", is_equal_approx(crate.weight(), 10.0 + load_lb + stone.weight()),
				"%s lb" % crate.weight())
		StashComponent.find_on(crate).inventory.get_container().remove(stone)
	crate.weight_lb = ada.basic_lift() * 3.0
	check("one too heavy to lift is refused", ThrowAbility.refusal_for_thing(ada, crate) == "Too heavy to throw.")
	crate.weight_lb = 10.0
	await _free_to_act(ada)
	# The hotbar picker's world click: on the crate it picks it, on nothing
	# it only ends the picking.
	var picking := ThrowPickIntent.new()
	picking.thrower = ada
	var over := Cursor.new()
	AbilityManager.disarm()
	check("a click on nothing while picking is claimed and arms nothing",
			picking.handle_left_click(null, over) and AbilityManager.armed_ability == null)
	over.interactable = crate
	picking.handle_left_click(null, over)
	var picked: ThrowAbility = AbilityManager.armed_ability as ThrowAbility
	check("a click on the crate while picking arms Throw with it", picked != null and picked.thing == crate)
	AbilityManager.disarm()
	# Physics carries it, turning over: its middle first touches down
	# where it was aimed, give or take its own size.
	var touched: Array[Vector3] = []
	crate.landed.connect(func() -> void: touched.append(crate.grid_aabb().get_center()), CONNECT_ONE_SHOT)
	await ada.use_ability(heave, aim + Vector3(0, 0, -4))
	for _frame in 600:
		if not touched.is_empty():
			break
		await ada.get_tree().physics_frame
	check("thrown, physics brings it down where it was aimed", not touched.is_empty()
			and Vector2(touched[0].x - aim.x, touched[0].z - (aim.z - 4)).length() < 0.5,
			"%s, aimed at %s" % [touched, aim + Vector3(0, 0, -4)])
	for _frame in 600:
		if not crate.in_flight:
			break
		await ada.get_tree().physics_frame
	# A thrown crate takes what it deals, and a long drop hurts it.
	var wood: Breakable = Breakable.of(crate)
	wood.max_hp = 200
	wood.hp = 200
	var hard := func() -> bool: return SystemLog.lines.any(func(line: String) -> bool: return line.contains("lands hard"))
	for _frame in 240:
		if hard.call():
			break
		await ada.get_tree().process_frame
	check("a thrown crate lands hard", hard.call())
	wood.hp = wood.full_hp()
	ThrowAbility._strike_thrown(crate, ada, 20)
	check("and is hurt by its own landing", wood.hp < wood.full_hp(), str(wood.hp))
	wood.hp = wood.full_hp()
	ArcFlight.take_fall(crate, 2.0)
	check("a short drop does nothing to it", wood.hp == wood.full_hp())
	wood.dr = 0
	ArcFlight.take_fall(crate, 12.0)
	check("a long one hurts it", wood.hp < wood.full_hp(), str(wood.hp))
	if is_instance_valid(crate):
		crate.queue_free()
	out.queue_free()

	# A living unit is thrown by its weight, and is hurt landing.
	await _free_to_act(ada)
	var imp: Unit = spawn_unit(&"player", 4, 10, 20, [melee()], Vector3(0, 0, 1.2))
	check("a body too heavy is refused, a light one offers Throw",
			ThrowAbility.refusal_for_thing(ada, foe) != "" and imp.get_interactions(ada).has(verb)
			and not ada.get_interactions(ada).has(verb) and ThrowAbility.refusal_for_thing(ada, imp) == "",
			ThrowAbility.refusal_for_thing(ada, imp))
	var hp_before: int = imp.get_pool(StatIds.HP)
	var to := Vector3(-3, 0, 0)
	await ada.use_ability(ThrowAbility.bound_thing(ada, imp), to)
	var down := func() -> bool: return SystemLog.lines.any(func(line: String) -> bool: return line.contains("lands hard (") and line.contains("takes"))
	for _frame in 600:
		if down.call():
			break
		await ada.get_tree().process_frame
	check("its landing is counted against it", down.call())
	check("it lies where it landed until it has got up", imp.is_busy() or imp.get_node_or_null("CharacterModel") == null)
	for _frame in 1200:
		if not imp.is_busy():
			break
		await ada.get_tree().process_frame
	ThrowAbility._strike_unit(imp, ada, 20)
	check("thrown, it lands by where it was aimed", Vector2(imp.global_position.x - to.x, imp.global_position.z - to.z).length() < 1.0
			and not imp.is_busy(), str(imp.global_position))
	check("and is hurt landing", imp.get_pool(StatIds.HP) < hp_before, str(imp.get_pool(StatIds.HP)))
	imp.queue_free()
	for item in lying:
		item.queue_free()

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
