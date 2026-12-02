class_name PersonalComputer
extends ScreenProp
## Someone's own computer: a colour monitor showing a late-90s desktop
## (DesktopOs) with their mail, personal log, files, recycling and a game. The shelter's own systems
## are green text Terminals; a PC is what a resident bought for themselves.
##
## It is off until first used. Sitting down powers it on (a self test, a
## splash, the log-on screen, then the desktop); after that it stays on,
## and the idle glass shows whatever was last on it.
##
## The log-on screen names `user_name`. With no `password` the PC is
## unlocked: Log On opens it. With one, the player types it in; once given,
## it is remembered (under `unlock_flag` when set, so it survives saves).
##
## A `hackable` locked PC can be broken into. The way in is the player's,
## not the machine's: a "Bypass" button on the game's own UI, under the
## screen, while the log-on screen is up. It opens the tool `hack_rules`
## names on the page: PASSCRACK.EXE (PasswordCrack) by default, HEX_PATCH.EXE
## (HexPatch) where the rules are HexPatchRules. Won, the PC unlocks and
## logs on; lost, it locks against hacking for good (under `unlock_flag` as
## "<flag>/hack_locked") and the button goes. Getting up or closing the
## window gives up: free before the first try or move, a loss after it.
##
## While seated the real pointer is hidden and the player's mouse and keys are pushed into the page, which
## draws its own pointer where the mouse meets the glass. Escape, or Log
## Off on the Halcyon menu, gets up.

## The OS's name on its splash and menu. "Halcyon 99" is a placeholder.
@export var os_name: String = "Halcyon 99"
## Shown in the self test ("Workstation B7-04").
@export var machine_label: String = ""
@export var mail: Array[PcDocument] = []
@export var log_entries: Array[PcDocument] = []
## What the Files window opens on: folders and files. Empty: no files.
@export var files: PcFolder
## What sits in the Recycling: shown only, nothing deletes or restores.
@export var recycling: PcFolder
## The clock's time at power-on, in minutes after midnight (a placeholder
## until the game keeps time).
@export var clock_start_minutes: int = 22 * 60 + 47
## The account on the log-on screen.
@export var user_name: String = ""
## Empty: no password, the PC is unlocked.
@export var password: String = ""
## A locked PC can be broken into.
@export var hackable: bool = true
## Which tool breaks in, and how hard it is. Empty: PASSCRACK.EXE at its
## defaults.
@export var hack_rules: PcHackRules
## Story flag the unlock is kept under ("<flag>/unlocked"). Empty: the PC
## only remembers the password until the game is closed.
@export var unlock_flag: String = ""

## The hack was won: the PC is unlocked and logged on.
signal hack_succeeded(pc: PersonalComputer)
## The hack was lost: the PC is locked against hacking for good.
signal hack_failed(pc: PersonalComputer)

var _desktop: DesktopOs = null
## The spill once the machine is on; it is dark until then.
var _light_on := 0.0
var _hid_mouse := false
## The bypass, on the game's UI rather than the page (made when first seated).
var _bypass_button: Button = null
## Locked against hacking, when there is no `unlock_flag` to keep it under.
var _hack_locked := false


func _setup_page() -> void:
	_desktop = _viewport.get_node("DesktopOs") as DesktopOs
	_desktop.setup(os_name, machine_label, mail, log_entries, clock_start_minutes, files, recycling)
	_desktop.set_login(user_name, password, _was_unlocked())
	_desktop.log_off_requested.connect(step_away)
	_desktop.logged_in.connect(_on_logged_in)
	_desktop.hack_succeeded.connect(_on_hack_succeeded)
	_desktop.hack_failed.connect(_on_hack_failed)
	_desktop.stage_changed.connect(_on_stage_changed)
	_light_on = light_idle
	light_idle = 0.0


func _show_idle() -> void:
	_desktop.go_idle()


func _show_content() -> void:
	if not _desktop.is_on():
		light_idle = _light_on
		_desktop.power_on()
	if Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
		Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
		_hid_mouse = true
	_refresh_bypass()


## Breaks the lock (the hacking minigame's win), and remembers it.
func unlock() -> void:
	_remember_unlock()
	if _desktop:
		_desktop.unlock()


func _was_unlocked() -> bool:
	return not unlock_flag.is_empty() and FlagManager.get_flag(unlock_flag + "/unlocked", false)


