class_name DesktopOs
extends Control
## The page inside a PersonalComputer's SubViewport: a late-90s colour
## desktop. It is an original OS ("Halcyon 99" is a placeholder name),
## not a copy of any real one: its own logo, palette, icons and wording.
##
## Powered off it draws nothing. power_on() runs the boot: a text-mode
## self test, then a splash, then the log-on screen, then the desktop. A
## click skips the self test and the splash, never the log-on. Once booted
## the machine stays on, and the desktop is left as it was.
##
## The log-on screen names the account (set_login). An account with no
## password logs on with Log On or Enter. One with a password takes it
## typed into the password box; a wrong one says so and clears the box.
## Once it has been given (or unlock() is called), the machine remembers
## it: the box comes back filled in. Log Off returns to the log-on screen.
##
## A locked account can be broken into with start_hack(): the rules name
## the tool (PcHackRules.make_window: PASSCRACK.EXE, or HEX_PATCH.EXE on a
## high-security machine), which opens over the log-on screen and takes the
## clicks. Won, it unlocks and logs straight on (hack_succeeded, then
## logged_in); lost, it closes back to the log-on screen (hack_failed).
## Giving up (abort_hack) is free until the tool's first costly move, and
## a loss after it. What starts a hack is
## outside the screen: the bypass is the player's, not the machine's.
##
## The desktop has an icon per app (Mail, Personal Log, Files, Recycling,
## Mothlight) and a bar along the top: the Halcyon menu (it drops down), a
## button per open window and the clock. Every window is a DeskWindow, with
## its close box at the left of its title bar. Mail and Personal Log are
## ReaderWindows: a list of PcDocuments and the selected one's text. Files
## walks a PcFolder (FolderWindow) and opens a file in the one FileWindow.
## The Recycling is a FolderWindow over its own folder: it only shows, as
## nothing here deletes. Mothlight is a small game (MothlightWindow).
##
## It is laid out on a 640 x 480 grid and scaled up to fill the viewport
## with nearest filtering, so the pixel font and the bevels stay crisp.
## PersonalComputer pushes the player's mouse and keys in with
## Viewport.push_input; the GUI here handles them like any other. The
## real cursor is hidden while seated, so this page draws its own.

signal log_off_requested
## The account was logged on to (the right password, or none needed).
signal logged_in
## The hack was won: the lock is broken and the account logs on.
signal hack_succeeded
## The hack was lost (or given up after a costly move): the tool closed
## with the account still locked.
signal hack_failed
## The boot moved on a stage (PersonalComputer flashes the tube as the
## picture switches mode).
signal stage_changed(stage: Stage)

enum Stage { OFF, POST, SPLASH, LOGIN, DESKTOP }

const DESIGN := Vector2(640, 480)
## VT323, not DotGothic16: DotGothic16's "i" has a one-dot gap under its
## dot, which the tube's blur closes, so "Mail" read "Mall".
const FONT_FILE: FontFile = preload("res://assets/fonts/vt323/VT323-Regular.ttf")
const POST_FONT_FILE: FontFile = preload("res://assets/fonts/vt323/VT323-Regular.ttf")
## VT323 is drawn on a grid of square dots, twelve pixels of size to a
## dot. At 24 every dot is two whole pixels; at 20 they came out one or two
## pixels wide, so strokes were uneven and the thin ones broke up.
const FONT_SIZE := 24
const TITLE_FONT_SIZE := 36

const DESK := Color(0.18, 0.3, 0.42)
const CHROME := Color(0.76, 0.75, 0.72)
const INK := Color(0.05, 0.05, 0.05)
const TITLE_A := Color(0.1, 0.28, 0.25)
const TITLE_B := Color(0.35, 0.55, 0.45)
const TITLE_IDLE_A := Color(0.42, 0.42, 0.4)
const TITLE_IDLE_B := Color(0.66, 0.66, 0.63)
const SELECT := Color(0.1, 0.28, 0.25)
const SUN := Color(0.98, 0.72, 0.25)
const SUN_RAY := Color(0.99, 0.86, 0.5)
const POST_TEXT := Color(0.75, 0.75, 0.75)
const ERROR_TEXT := Color(0.62, 0.08, 0.06)

const BAR_HEIGHT := 32
## How far in from the page's edge things are kept: the tube's curved glass
## and rounded corners hide the outermost pixels.
const SAFE := 20
const MENU_WIDTH := 170
const MENU_ITEM_HEIGHT := 30
const MENU_RULE := 8
## How far apart the desktop icons stand, top to top.
const ICON_PITCH := 84
## A bar button's width while there is room; more windows share the bar.
const TASK_BUTTON_WIDTH := 136.0
## How long the splash shows, and the busy cursor after it.
const SPLASH_TIME := 2.4
const BUSY_TIME := 0.7
## The memory count of the self test, in K, and how long it takes.
const MEMORY_K := 65536
const MEMORY_TIME := 0.9
const LOGIN_SIZE := Vector2(384, 198)

var os_name := "Halcyon 99"
var machine_label := ""
var mail: Array[PcDocument] = []
var log_entries: Array[PcDocument] = []
## What the Files window opens on, and what the Recycling holds.
var files: PcFolder = null
var recycling: PcFolder = null
## The clock's time at power-on, in minutes after midnight. A placeholder
## until the game has a clock of its own.
var clock_start_minutes := 22 * 60 + 47
## The account on the log-on screen, and its password (empty: none).
var user_name := ""
var password := ""
## The password has been given (or the lock broken): the box comes filled.
var unlocked := false

var stage := Stage.OFF
var _stage_time := 0.0
var _clock_from_msec := 0
var _font: FontFile
var _post_font: FontFile

