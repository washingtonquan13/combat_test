class_name DebugTimePanel
extends Control
## The Time tab's content: debug-only control of GameClock
## (docs/systems/time.md). Root-level like DebugMusicPanel, referenced via
## @onready from party_overview.gd, which hides %TabTime outside a debug build;
## this script's own _ready()/_process() no-op there too.
##
## Jumps go through GameClock.advance_to_hour()/advance(), the same path as
## rest and travel, so the sky steps at once and listeners see a skip. Speed
## writes GameClock.time_scale, which is not saved, so a debug speed never
## reaches a save file. Nothing here overrides a pin: a pinned sky stays
## pinned, and the readout says so.

const Cel := preload("res://world/sky/celestial.gd")

## Label -> hour. Dawn mirrors dusk about noon: the sun 3 degrees up, rising.
const JUMPS := [["Dawn", 24.0 - Cel.DUSK_HOUR], ["Noon", 12.0], ["Dusk", Cel.DUSK_HOUR], ["Midnight", 0.0]]
const SPEEDS := [["Pause", 0.0], ["1x", 1.0], ["10x", 10.0], ["60x", 60.0]]

var _readout: Label
var _hour_slider: HSlider
var _hour_value: Label


func _ready() -> void:
	if not OS.is_debug_build():
		return
	_build()


func _process(_delta: float) -> void:
	if not OS.is_debug_build() or not is_visible_in_tree():
		return
	_update_readout()


func refresh() -> void:
	if not OS.is_debug_build() or _readout == null:
		return
	_update_readout()


func _build() -> void:
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 24)
	for side in ["top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 20)
	add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	margin.add_child(box)

	var header := Label.new()
	header.text = "Time"
	box.add_child(header)
	box.add_child(HSeparator.new())

	_readout = Label.new()
	box.add_child(_readout)
	box.add_child(HSeparator.new())

	box.add_child(_caption("Jump to (forward, like rest)"))
	var jumps := _row(box)
	for jump in JUMPS:
		var hour: float = jump[1]
		_button(jumps, jump[0], func(): GameClock.advance_to_hour(hour))
	_button(jumps, "Next day", func(): GameClock.advance(GameClock.DAY_SECONDS))

	var slider_row := _row(box)
	_hour_slider = HSlider.new()
	_hour_slider.min_value = 0.0
	_hour_slider.max_value = 24.0
	_hour_slider.step = 0.25
	_hour_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hour_slider.value_changed.connect(func(v: float): _hour_value.text = _clock_text(v))
	slider_row.add_child(_hour_slider)
	_hour_value = Label.new()
	_hour_value.text = _clock_text(0.0)
	slider_row.add_child(_hour_value)
	_button(slider_row, "Go", func(): GameClock.advance_to_hour(_hour_slider.value))

	box.add_child(_caption("Speed (not saved)"))
	var speeds := _row(box)
	for speed in SPEEDS:
		var scale: float = speed[1]
		_button(speeds, speed[0], func(): GameClock.time_scale = scale)

	_update_readout()


func _update_readout() -> void:
	var day_fraction: float = GameClock.day_fraction()
	var sun := Cel.elevation_deg(Cel.sun_dir(day_fraction))
	var phase: float = GameClock.moon_phase()
	var lines := PackedStringArray([
		"Day %d, %s" % [GameClock.day(), _clock_text(GameClock.hour())],
		"Sun %.1f°" % sun,
		"Moon phase %.2f (%s), %d%% lit" % [phase, _phase_name(phase),
				roundi(Cel.moon_lit_fraction(phase) * 100.0)],
		"Clock: %s" % _mode_text(),
	])
	_readout.text = "\n".join(lines)


## What moves the clock (and the sky) right now.
func _mode_text() -> String:
	var rig := _focused_rig()
	if rig != null and rig.pin_hour() >= 0.0:
		return "sky pinned at %s (clock keeps running)" % _clock_text(rig.pin_hour())
	if WorldManager.context() == null:
		return "held (no world loaded)"
	if CombatManager.watched_fight() != null:
		return "combat rounds (6 s each)"
	if is_zero_approx(GameClock.time_scale):
		return "paused"
	return "live, %sx" % str(GameClock.time_scale)


## The sky rig of the world the player looks at, if it has one.
func _focused_rig() -> SkyDriver:
	var focused: Viewport = WorldManager.focused_viewport()
	for node in get_tree().get_nodes_in_group(SkyDriver.GROUP):
		var rig := node as SkyDriver
		if rig != null and rig.profile != null \
				and (focused == null or rig.get_viewport() == focused):
			return rig
	return null


static func _phase_name(phase: float) -> String:
	const NAMES := ["new", "waxing crescent", "first quarter", "waxing gibbous",
			"full", "waning gibbous", "last quarter", "waning crescent"]
	return NAMES[int(round(phase * 8.0)) % 8]


static func _clock_text(hour: float) -> String:
	var minutes := int(round(fposmod(hour, 24.0) * 60.0)) % (24 * 60)
	return "%02d:%02d" % [minutes / 60, minutes % 60]


static func _caption(text: String) -> Label:
	var label := Label.new()
	label.text = text
	return label


static func _row(parent: Container) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)
	return row


static func _button(parent: Container, text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(action)
	parent.add_child(button)
	return button
