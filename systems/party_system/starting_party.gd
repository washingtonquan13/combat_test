class_name StartingParty
extends RefCounted
## The one-time starting-party bootstrap: one character, the leader chargen
## produced (or the authored wizard when chargen never ran), built at an
## area's PartySpawnPoint. Shared by every area a game can begin in, so
## the starting area can change without copying this.
##
## The character starts with only the common actions every unit has
## (COMMON_ABILITIES, the same three chargen gives) and the shelter clothes.
## The bag starts empty. Spells and the rest come from the debug menu.
##
## Does nothing once PartyManager holds anyone: a reload or a re-entry
## restores the captured roster instead.

const FALLBACK_LEADER := "res://data/units/companions/tiefling_wizard.tres"
const ITEM_DIR := "res://data/items/"
## The actions any unit reasonably has. Pick Up, the aim toggles and
## Deceptive Attack come from UnitCombat on top of these; Reload and the
## ranged attack come with a weapon.
const COMMON_ABILITIES: Array[Ability] = [
	preload("res://data/abilities/basic_attack_melee.tres"),
	preload("res://data/abilities/jump.tres"),
	preload("res://data/abilities/shove.tres"),
	preload("res://data/abilities/hide.tres"),
]
## What the character starts wearing: only the shelter resident's clothes
## (one item: jacket, tee, belt, jeans and sneakers). No weapons.
const WORN := {
	EquipSlot.Slot.CHEST_ARMOR: "navy_bomber",
}


static func bootstrap(area: Node3D, spawn_point: Node3D) -> void:
	if not PartyManager.members.is_empty() or not PartyManager.roster.is_empty():
		return
	var leader: Unit = _build_leader(area, spawn_point)
	_give_starting_kit(leader)
	PartyManager.add_member(leader)
	PartyManager.set_leader(leader)


## The character chargen produced if there is one, and the authored wizard
## otherwise (a headless test loading straight into an area never runs
## chargen).
static func _build_leader(area: Node3D, spawn_point: Node3D) -> Unit:
	if PartyManager.pending_leader:
		var made: Unit = PartyManager.spawn_member(PartyManager.pending_leader, area, spawn_point)
		PartyManager.pending_leader = null
		return made
	var definition: UnitDefinition = load(FALLBACK_LEADER)
	var unit: Unit = definition.unit_scene.instantiate()
	# BEFORE add_child: Unit._enter_tree adopts the body a definition names.
	unit.definition = definition
	# Stamped from the definition's id rather than minted at first capture,
	# so two units can never answer to the same id.
	unit.persistent_id = StringName("companion_%s" % definition.id)
	area.add_child(unit)
	unit.position = spawn_point.position
	return unit


static func _give_starting_kit(leader: Unit) -> void:
	leader.set_abilities(COMMON_ABILITIES.duplicate())

	for slot in WORN:
		leader.equip_item(slot, ItemInstance.new(load(ITEM_DIR + WORN[slot] + ".tres")))

