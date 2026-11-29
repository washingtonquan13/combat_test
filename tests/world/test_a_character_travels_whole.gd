extends AiTestCase
## A party member leaving an area for the overworld and coming back is the
## same Character the whole way: the body is freed and a new one built,
## but the sheet, the sword in its hand and its wounds are the same
## objects, not a copy rebuilt from a record. What a travelling member
## loses is only what was temporary (a status that would have ticked).
##
## And a record written before Characters existed — no advantages, no
## weapon set, a bare item id — still becomes a member with a body.


func wants_world() -> bool:
	return true


func run() -> void:
	var world: Node = WorldManager.current_world()
	if not is_instance_valid(world):
		check("SETUP: a world to travel from", false)
		return
	var marker := Node3D.new()
	world.add_child(marker)
	await _the_same_character_comes_back(world, marker)
	await _an_old_record_gets_a_body(world, marker)
	marker.queue_free()


func _the_same_character_comes_back(world: Node, marker: Node3D) -> void:
	var record := PartyMemberData.new()
	record.display_name = "Traveller"
	record.faction = &"player"
	var group := PartyGroup.new()
	group.embodied = true
	PartyManager.groups.append(group)
	var unit: Unit = PartyManager.spawn_member(record, world, marker)
	group.units.append(unit)
	PartyManager.add_member(unit, group)

	var sword := ItemInstance.new(load("res://data/items/iron_sword.tres"))
	unit.equip_item(EquipSlot.Slot.SET_1_MAIN_HAND, sword)
	unit.set_pool(StatIds.HP, unit.get_pool(StatIds.HP) - 3)
	var hp: int = unit.get_pool(StatIds.HP)
	var weakened: StatusEffect = load("res://data/statuses/weakened.tres")
	unit.apply_status(weakened)
	var c: Character = unit.character
	var id: StringName = unit.persistent_id
	check("SETUP: the status is on", c.statuses().has(weakened))

	WorldManager._disembody(group)
	check("the group holds the Character, not a copy", group.characters.size() == 1 and group.characters[0] == c,
		"%d character(s)" % group.characters.size())
	check("with no body", c.body == null)
	check("and nothing temporary", not c.statuses().has(weakened))
	check("the wound travels", c.stats().get_current(StatIds.HP) == hp,
		"%d, was %d" % [c.stats().get_current(StatIds.HP), hp])
	await get_tree().process_frame
	check("the old body is gone", not is_instance_valid(unit))

	PartyManager.embody(group, world, marker)
	var back: Unit = group.live_units()[0] if group.live_units().size() == 1 else null
	check("one body comes back", back != null, "%d" % group.live_units().size())
	if back:
		check("wearing the same Character", back.character == c)
		check("holding the same sword", back.get_equipped_item(EquipSlot.Slot.SET_1_MAIN_HAND) == sword)
		check("still wounded", back.get_pool(StatIds.HP) == hp,
			"%d, was %d" % [back.get_pool(StatIds.HP), hp])
		check("under the same id, minted on the way out if it had none", back.persistent_id != &"" and (id == &"" or back.persistent_id == id)
			and back.persistent_id == c.body_state.get("id"), "%s" % back.persistent_id)
		check("and the body hears the Character", _hears(back))
	_drop(group)


## A pool change on the Character reaches the new body's own signal: the
## relay was rebound, not left on the freed one.
func _hears(unit: Unit) -> bool:
	var heard: Array = [false]
	var hear: Callable = func(_u, _id, _cur, _max): heard[0] = true
	unit.pool_changed.connect(hear)
	unit.character.stats().set_current(StatIds.HP, unit.get_pool(StatIds.HP) - 1)
	unit.pool_changed.disconnect(hear)
	return heard[0]


func _an_old_record_gets_a_body(world: Node, marker: Node3D) -> void:
	var entry: Dictionary = {
		"id": "old_save_member",
		"display_name": "From An Old Save",
		"faction": &"player",
		"equipment": {EquipSlot.Slot.SET_1_MAIN_HAND: "iron_sword"},
	}
	var group := PartyGroup.new()
	PartyManager.groups.append(group)
	group.add_record(PartyManager._load_one(entry))
	PartyManager.embody(group, world, marker)
	var unit: Unit = group.live_units()[0] if group.live_units().size() == 1 else null
	check("an old record gets a body", unit != null)
	if unit:
		check("with its name and id", unit.display_name == "From An Old Save"
			and unit.persistent_id == &"old_save_member")
		var item: ItemInstance = unit.get_equipped_item(EquipSlot.Slot.SET_1_MAIN_HAND)
		check("and its sword from a bare id", item != null and item.gear_data != null
			and item.gear_data.id == &"iron_sword")
	_drop(group)


func _drop(group: PartyGroup) -> void:
	for unit in group.live_units():
		if PartyManager.is_member(unit):
			PartyManager.remove_member(unit)
		if unit.is_in_group("units"):
			unit.remove_from_group("units")
		if unit.get_parent():
			unit.get_parent().remove_child(unit)
		unit.queue_free()
	for c in group.characters:
		if is_instance_valid(c):
			c.queue_free()
	PartyManager.groups.erase(group)
