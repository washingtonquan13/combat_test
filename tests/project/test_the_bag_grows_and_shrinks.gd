extends AiTestCase
## The party bag never fills: it keeps spare empty rows under its lowest
## item, growing as items reach the bottom and shrinking as rows empty,
## never under the rows the sheet shows. The widget follows.


func run() -> void:
	var bag := ItemContainer.growing(10, 13, 3)
	var grid: Inventory = (load("res://systems/inventory_system/inventory.tscn") as PackedScene).instantiate()
	grid.visible_height = 13
	add_child(grid)
	grid.bind(bag)
	var potion: ItemDefinition = load("res://data/items/healing_potion.tres")

	var low := ItemInstance.new(potion)
	check("an item at row 20 still fits", bag.place(low, Vector2i(0, 20)))
	check("three spare rows below it", bag.height == 24, "height %d" % bag.height)
	check("the widget follows", grid.height == 24, "widget %d" % grid.height)

	var added: int = 0
	for i in 300:
		if bag.add(ItemInstance.new(potion)):
			added += 1
	check("300 more all fit", added == 300, "%d added" % added)

	for item in bag.items():
		bag.remove(item)
	check("emptied, it shrinks back to 13", bag.height == 13 and grid.height == 13, "height %d" % bag.height)
	grid.queue_free()
