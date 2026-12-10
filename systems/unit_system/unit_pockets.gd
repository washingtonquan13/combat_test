class_name UnitPockets
extends RefCounted
## What a living unit carries but does not wear: the things a pickpocket
## can lift (PickpocketInteraction) and its corpse holds when it dies
## (Corpse._leave_now). One store for both, so a stolen item is gone from
## the body and nothing is rolled twice.
##
## Filled the first time anyone asks, with the same drop rolls a corpse
## used to make at death (Corpse.roll_drops: UnitDefinition.max_drops at
## drop_chance and level; party members and owned demons carry nothing).
## A unit nobody picks from is rolled at death exactly as before.
##
## Owned per Unit (Unit.pockets()), made on first use. Saved with the unit
## (Unit.save_state "pockets") once filled; an unfilled one saves nothing,
## so it is rolled fresh after a load, as it would have been.

## True once the drop rolls have been made (or a save restored them).
var filled: bool = false

var _owner: Unit
var _items: Array[ItemInstance] = []


func _init(owner: Unit) -> void:
	_owner = owner


## What is in them now. A copy of the list: take() to remove one.
func items() -> Array[ItemInstance]:
	_fill()
	return _items.duplicate()


## Takes item out. False when it is not in them (already taken).
func take(item: ItemInstance) -> bool:
	_fill()
	var at: int = _items.find(item)
	if at < 0:
		return false
	_items.remove_at(at)
	return true


## Puts item in them (a stolen thing handed back, CrimeManager.give_back).
func put(item: ItemInstance) -> void:
	_fill()
	if not _items.has(item):
		_items.append(item)


## Empties them: what the corpse is left holding.
func take_all() -> Array[ItemInstance]:
	_fill()
	var all: Array[ItemInstance] = _items
	_items = []
	return all


func _fill() -> void:
	if filled:
		return
	filled = true
	_items = Corpse.roll_drops(_owner)


## {} while never filled; otherwise {"items": [ItemInstance.to_dict()]}.
func save_state() -> Dictionary:
	if not filled:
		return {}
	var saved: Array = []
	for item in _items:
		saved.append(item.to_dict())
	return {"items": saved}


## The shape save_state writes. {} leaves them unfilled.
func load_state(state: Dictionary) -> void:
	if not state.has("items"):
		return
	filled = true
	_items = []
	for entry in state["items"]:
		var item: ItemInstance = ItemInstance.from_dict(entry)
		if item:
			_items.append(item)
