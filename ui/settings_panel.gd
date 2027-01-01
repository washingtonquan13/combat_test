class_name SettingsPanel
extends UIScreen
## The Settings screen: key bindings, volumes and display, all kept by the
## GameSettings autoload (see docs/systems/settings.md). Opened from the
## pause menu and the title screen, over them, like SaveLoadPanel.
##
## Controls lists GameSettings.ACTIONS with two key slots each. Clicking a
## slot waits for the next key (Escape cancels); a right click clears it.
## A key another action also uses is allowed and named in the row, since
## some keys are shared on purpose.

@onready var _close_button: Button = %CloseButton
@onready var _reset_button: Button = %ResetButton
@onready var _hint_label: Label = %HintLabel
@onready var _rows: GridContainer = %BindingRows
@onready var _master_slider: HSlider = %MasterSlider
@onready var _music_slider: HSlider = %MusicSlider
@onready var _fullscreen_check: Button = %FullscreenCheck
@onready var _vsync_check: Button = %VsyncCheck
@onready var _master_value: Label = %MasterValue
@onready var _music_value: Label = %MusicValue

const HINT := "Click a key to rebind it. Right click clears it."

var _illumination: OptionButton

## The slot waiting for a key: [action, slot index, button], or empty.
var _capturing: Array = []
## action -> its two slot buttons.
var _slot_buttons: Dictionary = {}
## action -> the label naming other actions on the same key.
var _clash_labels: Dictionary = {}


func _ready() -> void:
	visible = false
	_close_button.pressed.connect(close)
	_reset_button.pressed.connect(GameSettings.reset_bindings)
	_illumination = _add_display_choice("Global illumination", ["Off", "Low", "High", "Low, on screen", "High, on screen"],
			"Low: light that comes back from walls. High: reflections too. On screen: worked out from what the picture shows alone, much faster.")
	for button: Button in [_close_button, _reset_button, _fullscreen_check, _vsync_check, _illumination]:
		_style_button(button)
	_build_rows()
	_master_slider.value_changed.connect(func(v: float) -> void:
		GameSettings.set_master_volume(v / 100.0)
		_refresh())
	_music_slider.value_changed.connect(func(v: float) -> void:
		GameSettings.set_music_volume(v / 100.0)
		_refresh())
	_fullscreen_check.toggled.connect(func(on: bool) -> void:
		GameSettings.set_fullscreen(on)
		_refresh())
	_vsync_check.toggled.connect(func(on: bool) -> void:
		GameSettings.set_vsync(on)
		_refresh())
	_illumination.item_selected.connect(GameSettings.set_global_illumination)
	GameSettings.changed.connect(_refresh)
	visibility_changed.connect(func() -> void:
		_stop_capture()
		if visible:
			_refresh())


## One more row in the Display tab, below VSync's.
func _add_display_choice(text: String, choices: Array[String], hint: String) -> OptionButton:
	var label := Label.new()
	label.text = text
	var button := OptionButton.new()
	for choice in choices:
		button.add_item(choice)
	button.custom_minimum_size = _vsync_check.custom_minimum_size
	button.size_flags_horizontal = _vsync_check.size_flags_horizontal
	button.tooltip_text = hint
	_vsync_check.get_parent().add_child(label)
	_vsync_check.get_parent().add_child(button)
	return button


func _build_rows() -> void:
	var group := ""
	for row in GameSettings.ACTIONS:
		if row[2] != group:
			group = row[2]
			var heading := Label.new()
			heading.text = group.to_upper()
			heading.modulate = Color(1, 0.85, 0.5)
			_rows.add_child(heading)
			for i in 3:
				_rows.add_child(Control.new())
		var label := Label.new()
		label.text = row[1]
		label.custom_minimum_size.x = 260
		_rows.add_child(label)
		var buttons: Array[Button] = []
		for slot in GameSettings.KEYS_PER_ACTION:
			var button := Button.new()
			button.custom_minimum_size = Vector2(150, 28)
			_style_button(button)
			button.pressed.connect(_start_capture.bind(row[0], slot, button))
			button.gui_input.connect(_on_slot_input.bind(row[0], slot))
			_rows.add_child(button)
			buttons.append(button)
		_slot_buttons[row[0]] = buttons
		var clash := Label.new()
		clash.add_theme_color_override(&"font_color", Color(1, 0.38, 0.33))
		clash.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_rows.add_child(clash)
		_clash_labels[row[0]] = clash


