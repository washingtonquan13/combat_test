extends Node
## The player's settings: key bindings, volumes and display. Saved to
## user://settings.cfg (a ConfigFile) and applied at startup, so they hold
## across runs and are not part of any save game. The Settings screen
## (ui/settings_panel.gd) edits them through this autoload; nothing else
## writes them.
##
## Bindings are the InputMap itself. project.godot holds the defaults; this
## file only stores the actions the player rebound, and only the ones in
## ACTIONS can be rebound. Debug and test actions stay as authored.
## See docs/systems/settings.md.

signal changed

const PATH := "user://settings.cfg"

## How many keys one action can hold on the Controls tab.
const KEYS_PER_ACTION := 2

## The rebindable actions, as [action, label, group], in the order the
## Controls tab lists them.
const ACTIONS: Array = [
	[&"camera_pan_forward", "Camera forward", "Camera"],
	[&"camera_pan_backward", "Camera back", "Camera"],
	[&"camera_pan_left", "Camera left", "Camera"],
	[&"camera_pan_right", "Camera right", "Camera"],
	[&"camera_rotate_left", "Rotate camera left", "Camera"],
	[&"camera_rotate_right", "Rotate camera right", "Camera"],
	[&"camera_center", "Centre on the party", "Camera"],
	[&"camera_character_mode", "Character view", "Camera"],
	[&"cycle_selection_next", "Next character", "Party"],
	[&"cycle_selection_previous", "Previous character", "Party"],
	[&"select_additive", "Add to selection (hold)", "Party"],
	[&"box_select", "Box select (hold)", "Party"],
	[&"show_sneak_cones", "Show sneak cones (hold)", "Party"],
	[&"highlight_interactables", "Highlight interactables (hold)", "Party"],
	[&"toggle_sneak", "Sneak", "Party"],
	[&"interact", "Interact", "Actions"],
	[&"end_turn", "End turn", "Actions"],
	[&"delay_turn", "Delay turn", "Actions"],
	[&"swap_weapon_set", "Swap weapon set", "Actions"],
	[&"prop_turn_axis", "Held prop: next turn axis", "Actions"],
	[&"make_camp", "Make or break camp", "Actions"],
	[&"open_party_overview", "Character sheet", "Actions"],
	[&"hotbar_1", "Hotbar slot 1", "Hotbar"],
	[&"hotbar_2", "Hotbar slot 2", "Hotbar"],
	[&"hotbar_3", "Hotbar slot 3", "Hotbar"],
	[&"hotbar_4", "Hotbar slot 4", "Hotbar"],
	[&"hotbar_5", "Hotbar slot 5", "Hotbar"],
	[&"hotbar_6", "Hotbar slot 6", "Hotbar"],
	[&"hotbar_7", "Hotbar slot 7", "Hotbar"],
	[&"hotbar_8", "Hotbar slot 8", "Hotbar"],
	[&"hotbar_9", "Hotbar slot 9", "Hotbar"],
	[&"hotbar_10", "Hotbar slot 10", "Hotbar"],
]

## Linear volume, 0 to 1, of the whole game and of the music.
var master_volume: float = 1.0
var music_volume: float = 1.0
var fullscreen: bool = false
var vsync: bool = false
## Global illumination is Emberlight (systems/light_system): LOW is light that
## comes back from walls and the sky, in every area; HIGH adds reflections.
## ON_SCREEN and ON_SCREEN_HIGH are the same two worked out from the picture
## alone, far cheaper. OFF means it is not even loaded.
enum GlobalIllumination { OFF, LOW, HIGH, ON_SCREEN, ON_SCREEN_HIGH }
var global_illumination: GlobalIllumination = GlobalIllumination.LOW

const EMBER_WORLD := "res://systems/light_system/ember_world.gd"
var _ember_world: Node = null

## Each rebindable action's events as project.godot authors them, kept
## before anything saved is applied, for Reset.
var _defaults: Dictionary = {}
var _path: String = PATH


func _ready() -> void:
	for row in ACTIONS:
		_defaults[row[0]] = InputMap.action_get_events(row[0])
	fullscreen = DisplayServer.window_get_mode() >= DisplayServer.WINDOW_MODE_FULLSCREEN
	vsync = DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED
	load_settings()


## The keyboard keys bound to action, in order (mouse and pad events are
## not shown or rebound here).
func keys_of(action: StringName) -> Array[InputEventKey]:
	var keys: Array[InputEventKey] = []
	for event in InputMap.action_get_events(action):
		if event is InputEventKey:
			keys.append(event)
	return keys


## Binds key as the action's slot-th key (0 or 1), replacing what was
## there. A null key clears the slot. Saves.
func bind(action: StringName, slot: int, key: InputEventKey) -> void:
	var keys := keys_of(action)
	if slot < keys.size():
		InputMap.action_erase_event(action, keys[slot])
		keys.remove_at(slot)
	if key:
		keys.insert(mini(slot, keys.size()), key)
	for old in keys_of(action):
		InputMap.action_erase_event(action, old)
	for event in keys:
		InputMap.action_add_event(action, event)
	save_settings()
	changed.emit()


