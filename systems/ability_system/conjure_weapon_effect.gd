class_name ConjureWeaponEffect
extends AbilityEffect
## Puts a spell-made weapon in the caster's main hand (the drawn set's):
## the Water Blade. The weapon is `weapon` (a GearItem with
## ItemDefinition.conjured set), a fresh copy each cast; what the hand
## held is stowed in the party bag (a non-member, who has no bag, keeps
## it with the spell) and comes back to the hand when the spell ends, if
## it is still in the bag and the hand can take it.
##
## Maintained (statuses.md, Maintenance): `maintained_by` goes on the
## caster, cast by themselves, so it bills through FpDrainBehavior and is
## ended from the portrait strip (MaintainedSpell). Its
## EndConjuredWeaponBehavior takes the weapon away and gives the stowed
## one back, whatever ends it: dismissed, out of FP, Downed, a recast,
## leaving the area, or a load (a conjured weapon is never saved).
##
## One per caster: a recast ends the old one first (as SummonObjectEffect).

## Meta on the conjured copy: the ItemInstance it put away (or null).
const STOWED: StringName = &"conjure_stowed"
## In the status's tally (saved with it): which hand slot, and where in
## the bag the stowed item went and what it was, so a load can still give
## it back with the copy gone.
const TALLY_SLOT: StringName = &"conjured_slot"
const TALLY_CELL: StringName = &"stowed_cell"
const TALLY_ID: StringName = &"stowed_id"

@export var weapon: GearItem
@export var maintained_by: StatusEffect


func apply(attacker: Unit, _target, _ability: Ability, _is_critical: bool) -> Dictionary:
	if weapon == null or attacker == null:
		return {}
	if maintained_by and attacker.has_status(maintained_by):
		attacker.remove_status(maintained_by)
	var slot: EquipSlot.Slot = EquipSlot.hand_slot(attacker.active_weapon_set, false)
	var old: ItemInstance = attacker.unequip_item(slot)
	var stow: Dictionary = {}
	if old:
		stow = _stow(attacker, old)
	var blade := ItemInstance.new(weapon)
	blade.set_meta(STOWED, old)
	attacker.equip_item(slot, blade)
	attacker.set_weapons_sheathed(false)
	if maintained_by:
		attacker.apply_status(maintained_by, attacker)
		var tally: Dictionary = attacker.status_tally(maintained_by)
		tally[TALLY_SLOT] = int(slot)
		tally.merge(stow, true)
	SystemLog.print("%s conjures a %s." % [LogFormat.unit_name(attacker), weapon.item_name])
	return {"conjured": blade}


## Puts old in the party bag when caster is a member; the tally entries
## that find it there again.
static func _stow(caster: Unit, old: ItemInstance) -> Dictionary:
	if not PartyManager.is_member(caster) or not PartyManager.inventory.add(old):
		return {}
	var cell: Vector2i = PartyManager.inventory.cell_of(old)
	return {TALLY_CELL: [cell.x, cell.y], TALLY_ID: String(old.definition.id)}


func describe() -> String:
	return "Conjures %s into the main hand" % (weapon.item_name if weapon else "a weapon")
