extends AiTestCase
## Water Blade (ConjureWeaponEffect + EndConjuredWeaponBehavior): cast, a
## sword of water is in the main hand and what was there waits in the
## party bag. It cuts through armour (divisor 2). It never leaves the hand:
## no drag, no grid takes it, no throw, no verbs. Dismissed, or with the
## caster out of FP, it is gone and the old weapon is back in the hand.

const BLADE: Ability = preload("res://data/abilities/water_blade.tres")
const UPKEEP: StatusEffect = preload("res://data/statuses/water_blade.tres")
const ITEM = preload("res://systems/inventory_system/item.tscn")
const MAIN := EquipSlot.Slot.SET_1_MAIN_HAND


func run() -> void:
	var caster: Unit = spawn_unit(&"player", 10, 12, 20, [melee()], Vector3.ZERO)
	PartyManager.add_member(caster)
	var sword := ItemInstance.new(load("res://data/items/iron_sword.tres"))
	caster.equip_item(MAIN, sword)
	caster.set_pool(StatIds.FP, 30)
	var fp: int = caster.get_pool(StatIds.FP)

	# Cast: the blade in hand, the sword in the bag.
	await caster.use_ability(BLADE, caster)
	var blade: ItemInstance = caster.get_equipped_item(MAIN)
	check("casting puts the Water Blade in the main hand", _is_blade(blade), _name(blade))
	check("the sword waits in the party bag", PartyManager.inventory.has_instance(sword))
	check("the caster keeps it up", caster.has_status(UPKEEP))
	check("it costs 2 FP to cast", caster.get_pool(StatIds.FP) == fp - 2, "FP %d -> %d" % [fp, caster.get_pool(StatIds.FP)])

	# Armour-piercing.
	var swing: Ability = caster.combat_abilities()[0]
	var row: AttackRow = swing.effects[0].row_for(caster.character)
	check("its swing cuts at armour divisor 2", row.armor_divisor == 2.0 and row.wound_type == DamageResolver.WoundType.CUTTING,
		"divisor %s" % row.armor_divisor)

	# It never leaves the hand.
	var widget: Item = ITEM.instantiate()
	_root.add_child(widget)
	widget.instance = blade
	check("it can't be dragged", widget._get_drag_data(Vector2.ZERO) == null)
	check("it has no verbs (drop, throw, give)", widget.get_interactions(caster).is_empty())
	widget.queue_free()
	var chest := ItemContainer.new(8, 8)
	check("no grid takes it (bag, chest, stash, shop)", not chest.place(blade, Vector2i.ZERO)
		and not PartyManager.inventory.place(blade, Vector2i.ZERO))
	check("it can't be thrown", ThrowAbility.refusal_for(caster, blade) != "")

	# Dismissed: the sword is back, the blade nowhere.
	caster.remove_status(UPKEEP, true)
	_check_gone(caster, sword, "dismissed")

	# Out of FP: the minute's charge can't be paid and it ends the same.
	for i in 180:   # the first cast's animation plays out
		if caster.can_act():
			break
		await get_tree().physics_frame
	await caster.use_ability(BLADE, caster)
	check("cast again, the blade is back in hand", _is_blade(caster.get_equipped_item(MAIN)))
	caster.set_pool(StatIds.FP, 0)
	for i in 10:
		RoundClock.tick()
	check("out of FP it ends", not caster.has_status(UPKEEP))
	_check_gone(caster, sword, "out of FP")

	PartyManager.remove_member(caster)
	free_spawned()


func _check_gone(caster: Unit, sword: ItemInstance, how: String) -> void:
	check("%s: the sword is back in the hand" % how, caster.get_equipped_item(MAIN) == sword, _name(caster.get_equipped_item(MAIN)))
	check("%s: the sword left the bag" % how, not PartyManager.inventory.has_instance(sword))
	var left: Array = PartyManager.inventory.items().filter(_is_blade)
	for slot: EquipSlot.Slot in EquipSlot.Slot.values():
		if _is_blade(caster.get_equipped_item(slot)):
			left.append(slot)
	check("%s: no blade anywhere" % how, left.is_empty(), str(left))


func _is_blade(item) -> bool:
	return item is ItemInstance and item.definition != null and item.definition.conjured


func _name(item: ItemInstance) -> String:
	return item.definition.item_name if item and item.definition else "nothing"
