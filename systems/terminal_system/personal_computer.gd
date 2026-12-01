class_name PersonalComputer
extends ScreenProp
## Someone's own computer: a colour monitor showing a late-90s desktop
## (DesktopOs) with their mail and personal log. The shelter's own systems
## are green text Terminals; a PC is what a resident bought for themselves.
##
## It is off until first used. Sitting down powers it on (a self test, a
## splash, then the desktop); after that it stays on, and the idle glass
## shows the desktop as it was left. While seated the real pointer is
## hidden and the player's mouse and keys are pushed into the page, which
## draws its own pointer where the mouse meets the glass. Escape, or Log
## Off on the Halcyon menu, gets up.

## The OS's name on its splash and menu. "Halcyon 99" is a placeholder.
@export var os_name: String = "Halcyon 99"
## Shown in the self test ("Workstation B7-04").
@export var machine_label: String = ""
@export var mail: Array[PcDocument] = []
@export var log_entries: Array[PcDocument] = []
## The clock's time at power-on, in minutes after midnight (a placeholder
## until the game keeps time).
@export var clock_start_minutes: int = 22 * 60 + 47

var _desktop: DesktopOs = null
## The spill once the machine is on; it is dark until then.
var _light_on := 0.0
var _hid_mouse := false


func _setup_page() -> void:
	_desktop = _viewport.get_node("DesktopOs") as DesktopOs
	_desktop.setup(os_name, machine_label, mail, log_entries, clock_start_minutes)
	_desktop.log_off_requested.connect(step_away)
	_desktop.stage_changed.connect(_on_stage_changed)
	_light_on = light_idle
	light_idle = 0.0


func _show_idle() -> void:
	_desktop.close_menu()


func _show_content() -> void:
	if not _desktop.is_on():
		light_idle = _light_on
		_desktop.power_on()
	if Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
		Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
		_hid_mouse = true


func _on_stage_changed(_stage: DesktopOs.Stage) -> void:
	# The tube jumps as the picture switches mode.
	disturb(BURST_SMALL)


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
	_restore_mouse()


func _on_exit() -> void:
	_restore_mouse()


func _restore_mouse() -> void:
	if _hid_mouse:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_hid_mouse = false