var _post: Label
var _post_lines: Array = []
var _post_line := 0
var _post_next := 0.0
var _splash: Control
var _login: Control
var _login_box: LoginBox
var _login_user: LineEdit
var _login_password: LineEdit
var _login_message: Label
var _log_on_button: Button
var _hack: RetroToolWindow
## Swallows clicks meant for the log-on screen while the hack is open.
var _hack_blocker: Control
var _desk: Control
var _icons: Array[DesktopIcon] = []
var _windows_layer: Control
var _bar: Control
var _task_buttons: HBoxContainer
var _clock: Label
var _start_button: Button
var _menu: Control
var _cursor: PageCursor
var _mail_window: ReaderWindow
var _log_window: ReaderWindow
var _files_window: FolderWindow
var _recycling_window: FolderWindow
var _file_window: FileWindow
## The folder window the open file came from.
var _file_opener: FolderWindow
var _game_window: MothlightWindow


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = DESIGN
	var viewport := get_viewport()
	if viewport is SubViewport:
		scale = Vector2.ONE * ((viewport as SubViewport).size.y / DESIGN.y)
	_font = FONT_FILE.duplicate() as FontFile
	_font.antialiasing = TextServer.FONT_ANTIALIASING_NONE
	_font.hinting = TextServer.HINTING_NONE
	_font.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
	# VT323 joins fi and ff into one glyph, which breaks the character
	# grid ("Log Off"); a terminal-era face never did.
	var shaper := TextServerManager.get_primary_interface()
	_font.opentype_feature_overrides = {
		shaper.name_to_tag("liga"): 0,
		shaper.name_to_tag("clig"): 0,
	}
	_post_font = POST_FONT_FILE.duplicate() as FontFile
	_post_font.antialiasing = TextServer.FONT_ANTIALIASING_NONE
	_post_font.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
	theme = _make_theme()
	var black := ColorRect.new()
	black.color = Color.BLACK
	black.size = DESIGN
	black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(black)
	_build_post()
	_build_splash()
	_build_login()
	_build_desk()
	_cursor = PageCursor.new()
	_cursor.position = DESIGN * 0.5
	add_child(_cursor)
	_show_stage()


## Fills in what the desktop shows. Called by PersonalComputer before
## anything is drawn.
func setup(name_of_os: String, label: String, mail_docs: Array[PcDocument],
		log_docs: Array[PcDocument], clock_minutes: int, file_tree: PcFolder = null,
		recycled: PcFolder = null) -> void:
	os_name = name_of_os
	machine_label = label
	mail = mail_docs
	log_entries = log_docs
	clock_start_minutes = clock_minutes
	files = file_tree
	recycling = recycled
	if is_node_ready():
		_fill_windows()
		(_splash.get_node("Name") as Label).text = os_name


## The account the log-on screen shows. An empty password needs none;
## `is_unlocked` says it has been given before (or the lock was broken).
func set_login(account: String, account_password: String, is_unlocked: bool) -> void:
	user_name = account
	password = account_password
	unlocked = is_unlocked
	_refresh_login()


func is_locked() -> bool:
	return not password.is_empty() and not unlocked


## Breaks the lock (a won hack): logs straight on if the log-on screen is up.
func unlock() -> void:
	unlocked = true
	_refresh_login()
	if stage == Stage.LOGIN:
		_log_on()


## Opens the hacking tool `rules` names over a locked log-on screen, set
## to crack this account's password. Nothing happens unless the screen is
## up, the account is locked and no hack is running.
func start_hack(rules: PcHackRules, seed_value: int = -1) -> bool:
	if stage != Stage.LOGIN or not is_locked() or is_hacking():
		return false
	if rules == null:
		rules = PasswordCrackRules.new()
	var focused := get_viewport().gui_get_focus_owner()
	if focused:
		focused.release_focus()
	_hack_blocker = Control.new()
	_hack_blocker.size = DESIGN
	_hack_blocker.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_hack_blocker)
	_hack = rules.make_window(password)
	_hack.position = ((DESIGN - _hack.size) * 0.5).floor()
	add_child(_hack)
	# Under the page's own cursor, which is drawn last.
	move_child(_cursor, -1)
	_hack.succeeded.connect(_on_hack_succeeded)
	_hack.failed.connect(_on_hack_failed)
	_hack.closed.connect(abort_hack)
	_hack.start(rules, seed_value)
	return true


func is_hacking() -> bool:
	return _hack != null


## The player gave up or got up. Before the tool's first costly move that
## costs nothing; after it, it is a loss, so walking away can't dodge a
## lock-out. A run already won still counts as won.
func abort_hack() -> void:
	if not is_hacking():
		return
	if _hack.is_won():
		_on_hack_succeeded()
	elif _hack.acted:
		_on_hack_failed()
	else:
		_close_hack()
		_refresh_login()


func _on_hack_succeeded() -> void:
	_close_hack()
	hack_succeeded.emit()
	unlock()


func _on_hack_failed() -> void:
	_close_hack()
	hack_failed.emit()
	_refresh_login()


func _close_hack() -> void:
	_hack.queue_free()
	_hack_blocker.queue_free()
	_hack = null
	_hack_blocker = null


func is_on() -> bool:
	return stage != Stage.OFF


func power_on() -> void:
	if stage != Stage.OFF:
		return
	_clock_from_msec = Time.get_ticks_msec()
	_post_line = 0
	_post_next = 0.3
	_post.text = ""
	_go(Stage.POST)


## Moves the boot on to its next stage (a click while booting).
func skip() -> void:
	match stage:
		Stage.POST:
			_go(Stage.SPLASH)
		Stage.SPLASH:
			_go(Stage.LOGIN)


## The menu opening stops anything running (the game pauses): the menu's
## buttons never take the keyboard, so nothing else would notice.
func _on_start_toggled(on: bool) -> void:
	_menu.visible = on
	if on:
		for window in _windows():
			window.go_idle()
		# The menu's buttons never take focus, so whatever had the keys
		# would still answer them (Space would resume the game) under it.
		get_viewport().gui_release_focus()


func close_menu() -> void:
	_menu.visible = false
	_start_button.set_pressed_no_signal(false)


## The player got up: the menu shuts and anything running stops (the game
## pauses). The desktop is otherwise left as it was.
func go_idle() -> void:
	close_menu()
	for window in _windows():
		window.go_idle()


func _go(next: Stage) -> void:
	stage = next
	_stage_time = 0.0
	_show_stage()
	stage_changed.emit(stage)


func _show_stage() -> void:
	_post.visible = stage == Stage.POST
	_splash.visible = stage == Stage.SPLASH
	_login.visible = stage == Stage.LOGIN
	_desk.visible = stage == Stage.DESKTOP
	# Nothing to point at while it starts; the pointer comes with the log-on
	# screen, busy for a moment on the desktop.
	_cursor.visible = stage == Stage.LOGIN or stage == Stage.DESKTOP
	if stage == Stage.LOGIN:
		_refresh_login()
	if stage == Stage.DESKTOP:
		_update_clock()