## The other rebindable actions this key also triggers, by label: shown
## as a warning, not refused, since some keys are shared on purpose
## (Space both interacts and ends a turn).
func also_bound(action: StringName, key: InputEventKey) -> Array[String]:
	var labels: Array[String] = []
	for row in ACTIONS:
		if row[0] == action:
			continue
		for other in keys_of(row[0]):
			if _same_key(other, key):
				labels.append(row[1])
	return labels


## Every action back to project.godot's keys. Saves.
func reset_bindings() -> void:
	for action in _defaults:
		_set_events(action, _defaults[action])
	save_settings()
	changed.emit()


func set_master_volume(value: float) -> void:
	master_volume = clampf(value, 0.0, 1.0)
	_apply_audio()
	save_settings()


func set_music_volume(value: float) -> void:
	music_volume = clampf(value, 0.0, 1.0)
	_apply_audio()
	save_settings()


func set_fullscreen(value: bool) -> void:
	fullscreen = value
	_apply_display()
	save_settings()


func set_vsync(value: bool) -> void:
	vsync = value
	_apply_display()
	save_settings()


func set_global_illumination(value: GlobalIllumination) -> void:
	global_illumination = value
	_apply_global_illumination()
	save_settings()


## A key's name as the player reads it, modifiers included.
static func key_name(key: InputEventKey) -> String:
	if key == null:
		return ""
	return key.as_text_physical_keycode().replace(" (Physical)", "")


func save_settings() -> void:
	var file := ConfigFile.new()
	for action in _defaults:
		if _is_default(action):
			continue
		var keys: Array = []
		for key in keys_of(action):
			keys.append(_key_to_dict(key))
		file.set_value("input", action, keys)
	file.set_value("audio", "master", master_volume)
	file.set_value("audio", "music", music_volume)
	file.set_value("display", "fullscreen", fullscreen)
	file.set_value("display", "vsync", vsync)
	file.set_value("display", "global_illumination", global_illumination)
	file.save(_path)


## Applies what is saved. A missing file or key leaves the default.
func load_settings() -> void:
	var file := ConfigFile.new()
	if file.load(_path) == OK:
		if file.has_section("input"):
			for action in file.get_section_keys("input"):
				if not _defaults.has(StringName(action)):
					continue
				var events: Array[InputEvent] = []
				for entry in file.get_value("input", action, []):
					events.append(_dict_to_key(entry))
				# The action's mouse or pad events are not saved; keep them.
				for event in _defaults[StringName(action)]:
					if not event is InputEventKey:
						events.append(event)
				_set_events(StringName(action), events)
		master_volume = file.get_value("audio", "master", master_volume)
		music_volume = file.get_value("audio", "music", music_volume)
		if file.has_section_key("display", "fullscreen"):
			fullscreen = file.get_value("display", "fullscreen")
			vsync = file.get_value("display", "vsync", vsync)
			_apply_display()
		global_illumination = clampi(file.get_value("display", "global_illumination", global_illumination), 0, GlobalIllumination.ON_SCREEN_HIGH) as GlobalIllumination
	_apply_global_illumination.call_deferred()
	_apply_audio()
	changed.emit()


func _apply_audio() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(master_volume))
	# The music director owns its bus's level (ducking, pausing) and adds
	# its own volume_db to them, so the slider goes through it.
	Music.volume_db = linear_to_db(music_volume)


func _apply_display() -> void:
	if DisplayServer.get_name() == "headless":
		return
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen
			else DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync
			else DisplayServer.VSYNC_DISABLED)


func _apply_global_illumination() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var mirrors := global_illumination in [GlobalIllumination.HIGH, GlobalIllumination.ON_SCREEN_HIGH]
	var on_screen := global_illumination >= GlobalIllumination.ON_SCREEN
	if _ember_world:
		if global_illumination != GlobalIllumination.OFF and _ember_world.reflections == mirrors \
				and _ember_world.on_screen == on_screen:
			return
		_ember_world.queue_free()
		_ember_world = null
	if global_illumination != GlobalIllumination.OFF:
		_ember_world = load(EMBER_WORLD).new()
		_ember_world.reflections = mirrors
		_ember_world.on_screen = on_screen
		add_child(_ember_world)


func _set_events(action: StringName, events: Array) -> void:
	InputMap.action_erase_events(action)
	for event in events:
		InputMap.action_add_event(action, event)


func _is_default(action: StringName) -> bool:
	var now := keys_of(action)
	var was: Array[InputEventKey] = []
	for event in _defaults[action]:
		if event is InputEventKey:
			was.append(event)
	if now.size() != was.size():
		return false
	for i in now.size():
		if not _same_key(now[i], was[i]):
			return false
	return true


static func _same_key(a: InputEventKey, b: InputEventKey) -> bool:
	return a.physical_keycode == b.physical_keycode and a.shift_pressed == b.shift_pressed \
			and a.ctrl_pressed == b.ctrl_pressed and a.alt_pressed == b.alt_pressed


static func _key_to_dict(key: InputEventKey) -> Dictionary:
	return {"key": key.physical_keycode, "shift": key.shift_pressed,
			"ctrl": key.ctrl_pressed, "alt": key.alt_pressed}


static func _dict_to_key(entry: Dictionary) -> InputEventKey:
	var key := InputEventKey.new()
	key.physical_keycode = entry.get("key", KEY_NONE)
	key.shift_pressed = entry.get("shift", false)
	key.ctrl_pressed = entry.get("ctrl", false)
	key.alt_pressed = entry.get("alt", false)
	return key
