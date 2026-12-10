class_name PickpocketWindow
extends UIScreen
## The pickpocket's window (PickpocketInteraction): what a unit carries but
## does not wear (UnitPockets), one row per item with its icon, its name
## in its rarity's colour and the item tooltip on hover, and a Steal
## button showing the chance of lifting it (PickpocketInteraction.chance).
## No dragging: Steal rolls at once, and the roll goes to the log, which
## stays up beside the window. A lifted item goes into the party bag and
## leaves the list, and the next can be tried; a lift gone wrong closes the
## window (the thief is caught, and the victim turns on it).
##
## It opens in the middle of the screen; its title bar is a handle, held
## the window follows the mouse and stays on screen (as CarriedPanel).
##
## Closes with its own button, Escape (UIStack), a fight starting, or the
## lift no longer being possible (PickpocketInteraction.can_pick: the thief
## seen and stood up, either of them downed, ...), checked every frame.
## While it is up GameMode reports PICKPOCKETING (it reads `active`), which
## takes world clicks and the camera away like a stash does.

## Over the main UI (MainRoot's CanvasLayer, 1) and the interactable
## highlight (5), under the screen fade (10); the same as ReadableView.
const LAYER := 8
const TOOLTIP_SCENE: PackedScene = preload("res://systems/inventory_system/item_tooltip.tscn")
## Pixels per bag cell for the row icons, and the most cells an icon shows.
const ICON_CELL := 24.0
const ICON_MAX := Vector2(72, 72)

## The window that is up, or null. Static so GameMode can ask without an
## autoload, the same as LockpickScreen.active.
static var active: PickpocketWindow = null

var thief: Unit = null
var victim: Unit = null

var _rows: VBoxContainer = null
var _empty: Label = null
var _panel: PanelContainer = null
var _moving: bool = false


## Opens the window on victim's pockets for thief. Null if one is up
## already or the lift is not possible now.
static func open_on(by: Unit, on: Unit) -> PickpocketWindow:
	if active != null or not PickpocketInteraction.can_pick(by, on):
		return null
	var tree := Engine.get_main_loop() as SceneTree
	var layer := CanvasLayer.new()
	layer.name = "PickpocketLayer"
	layer.layer = LAYER
	tree.root.add_child(layer)
	var window := PickpocketWindow.new()
	window.name = "PickpocketWindow"
	window.thief = by
	window.victim = on
	window.visible = false
	layer.add_child(window)
	active = window
	window.open()
	return window


func _ready() -> void:
	blocks_input_below = true
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Clicks anywhere but the window go nowhere: not into the world, not
	# onto the hotbar.
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()
	refresh()
	centre()
	CombatManager.combat_starting.connect(close)
	visibility_changed.connect(func():
		if not visible:
			_finish())


func _process(_delta: float) -> void:
	if active != self:
		return
	if not PickpocketInteraction.can_pick(thief, victim) \
			or GameMode.current_mode() != GameMode.Mode.PICKPOCKETING:
		close()


func _build() -> void:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(360, 0)
	add_child(panel)
	_panel = panel
	var column := VBoxContainer.new()
	panel.add_child(column)

	var bar := HBoxContainer.new()
	bar.mouse_filter = Control.MOUSE_FILTER_STOP
	bar.mouse_default_cursor_shape = Control.CURSOR_MOVE
	bar.gui_input.connect(_on_bar_input)
	column.add_child(bar)
	var title := Label.new()
	title.text = "%s's pockets" % victim.get_display_name()
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(title)
	var close_button := Button.new()
	close_button.text = "X"
	close_button.pressed.connect(close)
	bar.add_child(close_button)

	column.add_child(HSeparator.new())
	_rows = VBoxContainer.new()
	column.add_child(_rows)
	_empty = Label.new()
	_empty.text = "Nothing worth taking."
	column.add_child(_empty)


## Puts the window in the middle of the screen.
func centre() -> void:
	_panel.reset_size()
	var screen: Vector2 = get_viewport_rect().size
	_panel.position = ((screen - _panel.size) * 0.5).max(Vector2.ZERO).round()


## The title bar is the handle: held, the window follows the mouse and
## stays on screen.
func _on_bar_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_moving = event.pressed
	elif event is InputEventMouseMotion and _moving:
		var room: Vector2 = (get_viewport_rect().size - _panel.size).max(Vector2.ZERO)
		_panel.position = (_panel.position + event.relative).clamp(Vector2.ZERO, room)


## Rebuilds the list from the pockets, each Steal button with its chance.
func refresh() -> void:
	for row in _rows.get_children():
		_rows.remove_child(row)
		row.queue_free()
	var items: Array[ItemInstance] = victim.pockets().items()
	_empty.visible = items.is_empty()
	for item in items:
		_rows.add_child(_row_for(item))
	# Fits the shorter list where it stands.
	_panel.reset_size()


func _row_for(item: ItemInstance) -> Control:
	var row := ItemRow.new()
	row.item = item
	row.tooltip_text = item.display_name()
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	var icon := TextureRect.new()
	icon.texture = item.definition.icon
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = (Vector2(item.size()) * ICON_CELL).min(ICON_MAX)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(icon)
	var label := Label.new()
	label.text = item.display_name()
	label.add_theme_color_override("font_color", item.rarity_color())
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(label)
	var steal := Button.new()
	steal.text = "Steal (%d%%)" % roundi(PickpocketInteraction.chance(thief, victim, item) * 100.0)
	steal.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	steal.pressed.connect(_on_steal.bind(item))
	row.add_child(steal)
	return row


func _on_steal(item: ItemInstance) -> void:
	if PickpocketInteraction.steal(thief, victim, item):
		refresh()
	elif active == self and not PickpocketInteraction.can_pick(thief, victim):
		# Caught: the thief stood up, and a fight may be starting.
		close()


## Every way out ends here: Escape or the close button (UIStack popping
## the screen), a fight, the lift no longer possible, or a world change
## (UIStack.close_all).
func _finish() -> void:
	if active == self:
		active = null
	if CombatManager.combat_starting.is_connected(close):
		CombatManager.combat_starting.disconnect(close)
	var layer := get_parent()
	if is_instance_valid(layer):
		layer.queue_free()


func _exit_tree() -> void:
	if active == self:
		active = null
		if UIStack.is_open(self):
			UIStack.pop(self)


## One row; hovering it shows the item tooltip (item_tooltip.tscn), the
## card the bag shows for the same item.
class ItemRow extends HBoxContainer:
	var item: ItemInstance

	func _make_custom_tooltip(_for_text: String) -> Object:
		var tooltip: Control = TOOLTIP_SCENE.instantiate()
		tooltip.ready.connect(tooltip.show_item.bind(item))
		return tooltip