func _process(delta: float) -> void:
	_stage_time += delta
	match stage:
		Stage.POST:
			_advance_post()
		Stage.SPLASH:
			(_splash as SplashPage).progress = _stage_time / SPLASH_TIME
			_splash.queue_redraw()
			if _stage_time >= SPLASH_TIME:
				_go(Stage.LOGIN)
		Stage.DESKTOP:
			_cursor.busy = _stage_time < BUSY_TIME
			_update_clock()


func _input(event: InputEvent) -> void:
	if stage == Stage.OFF:
		return
	var mouse := event as InputEventMouse
	if mouse:
		_cursor.position = (get_global_transform().affine_inverse() * mouse.position).clamp(Vector2.ZERO, DESIGN - Vector2.ONE)
	var press := event as InputEventMouseButton
	if press == null or not press.pressed:
		return
	if stage == Stage.POST or stage == Stage.SPLASH:
		skip()
		get_viewport().set_input_as_handled()
		return
	if stage != Stage.DESKTOP:
		# The log-on screen's own controls take the click.
		return
	var at := _cursor.position
	# A click anywhere but the menu (or the button that toggles it) shuts it.
	var start_rect := Rect2(_bar.position + _start_button.position, _start_button.size)
	if _menu.visible and not Rect2(_menu.position, _menu.size).has_point(at) \
			and not start_rect.has_point(at):
		close_menu()
	# A click on a window brings it to the front.
	for i in range(_windows_layer.get_child_count() - 1, -1, -1):
		var window := _windows_layer.get_child(i) as DeskWindow
		if window.visible and Rect2(window.position, window.size).has_point(at):
			_raise(window)
			break


# --- The self test --------------------------------------------------------

func _build_post() -> void:
	_post = Label.new()
	_post.position = Vector2(SAFE + 8, SAFE + 4)
	_post.size = DESIGN - Vector2(SAFE + 8, SAFE + 4) * 2.0
	_post.add_theme_font_override("font", _post_font)
	_post.add_theme_font_size_override("font_size", FONT_SIZE)
	_post.add_theme_color_override("font_color", POST_TEXT)
	_post.add_theme_constant_override("line_spacing", 0)
	_post.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_post.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_post)


## The lines of the self test and the pause after each. "%MEM%" is the
## memory count, which runs up over MEMORY_TIME.
func _post_script() -> Array:
	return [
		["Halcyon Systems  BIOS rev 4.02", 0.25],
		["Workstation " + machine_label if machine_label else "Workstation", 0.35],
		["", 0.1],
		["%MEM%", MEMORY_TIME + 0.2],
		["", 0.1],
		["Fixed disk 0 ......... 2.1 GB", 0.3],
		["Fixed disk 1 ......... none", 0.15],
		["Optical drive ........ 24x", 0.25],
		["Keyboard ............. ok", 0.15],
		["Pointer .............. ok", 0.35],
		["", 0.1],
		["Starting " + os_name + " ...", 0.7],
	]


func _advance_post() -> void:
	var script := _post_script()
	_post_next -= get_process_delta_time()
	var lines: PackedStringArray = []
	for i in mini(_post_line, script.size()):
		lines.append(_post_text(script[i][0], 1.0))
	# The memory line counts up while it is the newest line.
	if _post_line > 0 and _post_line <= script.size() and script[_post_line - 1][0] == "%MEM%":
		var counted := clampf(1.0 - (_post_next - 0.2) / MEMORY_TIME, 0.0, 1.0)
		lines[_post_line - 1] = _post_text("%MEM%", counted)
	_post.text = "\n".join(lines)
	if _post_next > 0.0:
		return
	if _post_line >= script.size():
		_go(Stage.SPLASH)
		return
	_post_next = script[_post_line][1]
	_post_line += 1


func _post_text(line: String, counted: float) -> String:
	if line != "%MEM%":
		return line
	var k := int(MEMORY_K * counted) / 1024 * 1024
	return "Memory test .......... %dK%s" % [k, " ok" if counted >= 1.0 else ""]


# --- The splash -----------------------------------------------------------

func _build_splash() -> void:
	_splash = SplashPage.new()
	_splash.size = DESIGN
	_splash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_splash)
	var title := Label.new()
	title.name = "Name"
	title.text = os_name
	title.add_theme_font_size_override("font_size", TITLE_FONT_SIZE)
	title.add_theme_color_override("font_color", Color(0.92, 0.92, 0.88))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.position = Vector2(0, 292)
	title.size = Vector2(DESIGN.x, 48)
	_splash.add_child(title)


# --- The log-on screen -------------------------------------------------------

func _build_login() -> void:
	var back := ColorRect.new()
	back.color = DESK
	back.size = DESIGN
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_login = back
	add_child(_login)
	_login_box = LoginBox.new()
	_login_box.size = LOGIN_SIZE
	_login_box.position = ((DESIGN - LOGIN_SIZE) * 0.5).floor()
	_login.add_child(_login_box)

	var left := 16.0
	var field_x := 136.0
	var field_w := LOGIN_SIZE.x - field_x - 16.0
	var row := LoginBox.TITLE_HEIGHT + 22.0
	var user_label := Label.new()
	user_label.text = "User name:"
	user_label.position = Vector2(left, row)
	_login_box.add_child(user_label)
	_login_user = _login_field(Vector2(field_x, row - 2), field_w)
	_login_user.editable = false
	_login_user.focus_mode = Control.FOCUS_NONE
	_login_box.add_child(_login_user)

	row += 40.0
	var password_label := Label.new()
	password_label.text = "Password:"
	password_label.position = Vector2(left, row)
	_login_box.add_child(password_label)
	_login_password = _login_field(Vector2(field_x, row - 2), field_w)
	_login_password.secret = true
	_login_password.secret_character = "*"
	_login_password.max_length = 24
	# A wrong password clears the box for another go; it must stay typable.
	_login_password.keep_editing_on_text_submit = true
	_login_password.text_submitted.connect(func(_text: String): _try_log_on())
	# Typing again puts the last complaint away.
	_login_password.text_changed.connect(func(_text: String): _login_message.text = "")
	_login_box.add_child(_login_password)

	row += 32.0
	_login_message = Label.new()
	_login_message.position = Vector2(left, row)
	_login_message.size = Vector2(LOGIN_SIZE.x - left * 2.0, 28)
	_login_message.add_theme_color_override("font_color", ERROR_TEXT)
	_login_box.add_child(_login_message)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_END
	buttons.add_theme_constant_override("separation", 8)
	buttons.position = Vector2(left, LOGIN_SIZE.y - 46)
	buttons.size = Vector2(LOGIN_SIZE.x - left * 2.0, 30)
	_login_box.add_child(buttons)
	_log_on_button = Button.new()
	_log_on_button.text = "Log On"
	_log_on_button.theme_type_variation = &"DefaultButton"
	_log_on_button.custom_minimum_size = Vector2(96, 30)
	_log_on_button.pressed.connect(_try_log_on)
	buttons.add_child(_log_on_button)
	_refresh_login()


