class_name Terminal
extends ScreenProp
## A diegetic text terminal, the shelter's own: green type on a monochrome
## tube (TerminalScreen in the ScreenViewport; the sitting down, the glass
## and its light are ScreenProp's). Its menu (TerminalMenu) works like a
## Fallout terminal's: Up/Down or the mouse moves the highlight, Enter or a
## click opens the entry, Tab (or a right click) goes back a level and logs
## off from the top. Escape logs off from anywhere.
##
## Scene setup: terminal.tscn.

@export var header: String = "TERMINAL"
## What the screen offers. An exam entry runs the exam (TerminalExam):
## the answers are menu lines, and A-I / 1-9 pick one too. Logging off or
## going back mid-exam voids the attempt.
@export var menu: TerminalMenu = null
## A password lock (TerminalHack): until it is broken, sitting down brings
## up its memory dump to hack instead of the menu. Arrows or the mouse move
## the cursor over it, Enter or a click tries what is under it.
@export var hack: TerminalHack = null
## Shown on the glass when nobody is using it.
@export var idle_text: String = "> READY_"
## The page's typeface (see TerminalScreen.Face).
@export var face: TerminalScreen.Face = TerminalScreen.Face.DOT_GOTHIC

## The line under a page that goes back up.
const RETURN_LINE := "[RETURN]"

@onready var _page: TerminalScreen = $ScreenViewport/TerminalScreen

var _exam_run: TerminalExamRun = null
var _hack_run: TerminalHackRun = null
## A fixed dump for a recording (TerminalHackRun's rng_seed); -1 draws a
## fresh one each sitting.
var hack_seed := -1
## Where the player is in the menus: each level is {menu, selected} for a
## menu, {entry, run} for an open page or exam. The last is on screen.
var _levels: Array[Dictionary] = []

## How long ACCESS / LOCKED stays on the dump before the next page.
const HACK_RESULT_HOLD := 1.4
## The footer while hacking.
const HACK_FOOTER := "[ARROWS / MOUSE] MOVE    [ENTER] TRY    [ESC / TAB] LOG OFF"
## The footer while hacking an entry's own lock (TerminalEntry.hack), where
## Tab goes back to the menu.
const ENTRY_HACK_FOOTER := "[ARROWS / MOUSE] MOVE    [ENTER] TRY    [TAB] BACK    [ESC] LOG OFF"

func _setup_page() -> void:
	_page.set_face(face)
	# The page moves its scroll in its own _process and the glass reads it;
	# as the parent, this would run first and hand the glass last frame's.
	_page.process_priority = process_priority - 1


func _scroll_velocity() -> float:
	return _page.scroll_velocity


func _scroll_rect() -> Vector4:
	return _page.scroll_area()


func _show_content() -> void:
	_page.show_page(header, "")
	_levels = [_hack_level(hack) if hack and not hack.is_hacked() else {"menu": menu, "selected": 0}]
	_show_level()
	disturb(BURST_LARGE, _log_in_rolls())


## The level for a lock still unbroken (the terminal's own, or an entry's):
## the dump to hack, or a page saying why not (locked out for good, or
## skill too low). An entry's level also carries the entry, as "for".
func _hack_level(lock: TerminalHack, for_entry: TerminalEntry = null) -> Dictionary:
	var level := _hack_gate(lock)
	if for_entry:
		level["for"] = for_entry
	return level


func _hack_gate(lock: TerminalHack) -> Dictionary:
	if lock.is_locked():
		return {"notice": "TERMINAL LOCKED\n\n[color=%s]TOO MANY FAILED LOGINS. THIS STATION NO LONGER ACCEPTS PASSWORDS.[/color]" % TerminalExamRun.DIM}
	if not lock.can_try(_user):
		var skill := TerminalHack.skill_of(_user)
		SystemLog.print("%s can't hack this terminal: a %s lock needs Hacking %d%s." % [
				_user.name if _user else "Nobody", lock.tier_name().to_lower(), lock.required_skill(),
				" (they have %d)" % skill if skill >= 0 else ""])
		return {"notice": "PASSWORD REQUIRED\n\n[color=%s]SECURITY LEVEL: %s. OVERRIDE BEYOND YOUR SKILL.[/color]" % [TerminalExamRun.DIM, lock.tier_name().to_upper()]}
	return {"hack": TerminalHackRun.new(lock, lock.word_count(_user), hack_seed)}


