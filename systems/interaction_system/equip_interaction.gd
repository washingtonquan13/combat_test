class_name EquipInteraction
extends BagVerb
## "Equip": an item in the bag that one of the shown member's slots takes
## (EquipSlot.accepts_item: gear that fits it, identified). Anything
## else, a book, a potion, a crate, has no Equip.


func is_available(_actor: Unit, target) -> bool:
	return _slot_for(target) != null


## The first slot that takes the item; null when none does, or it is
## worn already.
static func _slot_for(target) -> Node:
	if BagVerb.instance_of(target) == null or not target is Item or not target.is_inside_tree() \
			or target.owning_inventory() == null:
		return null
	for slot in (target as Item).get_tree().get_nodes_in_group("equip_slots"):
		if slot.accepts_item(target):
			return slot
	return null


func execute(_actor: Unit, target) -> void:
	var slot: Node = _slot_for(target)
	if slot == null:
		return
	var instance: ItemInstance = (target as Item).instance
	target.detach_from_current_location()
	slot.equip(instance)