func _refresh() -> void:
	for action in _slot_buttons:
		var keys := GameSettings.keys_of(action)
		var buttons: Array = _slot_buttons[action]
		for slot in buttons.size():
			var bound: bool = slot < keys.size()
			buttons[slot].text = GameSettings.key_name(keys[slot]) if bound else "unbound"
			if bound:
				buttons[slot].remove_theme_color_override(&"font_color")
			else:
				buttons[slot].add_theme_color_override(&"font_color", Color(0.55, 0.55, 0.6))
		var clashes: Array[String] = []
		for key in keys:
			for other in GameSettings.also_bound(action, key):
				if not other in clashes:
					clashes.append(other)
		_clash_labels[action].text = ("Also: " + ", ".join(clashes)) if not clashes.is_empty() else ""
	_master_slider.set_value_no_signal(GameSettings.master_volume * 100.0)
	_music_slider.set_value_no_signal(GameSettings.music_volume * 100.0)
	_fullscreen_check.set_pressed_no_signal(GameSettings.fullscreen)
	_vsync_check.set_pressed_no_signal(GameSettings.vsync)
	_master_value.text = "%d%%" % roundi(GameSettings.master_volume * 100.0)
	_music_value.text = "%d%%" % roundi(GameSettings.music_volume * 100.0)
	_fullscreen_check.text = "On" if GameSettings.fullscreen else "Off"
	_vsync_check.text = "On" if GameSettings.vsync else "Off"
	_illumination.select(GameSettings.global_illumination)


## A framed button that reads as clickable on the dark panel; a toggle
## that is on is lit gold.
static func _style_button(button: Button) -> void:
	for state: String in ["normal", "hover", "pressed", "focus"]:
		var box := StyleBoxFlat.new()
		box.bg_color = {"normal": Color(0.16, 0.16, 0.18), "hover": Color(0.24, 0.24, 0.27),
			"pressed": Color(0.42, 0.33, 0.14), "focus": Color(0, 0, 0, 0)}[state]
		box.draw_center = state != "focus"
		box.set_border_width_all(1)
		box.border_color = Color(0.85, 0.7, 0.35) if state in ["pressed", "focus"] else Color(0.36, 0.36, 0.4)
		box.set_corner_radius_all(3)
		box.set_content_margin_all(6)
		button.add_theme_stylebox_override(state, box)
	button.add_theme_stylebox_override(&"hover_pressed", button.get_theme_stylebox(&"pressed"))


func _start_capture(action: StringName, slot: int, button: Button) -> void:
	_stop_capture()
	_capturing = [action, slot, button]
	button.text = "Press a key…"
	_hint_label.text = "Press a key for %s. Escape cancels." % _label_of(action)


func _stop_capture() -> void:
	if _capturing.is_empty():
		return
	_capturing = []
	_hint_label.text = HINT
	_refresh()


func _on_slot_input(event: InputEvent, action: StringName, slot: int) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		_stop_capture()
		GameSettings.bind(action, slot, null)
		accept_event()


## Ahead of everything else while a slot waits, so the key neither
## triggers its game action nor (Escape) closes this screen.
func _input(event: InputEvent) -> void:
	if _capturing.is_empty() or not event is InputEventKey:
		return
	get_viewport().set_input_as_handled()
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return
	if key.physical_keycode == KEY_ESCAPE:
		_stop_capture()
		return
	var action: StringName = _capturing[0]
	var slot: int = _capturing[1]
	_capturing = []
	_hint_label.text = HINT
	GameSettings.bind(action, slot, captured_key(key))


## The binding a key press makes: its physical key, plus Shift, Ctrl or
## Alt when held with another key (a modifier pressed alone binds itself).
static func captured_key(pressed: InputEventKey) -> InputEventKey:
	var key := InputEventKey.new()
	key.physical_keycode = pressed.physical_keycode
	var is_modifier: bool = pressed.physical_keycode in [KEY_SHIFT, KEY_CTRL, KEY_ALT, KEY_META]
	if not is_modifier:
		key.shift_pressed = pressed.shift_pressed
		key.ctrl_pressed = pressed.ctrl_pressed
		key.alt_pressed = pressed.alt_pressed
	return key


static func _label_of(action: StringName) -> String:
	for row in GameSettings.ACTIONS:
		if row[0] == action:
			return row[1]
	return String(action)
