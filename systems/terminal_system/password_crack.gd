class_name PasswordCrack
extends RetroToolWindow
## PASSCRACK.EXE: the everyday bypass for a locked PersonalComputer, a
## RetroToolWindow over its log-on screen. The rules are PasswordCrackPuzzle's;
## how hard it is comes from PasswordCrackRules.
##
## The password is spelled from a pool of letter tiles: its own letters and
## a few decoys. Click a tile (or type its letter) to lay it in the next
## empty slot, click a laid slot to take it back, and TRY when the row is
## full. Each try is marked on the board, green where the letter is in its
## place, yellow where the password has it elsewhere, grey where it has no
## more of it, and the pool's tiles take the best colour their letter has
## had. Spelling the password grants access; running out of tries locks
## the account.
##
## The board and the pool are drawn Controls (Board, Pool); slot_centre and
## tile_centre give where to click, in window coordinates.

const WIDTH := 492
const CELL := 30
const GAP := 4
## The mark colours, of the era's 16: green and yellow (ruled out is DARK).
const GREEN := Color("#008000")
const OLIVE := Color("#C0A000")

## The password the window cracks: the PC's own, set before start.
var password := ""
var rules: PasswordCrackRules
var puzzle := PasswordCrackPuzzle.new()
## The row being laid: a pool tile index per slot, -1 where empty.
var entry: PackedInt32Array = []

var _header: Label
var _key: MarkKey
var _board: Board
var _pool: Pool
var _pool_label: Label
var _status: Label
var _buttons: HBoxContainer
var _clear_button: Button
var _try_button: Button
var _violation: Panel


func _init() -> void:
	size = Vector2(WIDTH, 400)
	window_title = "PASSCRACK.EXE"
	focus_mode = Control.FOCUS_ALL
	_build()


## Deals a new pool for `password` under `with_rules`. A `seed_value` of
## -1 picks one at random.
func start(with_rules: PcHackRules, seed_value: int = -1) -> void:
	rules = with_rules as PasswordCrackRules if with_rules is PasswordCrackRules else PasswordCrackRules.new()
	var rng := RandomNumberGenerator.new()
	if seed_value == -1:
		rng.randomize()
	else:
		rng.seed = seed_value
	puzzle.generate(rng, password, rules)
	entry.resize(puzzle.answer.length())
	entry.fill(-1)
	_done = false
	_won = false
	acted = false
	_granted_left = -1.0
	if _violation:
		_violation.queue_free()
		_violation = null
	_layout(puzzle.attempts)
	_say("Spell the password. Some tiles are decoys.")
	_refresh()
	grab_focus.call_deferred()


## The word laid so far, with a space for each empty slot.
func laid() -> String:
	var out := ""
	for index in entry:
		out += " " if index == -1 else puzzle.pool[index]
	return out


## Where pool tile `index`'s centre is, in window coordinates.
func tile_centre(index: int) -> Vector2:
	return _pool.position + _pool.tile_rect(index).get_center()


## Where slot `slot` of the row being laid is, in window coordinates.
func slot_centre(slot: int) -> Vector2:
	return _board.position + _board.cell_rect(puzzle.tries.size(), slot).get_center()


## Where the TRY button is, in window coordinates.
func try_centre() -> Vector2:
	return _buttons.position + _try_button.position + _try_button.size * 0.5


# --- Moves -------------------------------------------------------------------

func _on_tile(index: int) -> void:
	if _done or entry.has(index):
		return
	var slot := entry.find(-1)
	if slot == -1:
		return
	entry[slot] = index
	if puzzle.tries.is_empty():
		_say("Click a laid letter, or Backspace, to take it back.")
	_refresh()


func _on_slot(slot: int) -> void:
	if _done or slot < 0 or slot >= entry.size():
		return
	entry[slot] = -1
	_refresh()


func _on_clear() -> void:
	entry.fill(-1)
	_refresh()


