extends AiTestCase
## The figure on the character sheet (CharacterDoll): made from the
## Character alone, so a traveller with no body has one; dressed and armed
## as they are now; and gone when the screen is closed by any route.


func run() -> void:
	var traveller := Character.new()
	add_child(traveller)
	traveller.apply_definition(load("res://data/units/npcs/vitruvian_m1.tres"))
	var sheet: PartyOverview = load("res://ui/party_overview.tscn").instantiate()
	add_child(sheet)
	sheet.open_for_character(traveller)
	var doll: CharacterDoll = sheet._doll
	for i in 1200:
		if doll._body:
			break
		await get_tree().process_frame
	check("a traveller with no body has a figure", doll._body != null)
	if doll._body:
		check("the portrait makes way for it", not doll.picture.visible)
		var hand := EquipSlot.Slot.SET_1_MAIN_HAND
		traveller.equipment().equip(hand, ItemInstance.new(load("res://data/items/iron_sword.tres")))
		traveller.equipment().equip(EquipSlot.Slot.SET_2_MAIN_HAND, ItemInstance.new(load("res://data/items/crossbow.tres")))
		check("a sword put on is in its hand at once", is_instance_valid(doll._weapons.held.get(hand)))
		check("the other set is carried", is_instance_valid(doll._weapons.carried.get(EquipSlot.Slot.SET_2_MAIN_HAND)))
		traveller.equipment().unequip(hand)
		check("and taken off it is gone", doll._weapons.held.is_empty())
	UIStack.pop(sheet)
	check("closing the screen lets the figure go", doll._body == null and doll.picture.visible)
	sheet.queue_free()
	traveller.queue_free()
