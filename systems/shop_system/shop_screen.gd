class_name ShopScreen
extends UIScreen
## Trading with a merchant (a Shop), BG3's way on our item grid: their
## stock on the left, the party bag on the right, and between them two
## offer grids, what the party buys and what it sells. Clicking an item
## (one from a stack; Shift, the whole stack) or dragging it moves it
## between a side and its offer. Trade settles the balance in gold and
## swaps the offers; Reset, or closing, puts them back. Opened from
## dialogue (OpenShopEffect). Built in code, as NightScreen is. See
## docs/systems/shop.md.

const INVENTORY_SCENE := "res://systems/inventory_system/inventory.tscn"
const CELL := 32
const OFFER_SIZE := Vector2i(6, 4)
const GOLD := Color(0.85, 0.66, 0.27)
const SHORT := Color(0.88, 0.44, 0.36)

static var active: ShopScreen

var shop: Shop
## What the merchant holds while the screen is up; remembered on close.
var stock: ItemContainer
var purse: int = 0
var buying: ItemContainer
var selling: ItemContainer
var bag: ItemContainer

var _purse_label: Label
var _gold_label: Label
var _balance_label: Label
var _reason_label: Label
var _trade_button: Button
## [container, callable] pairs connected in _grid.
var _watched: Array = []
## Where each item in the stock and the bag sat when the screen opened or
## last traded: an offered item goes back to that cell. Nothing is dropped
## into the stock or the bag, and nothing else is placed on an offered
## item's cell (_free_cell), so the cell is still free when it goes back.
var _homes: Dictionary = {}
## A single copy clicked off a stack -> that stack. Going back, the copy
## joins it again.
var _origin: Dictionary = {}


## Opens the trade with on_shop. False when it can't open now.
static func begin(on_shop: Shop) -> bool:
	var world := WorldManager.current_world()
	if active != null or on_shop == null or world == null or not UIStack.can_open() \
			or GameMode.input_is_taken():
		return false
	var layer := CanvasLayer.new()
	layer.name = "ShopLayer"
	world.add_child(layer)
	var screen := ShopScreen.new()
	screen.name = "ShopScreen"
	layer.add_child(screen)
	screen._setup(on_shop)
	active = screen
	CombatManager.combat_starting.connect(screen._on_combat_starting)
	screen.open()
	return true


func _setup(on_shop: Shop) -> void:
	shop = on_shop
	var held := shop.current()
	stock = held["stock"]
	purse = held["gold"]
	buying = ItemContainer.new(OFFER_SIZE.x, OFFER_SIZE.y)
	selling = ItemContainer.new(OFFER_SIZE.x, OFFER_SIZE.y)
	bag = PartyManager.inventory
	_remember_homes()
	hides_hud = true
	blocks_input_below = true
	visible = false
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build_panel()
	_refresh()
	visibility_changed.connect(func():
		if not visible:
			_finish())


func _on_combat_starting() -> void:
	close()


## Every way out ends here: Escape or the close button (UIStack popping
## the screen), or a fight. The offers go back first, so nothing is lost.
func _finish() -> void:
	if active == self:
		active = null
	if CombatManager.combat_starting.is_connected(_on_combat_starting):
		CombatManager.combat_starting.disconnect(_on_combat_starting)
	# A drag still in the air holds an Item widget this is about to free.
	var viewport := get_viewport()
	if viewport and viewport.gui_is_dragging():
		viewport.gui_cancel_drag()
	_reset()
	shop.remember(stock, purse)
	for pair: Array in _watched:
		pair[0].item_added.disconnect(pair[1])
		pair[0].item_removed.disconnect(pair[1])
	_watched.clear()
	var layer := get_parent()
	if is_instance_valid(layer):
		layer.queue_free()


func _exit_tree() -> void:
	if active == self:
		active = null
		if UIStack.is_open(self):
			UIStack.pop(self)


# --- Moving items ---

## Which grid a click in from sends its item to.
func _destination(from: ItemContainer) -> ItemContainer:
	if from == stock:
		return buying
	if from == buying:
		return stock
	if from == bag:
		return selling
	if from == selling:
		return bag
	return null


