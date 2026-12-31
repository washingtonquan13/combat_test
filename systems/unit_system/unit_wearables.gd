class_name UnitWearables
extends Node
## Dresses the body in what the unit wears - the worn counterpart of
## UnitWeapons, wired the same way and deciding nothing. Every equipped
## item with a GearItem.wearable goes on the body through its
## VitruvianBody (dress()), or its CCLook (wear()) on a Character Creator
## body. A body without either - a demon, a placeholder mannequin - wears
## nothing.

const VITRUVIAN := ^"Body/GeneralSkeleton/VitruvianBody"

@export var unit: Unit

## What the last refresh put on, to skip rebuilding when nothing worn
## changed (loadout_changed also fires for abilities).
var _shown: Array = []


func _ready() -> void:
	if not unit:
		unit = get_parent() as Unit
	unit.loadout_changed.connect(func(_unit: Unit) -> void: refresh())
	# Deferred: equipment restored from a save or authored on the unit
	# lands after the unit's own _ready, without a signal.
	refresh.call_deferred()


## Puts on the body whatever the Unit has equipped.
func refresh() -> void:
	if not is_instance_valid(unit) or unit.is_released():
		return
	var body := unit.get_node_or_null("CharacterModel") as CharacterModel
	var items: Array[Wearable] = worn_items(unit.character.equipment())
	var shown: Array = [body, items]
	if body == null or shown == _shown:
		return
	_shown = shown
	for node in dress(body, items):
		unit.light_as_body(node)


## The Wearable of everything equipped that has one, in slot order.
static func worn_items(equipment: UnitEquipment) -> Array[Wearable]:
	var items: Array[Wearable] = []
	for slot: EquipSlot.Slot in EquipSlot.Slot.values():
		var item: ItemInstance = equipment.get_item(slot)
		var gear := item.definition as GearItem if item else null
		if gear and gear.wearable:
			items.append(gear.wearable)
	return items


## Dresses a body in items, in place of the items it wore. Returns the new
## nodes that are not lit as the body yet.
static func dress(body: CharacterModel, items: Array[Wearable]) -> Array[Node]:
	var vitruvian := body.get_node_or_null(VITRUVIAN)
	if vitruvian:
		return vitruvian.dress(items)
	for child in body.get_children():
		if child is CCLook:
			(child as CCLook).wear(items)
	return []
