class_name EndConjuredWeaponBehavior
extends StatusBehavior
## On the caster of a conjured weapon (ConjureWeaponEffect.maintained_by):
## the weapon goes when this status does - ended from the portrait, the
## caster out of FP or Downed at their turn start, a recast, leaving the
## area. Its held model leaves its going-away look behind
## (leave_behind() on the model scene, when it has one), then what the
## spell stowed goes back in that hand if it is still in the party bag
## (or, for a non-member, still with the spell) and the hand takes it.
##
## A conjured weapon is never saved (Character.to_record skips it): a
## status restored from a save takes itself off, which gives the stowed
## item back from the bag cell the tally recorded.

## By path, not class name: a fresh checkout's class cache may not list it yet.
const Conjure := preload("res://systems/ability_system/conjure_weapon_effect.gd")

func on_remove(unit: Unit, active: ActiveStatus, _voluntary: bool = false) -> void:
	if not active.tally.has(Conjure.TALLY_SLOT):
		return
	var slot: EquipSlot.Slot = int(active.tally[Conjure.TALLY_SLOT]) as EquipSlot.Slot
	var blade: ItemInstance = unit.get_equipped_item(slot)
	var stowed: ItemInstance = null
	if blade and blade.definition and blade.definition.conjured:
		stowed = blade.get_meta(Conjure.STOWED, null)
		_leave_behind(unit, slot)
		unit.unequip_item(slot)
	elif blade == null:
		stowed = _stowed_in_bag(active.tally)
	else:
		return   # the hand holds something real: nothing of ours is there
	if stowed == null or unit.get_equipped_item(slot) != null:
		return
	var in_bag: bool = PartyManager.inventory.has_instance(stowed)
	if PartyManager.is_member(unit) and not in_bag:
		return   # moved, sold or given away while the spell lasted
	if not unit.hands_allow(slot, stowed):
		return
	if in_bag:
		PartyManager.inventory.remove(stowed)
	unit.equip_item(slot, stowed)


func on_restore(unit: Unit, active: ActiveStatus) -> void:
	unit.remove_status.call_deferred(active.effect)


## The held model's own going-away look, left in the world while the
## hand empties.
static func _leave_behind(unit: Unit, slot: EquipSlot.Slot) -> void:
	var weapons := unit.get_node_or_null("UnitWeapons") as UnitWeapons
	var model: Node3D = weapons.held_model(slot) if weapons else null
	if model and model.is_inside_tree() and model.has_method("leave_behind"):
		model.leave_behind()


## After a load: the item at the recorded bag cell, if it is still the
## one that was stowed.
static func _stowed_in_bag(tally: Dictionary) -> ItemInstance:
	var at: Array = tally.get(Conjure.TALLY_CELL, [])
	if at.size() != 2:
		return null
	var cell := Vector2i(int(at[0]), int(at[1]))
	var id := StringName(tally.get(Conjure.TALLY_ID, ""))
	for item: ItemInstance in PartyManager.inventory.items():
		if item.definition and item.definition.id == id and PartyManager.inventory.cell_of(item) == cell:
			return item
	return null


func describe() -> String:
	return "Ends the conjured weapon when it comes off"