func _login_field(at: Vector2, width: float) -> LineEdit:
	var field := LineEdit.new()
	field.position = at
	field.size = Vector2(width, 30)
	field.context_menu_enabled = false
	field.virtual_keyboard_enabled = false
	field.shortcut_keys_enabled = false
	field.middle_mouse_paste_enabled = false
	field.drag_and_drop_selection_enabled = false
	field.caret_blink = true
	return field


## Fills the log-on screen in from the account, and gives the keyboard to
## whatever Enter should work: the password box, or Log On if none is
## needed.
func _refresh_login() -> void:
	if _login_box == null:
		return
	_login_box.title = "Log On to " + os_name
	_login_box.queue_redraw()
	_login_user.text = user_name
	var needs := not password.is_empty()
	_login_password.editable = needs
	_login_password.focus_mode = Control.FOCUS_ALL if needs else Control.FOCUS_NONE
	_login_password.text = password if needs and unlocked else ""
	_login_password.placeholder_text = "" if needs else "(none)"
	_login_message.text = ""
	if stage == Stage.LOGIN and not is_hacking():
		if needs:
			_login_password.grab_focus()
			_login_password.caret_column = _login_password.text.length()
		else:
			_log_on_button.grab_focus()


## Log On: the password must match (case is not checked, as on the
## era's systems). An account with no password always opens.
func _try_log_on() -> void:
	if stage != Stage.LOGIN:
		return
	if password.is_empty():
		_log_on()
		return
	var given := _login_password.text.strip_edges()
	if not given.is_empty() and given.to_lower() == password.to_lower():
		unlocked = true
		_log_on()
		return
	# clear() emits text_changed, which puts the message away: clear first.
	_login_password.clear()
	_login_message.text = "The password is not correct."
	_login_password.grab_focus()


func _log_on() -> void:
	var focused := get_viewport().gui_get_focus_owner()
	if focused:
		focused.release_focus()
	_go(Stage.DESKTOP)
	logged_in.emit()


# --- The desktop ------------------------------------------------------------

func _build_desk() -> void:
	_desk = Control.new()
	_desk.size = DESIGN
	_desk.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_desk)
	var wallpaper := ColorRect.new()
	wallpaper.color = DESK
	wallpaper.size = DESIGN
	wallpaper.mouse_filter = Control.MOUSE_FILTER_PASS
	wallpaper.gui_input.connect(_on_wallpaper_input)
	_desk.add_child(wallpaper)

	# Clear of the icon column, and staggered so every title bar shows.
	_mail_window = ReaderWindow.new("Mail", true)
	_mail_window.position = Vector2(150, BAR_HEIGHT + 16)
	_log_window = ReaderWindow.new("Personal Log", false)
	_log_window.position = Vector2(166, BAR_HEIGHT + 44)
	_files_window = FolderWindow.new("Files")
	_files_window.position = Vector2(158, BAR_HEIGHT + 30)
	_files_window.open_file.connect(_open_file)
	_recycling_window = FolderWindow.new("Recycling", "Emptied every Sunday.")
	_recycling_window.position = Vector2(176, BAR_HEIGHT + 60)
	_recycling_window.open_file.connect(_open_file)
	_file_window = FileWindow.new()
	_file_window.position = Vector2(212, BAR_HEIGHT + 64)
	_file_window.back_requested.connect(_on_file_back)
	_game_window = MothlightWindow.new()
	_game_window.position = Vector2(184, BAR_HEIGHT + 6)

	var apps := [
		["Mail", DesktopIcon.Kind.MAIL, null, _mail_window],
		["Personal Log", DesktopIcon.Kind.LOG, null, _log_window],
		["Files", DesktopIcon.Kind.PICTURE, PcIcons.get_picture(PcIcons.Picture.FOLDER), _files_window],
		["Recycling", DesktopIcon.Kind.PICTURE, PcIcons.get_picture(PcIcons.Picture.RECYCLING), _recycling_window],
		["Mothlight", DesktopIcon.Kind.PICTURE, PcIcons.get_picture(PcIcons.Picture.MOTHLIGHT), _game_window],
	]
	_icons = []
	for i in apps.size():
		var app: Array = apps[i]
		var icon := DesktopIcon.new(app[0], app[1], app[2])
		icon.position = Vector2(SAFE - 8, BAR_HEIGHT + 10 + i * ICON_PITCH)
		icon.activated.connect(_open.bind(app[3]))
		icon.picked.connect(_pick_icon.bind(icon))
		_desk.add_child(icon)
		_icons.append(icon)

	_windows_layer = Control.new()
	_windows_layer.size = DESIGN
	_windows_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_desk.add_child(_windows_layer)
	for window: DeskWindow in [_mail_window, _log_window, _files_window, _recycling_window,
			_file_window, _game_window]:
		window.visible = false
		window.closed.connect(_on_window_closed.bind(window))
		_windows_layer.add_child(window)
	_fill_windows()

	_build_bar()
	_build_menu()


## The bar along the top: the Halcyon menu at the left, a button per open
## window after it, and the clock at the right.
func _build_bar() -> void:
	_bar = Panel.new()
	_bar.size = Vector2(DESIGN.x, BAR_HEIGHT)
	_bar.add_theme_stylebox_override("panel", BarBox.new())
	_desk.add_child(_bar)
	var inner := BAR_HEIGHT - 8

	_start_button = Button.new()
	_start_button.text = "Halcyon"
	_start_button.icon = _sun_icon()
	_start_button.toggle_mode = true
	_start_button.focus_mode = Control.FOCUS_NONE
	_start_button.position = Vector2(SAFE, 4)
	_start_button.size = Vector2(112, inner)
	_start_button.toggled.connect(_on_start_toggled)
	_bar.add_child(_start_button)

	var clock_width := 96.0
	var buttons_x := SAFE + 112 + 8
	_task_buttons = HBoxContainer.new()
	_task_buttons.position = Vector2(buttons_x, 4)
	_task_buttons.size = Vector2(DESIGN.x - SAFE - clock_width - 8 - buttons_x, inner)
	_task_buttons.add_theme_constant_override("separation", 4)
	_bar.add_child(_task_buttons)

	_clock = Label.new()
	_clock.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_clock.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_clock.position = Vector2(DESIGN.x - SAFE - clock_width, 4)
	_clock.size = Vector2(clock_width, inner)
	_bar.add_child(_clock)