## Draws the level on top of _levels. Entries a flag hides are worked out
## here, each time, so one set while the player was in a submenu shows up.
func _show_level() -> void:
	var level: Dictionary = _levels.back()
	_exam_run = null
	_hack_run = null
	if level.has("hack"):
		_hack_run = level.hack
		_page.show_hack(header, _hack_run, ENTRY_HACK_FOOTER if level.has("for") else HACK_FOOTER)
		return
	if level.has("notice"):
		var keys := "[ENTER / TAB / ESC] LOG OFF" if _levels.size() == 1 else "[ENTER / TAB] BACK    [ESC] LOG OFF"
		_page.show_page(header, level.notice, keys, PackedStringArray([RETURN_LINE]))
		return
	if level.has("menu"):
		var at: TerminalMenu = level.menu
		var labels := PackedStringArray()
		if at:
			for entry in at.shown_entries():
				labels.append(entry.label)
		var back := "[ESC / TAB] LOG OFF" if _levels.size() == 1 else "[TAB] BACK    [ESC] LOG OFF"
		_page.show_page(header, at.intro if at else "", "[UP/DOWN] SELECT    [ENTER] OPEN    " + back,
				labels, level.selected)
		return
	var entry: TerminalEntry = level.entry
	if entry.exam:
		_exam_run = level.run
		_show_exam_page()
	else:
		_page.show_page(header, entry.page, "[WHEEL / UP / DOWN] SCROLL    [ENTER / TAB] BACK    [ESC] LOG OFF",
				PackedStringArray([RETURN_LINE]))


func _show_exam_page() -> void:
	var choices := _exam_run.choices()
	if choices.is_empty():
		choices.append(RETURN_LINE)
	_page.show_page(header, _exam_run.page_text(), _exam_run.footer(), choices)


## Opens line index: an entry on a menu, an answer on an exam, Return on a
## page. A press while the page is still typing only finishes it.
func _activate(index: int) -> void:
	if _page.finish_typing():
		return
	var level: Dictionary = _levels.back()
	if level.has("menu"):
		var shown: Array[TerminalEntry] = level.menu.shown_entries() if level.menu else []
		if index < 0 or index >= shown.size():
			return
		level.selected = index
		_open(shown[index])
	elif _exam_run and not _exam_run.choices().is_empty():
		if _exam_run.choose(index):
			_show_exam_page()
			disturb(BURST_SMALL)
	else:
		_back()


## Opens entry, or its lock's dump first while that is unbroken.
func _open(entry: TerminalEntry) -> void:
	if entry.hack and not entry.hack.is_hacked():
		_levels.append(_hack_level(entry.hack, entry))
		_show_level()
		disturb(BURST_SMALL)
		return
	_enter(entry)


func _enter(entry: TerminalEntry) -> void:
	if not entry.sets_flag.is_empty():
		FlagManager.set_flag(entry.sets_flag)
	if entry.exam:
		_levels.append({"entry": entry, "run": TerminalExamRun.new(entry.exam)})
	elif entry.submenu:
		_levels.append({"menu": entry.submenu, "selected": 0})
	else:
		_levels.append({"entry": entry})
	_show_level()
	disturb(BURST_SMALL)


## Up a level; from the top, logs off.
func _back() -> void:
	if _levels.size() <= 1:
		step_away()
		return
	_levels.pop_back()
	_show_level()
	disturb(BURST_SMALL)


func _on_release() -> void:
	_exam_run = null
	_hack_run = null
	_levels.clear()


func _show_idle() -> void:
	_page.show_page(header, idle_text)
	_page.finish_typing()


func _screen_input(event: InputEvent) -> bool:
	if _exam_run and _exam_key(event):
		return true
	if _hack_run:
		return _hack_input(event)
	# Still gliding in: nothing on the glass to pick yet.
	if _levels.is_empty():
		if event.is_action_pressed("ui_cancel"):
			step_away()
			return true
		return false
	var on_page: bool = not _levels.back().has("menu") and _exam_run == null
	var handled := true
	if event.is_action_pressed("ui_cancel"):
		step_away()
	elif event is InputEventMouseMotion:
		var item := _item_under_mouse()
		if item >= 0:
			_page.select(item)
		handled = false
	elif event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP: _page.scroll(-1.0)
			MOUSE_BUTTON_WHEEL_DOWN: _page.scroll(1.0)
			MOUSE_BUTTON_LEFT:
				var item := _item_under_mouse()
				if item >= 0:
					_page.select(item)
					_activate(item)
				else:
					_page.finish_typing()
			MOUSE_BUTTON_RIGHT: _back()
			_: handled = false
	elif _is_key(event, [KEY_TAB, KEY_BACKSPACE]):
		_back()
	elif event.is_action_pressed("ui_accept") or _is_key(event, [KEY_KP_ENTER]):
		_activate(_page.selected())
	elif event.is_action_pressed("ui_up", true):
		if on_page:
			_page.scroll(-1.0)
		else:
			_page.select(_page.selected() - 1)
	elif event.is_action_pressed("ui_down", true):
		if on_page:
			_page.scroll(1.0)
		else:
			_page.select(_page.selected() + 1)
	elif event.is_action_pressed("ui_page_up"):
		_page.scroll(-8.0)
	elif event.is_action_pressed("ui_page_down"):
		_page.scroll(8.0)
	else:
		handled = false
	return handled


