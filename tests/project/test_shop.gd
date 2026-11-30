extends AiTestCase
## The trade screen: a click offers one from a stack, Trade swaps the
## offers and the gold, closing puts an untraded offer back, the merchant
## remembers what they hold, and a night's sleep restocks them.


func wants_world() -> bool:
	return true


func run() -> void:
	var shop: Shop = load("res://data/shops/townsperson.tres")
	var potion: ItemDefinition = load("res://data/items/healing_potion.tres")
	var sweater: ItemDefinition = load("res://data/items/sweater.tres")
	var lock_pick: ItemDefinition = load("res://data/items/lock_pick.tres")
	var mana: ItemDefinition = load("res://data/items/mana_potion.tres")
	var bag := PartyManager.inventory
	var was := {"bag": bag.save_state(), "gold": CurrencyManager.gold,
		"shop": FlagManager.get_flag(shop.flag_name(), null),
		"nights": FlagManager.get_flag(Rest.NIGHTS_FLAG, 0)}
	FlagManager.set_flag(shop.flag_name(), null)
	bag.clear()
	bag.add(ItemInstance.new(sweater))
	var pick := ItemInstance.new(lock_pick)
	bag.place(pick, Vector2i(4, 4))
	# A magic stack: not plain, so its offered copy can't just top up a
	# matching stack; it has to find its own way back.
	var magic := ItemInstance.new(mana, 3)
	magic.rarity = ItemInstance.Rarity.MAGIC
	bag.place(magic, Vector2i(0, 4))
	# Two stacks of one plain item, the first full: offered pieces of
	# each must go back without overfilling it.
	var supplies: ItemDefinition = load("res://data/items/camp_supplies.tres")
	var full := ItemInstance.new(supplies, supplies.maximum_stack_count)
	var part := ItemInstance.new(supplies, 5)
	bag.add(full)
	bag.add(part)
	CurrencyManager.gold = 100

	var opened := ShopScreen.begin(shop)
	check("it opens", opened)
	if opened:
		await _trade(shop, potion, sweater, pick, magic, full, part)
	bag.clear()
	bag.load_state(was["bag"])
	CurrencyManager.gold = was["gold"]
	FlagManager.set_flag(shop.flag_name(), was["shop"])
	FlagManager.set_flag(Rest.NIGHTS_FLAG, was["nights"])


func _trade(shop: Shop, potion: ItemDefinition, sweater: ItemDefinition,
		pick: ItemInstance, magic: ItemInstance, full: ItemInstance, part: ItemInstance) -> void:
	var bag := PartyManager.inventory
	var screen := ShopScreen.active
	var stack: ItemInstance = screen.stock.find_definition(potion)
	check("three potions in stock", stack != null and stack.count == 3)
	screen.move(stack, false, screen.stock)
	check("a click offers one of the three", stack.count == 2 and screen.buying.items().size() == 1
		and screen.buying.items()[0].count == 1)
	screen.move(bag.find_definition(sweater), false, bag)
	check("the balance is 15 to buy less 2 for the sweater", screen.balance() == 13, "balance %d" % screen.balance())
	check("trade goes through", screen.trade())
	check("the party paid 13 and holds the potion, not the sweater", CurrencyManager.gold == 87
		and bag.has(potion) and not bag.has(sweater))
	check("the merchant has the sweater and 163 gold", screen.stock.has(sweater) and screen.purse == 163)

	screen.move(screen.stock.find_definition(potion), true, screen.stock)
	screen.move(pick, true, bag)
	screen.move(magic, false, bag)
	screen.move(full, false, bag)
	screen.move(part, true, bag)
	var layer := screen.get_parent()
	var buying := screen.buying
	var selling := screen.selling
	# A fight closes the screen before its autosave, which a trade would refuse.
	CombatManager.combat_starting.emit()
	check("a fight starting closes it, so its autosave isn't refused", ShopScreen.active == null
		and GameMode.current_mode() != GameMode.Mode.TRADING and not GameMode.input_is_taken())
	check("closing emptied both offers", buying.items().is_empty() and selling.items().is_empty())
	await get_tree().process_frame
	check("closing freed the screen", ShopScreen.active == null and not is_instance_valid(layer))
	check("the offered lock pick went back to its own cell", bag.has_instance(pick)
		and bag.cell_of(pick) == Vector2i(4, 4))
	check("the one magic potion offered went back onto its stack", bag.has_instance(magic) and magic.count == 3
		and bag.items().filter(func(i): return i.definition == magic.definition).size() == 1)
	check("two offered stacks went back as they were, neither past its maximum",
		bag.has_instance(full) and full.count == full.definition.maximum_stack_count
		and bag.has_instance(part) and part.count == 5, "%d and %d" % [full.count, part.count])
	var held: Dictionary = shop.current()
	var left: ItemInstance = held["stock"].find_definition(potion)
	check("reopened, the merchant still has 2 potions and 163 gold", left != null and left.count == 2
		and held["gold"] == 163)
	FlagManager.set_flag(Rest.NIGHTS_FLAG, int(FlagManager.get_flag(Rest.NIGHTS_FLAG, 0)) + 1)
	held = shop.current()
	check("a night later they are restocked", held["stock"].find_definition(potion).count == 3
		and held["gold"] == 150
		and held["stock"].items().filter(func(i): return i.definition == sweater).size() == 1)