func _fill_windows() -> void:
	_mail_window.set_documents(mail, true)
	_log_window.set_documents(log_entries, false)
	_files_window.set_folder(files)
	_recycling_window.set_folder(recycling)


## Every window on the desk, open or not.
func _windows() -> Array[DeskWindow]:
	var all: Array[DeskWindow] = []
	if _windows_layer:
		for child in _windows_layer.get_children():
			all.append(child as DeskWindow)
	return all


func _build_menu() -> void:
	_menu = StartMenu.new()
	var items := VBoxContainer.new()
	items.position = Vector2(3, 3)
	items.add_theme_constant_override("separation", 0)
	_menu.add_child(items)
	var entries := [["Mail", _open.bind(_mail_window)],
		["Personal Log", _open.bind(_log_window)],
		["Files", _open.bind(_files_window)],
		["Recycling", _open.bind(_recycling_window)],
		["Mothlight", _open.bind(_game_window)],
		["Log Off", _on_log_off]]
	for entry in entries:
		if entry[0] == "Log Off":
			var rule := HSeparator.new()
			rule.add_theme_constant_override("separation", MENU_RULE)
			items.add_child(rule)
		var item := Button.new()
		item.text = entry[0]
		item.alignment = HORIZONTAL_ALIGNMENT_LEFT
		item.theme_type_variation = &"MenuItem"
		item.focus_mode = Control.FOCUS_NONE
		item.custom_minimum_size = Vector2(MENU_WIDTH, MENU_ITEM_HEIGHT)
		var action: Callable = entry[1]
		item.pressed.connect(func():
			close_menu()
			action.call())
		items.add_child(item)
	_menu.size = Vector2(6 + MENU_WIDTH, MENU_ITEM_HEIGHT * entries.size() + MENU_RULE + 6)
	# Dropped from under the Halcyon button.
	_menu.position = Vector2(SAFE, BAR_HEIGHT - 2)
	_menu.visible = false
	_desk.add_child(_menu)


func _on_wallpaper_input(event: InputEvent) -> void:
	var press := event as InputEventMouseButton
	if press and press.pressed:
		# Clicking bare desktop drops the icon selection.
		var focused := get_viewport().gui_get_focus_owner()
		if focused:
			focused.release_focus()
		for icon in _icons:
			icon.selected = false


func _pick_icon(chosen: DesktopIcon) -> void:
	for icon in _icons:
		icon.selected = icon == chosen


func _on_log_off() -> void:
	for window in _windows():
		if window.visible:
			_on_window_closed(window)
	_go(Stage.LOGIN)
	log_off_requested.emit()


func _open(window: DeskWindow) -> void:
	if not window.visible:
		window.visible = true
		var button := Button.new()
		button.text = window.title
		button.toggle_mode = true
		button.theme_type_variation = &"TaskButton"
		button.focus_mode = Control.FOCUS_NONE
		button.clip_text = true
		button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		button.pressed.connect(func():
			window.visible = true
			_raise(window))
		_task_buttons.add_child(button)
		window.task_button = button
		_fit_task_buttons()
	_raise(window)


## Shows a file from a folder in the viewer, in front.
func _open_file(doc: PcDocument) -> void:
	for window in [_files_window, _recycling_window]:
		if window.visible and doc in window.current().documents:
			_file_opener = window
	_file_window.show_document(doc)
	_open(_file_window)


## Backspace in the viewer goes back to the folder the file came from.
func _on_file_back() -> void:
	if _file_opener == null:
		return
	if _file_opener.visible:
		_raise(_file_opener)
	else:
		_open(_file_opener)


## The bar's buttons share its width, each at most TASK_BUTTON_WIDTH wide.
func _fit_task_buttons() -> void:
	var buttons: Array[Button] = []
	for child in _task_buttons.get_children():
		if not child.is_queued_for_deletion():
			buttons.append(child as Button)
	if buttons.is_empty():
		return
	var gap := _task_buttons.get_theme_constant("separation")
	var share := floorf((_task_buttons.size.x - gap * (buttons.size() - 1)) / buttons.size())
	for button in buttons:
		button.custom_minimum_size.x = minf(TASK_BUTTON_WIDTH, share)


func _raise(window: DeskWindow) -> void:
	_windows_layer.move_child(window, -1)
	for other in _windows():
		other.set_active(other == window)
		if other.task_button:
			other.task_button.set_pressed_no_signal(other == window)
	window.focus_content()


func _on_window_closed(window: DeskWindow) -> void:
	window.visible = false
	window.go_idle()
	window.on_closed()
	if window.task_button:
		window.task_button.queue_free()
		window.task_button = null
		_fit_task_buttons()


func _update_clock() -> void:
	var minutes := clock_start_minutes + (Time.get_ticks_msec() - _clock_from_msec) / 60000
	minutes %= 24 * 60
	var hour := minutes / 60
	var shown := "%d:%02d %s" % [(hour + 11) % 12 + 1, minutes % 60, "PM" if hour >= 12 else "AM"]
	if _clock.text != shown:
		_clock.text = shown


# --- Theme and drawn icons --------------------------------------------------