func _on_item_clicked(item: Item, whole_stack: bool, from: ItemContainer) -> void:
	move(item.instance, whole_stack, from)


## Moves one of instance (or its whole stack) out of from to the grid
## across from it: stock and the buy offer, the bag and the sell offer.
## Out of an offer, the item goes back whole.
func move(instance: ItemInstance, whole_stack: bool, from: ItemContainer) -> void:
	var to := _destination(from)
	if instance == null or to == null or not from.has_instance(instance):
		return
	if from == buying or from == selling:
		if not _send_back(instance, from, to):
			_say("No room.")
	elif to == selling and not shop.will_buy(instance):
		_say("%s won't take that." % shop.display_name)
	elif whole_stack or instance.count <= 1:
		var cell := from.cell_of(instance)
		from.remove(instance)
		# Into its own cells, never onto another offered item: everything
		# in an offer keeps its own identity, so it can go back whole to
		# its home and a copy back onto the stack it came off.
		if not to.add(instance):
			from.place(instance, cell)
			_say("No room.")
	else:
		_offer_one(instance, to)
	_refresh()


## One copy off instance's stack into the offer to: onto the copy already
## offered from that stack, or as a new one.
func _offer_one(instance: ItemInstance, to: ItemContainer) -> void:
	for offered: ItemInstance in to.items():
		if _origin.get(offered) == instance:
			offered.count += 1
			instance.count -= 1
			return
	var one := instance.copy()
	one.count = 1
	if to.add(one):
		_origin[one] = instance
		instance.count -= 1
	else:
		_say("No room.")


## instance out of the offer from, back into to: a whole item to the cell
## it left, a single copy onto the stack it came off, anything else to a
## cell no offered item will need. False, and nothing changed, when none
## of those has room.
func _send_back(instance: ItemInstance, from: ItemContainer, to: ItemContainer) -> bool:
	var home: Vector2i = _homes.get(instance, Vector2i(-1, -1))
	var stack: ItemInstance = _origin.get(instance)
	if home != Vector2i(-1, -1) and to.fits(instance, home):
		from.remove(instance)
		to.place(instance, home)
	elif stack != null and to.has_instance(stack):
		from.remove(instance)
		stack.count += instance.count
	else:
		var cell := _free_cell(instance, to, from)
		if cell == Vector2i(-1, -1):
			return false
		from.remove(instance)
		to.place(instance, cell)
	_origin.erase(instance)
	return true


## A free cell in to that isn't the home of anything still in offer.
func _free_cell(instance: ItemInstance, to: ItemContainer, offer: ItemContainer) -> Vector2i:
	var trial := ItemContainer.new(to.width, to.height)
	for held: ItemInstance in to.items():
		trial.place(held.copy(), to.cell_of(held))
	for offered: ItemInstance in offer.items():
		if offered != instance and _homes.has(offered):
			trial.place(offered.copy(), _homes[offered])
	return trial.first_free_cell(instance)


## Puts instance into container, topping up a matching stack first.
## False, and nothing changed, when it doesn't all fit.
static func _put(container: ItemContainer, instance: ItemInstance) -> bool:
	var left := instance.count
	var tops: Array = []
	if _plain(instance):
		for held: ItemInstance in container.items():
			if left <= 0:
				break
			if held != instance and held.definition == instance.definition and _plain(held):
				var room := held.definition.maximum_stack_count - held.count
				if room > 0:
					var take := mini(room, left)
					tops.append([held, take])
					left -= take
	if left > 0 and container.first_free_cell(instance) == Vector2i(-1, -1):
		return false
	for top: Array in tops:
		top[0].count += top[1]
	if left > 0:
		instance.count = left
		return container.add(instance)
	return true


