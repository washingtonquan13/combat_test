class_name RetroToolWindow
extends Panel
## The window of a third-party tool of the late 90s, run over a locked
## PersonalComputer's log-on screen: the grey and navy of its own palette
## (not the Halcyon desktop's), a title bar that drags, a close box, and the
## small notice boxes ACCESS GRANTED and ACCESS VIOLATION. HexPatch and
## PasswordCrack are the tools; the rules they take name which one runs
## (PcHackRules.make_window).
##
## A tool emits `succeeded` once ACCESS GRANTED has shown, `failed` once
## the player has read the violation, and `closed` from the close box.
## `acted` turns on with the first move that costs anything: from then on
## walking away is a loss (DesktopOs.abort_hack reads it).

signal succeeded
signal failed
signal closed

const FACE := Color("#C0C0C0")
const WHITE := Color("#FFFFFF")
const SHADE := Color("#808080")
const DARK := Color("#404040")
const LIT := Color("#DFDFDF")
const NAVY := Color("#000080")
const TEAL := Color("#008080")
const YELLOW := Color("#FFFF00")
const CYAN := Color("#00FFFF")
const RED := Color("#C00000")
const INK := Color.BLACK

const TITLE_HEIGHT := 24
const CLOSE_SIZE := 18
## How long ACCESS GRANTED shows before the window goes.
const GRANTED_TIME := 1.2

## The title bar's text, and the notices'.
var window_title := ""
## The player has made a move that costs: giving up now is a loss.
var acted := false

var _done := false
var _won := false
var _granted_left := -1.0
var _dragging := false
var _grab := Vector2.ZERO
var _title_bar: Control
var _close: Button


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = _make_theme()
	add_theme_stylebox_override("panel", _bevel(false, true))


## Deals a new puzzle under `rules`. A `seed_value` of -1 picks one at
## random. Each tool takes its own kind of rules.
func start(_rules: PcHackRules, _seed_value: int = -1) -> void:
	pass


## Won or lost: the window takes no more moves.
func is_done() -> bool:
	return _done


## Won: ACCESS GRANTED is showing, or has shown.
func is_won() -> bool:
	return _won


func _process(delta: float) -> void:
	if _granted_left >= 0.0:
		_granted_left -= delta
		if _granted_left < 0.0:
			succeeded.emit()


## Ends the run won: ACCESS GRANTED, then `succeeded` by itself.
func _grant() -> Panel:
	_done = true
	_won = true
	_granted_left = GRANTED_TIME
	_title_bar.queue_redraw()
	_close.disabled = true
	var box := _make_notice("ACCESS GRANTED", false)
	add_child(box)
	return box


## Ends the run lost: the violation box, whose OK emits `failed`.
func _violate(message: String) -> Panel:
	_done = true
	_title_bar.queue_redraw()
	_close.disabled = true
	var box := _make_notice(message, true)
	add_child(box)
	return box


# --- Building the window -----------------------------------------------------

func _build_title_bar() -> void:
	_title_bar = Control.new()
	_title_bar.position = Vector2(3, 3)
	_title_bar.size = Vector2(size.x - 6, TITLE_HEIGHT)
	_title_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	_title_bar.draw.connect(func(): _draw_title(_title_bar, window_title))
	_title_bar.gui_input.connect(_on_title_input)
	add_child(_title_bar)
	_close = _close_box()
	_close.position = Vector2(_title_bar.size.x - CLOSE_SIZE - 3, 3)
	_close.pressed.connect(func(): closed.emit())
	_title_bar.add_child(_close)


func _button(text: String, parent: Control) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(72, 28)
	# Button can't shadow its text, so a disabled label is drawn here.
	button.add_theme_color_override("font_disabled_color", Color.TRANSPARENT)
	button.draw.connect(_draw_etched.bind(button))
	parent.add_child(button)
	return button


