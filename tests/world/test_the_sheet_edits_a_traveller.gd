extends AiTestCase
## The character sheet works on a member with no body: one half of a
## split party travels the overworld as Characters, and C still shows,
## equips and lists them. What the sheet put on a traveller is in the
## hand of the body they get back.


func wants_world() -> bool:
	return true


func run() -> void:
	var world: Node = WorldManager.current_world()
	if not is_instance_valid(world):
		check("SETUP: a world", false)
		return
	var marker := Node3D.new()
	world.add_child(marker)
	var here: PartyGroup = _group_with(world, marker, "Stays")
	var away: PartyGroup = _group_with(world, marker, "Travels")
	var stays: Character = here.live_units()[0].character
	WorldManager._disembody(away)
	var travels: Character = away.characters[0] if away.characters.size() == 1 else null
	check("SETUP: one member travels with no body", travels != null and travels.body == null)
	if travels == null:
		_drop([here, away], marker)
		return

	var sheet: Node = preload("res://ui/party_overview.tscn").instantiate()
	world.add_child(sheet)
	sheet.open_for_character(travels)
	check("the sheet shows the traveller", sheet._shown == travels)
	var listed: Array = []
	for button in sheet._party_list.get_children():
		if not button.is_queued_for_deletion():
			listed.append(button.get_meta("character"))
	check("the rail lists both halves of the split", stays in listed and travels in listed)
	if OS.is_debug_build():
		check("no spawn tab without a body", not sheet.get_node("%TabSpawn").visible)

	var sword := ItemInstance.new(load("res://data/items/iron_sword.tres"))
	var hand: EquipSlot = null
	for slot in sheet._equip_slots:
		if slot.slot == EquipSlot.Slot.SET_1_MAIN_HAND:
			hand = slot
	var heard := [0]
	travels.equipment_changed.connect(func() -> void: heard[0] += 1)
	hand.equip(sword)
	check("the sheet equips the traveller", travels.equipment().get_item(EquipSlot.Slot.SET_1_MAIN_HAND) == sword)
	check("the equip is heard once with no body to relay it", heard[0] == 1)
	sheet.close()
	sheet.queue_free()

	PartyManager.embody(away, world, marker)
	var back: Unit = away.live_units()[0] if away.live_units().size() == 1 else null
	check("the body they get back holds it", back != null
		and back.get_equipped_item(EquipSlot.Slot.SET_1_MAIN_HAND) == sword)
	_drop([here, away], marker)


func _group_with(world: Node, marker: Node3D, who: String) -> PartyGroup:
	var record := PartyMemberData.new()
	record.display_name = who
	record.faction = &"player"
	var group := PartyGroup.new()
	group.embodied = true
	PartyManager.groups.append(group)
	var unit: Unit = PartyManager.spawn_member(record, world, marker)
	group.units.append(unit)
	PartyManager.add_member(unit, group)
	return group


func _drop(groups: Array, marker: Node3D) -> void:
	for group: PartyGroup in groups:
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
	marker.queue_free()
