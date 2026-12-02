class_name StartingParty
extends RefCounted
## The one-time starting-party bootstrap: one character, the leader chargen
## produced (or the authored wizard when chargen never ran), built at an
## area's PartySpawnPoint. Shared by every area a game can begin in, so
## the starting area can change without copying this.
##
## The demo hands that one character every ability in res://data/abilities
## (read from the folder, so a new spell is picked up without listing it
## here) and a worn loadout. The bag starts empty.
##
## Does nothing once PartyManager holds anyone: a reload or a re-entry
## restores the captured roster instead.

const FALLBACK_LEADER := "res://data/units/companions/tiefling_wizard.tres"
const ABILITY_DIR := "res://data/abilities/"
const ITEM_DIR := "res://data/items/"
## Every unit gets these whatever it lists (UnitCombat's innate set), so
## listing them as well would show them twice.
const INNATE_ABILITIES: Array[String] = [
	"pick_up", "target_head", "target_vitals", "deceptive_attack", "reload",
]
## These come with an advantage, and the leader hasn't got it.
const ADVANTAGE_ABILITIES: Array[String] = ["cling"]
## What the character starts wearing: the shelter resident's clothes (one
## item: jacket, tee, belt, jeans and sneakers) and the weapon sets.
const WORN := {
	EquipSlot.Slot.CHEST_ARMOR: "navy_bomber",
	EquipSlot.Slot.SET_1_MAIN_HAND: "iron_sword",
	EquipSlot.Slot.SET_1_OFF_HAND: "wooden_shield",
	EquipSlot.Slot.SET_2_MAIN_HAND: "longbow",
}


static func bootstrap(area: Node3D, spawn_point: Node3D) -> void:
	if not PartyManager.members.is_empty() or not PartyManager.roster.is_empty():
		return
	var leader: Unit = _build_leader(area, spawn_point)
	_give_everything(leader)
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


static func _give_everything(leader: Unit) -> void:
	var abilities: Array[Ability] = []
	for id in _resource_ids(ABILITY_DIR):
		if not INNATE_ABILITIES.has(id) and not ADVANTAGE_ABILITIES.has(id):
			abilities.append(load(ABILITY_DIR + id + ".tres"))
	leader.set_abilities(abilities)

	for slot in WORN:
		leader.equip_item(slot, ItemInstance.new(load(ITEM_DIR + WORN[slot] + ".tres")))


## The .tres basenames in dir, sorted. An exported build lists them as
## .tres.remap, so that suffix is stripped too.
static func _resource_ids(dir: String) -> Array[String]:
	var ids: Array[String] = []
	for file in DirAccess.get_files_at(dir):
		file = file.trim_suffix(".remap")
		if file.ends_with(".tres"):
			ids.append(file.get_basename())
	ids.sort()
	return ids