func _make_theme() -> Theme:
	var t := Theme.new()
	t.default_font = _font
	t.default_font_size = FONT_SIZE
	var raised := BevelBox.new()
	raised.content_margin_left = 6
	raised.content_margin_right = 6
	var pushed := BevelBox.new()
	pushed.sunken = true
	pushed.double = true
	pushed.content_margin_left = 7
	pushed.content_margin_right = 5
	pushed.content_margin_top = 4
	pushed.content_margin_bottom = 2
	pushed.fill = Color(0.9, 0.89, 0.87)
	for state in ["normal", "hover", "disabled"]:
		t.set_stylebox(state, "Button", raised)
	t.set_stylebox("pressed", "Button", pushed)
	t.set_stylebox("hover_pressed", "Button", pushed)
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	for state in ["font_color", "font_hover_color", "font_pressed_color",
			"font_hover_pressed_color", "font_focus_color"]:
		t.set_color(state, "Button", INK)
	t.set_color("font_disabled_color", "Button", Color(0.42, 0.42, 0.4))
	t.set_constant("h_separation", "Button", 4)

	# A bar button whose window is in front sits pushed in on a pale green
	# face, so which window is active reads from across the room.
	t.set_type_variation(&"TaskButton", &"Button")
	var front := pushed.duplicate() as BevelBox
	front.fill = Color(0.7, 0.83, 0.76)
	t.set_stylebox("pressed", &"TaskButton", front)
	t.set_stylebox("hover_pressed", &"TaskButton", front)

	# The default button (Enter presses it) has a dark frame round it.
	t.set_type_variation(&"DefaultButton", &"Button")
	var raised_framed := raised.duplicate() as BevelBox
	raised_framed.framed = true
	var pushed_framed := pushed.duplicate() as BevelBox
	pushed_framed.framed = true
	for state in ["normal", "hover", "disabled"]:
		t.set_stylebox(state, &"DefaultButton", raised_framed)
	t.set_stylebox("pressed", &"DefaultButton", pushed_framed)
	t.set_stylebox("hover_pressed", &"DefaultButton", pushed_framed)

	# The Halcyon menu's items: flat until the pointer is over one.
	t.set_type_variation(&"MenuItem", &"Button")
	var plain := StyleBoxEmpty.new()
	plain.content_margin_left = 8
	var lit := StyleBoxFlat.new()
	lit.bg_color = SELECT
	lit.content_margin_left = 8
	for state in ["normal", "pressed", "disabled"]:
		t.set_stylebox(state, &"MenuItem", plain)
	t.set_stylebox("hover", &"MenuItem", lit)
	t.set_stylebox("hover_pressed", &"MenuItem", lit)
	t.set_color("font_color", &"MenuItem", INK)
	t.set_color("font_pressed_color", &"MenuItem", INK)
	t.set_color("font_hover_color", &"MenuItem", Color.WHITE)
	t.set_color("font_hover_pressed_color", &"MenuItem", Color.WHITE)

	t.set_color("font_color", "Label", INK)

	var field := BevelBox.new()
	field.sunken = true
	field.double = true
	field.fill = Color.WHITE
	field.content_margin_left = 6
	field.content_margin_right = 6
	field.content_margin_top = 2
	field.content_margin_bottom = 2
	var greyed := field.duplicate() as BevelBox
	greyed.fill = CHROME
	t.set_stylebox("normal", "LineEdit", field)
	t.set_stylebox("focus", "LineEdit", StyleBoxEmpty.new())
	t.set_stylebox("read_only", "LineEdit", greyed)
	t.set_color("font_color", "LineEdit", INK)
	t.set_color("font_uneditable_color", "LineEdit", INK)
	t.set_color("font_placeholder_color", "LineEdit", Color(0.4, 0.4, 0.38))
	t.set_color("caret_color", "LineEdit", INK)
	t.set_color("selection_color", "LineEdit", SELECT)
	t.set_color("font_selected_color", "LineEdit", Color.WHITE)
	t.set_constant("caret_width", "LineEdit", 2)
	t.set_stylebox("panel", "Panel", raised)

	var well := BevelBox.new()
	well.sunken = true
	well.double = true
	well.fill = Color.WHITE
	well.content_margin_left = 5
	well.content_margin_right = 5
	well.content_margin_top = 5
	well.content_margin_bottom = 5
	t.set_stylebox("panel", "ItemList", well)
	t.set_stylebox("focus", "ItemList", StyleBoxEmpty.new())
	var picked := StyleBoxFlat.new()
	picked.bg_color = SELECT
	t.set_stylebox("selected", "ItemList", picked)
	t.set_stylebox("selected_focus", "ItemList", picked)
	t.set_stylebox("hovered", "ItemList", StyleBoxEmpty.new())
	t.set_stylebox("cursor", "ItemList", StyleBoxEmpty.new())
	t.set_stylebox("cursor_unfocused", "ItemList", StyleBoxEmpty.new())
	t.set_color("font_color", "ItemList", INK)
	t.set_color("font_hovered_color", "ItemList", INK)
	t.set_color("font_selected_color", "ItemList", Color.WHITE)
	t.set_constant("v_separation", "ItemList", 2)

	t.set_stylebox("normal", "RichTextLabel", well)
	t.set_stylebox("focus", "RichTextLabel", StyleBoxEmpty.new())
	t.set_color("default_color", "RichTextLabel", INK)
	t.set_font("normal_font", "RichTextLabel", _font)
	t.set_font("bold_font", "RichTextLabel", _font)
	t.set_font_size("normal_font_size", "RichTextLabel", FONT_SIZE)
	t.set_font_size("bold_font_size", "RichTextLabel", FONT_SIZE)

	var track := BevelBox.new()
	track.fill = Color(0.42, 0.41, 0.39)
	track.light = track.fill
	track.dark = track.fill
	track.shade = track.fill
	track.content_margin_left = 8
	track.content_margin_right = 8
	t.set_stylebox("scroll", "VScrollBar", track)
	t.set_stylebox("scroll_focus", "VScrollBar", track)
	# The thumb is a raised button, lighter than the dark track it slides
	# in, with the same white-and-black bevel as the arrows.
	var thumb := BevelBox.new()
	thumb.double = true
	thumb.fill = Color(0.76, 0.75, 0.72)
	for state in ["grabber", "grabber_highlight", "grabber_pressed"]:
		t.set_stylebox(state, "VScrollBar", thumb)
	for up in [true, false]:
		var arrow := _scroll_arrow(up)
		var key := "decrement" if up else "increment"
		for suffix in ["", "_highlight", "_pressed"]:
			t.set_icon(key + suffix, "VScrollBar", arrow)

	var rule := StyleBoxLine.new()
	rule.color = Color(0.5, 0.49, 0.47)
	rule.thickness = 1
	t.set_stylebox("separator", "HSeparator", rule)
	return t


