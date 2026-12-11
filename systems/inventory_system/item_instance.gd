class_name ItemInstance
extends RefCounted
## One copy of an item — the per-copy state that ItemDefinition (shared,
## authored, one per kind of item) can't hold: the stack count, who owns
## it, and for gear its GearState (rarity, item level, affixes or unique,
## identification, sockets and runes, magazine). A copy of anything that
## isn't gear has no GearState at all.
##
## RefCounted rather than Resource on purpose: a Resource can be saved
## into a .tres and shared by accident, the same trap
## resource_vs_node_for_mutable_state warns about. Two units can never
## end up wearing the same copy.
##
## Lives in an ItemContainer (a grid) or a UnitEquipment slot. The Item
## Control is only a view of one of these — see item.gd.

signal changed

var definition: ItemDefinition

## The gear-only state of a copy of a GearItem, made with the copy; null
## for anything else. Its changes are this copy's `changed`.
var gear: GearState = null

var count: int = 1:
	set(value):
		count = value
		changed.emit()

## Same name and meaning as Item.gear_data had, so call sites that read
## `.gear_data` (UnitCombat, GearDamageEffect, PartyManager) read an
## instance exactly the way they read a widget.
var gear_data: GearItem:
	get: return definition as GearItem


## The crate, barrel or body this copy is, when it is one carried in a
## bag (Carried); its name and size in cells then come from there.
var carried: Carried = null

## Whose this copy is while it lies in the world, by persistent_id (see
## Owned): taking it is a crime. Cleared once it is taken.
var owner_id: StringName = &""
## Whose it was when the party took it without leave (CrimeManager): the
## tooltip's "Stolen" line. Kept for good, as BG3 keeps its tag.
var stolen_from: StringName = &""


func _init(item_definition: ItemDefinition = null, stack: int = 1) -> void:
	definition = item_definition
	count = stack
	if item_definition is GearItem:
		gear = GearState.new(item_definition)
		gear.changed.connect(_on_gear_changed)


func _on_gear_changed() -> void:
	changed.emit()


## What one of these weighs when nothing says, lb.
const DEFAULT_WEIGHT: float = 1.0


## What one of these weighs, lb: the one answer for wearing it, throwing
## it and weighing what holds it. A carried crate or body answers for
## itself (Carried.weight), anything else by its definition's weight, or
## DEFAULT_WEIGHT where that is not set.
func weight() -> float:
	if carried:
		return carried.weight()
	return definition.weight if definition and definition.weight > 0.0 else DEFAULT_WEIGHT


## The whole stack's weight, lb.
func stack_weight() -> float:
	return weight() * maxi(count, 1)


func size() -> Vector2i:
	if carried:
		return carried.cells
	if not definition:
		return Vector2i.ONE
	return Vector2i(definition.width, definition.height)


## Unidentified gear shows only the base's name, magic gear its affixes
## round it, rare and unique their own name (GearState.display_name).
func display_name() -> String:
	if carried:
		return carried.label
	if not definition:
		return ""
	return gear.display_name() if gear else definition.item_name


## The colour a copy's name is shown in: gear's rarity, anything else
## the normal tier's.
func rarity_color() -> Color:
	return gear.rarity_color() if gear else GearState.RARITY_COLORS[GearState.Rarity.NORMAL]


## --- Save/load ---

## Everything per-copy, as plain data keyed by ids. Defaults are left out,
## so an untouched copy saves as {"id": ...} alone.
func to_dict() -> Dictionary:
	var entry: Dictionary = {"id": definition.id}
	if count != 1:
		entry["stack"] = count
	if gear:
		gear.write_to(entry)
	if carried:
		entry["carried"] = carried.to_dict()
	if owner_id != &"":
		entry["owner"] = owner_id
	if stolen_from != &"":
		entry["stolen_from"] = stolen_from
	return entry


## Null when the id is unknown. Takes a bare id too — what a save from
## before per-copy state wrote.
static func from_dict(entry: Variant) -> ItemInstance:
	if not entry is Dictionary:
		entry = {"id": entry}
	var definition: ItemDefinition = ItemDatabase.find(entry.get("id", &""))
	if not definition:
		return null
	var item := ItemInstance.new(definition, int(entry.get("stack", 1)))
	if item.gear:
		item.gear.read_from(entry)
	if entry.has("carried"):
		item.carried = Carried.from_dict(entry["carried"])
	item.owner_id = StringName(entry.get("owner", &""))
	item.stolen_from = StringName(entry.get("stolen_from", &""))
	return item


## A second copy with this one's state — rounds in the magazine included.
func copy() -> ItemInstance:
	var twin := ItemInstance.new(definition, count)
	if gear:
		gear.copy_to(twin.gear)
	twin.owner_id = owner_id
	twin.stolen_from = stolen_from
	if carried:
		twin.carried = Carried.from_dict(carried.to_dict())
	return twin