func _on_try() -> void:
	if _done or entry.has(-1):
		return
	acted = true
	var guess := laid()
	var mark := puzzle.try_guess(guess)
	entry.fill(-1)
	if puzzle.is_solved():
		_say("Password found.")
		_drop_notice(_grant())
	elif puzzle.attempts_left() <= 0:
		_say("No tries left.")
		_violation = _violate("ACCESS VIOLATION - ACCOUNT LOCKED")
		_drop_notice(_violation)
	else:
		var right := mark.count(PasswordCrackPuzzle.Mark.RIGHT)
		var elsewhere := mark.count(PasswordCrackPuzzle.Mark.ELSEWHERE)
		_say("%s: %d in place, %d elsewhere." % [guess, right, elsewhere])
	_refresh()


func _gui_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or _done:
		return
	if key.keycode == KEY_ENTER or key.keycode == KEY_KP_ENTER:
		_on_try()
	elif key.keycode == KEY_BACKSPACE:
		for slot in range(entry.size() - 1, -1, -1):
			if entry[slot] != -1:
				_on_slot(slot)
				break
	elif key.unicode > 0:
		var letter := String.chr(key.unicode).to_upper()
		for index in puzzle.pool.size():
			if puzzle.pool[index] == letter and not entry.has(index):
				_on_tile(index)
				break
	else:
		return
	accept_event()


func _refresh() -> void:
	_header.text = "PASSWORD: %d LETTERS" % puzzle.answer.length()
	_pool_label.text = "TILES                        TRIES LEFT: %d" % puzzle.attempts_left()
	_clear_button.disabled = _done or entry.count(-1) == entry.size()
	_try_button.disabled = _done or entry.has(-1)
	for button in [_clear_button, _try_button]:
		button.queue_redraw()
	# The window's own title greys while a notice box is the front one.
	_title_bar.queue_redraw()
	_board.queue_redraw()
	_pool.queue_redraw()


## Sits a notice box over the tiles, not the board, so the last try's
## marks stay in view behind it.
func _drop_notice(box: Panel) -> void:
	box.position.y = minf(_pool_label.position.y - 6, size.y - box.size.y - 6)


func _say(text: String) -> void:
	_status.text = text


func _mark_colour(mark: int) -> Color:
	match mark:
		PasswordCrackPuzzle.Mark.RIGHT:
			return GREEN
		PasswordCrackPuzzle.Mark.ELSEWHERE:
			return OLIVE
	return DARK


## The letter's colour on a tile of `fill`.
func _ink_on(fill: Color) -> Color:
	if fill == DARK:
		return LIT
	return INK if fill == OLIVE or fill == FACE or fill == WHITE else WHITE


# --- Building the window -----------------------------------------------------

func _build() -> void:
	_build_title_bar()

	_header = Label.new()
	_header.position = Vector2(10, 30)
	_header.size = Vector2(WIDTH - 20, 25)
	add_child(_header)

	_key = MarkKey.new(self)
	_key.position = Vector2(10, 54)
	_key.size = Vector2(WIDTH - 20, 18)
	add_child(_key)

	_board = Board.new(self)
	_board.position = Vector2(10, 80)
	_board.size = Vector2(WIDTH - 20, CELL)
	_board.slot_clicked.connect(_on_slot)
	add_child(_board)

	_pool_label = Label.new()
	_pool_label.size = Vector2(WIDTH - 20, 25)
	add_child(_pool_label)
	_pool = Pool.new(self)
	_pool.size = Vector2(WIDTH - 20, CELL + 8)
	_pool.tile_clicked.connect(_on_tile)
	add_child(_pool)

	_status = Label.new()
	_status.size = Vector2(WIDTH - 20, 25)
	_status.clip_text = true
	add_child(_status)

	_buttons = HBoxContainer.new()
	_buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	_buttons.add_theme_constant_override("separation", 6)
	_buttons.size = Vector2(WIDTH - 16, 28)
	add_child(_buttons)
	_clear_button = _button("CLEAR", _buttons)
	_clear_button.pressed.connect(_on_clear)
	_try_button = _button("TRY", _buttons)
	_try_button.pressed.connect(_on_try)
	_layout(6)