## The Halcyon button's icon: a whole sun with four rays, over a horizon.
func _sun_icon() -> Texture2D:
	var image := Image.create_empty(18, 18, false, Image.FORMAT_RGBA8)
	var centre := Vector2(8.5, 7.5)
	for y in 18:
		for x in 18:
			if Vector2(x, y).distance_to(centre) <= 4.6:
				image.set_pixel(x, y, SUN)
	for ray: Vector2i in [Vector2i(8, 0), Vector2i(9, 0), Vector2i(8, 1), Vector2i(9, 1),
			Vector2i(1, 7), Vector2i(1, 8), Vector2i(16, 7), Vector2i(16, 8),
			Vector2i(3, 2), Vector2i(14, 2), Vector2i(3, 13), Vector2i(14, 13)]:
		image.set_pixelv(ray, SUN_RAY)
	for x in 18:
		image.set_pixel(x, 15, TITLE_A)
		image.set_pixel(x, 16, TITLE_A)
	return ImageTexture.create_from_image(image)


## A scrollbar end button: a raised square with a solid arrow.
func _scroll_arrow(up: bool) -> Texture2D:
	var side := 16
	var image := Image.create_empty(side, side, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.76, 0.75, 0.72))
	for i in side:
		image.set_pixel(i, 0, Color.WHITE)
		image.set_pixel(0, i, Color.WHITE)
		image.set_pixel(i, side - 1, Color(0.1, 0.1, 0.1))
		image.set_pixel(side - 1, i, Color(0.1, 0.1, 0.1))
		if i > 0 and i < side - 1:
			image.set_pixel(i, side - 2, Color(0.5, 0.49, 0.47))
			image.set_pixel(side - 2, i, Color(0.5, 0.49, 0.47))
	for row in 5:
		var y := 5 + row if up else 10 - row
		for x in range(7 - row, 9 + row):
			image.set_pixel(x, y, INK)
	return ImageTexture.create_from_image(image)


# --- Parts ------------------------------------------------------------------

## The log-on dialog: a raised box with a title band like a window's.
class LoginBox extends Panel:
	const TITLE_HEIGHT := 24
	var title := ""

	func _init() -> void:
		var frame := BevelBox.new()
		frame.double = true
		add_theme_stylebox_override("panel", frame)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var band := Rect2(Vector2(3, 3), Vector2(size.x - 6, TITLE_HEIGHT))
		draw_rect(band, DesktopOs.TITLE_A)
		var font := get_theme_default_font()
		var baseline := band.position.y + (TITLE_HEIGHT + font.get_ascent(DesktopOs.FONT_SIZE) - font.get_descent(DesktopOs.FONT_SIZE)) * 0.5
		draw_string(font, Vector2(band.position.x + 8, baseline), title, HORIZONTAL_ALIGNMENT_LEFT, -1, DesktopOs.FONT_SIZE, Color.WHITE)


## The splash: a sun rising over a horizon, its halo of rays, and a
## segmented bar filling left to right while the system starts.
class SplashPage extends Control:
	## How far the start has got, 0 to 1.
	var progress := 0.0

	func _draw() -> void:
		var centre := Vector2(320, 200)
		draw_rect(Rect2(Vector2.ZERO, size), Color.BLACK)
		# The halo: rays fanning up from the sun.
		for i in 13:
			var angle := PI + PI * (i + 0.5) / 13.0
			var from := centre + Vector2.from_angle(angle) * 62.0
			var to := centre + Vector2.from_angle(angle) * (88.0 if i % 2 == 0 else 76.0)
			draw_line(from, to, DesktopOs.SUN_RAY, 3.0)
		# The sun, cut by the dark bands of a low horizon haze.
		draw_circle(centre, 52.0, DesktopOs.SUN)
		for band in 4:
			var y := centre.y - 6.0 - band * 12.0
			draw_rect(Rect2(centre.x - 60.0, y, 120.0, 4.0 - band), Color.BLACK)
		draw_rect(Rect2(centre.x - 60.0, centre.y, 120.0, 60.0), Color.BLACK)
		draw_rect(Rect2(150, centre.y + 2.0, 340, 3), DesktopOs.TITLE_B)
		draw_rect(Rect2(190, centre.y + 10.0, 260, 2), DesktopOs.TITLE_A)
		# The progress bar: twelve segments lighting in turn, in fits and
		# starts as the system loads its parts.
		var strip := Rect2(220, 370, 200, 16)
		draw_rect(strip, Color(0.3, 0.3, 0.3), false, 1.0)
		var segments := 12
		var eased := pow(progress, 1.4)
		var lit := clampi(int(eased * segments + 0.5), 0, segments)
		var step := (strip.size.x - 4.0) / segments
		for k in lit:
			draw_rect(Rect2(strip.position.x + 3.0 + k * step, strip.position.y + 3.0, step - 2.0, strip.size.y - 6.0), DesktopOs.TITLE_B)


## A desktop icon: a drawn picture and its name. One click selects it, a
## double click (or Enter while it is selected) opens its app.
class DesktopIcon extends Control:
	signal activated
	signal picked
	## MAIL and LOG are drawn here; PICTURE draws `picture` (from PcIcons).
	enum Kind { MAIL, LOG, PICTURE }
	var kind: Kind
	var label: String
	var picture: Texture2D

	func _init(text: String, of_kind: Kind, drawn: Texture2D = null) -> void:
		label = text
		kind = of_kind
		picture = drawn
		size = Vector2(124, 72)
		focus_mode = Control.FOCUS_CLICK
		mouse_filter = Control.MOUSE_FILTER_STOP

	## Picked by a click; stays picked until the desk or another icon is
	## clicked, as the windows it opens take the keyboard.
	var selected := false:
		set(on):
			selected = on
			queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		var press := event as InputEventMouseButton
		if press and press.pressed and press.button_index == MOUSE_BUTTON_LEFT:
			picked.emit()
			grab_focus()
			if press.double_click:
				activated.emit()
			accept_event()
		elif event.is_action_pressed("ui_accept") and has_focus():
			activated.emit()
			accept_event()

	func _draw() -> void:
		var at := Vector2(size.x * 0.5 - 16, 4)
		match kind:
			Kind.MAIL:
				_draw_envelope(at)
			Kind.LOG:
				_draw_notebook(at)
			Kind.PICTURE:
				draw_texture(picture, at)
		if selected:
			# A selected icon is tinted, as if seen through the selection.
			draw_rect(Rect2(at, Vector2(32, 32)), Color(DesktopOs.SELECT, 0.45))
		var font := get_theme_default_font()
		var width := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, DesktopOs.FONT_SIZE).x
		var box := Rect2(size.x * 0.5 - width * 0.5 - 3, 40, width + 6, 24)
		if selected:
			draw_rect(box, DesktopOs.SELECT)
		var baseline := box.position.y + (box.size.y + font.get_ascent(DesktopOs.FONT_SIZE) - font.get_descent(DesktopOs.FONT_SIZE)) * 0.5
		draw_string(font, Vector2(box.position.x + 3, baseline), label, HORIZONTAL_ALIGNMENT_LEFT, -1, DesktopOs.FONT_SIZE, Color.WHITE)

	func _draw_envelope(at: Vector2) -> void:
		var body := Rect2(at + Vector2(1, 6), Vector2(30, 20))
		draw_rect(body, Color(0.95, 0.94, 0.88))
		draw_rect(body, DesktopOs.INK, false, 1.0)
		draw_line(body.position, body.position + Vector2(15, 11), DesktopOs.INK, 1.0)
		draw_line(Vector2(body.end.x, body.position.y), body.position + Vector2(15, 11), DesktopOs.INK, 1.0)
		# A stamp.
		draw_rect(Rect2(body.end - Vector2(8, 18), Vector2(5, 6)), Color(0.75, 0.3, 0.25))

	func _draw_notebook(at: Vector2) -> void:
		var pages := Rect2(at + Vector2(6, 2), Vector2(22, 28))
		draw_rect(pages.grow_individual(0, 0, 2, 0), Color(0.95, 0.94, 0.88))
		draw_rect(pages, DesktopOs.TITLE_A)
		draw_rect(pages, DesktopOs.INK, false, 1.0)
		draw_rect(Rect2(pages.position + Vector2(6, 6), Vector2(12, 6)), Color(0.95, 0.94, 0.88))
		for ring in 5:
			draw_rect(Rect2(pages.position + Vector2(-3, 3 + ring * 5), Vector2(5, 2)), Color(0.7, 0.7, 0.68))


