class_name CarriedPanel
extends PanelContainer
## What a carried crate, barrel or body holds, as a small window over the
## character sheet: "Open" on it in the bag (ContextMenu). Items drag
## between it and the bag like between any two grids. Dragging its title
## bar moves it about the sheet. It closes with the
## sheet, with its own button, or when the thing is put back in the world.

const INVENTORY_SCENE: String = "res://systems/inventory_system/inventory.tscn"
const CELL: int = 48
const MAX_ROWS: int = 6

var _carried: Carried = null
var _moving: bool = false


## Opens `carried` over `sheet`, near `at` (screen). One window per thing.
static func open(carried: Carried, sheet: Control, at: Vector2) -> CarriedPanel:
	for other in sheet.get_children():
		if other is CarriedPanel and other._carried == carried:
			return other
	var panel := CarriedPanel.new()
	panel._carried = carried
	sheet.add_child(panel)
	panel._build()
	panel.reset_size()
	var room: Vector2 = sheet.size - panel.size
	panel.position = (at - sheet.global_position).clamp(Vector2.ZERO, room.max(Vector2.ZERO))
	return panel


func _build() -> void:
	var column := VBoxContainer.new()
	add_child(column)
	var bar := HBoxContainer.new()
	column.add_child(bar)
	bar.mouse_filter = Control.MOUSE_FILTER_STOP
	bar.mouse_default_cursor_shape = Control.CURSOR_MOVE
	bar.gui_input.connect(_on_bar_input)
	var title := Label.new()
	title.text = _carried.label
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(title)
	var close := Button.new()
	close.text = "X"
	close.pressed.connect(queue_free)
	bar.add_child(close)

	var held: ItemContainer = _carried.contents
	var grid: Inventory = (load(INVENTORY_SCENE) as PackedScene).instantiate()
	column.add_child(grid)
	grid.cell_size_px = CELL
	grid.width = held.width
	grid.height = held.height
	grid.visible_width = held.width
	grid.visible_height = mini(held.height, MAX_ROWS)
	# Nothing goes inside itself, or inside something it holds.
	var mine: Carried = _carried
	grid.accepts = func(item: ItemInstance) -> bool:
		return item.carried == null or not item.carried.holds(mine)
	grid.bind(held)

	_carried.put_back.connect(queue_free)
	get_parent().visibility_changed.connect(_on_sheet_visibility)


## The title bar is the handle: held, the window follows the mouse and
## stays inside the sheet.
func _on_bar_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_moving = event.pressed
		if _moving:
			move_to_front()
	elif event is InputEventMouseMotion and _moving:
		var room: Vector2 = ((get_parent() as Control).size - size).max(Vector2.ZERO)
		position = (position + event.relative).clamp(Vector2.ZERO, room)


func _on_sheet_visibility() -> void:
	if not (get_parent() as Control).is_visible_in_tree():
		queue_free()