## Win98's disabled label: grey, with a white copy a pixel down and right.
func _draw_etched(button: Button) -> void:
	if not button.disabled:
		return
	var font := button.get_theme_font("font")
	var font_size := button.get_theme_font_size("font_size")
	var width := font.get_string_size(button.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var at := Vector2(floorf((button.size.x - width) * 0.5),
			floorf((button.size.y + font.get_ascent(font_size) - font.get_descent(font_size)) * 0.5))
	button.draw_string(font, at + Vector2.ONE, button.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, WHITE)
	button.draw_string(font, at, button.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, SHADE)


func _close_box() -> Button:
	var close := Button.new()
	close.focus_mode = Control.FOCUS_NONE
	close.size = Vector2(CLOSE_SIZE, CLOSE_SIZE - 2)
	var tight := _bevel(false, true)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		tight.set_content_margin(side, 0)
	var tight_pushed := _bevel(true, true)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		tight_pushed.set_content_margin(side, 0)
	for state in ["normal", "hover", "disabled"]:
		close.add_theme_stylebox_override(state, tight)
	close.add_theme_stylebox_override("pressed", tight_pushed)
	close.add_theme_stylebox_override("hover_pressed", tight_pushed)
	# An X of two-pixel steps, drawn: the font's own is taller than the box.
	close.draw.connect(func():
		var ink := SHADE if close.disabled else INK
		var o := Vector2(4, 3)
		for i in 8:
			close.draw_rect(Rect2(o + Vector2(i, i), Vector2(2, 1)), ink)
			close.draw_rect(Rect2(o + Vector2(7 - i, i), Vector2(2, 1)), ink))
	return close


## A small modal box over the window: the lock-out (with OK, which emits
## `failed`) or the grant (no button; the window closes by itself).
func _make_notice(message: String, with_ok: bool) -> Panel:
	var box := Panel.new()
	box.add_theme_stylebox_override("panel", _bevel(false, true))
	box.size = Vector2(380, 132 if with_ok else 84)
	box.position = ((size - box.size) * 0.5).floor()
	box.mouse_filter = Control.MOUSE_FILTER_STOP
	var bar := Control.new()
	bar.position = Vector2(3, 3)
	bar.size = Vector2(box.size.x - 6, TITLE_HEIGHT)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.draw.connect(func(): _draw_title(bar, window_title))
	box.add_child(bar)
	var text := Label.new()
	text.text = message
	text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	text.position = Vector2(8, 44)
	text.size = Vector2(box.size.x - 16, 25)
	box.add_child(text)
	if not with_ok:
		return box
	var ok := Button.new()
	ok.text = "OK"
	ok.focus_mode = Control.FOCUS_NONE
	ok.size = Vector2(84, 28)
	ok.position = Vector2(floorf((box.size.x - 84) * 0.5), box.size.y - 40)
	ok.pressed.connect(func(): failed.emit())
	box.add_child(ok)
	return box


## A navy band with the title in white, set bold by drawing it twice a
## pixel apart.
func _draw_title(bar: Control, title: String) -> void:
	# Behind a notice box the window is inactive: Win98 greys its title.
	bar.draw_rect(Rect2(Vector2.ZERO, bar.size), SHADE if bar == _title_bar and _done else NAVY)
	var font := bar.get_theme_default_font()
	var font_size := bar.get_theme_default_font_size()
	var baseline := floorf((TITLE_HEIGHT + font.get_ascent(font_size) - font.get_descent(font_size)) * 0.5)
	for dx in 2:
		bar.draw_string(font, Vector2(6 + dx, baseline), title, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, WHITE)


func _on_title_input(event: InputEvent) -> void:
	var press := event as InputEventMouseButton
	if press and press.button_index == MOUSE_BUTTON_LEFT:
		_dragging = press.pressed
		_grab = press.position
		return
	var motion := event as InputEventMouseMotion
	if motion and _dragging:
		# Kept clear of the glass's curved edge, like the desktop's windows.
		var low := Vector2.ONE * DesktopOs.SAFE
		var high := DesktopOs.DESIGN - Vector2.ONE * (DesktopOs.SAFE + 8) - size
		position = (position + motion.position - _grab).clamp(low, high)


func _bevel(sunken: bool, double: bool) -> BevelBox:
	var box := BevelBox.new()
	box.sunken = sunken
	box.double = double
	box.fill = FACE
	box.light = WHITE if sunken else LIT
	box.highlight = LIT if sunken else WHITE
	box.shade = SHADE
	box.dark = DARK
	return box


func _make_theme() -> Theme:
	# No font here: the desktop's pixel font comes down from its Theme.
	var t := Theme.new()
	var raised := _bevel(false, true)
	raised.content_margin_left = 8
	raised.content_margin_right = 8
	raised.content_margin_top = 1
	raised.content_margin_bottom = 1
	var pushed := _bevel(true, true)
	pushed.content_margin_left = 9
	pushed.content_margin_right = 7
	pushed.content_margin_top = 2
	pushed.content_margin_bottom = 0
	for state in ["normal", "hover", "disabled"]:
		t.set_stylebox(state, "Button", raised)
	t.set_stylebox("pressed", "Button", pushed)
	t.set_stylebox("hover_pressed", "Button", pushed)
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	for state in ["font_color", "font_hover_color", "font_pressed_color",
			"font_hover_pressed_color", "font_focus_color"]:
		t.set_color(state, "Button", INK)
	t.set_color("font_disabled_color", "Button", SHADE)
	t.set_color("font_color", "Label", INK)
	return t
