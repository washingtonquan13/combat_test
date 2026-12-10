extends AiTestCase
## The bag's right-click menu has no buttons of its own: it shows the
## verbs the item offers (Item.get_interactions). A note is read and not
## equipped or opened; a sword is equipped when a slot takes it.

const INVENTORY = preload("res://systems/inventory_system/inventory.tscn")
const ITEM = preload("res://systems/inventory_system/item.tscn")
const MENU = preload("res://systems/inventory_system/context_menu.tscn")
const NOTE: ItemDefinition = preload("res://data/items/tams_note.tres")
const SWORD: ItemDefinition = preload("res://data/items/iron_sword.tres")
const POTION: ItemDefinition = preload("res://data/items/healing_potion.tres")


## Stands in for the sheet's equip slots: takes gear, nothing else.
class Slot extends Node:
	func accepts_item(item: Item) -> bool:
		return item.instance.definition is GearItem


func run() -> void:
	var inventory: Inventory = INVENTORY.instantiate()
	add_child(inventory)
	inventory.bind(ItemContainer.new(60, 60))
	var slot := Slot.new()
	slot.add_to_group("equip_slots")
	add_child(slot)
	var note: Item = _item(inventory, NOTE)
	var sword: Item = _item(inventory, SWORD)
	var potion: Item = _item(inventory, POTION)
	await get_tree().process_frame

	check("a note is read, thrown or dropped, and nothing else", _labels(note) == ["Read", "Throw", "Drop"], str(_labels(note)))
	check("a sword a slot takes is equipped", _labels(sword) == ["Equip", "Throw", "Drop"], str(_labels(sword)))
	check("a potion is used", _labels(potion).has("Use") and not _labels(potion).has("Equip"), str(_labels(potion)))

	var menu: PopupPanel = MENU.instantiate()
	add_child(menu)
	menu.setup(note)
	var shown: Array = []
	for button: Button in menu.get_node("VBoxContainer").get_children():
		shown.append(String(button.name))
	check("the menu shows those verbs and no others", shown == _labels(note), str(shown))
	var drop: Button = menu.get_node_or_null("VBoxContainer/Drop")
	check("with no one to drop it, Drop is greyed and says why", drop != null and drop.disabled and drop.tooltip_text != "")
	menu.free()
	slot.free()
	inventory.free()


func _item(inventory: Inventory, definition: ItemDefinition) -> Item:
	var item: Item = ITEM.instantiate()
	inventory.item_layer.add_child(item)
	item.instance = ItemInstance.new(definition)
	return item


func _labels(item: Item) -> Array:
	var labels: Array = []
	for option in item.get_interactions(null):
		labels.append(option.label)
	return labels