## Fits the board to `rows` tries and stacks the rest under it; the window
## grows or shrinks to hold them.
func _layout(rows: int) -> void:
	_board.size.y = rows * (CELL + GAP) - GAP + 4
	_pool_label.position = Vector2(10, _board.position.y + _board.size.y + 10)
	_pool.position = Vector2(10, _pool_label.position.y + 24)
	_status.position = Vector2(10, _pool.position.y + _pool.size.y + 8)
	_buttons.position = Vector2(8, _status.position.y + 30)
	size.y = _buttons.position.y + 28 + 10


# --- The board: one row per try ----------------------------------------------

class Board:
	extends Control

	signal slot_clicked(slot: int)

	var _crack: PasswordCrack

	func _init(owner_crack: PasswordCrack) -> void:
		_crack = owner_crack
		mouse_filter = Control.MOUSE_FILTER_STOP

	func cell_rect(row: int, slot: int) -> Rect2:
		var length := _crack.puzzle.answer.length()
		var left := floorf((size.x - length * (PasswordCrack.CELL + PasswordCrack.GAP) + PasswordCrack.GAP) * 0.5)
		return Rect2(Vector2(left + slot * (PasswordCrack.CELL + PasswordCrack.GAP), 2 + row * (PasswordCrack.CELL + PasswordCrack.GAP)), Vector2(PasswordCrack.CELL, PasswordCrack.CELL))

	func _gui_input(event: InputEvent) -> void:
		var press := event as InputEventMouseButton
		if press == null or not press.pressed or press.button_index != MOUSE_BUTTON_LEFT:
			return
		var row := _crack.puzzle.tries.size()
		for slot in _crack.puzzle.answer.length():
			if cell_rect(row, slot).has_point(press.position):
				slot_clicked.emit(slot)
				accept_event()
				return

	func _draw() -> void:
		var p := _crack.puzzle
		var font := get_theme_default_font()
		var font_size := get_theme_default_font_size()
		for row in p.attempts:
			for slot in p.answer.length():
				var rect := cell_rect(row, slot)
				var letter := ""
				var fill := RetroToolWindow.FACE
				var ink := RetroToolWindow.INK
				var sunken := true
				if row < p.tries.size():
					# A marked try: raised, in its mark's colour.
					letter = p.tries[row][slot]
					fill = _crack._mark_colour(p.marks[row][slot])
					ink = _crack._ink_on(fill)
					sunken = false
				elif row == p.tries.size() and not _crack.is_done():
					# The row being laid: white wells.
					fill = RetroToolWindow.WHITE
					var index := _crack.entry[slot]
					if index != -1:
						letter = p.pool[index]
				_draw_cell(rect, fill, sunken)
				if letter != "":
					_draw_letter(font, font_size, rect, letter, ink)
		if not _crack.is_done():
			# The row being laid gets a pointer, so the eye finds it.
			var first := cell_rect(p.tries.size(), 0)
			var tip := Vector2(first.position.x - 6, first.get_center().y)
			draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(-7, -6), tip + Vector2(-7, 6)]), RetroToolWindow.NAVY)

	func _draw_cell(rect: Rect2, fill: Color, sunken: bool) -> void:
		draw_rect(rect, fill)
		var top_left := RetroToolWindow.SHADE if sunken else RetroToolWindow.WHITE
		var bottom_right := RetroToolWindow.WHITE if sunken else RetroToolWindow.DARK
		draw_rect(Rect2(rect.position, Vector2(rect.size.x, 1)), top_left)
		draw_rect(Rect2(rect.position, Vector2(1, rect.size.y)), top_left)
		draw_rect(Rect2(rect.position + Vector2(0, rect.size.y - 1), Vector2(rect.size.x, 1)), bottom_right)
		draw_rect(Rect2(rect.position + Vector2(rect.size.x - 1, 0), Vector2(1, rect.size.y)), bottom_right)

	func _draw_letter(font: Font, font_size: int, rect: Rect2, letter: String, ink: Color) -> void:
		var width := font.get_string_size(letter, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		var at := Vector2(floorf(rect.position.x + (rect.size.x - width) * 0.5),
				floorf(rect.position.y + (rect.size.y + font.get_ascent(font_size) - font.get_descent(font_size)) * 0.5))
		draw_string(font, at, letter, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, ink)


# --- The pool of tiles -------------------------------------------------------

class Pool:
	extends Board

	signal tile_clicked(index: int)

	func tile_rect(index: int) -> Rect2:
		var count := _crack.puzzle.pool.size()
		var left := floorf((size.x - count * (PasswordCrack.CELL + PasswordCrack.GAP) + PasswordCrack.GAP) * 0.5)
		return Rect2(Vector2(left + index * (PasswordCrack.CELL + PasswordCrack.GAP), 4), Vector2(PasswordCrack.CELL, PasswordCrack.CELL))

	func _gui_input(event: InputEvent) -> void:
		var press := event as InputEventMouseButton
		if press == null or not press.pressed or press.button_index != MOUSE_BUTTON_LEFT:
			return
		for index in _crack.puzzle.pool.size():
			if tile_rect(index).has_point(press.position):
				tile_clicked.emit(index)
				accept_event()
				return

	func _draw() -> void:
		var p := _crack.puzzle
		var font := get_theme_default_font()
		var font_size := get_theme_default_font_size()
		for index in p.pool.size():
			var rect := tile_rect(index)
			if _crack.entry.has(index):
				# Laid: the tile's place shows as an empty dent.
				_draw_cell(rect, RetroToolWindow.FACE, true)
				continue
			var letter := p.pool[index]
			var known := p.known(letter)
			var fill := RetroToolWindow.FACE if known == -1 else _crack._mark_colour(known)
			# Ruled out: pressed in, unlike an untried tile.
			_draw_cell(rect, fill, known == PasswordCrackPuzzle.Mark.NONE)
			_draw_letter(font, font_size, rect, letter, _crack._ink_on(fill))


# --- The key to the marks ----------------------------------------------------

## One line under the header: what green, yellow and grey mean.
class MarkKey:
	extends Control

	const ENTRIES := ["IN PLACE", "ELSEWHERE", "NOT IN IT"]

	var _crack: PasswordCrack

	func _init(owner_crack: PasswordCrack) -> void:
		_crack = owner_crack
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var font := get_theme_default_font()
		var font_size := get_theme_default_font_size()
		var marks := [PasswordCrackPuzzle.Mark.RIGHT, PasswordCrackPuzzle.Mark.ELSEWHERE, PasswordCrackPuzzle.Mark.NONE]
		var widths := []
		var total := 0.0
		for entry in ENTRIES:
			var w: float = 14 + 6 + font.get_string_size(entry, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
			widths.append(w)
			total += w
		total += 24 * (ENTRIES.size() - 1)
		var x := floorf((size.x - total) * 0.5)
		var baseline := floorf((size.y + font.get_ascent(font_size) - font.get_descent(font_size)) * 0.5)
		for i in ENTRIES.size():
			var swatch := Rect2(Vector2(x, floorf((size.y - 14) * 0.5)), Vector2(14, 14))
			draw_rect(swatch, _crack._mark_colour(marks[i]))
			draw_rect(swatch, RetroToolWindow.DARK, false, 1.0)
			draw_string(font, Vector2(x + 20, baseline), ENTRIES[i], HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, RetroToolWindow.INK)
			x += widths[i] + 24
