class_name ItemTooltip
extends PanelContainer
## The hover card Item._make_custom_tooltip shows: name in its rarity's
## colour above the item's art at twice its bag size with its sockets on
## it (the one place an equipped item's sockets show), what kind of item
## it is and its item level, then one line per attack row and stat
## modifier, its affixes or unique (or "Unidentified"), socket count and
## rune, and "Stolen" on a copy the party took without leave. The
## layout is the scene's; this only fills it.

@onready var _name: Label = %Name
@onready var _kind: Label = %Kind
@onready var _details: VBoxContainer = %Details
@onready var _art_plate: PanelContainer = %ArtPlate
@onready var _art: TextureRect = %Art
@onready var _art_sockets: SocketOverlay = %ArtSockets

## Pixels per grid cell in the tooltip's art: fixed, whatever grid the item
## is hovered in.
const ART_CELL := 64.0
const AFFIX_COLOR := Color(0.55, 0.65, 1.0)
const STOLEN_COLOR := Color(0.9, 0.3, 0.3)


func show_item(item: ItemInstance) -> void:
	_art_plate.visible = item.definition.icon != null
	_art.texture = item.definition.icon
	_art.custom_minimum_size = Vector2(item.size()) * ART_CELL
	_art_sockets.show_sockets(item, ART_CELL)
	_name.text = item.display_name()
	_name.add_theme_color_override("font_color", item.rarity_color())
	_kind.text = _kind_of(item)
	var gear: GearState = item.gear
	# A rare or unique's own name hides what it is.
	if gear and gear.rarity in [GearState.Rarity.RARE, GearState.Rarity.UNIQUE] and gear.identified:
		_kind.text = "%s — %s" % [item.definition.item_name, _kind.text]
	if gear:
		_kind.text += "  ·  Item level %d" % gear.item_level
	# BG3's tag: taken without leave, and so it stays.
	if item.stolen_from != &"":
		_add("Stolen", STOLEN_COLOR)
	if not gear:
		return
	for row in gear.attacks():
		var line := "%s: %s" % [row.label, row.describe_damage()]
		if row.to_hit_bonus != 0:
			line += ", %+d to hit" % row.to_hit_bonus
		_add(line)
	for modifier in gear.stat_modifiers():
		_add(modifier.describe())
	if not gear.identified:
		_add("Unidentified", Color(0.9, 0.3, 0.3))
	else:
		for affix in gear.affixes:
			_add(affix.modifier.label, AFFIX_COLOR)
		if gear.unique:
			for modifier in gear.unique.modifiers:
				_add(modifier.label, GearState.RARITY_COLORS[GearState.Rarity.UNIQUE])
	if gear.max_sockets() > 0:
		_add("Sockets: %d / %d" % [gear.sockets, gear.max_sockets()], Color(0.7, 0.7, 0.7))
	for rune in gear.runes:
		var modifier: ItemModifier = rune.modifier_for(gear.kind)
		_add("%s: %s" % [rune.item_name, modifier.label if modifier else "—"], Color(0.9, 0.75, 0.35))


## A line the grid it's hovered in adds under the rest (a price).
func add_note(text: String) -> void:
	_add(text, Color(0.85, 0.66, 0.27))


## What a tooltip with no item to show (a hand-placed Item) falls back to.
func set_text(text: String) -> void:
	_name.text = text
	_kind.hide()
	_art_plate.hide()


func _kind_of(item: ItemInstance) -> String:
	if item.gear_data:
		match item.gear_data.slot_type:
			GearItem.SlotType.HAND:
				var two_handed: bool = item.gear_data.weapon_data and item.gear_data.weapon_data.two_handed
				return "Two-handed" if two_handed else "One-handed"
			GearItem.SlotType.OFF_HAND:
				return "Off hand"
		return GearItem.SlotType.keys()[item.gear_data.slot_type].capitalize()
	if item.definition is RuneItem:
		return "Rune — drag onto an item with a free socket"
	if item.definition is SocketTool:
		return "Currency — drag onto an item to add a socket"
	if item.definition is IdentifyScroll:
		return "Currency — drag onto an unidentified item"
	return "Item"


func _add(text: String, color: Color = Color(0.92, 0.92, 0.92)) -> void:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# A wrapping label measured before layout has no width and reports a
	# screen-tall height; pin the wrap width to the panel's inner width.
	label.custom_minimum_size.x = custom_minimum_size.x - 16
	label.add_theme_color_override("font_color", color)
	_details.add_child(label)