## The menu line under the mouse, or -1.
func _item_under_mouse() -> int:
	if _page.item_count() == 0:
		return -1
	var at: Variant = _mouse_on_page()
	return _page.item_at(at) if at != null else -1


## Input on the dump. Walking away (Escape, Tab, a right click) drops the
## sitting: the next one is a new dump. True if the event was used.
func _hack_input(event: InputEvent) -> bool:
	var grid := _page.hack_grid()
	if grid == null:
		return false
	if event.is_action_pressed("ui_cancel"):
		step_away()
		return true
	# Back: to the menu from an entry's lock, off the terminal from its own.
	if _is_key(event, [KEY_TAB, KEY_BACKSPACE]) 			or (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT):
		_back()
		return true
	if _hack_run.stage != TerminalHackRun.Stage.PLAYING:
		return event is InputEventKey or event is InputEventMouseButton
	if event is InputEventMouseMotion:
		var at: Variant = _mouse_on_page()
		var i := grid.index_at(at) if at != null else -1
		if i >= 0:
			grid.set_cursor(i)
		return false
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if grid.finish_typing():
			return true
		var at: Variant = _mouse_on_page()
		var i := grid.index_at(at) if at != null else -1
		if i >= 0:
			grid.set_cursor(i)
			_hack_pick(i)
		return true
	if event.is_action_pressed("ui_accept") or _is_key(event, [KEY_KP_ENTER]):
		if not grid.finish_typing():
			_hack_pick(grid.cursor)
		return true
	for dir: Array in [["ui_left", Vector2i.LEFT], ["ui_right", Vector2i.RIGHT], ["ui_up", Vector2i.UP], ["ui_down", Vector2i.DOWN]]:
		if event.is_action_pressed(dir[0], true):
			if not grid.finish_typing():
				grid.move(dir[1])
			return true
	return false


## Tries what is at dump cell i. A break opens the menu (or the locked
## entry) and a lockout shows the locked page, each after HACK_RESULT_HOLD
## with the dump still up.
func _hack_pick(i: int) -> void:
	var run := _hack_run
	if not run.pick(i):
		return
	_page.hack_grid().refresh()
	if run.stage == TerminalHackRun.Stage.PLAYING:
		disturb(BURST_SMALL * 0.5)
		return
	disturb(BURST_SMALL)
	var for_entry: TerminalEntry = _levels.back().get("for")
	_page.set_footer("[ESC] LOG OFF" if for_entry else "[ESC / TAB] LOG OFF")
	await get_tree().create_timer(HACK_RESULT_HOLD).timeout
	# Still here, at this same sitting.
	if active != self or _levels.is_empty() or not _levels.back().has("hack") or _levels.back().hack != run:
		return
	if for_entry == null:
		_levels = [{"menu": menu, "selected": 0} if run.stage == TerminalHackRun.Stage.GRANTED else _hack_level(hack)]
	else:
		_levels.pop_back()
		if run.stage == TerminalHackRun.Stage.GRANTED:
			_enter(for_entry)
			disturb(BURST_LARGE, VHOLD_ROLLS)
			return
		_levels.append(_hack_level(for_entry.hack, for_entry))
	_show_level()
	disturb(BURST_LARGE, VHOLD_ROLLS)


## A letter or number answers the question up (Enter on the highlighted
## line does too, through _activate). A key while the page is still typing
## only finishes it, so an answer is never given to a question the player
## hasn't seen. True if the key was the exam's.
func _exam_key(event: InputEvent) -> bool:
	var key := event as InputEventKey
	# Answers are final, so Ctrl+C or Alt+A must not give one.
	if key == null or not key.pressed or key.echo \
			or key.ctrl_pressed or key.alt_pressed or key.meta_pressed:
		return false
	var choice := -1
	if key.keycode >= KEY_A and key.keycode <= KEY_I:
		choice = key.keycode - KEY_A
	elif key.keycode >= KEY_1 and key.keycode <= KEY_9:
		choice = key.keycode - KEY_1
	elif key.keycode >= KEY_KP_1 and key.keycode <= KEY_KP_9:
		choice = key.keycode - KEY_KP_1
	if choice < 0 or _exam_run.stage != TerminalExamRun.Stage.QUESTION:
		return false
	if _page.finish_typing():
		return true
	if _exam_run.answer(choice):
		_show_exam_page()
		disturb(BURST_SMALL)
	return true