## A copy with nothing of its own (no rarity, sockets or the like), so
## one is as good as another and they can share a stack. Gear never
## stacks here: its stack limits aren't authored for it.
static func _plain(instance: ItemInstance) -> bool:
	return not (instance.definition is GearItem) \
		and instance.rarity == ItemInstance.Rarity.NORMAL \
		and instance.identified and instance.affixes.is_empty() \
		and instance.unique == null and instance.sockets == 0 \
		and instance.runes.is_empty()


## Each offer back where it came from.
func _reset() -> void:
	_return_all(buying, stock)
	_return_all(selling, bag)
	_refresh()


## Whole items first, each to the cell it left; then the single copies,
## onto the stacks those whole items may have been.
func _return_all(from: ItemContainer, to: ItemContainer) -> void:
	var homed: Array[ItemInstance] = []
	var split: Array[ItemInstance] = []
	for instance: ItemInstance in from.items():
		(homed if _homes.has(instance) else split).append(instance)
	for instance: ItemInstance in homed + split:
		if not _send_back(instance, from, to):
			# Can't happen: homes are kept free, and a copy's stack never
			# leaves except whole into an offer, which goes back first.
			# Should it, the item is lost with the screen; hence the error.
			push_error("ShopScreen: no room to return %s." % instance.definition.item_name)


func _remember_homes() -> void:
	_homes.clear()
	for side: ItemContainer in [stock, bag]:
		for instance: ItemInstance in side.items():
			_homes[instance] = side.cell_of(instance)


# --- The balance ---

## What the party pays (positive) or is paid (negative).
func balance() -> int:
	var net := 0
	for instance: ItemInstance in buying.items():
		net += shop.price_to_buy(instance)
	for instance: ItemInstance in selling.items():
		net -= shop.price_to_sell(instance)
	return net


## Why Trade can't go ahead now, or "" when it can.
func why_not() -> String:
	if buying.items().is_empty() and selling.items().is_empty():
		return "Offer something, or pick something to buy."
	var net := balance()
	if net > 0 and not CurrencyManager.has_gold(net):
		return "The party can't pay %d gold." % net
	if net < 0 and purse < -net:
		return "%s can't pay %d gold." % [shop.display_name, -net]
	if not _all_fit(buying, bag):
		return "No room in the bag."
	if not _all_fit(selling, stock):
		return "%s has no room for it." % shop.display_name
	return ""


## A price line for a tooltip: the whole stack, and each when there are
## several, since a click takes just one.
static func _price_note(verb: String, total: int, count: int) -> String:
	if count > 1:
		return "%s: %d gold (%d each)" % [verb, total, total / count]
	return "%s: %d gold" % [verb, total]


## Whether every item in offer would fit into into, on a copy of it.
static func _all_fit(offer: ItemContainer, into: ItemContainer) -> bool:
	var trial := ItemContainer.new(into.width, into.height)
	for held: ItemInstance in into.items():
		trial.place(held.copy(), into.cell_of(held))
	for instance: ItemInstance in offer.items():
		if not _put(trial, instance.copy()):
			return false
	return true


func trade() -> bool:
	if why_not() != "":
		return false
	var net := balance()
	if net > 0:
		CurrencyManager.spend_gold(net)
	elif net < 0:
		CurrencyManager.add_gold(-net)
	purse += net
	for instance: ItemInstance in buying.items():
		buying.remove(instance)
		_put(bag, instance)
	for instance: ItemInstance in selling.items():
		selling.remove(instance)
		_put(stock, instance)
	shop.remember(stock, purse)
	_remember_homes()
	_origin.clear()
	_refresh()
	return true


# --- Building ---

