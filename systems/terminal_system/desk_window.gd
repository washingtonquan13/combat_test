class_name DeskWindow
extends Panel
## A window on DesktopOs's desk: a double-bevelled frame and a title bar
## with the close box at its left end. The bar drags the window and lights
## while it is the one in front. What sits inside is the subclass's
## (ReaderWindow, FolderWindow, FileWindow, MothlightWindow); it lays its
## parts out in content_rect().
##
## DesktopOs owns the order: it raises a window on a click, gives it its
## bar button (task_button) and calls set_active and focus_content.

## The close box was pressed. DesktopOs hides the window.
signal closed

const TITLE_HEIGHT := 24
const CLOSE_SIZE := 18

var title: String:
	set(value):
		title = value
		if _title_bar:
			_title_bar.queue_redraw()
		if task_button:
			task_button.text = value
var task_button: Button = null
var _active := true
var _grab := Vector2.ZERO
var _dragging := false
var _title_bar: Control

static var _close_mark: Texture2D
static var _idle_pick: StyleBoxFlat


func _init(window_title: String, window_size: Vector2) -> void:
	size = window_size
	var frame := BevelBox.new()
	frame.double = true
	add_theme_stylebox_override("panel", frame)
	mouse_filter = Control.MOUSE_FILTER_STOP

	_title_bar = Control.new()
	_title_bar.position = Vector2(3, 3)
	_title_bar.size = Vector2(window_size.x - 6, TITLE_HEIGHT)
	_title_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	_title_bar.draw.connect(_draw_title)
	_title_bar.gui_input.connect(_on_title_input)
	add_child(_title_bar)
	title = window_title

	var close := Button.new()
	close.name = "Close"
	close.icon = _close_icon()
	close.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	close.focus_mode = Control.FOCUS_NONE
	var tight := BevelBox.new()
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		tight.set_content_margin(side, 0)
	var tight_pushed := tight.duplicate() as BevelBox
	tight_pushed.sunken = true
	for state in ["normal", "hover", "disabled"]:
		close.add_theme_stylebox_override(state, tight)
	close.add_theme_stylebox_override("pressed", tight_pushed)
	close.add_theme_stylebox_override("hover_pressed", tight_pushed)
	var inset := (TITLE_HEIGHT - CLOSE_SIZE) / 2
	close.position = Vector2(inset, inset)
	close.size = Vector2(CLOSE_SIZE, CLOSE_SIZE)
	close.pressed.connect(func(): closed.emit())
	_title_bar.add_child(close)


## The space under the title bar, inside the frame, in the window's own
## coordinates.
func content_rect() -> Rect2:
	var top := TITLE_HEIGHT + 8.0
	return Rect2(7, top, size.x - 14, size.y - top - 7)


## Lit as the window in front, or greyed behind another.
func set_active(on: bool) -> void:
	_active = on
	_title_bar.queue_redraw()


## Gives the keyboard to whatever in the window takes it. Called when the
## window comes to the front.
func focus_content() -> void:
	pass


## The window was closed, or the player logged off: it goes back to how it
## first opens. Not called when the player only gets up.
func on_closed() -> void:
	pass


## The player got up: anything running stops.
func go_idle() -> void:
	pass


func _draw_title() -> void:
	# A flat band with the close box and the title, lit while the window is
	# the one in front.
	var r := Rect2(Vector2.ZERO, _title_bar.size)
	var a := DesktopOs.TITLE_A if _active else DesktopOs.TITLE_IDLE_A
	var b := DesktopOs.TITLE_B if _active else DesktopOs.TITLE_IDLE_B
	_title_bar.draw_rect(r, a)
	var font := _title_bar.get_theme_default_font()
	var colour := Color.WHITE if _active else Color(0.86, 0.86, 0.84)
	var baseline := (TITLE_HEIGHT + font.get_ascent(DesktopOs.FONT_SIZE) - font.get_descent(DesktopOs.FONT_SIZE)) * 0.5
	var text_x := float(TITLE_HEIGHT + 4)
	_title_bar.draw_string(font, Vector2(text_x, baseline), title, HORIZONTAL_ALIGNMENT_LEFT,
			r.size.x - text_x - 4, DesktopOs.FONT_SIZE, colour)
	# A lit edge along the bottom of the band.
	_title_bar.draw_rect(Rect2(0, r.end.y - 2, r.size.x, 2), b)


func _on_title_input(event: InputEvent) -> void:
	var press := event as InputEventMouseButton
	if press and press.button_index == MOUSE_BUTTON_LEFT:
		_dragging = press.pressed
		_grab = press.position
		return
	var motion := event as InputEventMouseMotion
	if motion and _dragging:
		# Wholly on the desk, under the bar and clear of the glass's curved
		# edge, so the close box and the text are always in sight.
		var low := Vector2(DesktopOs.SAFE, DesktopOs.BAR_HEIGHT + 4)
		# The far corners round in deepest, so the bottom right keeps more.
		var high := DesktopOs.DESIGN - Vector2.ONE * (DesktopOs.SAFE + 8) - size
		position = (position + motion.position - _grab).clamp(low, high)


## Greys a list's selection while its window is behind another, so only
## the window in front shows a lit pick.
static func dim_selection(list: ItemList, dim: bool) -> void:
	if not dim:
		list.remove_theme_stylebox_override("selected")
		list.remove_theme_stylebox_override("selected_focus")
		list.remove_theme_color_override("font_selected_color")
		return
	if _idle_pick == null:
		_idle_pick = StyleBoxFlat.new()
		_idle_pick.bg_color = DesktopOs.TITLE_IDLE_B
	list.add_theme_stylebox_override("selected", _idle_pick)
	list.add_theme_stylebox_override("selected_focus", _idle_pick)
	list.add_theme_color_override("font_selected_color", DesktopOs.INK)


## The close box's mark: a cross two pixels thick.
static func _close_icon() -> Texture2D:
	if _close_mark == null:
		var image := Image.create_empty(10, 10, false, Image.FORMAT_RGBA8)
		for i in 10:
			for j in [i, 9 - i]:
				image.set_pixel(i, j, DesktopOs.INK)
				if i < 9:
					image.set_pixel(i + 1, j, DesktopOs.INK)
		_close_mark = ImageTexture.create_from_image(image)
	return _close_mark