func _remember_unlock() -> void:
	if not password.is_empty() and not unlock_flag.is_empty():
		FlagManager.set_flag(unlock_flag + "/unlocked", true)


func _on_logged_in() -> void:
	_remember_unlock()


## The last hack lost: no hack will run here again.
func is_hack_locked() -> bool:
	if unlock_flag.is_empty():
		return _hack_locked
	return FlagManager.get_flag(unlock_flag + "/hack_locked", false)


func start_hack(seed_value: int = -1) -> bool:
	if not _can_hack():
		return false
	var started := _desktop.start_hack(hack_rules, seed_value)
	_refresh_bypass()
	return started


func _can_hack() -> bool:
	return hackable and _desktop != null and _desktop.stage == DesktopOs.Stage.LOGIN 			and _desktop.is_locked() and not _desktop.is_hacking() and not is_hack_locked()


func _on_hack_succeeded() -> void:
	_remember_unlock()
	_refresh_bypass()
	hack_succeeded.emit(self)


func _on_hack_failed() -> void:
	if unlock_flag.is_empty():
		_hack_locked = true
	else:
		FlagManager.set_flag(unlock_flag + "/hack_locked", true)
	disturb(BURST_SMALL)
	_refresh_bypass()
	hack_failed.emit(self)


func _on_stage_changed(_stage: DesktopOs.Stage) -> void:
	# The tube jumps as the picture switches mode.
	disturb(BURST_SMALL)
	_refresh_bypass()


## Shows the bypass while seated at a log-on screen it can break.
func _refresh_bypass() -> void:
	var show := active == self and _can_hack()
	if _bypass_button == null:
		if not show or _overlay == null:
			return
		_bypass_button = _make_bypass_button()
		_overlay.add_child(_bypass_button)
	_bypass_button.visible = show
	if not show:
		_pointer_on_page()


func _make_bypass_button() -> Button:
	var button := Button.new()
	button.name = "BypassButton"
	button.text = "Bypass"
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", 20)
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.06, 0.07, 0.09, 0.88)
	box.border_color = Color(0.55, 0.85, 0.6)
	box.set_border_width_all(2)
	box.set_corner_radius_all(4)
	box.set_content_margin_all(10)
	box.content_margin_left = 22
	box.content_margin_right = 22
	var lit := box.duplicate() as StyleBoxFlat
	lit.bg_color = Color(0.12, 0.2, 0.14, 0.95)
	button.add_theme_stylebox_override("normal", box)
	button.add_theme_stylebox_override("hover", lit)
	button.add_theme_stylebox_override("pressed", lit)
	button.add_theme_color_override("font_color", Color(0.75, 1.0, 0.8))
	button.add_theme_color_override("font_hover_color", Color.WHITE)
	button.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 12)
	button.grow_horizontal = Control.GROW_DIRECTION_BOTH
	button.grow_vertical = Control.GROW_DIRECTION_BEGIN
	button.pressed.connect(func(): start_hack())
	# The page draws its own pointer; over the game's button the real one
	# shows instead.
	button.mouse_entered.connect(func():
		if _hid_mouse:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE)
	button.mouse_exited.connect(_pointer_on_page)
	return button


func _pointer_on_page() -> void:
	if _hid_mouse and active == self:
		Input.mouse_mode = Input.MOUSE_MODE_HIDDEN


func _screen_input(event: InputEvent) -> bool:
	if event.is_action_pressed("ui_cancel"):
		step_away()
		return true
	var mouse := event as InputEventMouse
	if mouse:
		var at: Variant = _mouse_on_page(mouse.position)
		if at == null:
			return true
		var on_page := (at as Vector2).clamp(Vector2.ZERO, Vector2(_viewport.size) - Vector2.ONE)
		var moved := mouse.duplicate() as InputEventMouse
		moved.position = on_page
		moved.global_position = on_page
		_viewport.push_input(moved, true)
		return true
	if event is InputEventKey:
		_viewport.push_input(event, true)
	return true


func _on_release() -> void:
	if _desktop:
		_desktop.abort_hack()
	if _bypass_button:
		_bypass_button.visible = false
	_restore_mouse()


func _on_exit() -> void:
	_restore_mouse()


func _restore_mouse() -> void:
	if _hid_mouse:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_hid_mouse = false