## The Halcyon menu: a bevelled panel of items casting a shadow. It has no
## header; the Halcyon button it drops from names it.
class StartMenu extends Panel:
	func _init() -> void:
		var frame := BevelBox.new()
		frame.double = true
		add_theme_stylebox_override("panel", frame)

	func _draw() -> void:
		# A hard drop shadow off the right and bottom edges, so the menu
		# sits over what it covers.
		var shade := Color(0, 0, 0, 0.85)
		draw_rect(Rect2(size.x, 4, 4, size.y), shade)
		draw_rect(Rect2(4, size.y, size.x - 4, 4), shade)


## A window listing PcDocuments: their titles on the left, the picked one's
## text on the right (Mail and Personal Log).
class ReaderWindow extends DeskWindow:
	const SIZE := Vector2(440, 320)
	var is_mail: bool
	var _list: ItemList
	var _text: RichTextLabel
	var _docs: Array[PcDocument] = []

	func _init(window_title: String, mail_window: bool) -> void:
		super(window_title, SIZE)
		is_mail = mail_window
		var r := content_rect()
		var list_width := 176.0
		_list = ItemList.new()
		_list.position = r.position
		_list.size = Vector2(list_width, r.size.y)
		_list.item_selected.connect(_show)
		add_child(_list)

		_text = RichTextLabel.new()
		_text.bbcode_enabled = true
		_text.scroll_active = true
		_text.selection_enabled = false
		_text.position = r.position + Vector2(list_width + 5, 0)
		_text.size = Vector2(r.size.x - list_width - 5, r.size.y)
		add_child(_text)

	func set_documents(docs: Array[PcDocument], mail_window: bool) -> void:
		is_mail = mail_window
		_docs = docs
		_list.clear()
		for doc in docs:
			_list.add_item(doc.title)
		if not docs.is_empty():
			_list.select(0)
			_show(0)
		else:
			_text.text = "No messages." if mail_window else "No entries."

	func set_active(on: bool) -> void:
		super.set_active(on)
		DeskWindow.dim_selection(_list, not on)

	## Gives the list the keyboard, so the arrow keys move through it.
	func focus_content() -> void:
		_list.grab_focus()

	func _show(index: int) -> void:
		var doc := _docs[index]
		var head := ""
		if is_mail:
			head = "From: %s\nDate: %s\nSubject: %s\n\n" % [doc.sender, doc.date, doc.title]
		else:
			head = "%s\n%s\n\n" % [doc.date, doc.title] if doc.date else "%s\n\n" % doc.title
		_text.text = head + doc.body
		_text.scroll_to_line(0)


## The top bar's box: chrome with a light top edge and a dark rule along
## the bottom, where it meets the desk.
class BarBox extends StyleBox:
	func _init() -> void:
		content_margin_left = 3
		content_margin_right = 3

	func _draw(to_canvas_item: RID, rect: Rect2) -> void:
		var rs := RenderingServer
		rs.canvas_item_add_rect(to_canvas_item, rect, DesktopOs.CHROME)
		rs.canvas_item_add_rect(to_canvas_item, Rect2(rect.position, Vector2(rect.size.x, 1)), Color.WHITE)
		rs.canvas_item_add_rect(to_canvas_item, Rect2(rect.position.x, rect.end.y - 2, rect.size.x, 1), Color(0.5, 0.49, 0.47))
		rs.canvas_item_add_rect(to_canvas_item, Rect2(rect.position.x, rect.end.y - 1, rect.size.x, 1), DesktopOs.INK)


## The pointer, drawn on the page (the real one is hidden while seated): an
## arrow, or an hourglass while the machine is busy.
class PageCursor extends Control:
	var busy := false:
		set(value):
			if value != busy:
				busy = value
				queue_redraw()

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		z_index = 10

	func _draw() -> void:
		if busy:
			var glass := PackedVector2Array([Vector2(1, 2), Vector2(10, 2), Vector2(6, 8), Vector2(10, 14), Vector2(1, 14), Vector2(5, 8)])
			draw_colored_polygon(glass, Color.WHITE)
			draw_polyline(glass + PackedVector2Array([glass[0]]), Color.BLACK, 1.0)
			draw_rect(Rect2(0, 0, 12, 2), Color.BLACK)
			draw_rect(Rect2(0, 14, 12, 2), Color.BLACK)
			draw_rect(Rect2(3, 11, 5, 2), DesktopOs.SUN)
			return
		var arrow := PackedVector2Array([Vector2(1, 1), Vector2(1, 22), Vector2(6, 17), Vector2(10, 25),
				Vector2(13, 24), Vector2(9, 16), Vector2(16, 16)])
		draw_colored_polygon(arrow, Color.WHITE)
		draw_polyline(arrow + PackedVector2Array([arrow[0]]), Color.BLACK, 2.0)
