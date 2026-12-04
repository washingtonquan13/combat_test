extends AiTestCase
## A pinned item type (Character.pin_item) shows on the hotbar as a slot
## counting the party bag: greyed at 0 but kept, lit again when one is
## picked up, and saved with the member's record.


func run() -> void:
	var unit: Unit = spawn_unit(&"player", 10, 10, 20, [melee()], Vector3.ZERO)
	var potion: ItemDefinition = load("res://data/items/healing_potion.tres")
	var bag: ItemContainer = PartyManager.inventory
	var before: int = bag.count_of(potion)
	var dock: Control = load("res://ui/hotbar/dock.tscn").instantiate()
	add_child(dock)
	await get_tree().process_frame
	dock._show_unit(unit)

	unit.character.pin_item(potion)
	await get_tree().process_frame
	var slot: DockSlot = _pin_slot(dock, potion)
	check("the pin shows on the bar", slot != null)
	if slot == null:
		dock.queue_free()
		free_spawned()
		return

	var stack := ItemInstance.new(potion, 2)
	bag.add(stack)
	check("it counts the bag", slot.get_node("TagLabel").text == str(before + 2),
		"shows %s" % slot.get_node("TagLabel").text)
	check("and is usable", not slot.disabled)

	# Take every potion out, ours and any the bag already held.
	var held: Array[ItemInstance] = []
	while bag.find_definition(potion):
		var found: ItemInstance = bag.find_definition(potion)
		held.append(found)
		bag.remove(found)
	check("at 0 it stays but greys out", is_instance_valid(slot) and slot.disabled)

	bag.add(stack)
	check("one picked up lights it again", not slot.disabled
		and slot.get_node("TagLabel").text == "2")

	var record: PartyMemberData = unit.character.to_record()
	var other := Character.new()
	other.apply_record(record)
	check("the pin is saved with the member", other.pinned_items == [potion])
	other.free()

	bag.remove(stack)
	for item in held:
		if item != stack:
			bag.add(item)
	dock.queue_free()
	free_spawned()


func _pin_slot(dock: Control, item: ItemDefinition) -> DockSlot:
	for slot in dock._slots:
		if is_instance_valid(slot) and slot.pinned_item == item:
			return slot
	return null