func _build_panel() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 20)
	panel.add_child(columns)

	var left := _column(columns, shop.display_name)
	_purse_label = _gold_line(left)
	_grid(left, stock, shop.grid_width, shop.grid_height,
		func(_i: ItemInstance) -> bool: return false,
		false, func(i: ItemInstance) -> String: return _price_note("Buy", shop.price_to_buy(i), i.count))

	var middle := _column(columns, "You buy")
	_grid(middle, buying, OFFER_SIZE.x, OFFER_SIZE.y,
		func(i: ItemInstance) -> bool: return _ours(i, [stock, buying]),
		false, func(i: ItemInstance) -> String: return _price_note("Buy", shop.price_to_buy(i), i.count))
	_heading(middle, "You sell")
	_grid(middle, selling, OFFER_SIZE.x, OFFER_SIZE.y,
		func(i: ItemInstance) -> bool: return _ours(i, [bag, selling]) and shop.will_buy(i),
		false, func(i: ItemInstance) -> String: return _price_note("Sell", shop.price_to_sell(i), i.count))
	_balance_label = Label.new()
	_balance_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	middle.add_child(_balance_label)
	_reason_label = Label.new()
	_reason_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_reason_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_reason_label.custom_minimum_size.x = OFFER_SIZE.x * CELL
	_reason_label.modulate = Color(1, 1, 1, 0.75)
	middle.add_child(_reason_label)
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 8)
	middle.add_child(buttons)
	var reset := Button.new()
	reset.text = "Reset"
	reset.pressed.connect(_reset)
	buttons.add_child(reset)
	_trade_button = Button.new()
	_trade_button.text = "Trade"
	_trade_button.pressed.connect(trade)
	buttons.add_child(_trade_button)
	var leave := Button.new()
	leave.text = "Close"
	leave.pressed.connect(close)
	buttons.add_child(leave)

	# Nothing is dropped into the stock or the bag (a click or Reset puts
	# an offer back) and the bag can't be used from here (equipping would
	# drop the old piece into a free cell): so every offered item's cell
	# is still free when it goes back (_homes).
	var right := _column(columns, "Party")
	_gold_label = _gold_line(right)
	_grid(right, bag, bag.width, bag.height,
		func(_i: ItemInstance) -> bool: return false,
		false, func(i: ItemInstance) -> String:
			return _price_note("Sells for", shop.price_to_sell(i), i.count) if shop.will_buy(i) else "Worthless here")


## True when instance is in one of sides: what keeps the merchant's goods
## and the party's apart, so nothing crosses without a trade.
static func _ours(instance: ItemInstance, sides: Array) -> bool:
	for side: ItemContainer in sides:
		if side.has_instance(instance):
			return true
	return false


func _column(parent: Control, title: String) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	parent.add_child(column)
	_heading(column, title)
	return column


func _heading(parent: Control, title: String) -> void:
	var label := Label.new()
	label.text = title
	parent.add_child(label)


func _gold_line(parent: Control) -> Label:
	var label := Label.new()
	label.add_theme_color_override("font_color", GOLD)
	parent.add_child(label)
	return label


func _grid(parent: Control, container: ItemContainer, w: int, h: int,
		accepts: Callable, allow_use: bool, note: Callable) -> Inventory:
	var grid: Inventory = (load(INVENTORY_SCENE) as PackedScene).instantiate()
	parent.add_child(grid)
	grid.cell_size_px = CELL
	grid.visible_width = w
	grid.visible_height = h
	grid.accepts = accepts
	grid.allow_use = allow_use
	grid.tooltip_note = note
	grid.bind(container)
	grid.item_clicked.connect(_on_item_clicked.bind(container))
	# A drag between grids moves items without a click; the balance follows.
	# The bag outlives this screen, so _finish lets go of these.
	var follow := _refresh.unbind(1)
	container.item_added.connect(follow)
	container.item_removed.connect(follow)
	_watched.append([container, follow])
	return grid


func _refresh() -> void:
	if _balance_label == null:
		return
	_purse_label.text = "%d gold" % purse
	_gold_label.text = "%d gold" % CurrencyManager.gold
	var net := balance()
	if net > 0:
		_balance_label.text = "You pay %d gold" % net
	elif net < 0:
		_balance_label.text = "You receive %d gold" % -net
	else:
		_balance_label.text = "Even"
	var reason := why_not()
	_trade_button.disabled = reason != ""
	_reason_label.text = reason
	_balance_label.add_theme_color_override("font_color",
		SHORT if reason != "" and net != 0 else GOLD)


func _say(text: String) -> void:
	if _reason_label:
		_reason_label.text = text
