class_name HexPatch
extends RetroToolWindow
## HEX_PATCH.EXE: the bypass a locked PersonalComputer runs, a beveled
## window over its log-on screen. The rules live in HexPatchPuzzle; this
## draws them, takes the clicks and runs the System Trace.
##
## The player rebuilds the TARGET SEQUENCE, whole and inside one row, in
## the memory dump, then presses EXECUTE. Every action raises the trace by
## its share of HexPatchRules (or the trace rises by itself, with
## `realtime_trace`); at 100% the terminal locks and `failed` is emitted
## once the player has read the violation. A right EXECUTE says ACCESS
## GRANTED and emits `succeeded`. The close box emits `closed` (the
## player gave up; nothing is spent).
##
## Clicking a byte selects it, clicking it again lets go. With SWAP held in,
## clicking a byte beside (or above or below) the selected one trades them,
## and the selection follows its byte. INJECT writes 90 90 over the
## selected byte and the one to its right. PEEK lights the row holding the
## most of the target for a moment.
##
## The window is a RetroToolWindow (its palette, title bar and notices).
## The dump is one
## drawn Control, not 144 Buttons: a Button can't be shorter than the
## font, and twelve rows of Buttons don't fit on the 640 x 480 page.

const SIZE := Vector2(492, 425)
const ROW_HEIGHT := 22
const CELL_WIDTH := 28
const ADDRESS_WIDTH := 106
const ADDRESS_GAP := 10
## How long a missed EXECUTE shows the trace red.
const FLASH_TIME := 0.45

var rules: HexPatchRules
var puzzle := HexPatchPuzzle.new()
## The System Trace, in percent.
var trace := 0.0
var selected := -1
var hovered := -1
var peek_row := -1

var _swap_mode := false
var _peek_left := 0.0
var _flash_left := 0.0

var _header: Label
var _bar: ProgressBar
var _fill: TraceFill
var _percent: Label
var _grid: MemoryGrid
var _status: Label
var _swap_button: Button
var _inject_button: Button
var _peek_button: Button
var _execute_button: Button
var _violation: Panel


func _init() -> void:
	size = SIZE
	window_title = "HEX_PATCH.EXE"
	_build()


## Deals a new dump under `with_rules` and starts the trace at 0. A
## `seed_value` of -1 picks one at random.
func start(with_rules: PcHackRules, seed_value: int = -1) -> void:
	rules = with_rules as HexPatchRules if with_rules is HexPatchRules else HexPatchRules.new()
	var rng := RandomNumberGenerator.new()
	if seed_value == -1:
		rng.randomize()
	else:
		rng.seed = seed_value
	puzzle.generate(rng, rules)
	trace = 0.0
	selected = -1
	hovered = -1
	peek_row = -1
	_swap_mode = false
	_done = false
	_won = false
	acted = false
	_peek_left = 0.0
	_flash_left = 0.0
	_granted_left = -1.0
	_swap_button.set_pressed_no_signal(false)
	var bytes: PackedStringArray = []
	for value in puzzle.target:
		bytes.append(HexPatchPuzzle.hex(value))
	_header.text = "TARGET SEQUENCE: " + " ".join(bytes)
	if _violation:
		_violation.queue_free()
		_violation = null
	_say("Select a byte.")
	_refresh()


func _process(delta: float) -> void:
	super(delta)
	if rules == null:
		return
	if rules.realtime_trace and not _done:
		_spend(rules.trace_per_second * delta, false)
	if _peek_left > 0.0:
		_peek_left -= delta
		if _peek_left <= 0.0:
			peek_row = -1
			_grid.queue_redraw()
	if _flash_left > 0.0:
		_flash_left -= delta
		if _flash_left <= 0.0:
			_fill.colour = NAVY
			_bar.queue_redraw()


# --- The player's moves ------------------------------------------------------

func _on_cell(cell: int) -> void:
	if _done:
		return
	if puzzle.is_locked(cell):
		_say("%s is read-only." % _cell_name(cell))
		return
	if _swap_mode and selected != -1 and cell != selected and puzzle.are_neighbours(selected, cell):
		puzzle.swap(selected, cell)
		selected = cell
		_say("Swapped.")
		_refresh()
		_spend(rules.trace_per_move)
		return
	if cell == selected:
		selected = -1
		_say("Select a byte.")
	else:
		selected = cell
		_say("SWAP: click a byte beside it." if _swap_mode else "Selected " + _cell_name(cell) + ".")
	_refresh()


func _on_swap_toggled(on: bool) -> void:
	_swap_mode = on
	if on:
		_say("SWAP: click a byte beside it." if selected != -1 else "SWAP: select a byte first.")
	else:
		_say("Select a byte.")


func _on_inject() -> void:
	if _done or not puzzle.inject(selected):
		return
	_say("Wrote 90 90 at %s." % _cell_name(selected))
	_refresh()
	_spend(rules.trace_per_inject)


func _on_peek() -> void:
	if _done:
		return
	var whole := puzzle.find_match()
	peek_row = puzzle.row_of(whole) if whole != -1 else puzzle.peek_row()
	_peek_left = rules.peek_seconds
	if whole != -1:
		_say("The target is whole in row %s." % HexPatchPuzzle.address(peek_row))
	else:
		_say("Most of the target is in row %s." % HexPatchPuzzle.address(peek_row))
	_grid.queue_redraw()
	_spend(rules.trace_per_peek)


func _on_execute() -> void:
	if _done:
		return
	acted = true
	if puzzle.find_match() != -1:
		selected = -1
		peek_row = -1
		_say("Patched.")
		_grant()
		_refresh()
		return
	_say("No match. The trace jumps.")
	_fill.colour = RED
	_flash_left = FLASH_TIME
	_bar.queue_redraw()
	_spend(rules.trace_per_miss, false)


## Adds to the trace. An action's share counts only when the trace isn't
## running by itself (`per_action`); a miss always counts.
func _spend(amount: float, per_action: bool = true) -> void:
	if _done:
		return
	acted = true
	if per_action and rules.realtime_trace:
		return
	trace = minf(trace + amount, 100.0)
	_bar.value = trace
	_percent.text = "%d%%" % int(trace)
	if trace >= 100.0:
		_lock_out()


func _lock_out() -> void:
	selected = -1
	peek_row = -1
	_violation = _violate("ACCESS VIOLATION - TERMINAL LOCKED")
	_refresh()


func _refresh() -> void:
	_inject_button.text = "INJECT [90 90] (%d)" % puzzle.inject_charges
	_inject_button.disabled = _done or selected == -1 or not puzzle.can_inject(selected)
	_swap_button.disabled = _done
	_peek_button.disabled = _done
	_execute_button.disabled = _done
	_close.disabled = _done
	for button in [_swap_button, _inject_button, _peek_button, _execute_button]:
		button.queue_redraw()
	# The window's own title greys while a notice box is the front one.
	_title_bar.queue_redraw()
	_bar.value = trace
	_percent.text = "%d%%" % int(trace)
	_grid.queue_redraw()


func _say(text: String) -> void:
	_status.text = text


func _cell_name(cell: int) -> String:
	return "%s+%X" % [HexPatchPuzzle.address(puzzle.row_of(cell)), cell % HexPatchPuzzle.COLS]


# --- Building the window -----------------------------------------------------

func _build() -> void:
	_build_title_bar()

	_header = Label.new()
	_header.position = Vector2(10, 30)
	_header.size = Vector2(SIZE.x - 20, 25)
	add_child(_header)

	var trace_label := Label.new()
	trace_label.text = "SYSTEM TRACE"
	trace_label.position = Vector2(10, 56)
	add_child(trace_label)
	_bar = ProgressBar.new()
	_bar.show_percentage = false
	_bar.min_value = 0.0
	_bar.max_value = 100.0
	_bar.step = 0.01
	_bar.position = Vector2(136, 58)
	_bar.size = Vector2(SIZE.x - 136 - 60, 22)
	_fill = TraceFill.new()
	_bar.add_theme_stylebox_override("fill", _fill)
	var trough := _bevel(true, false)
	_bar.add_theme_stylebox_override("background", trough)
	add_child(_bar)
	_percent = Label.new()
	_percent.position = Vector2(SIZE.x - 54, 56)
	_percent.size = Vector2(44, 25)
	_percent.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(_percent)

	var well := Panel.new()
	var well_box := _bevel(true, true)
	well_box.fill = WHITE
	well.add_theme_stylebox_override("panel", well_box)
	var grid_width := ADDRESS_WIDTH + ADDRESS_GAP + HexPatchPuzzle.COLS * CELL_WIDTH
	well.size = Vector2(grid_width + 16, HexPatchPuzzle.ROWS * ROW_HEIGHT + 8)
	well.position = Vector2(floorf((SIZE.x - well.size.x) * 0.5), 84)
	well.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(well)
	_grid = MemoryGrid.new(self)
	_grid.position = Vector2(8, 4)
	_grid.size = Vector2(grid_width, HexPatchPuzzle.ROWS * ROW_HEIGHT)
	_grid.cell_clicked.connect(_on_cell)
	well.add_child(_grid)

	_status = Label.new()
	_status.position = Vector2(10, 360)
	_status.size = Vector2(SIZE.x - 20, 25)
	_status.clip_text = true
	add_child(_status)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 6)
	buttons.position = Vector2(8, 388)
	buttons.size = Vector2(SIZE.x - 16, 28)
	add_child(buttons)
	_swap_button = _button("SWAP", buttons)
	_swap_button.toggle_mode = true
	_swap_button.toggled.connect(_on_swap_toggled)
	_inject_button = _button("INJECT [90 90] (2)", buttons)
	_inject_button.pressed.connect(_on_inject)
	_peek_button = _button("PEEK", buttons)
	_peek_button.pressed.connect(_on_peek)
	_execute_button = _button("EXECUTE", buttons)
	_execute_button.pressed.connect(_on_execute)


# --- The memory dump -----------------------------------------------------------

class MemoryGrid extends Control:
	signal cell_clicked(cell: int)
	var patch: HexPatch

	func _init(owner_patch: HexPatch) -> void:
		patch = owner_patch
		mouse_filter = Control.MOUSE_FILTER_STOP
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	func cell_at(at: Vector2) -> int:
		var x := at.x - (ADDRESS_WIDTH + ADDRESS_GAP)
		if x < 0.0 or at.y < 0.0:
			return -1
		var col := int(x / CELL_WIDTH)
		var row := int(at.y / ROW_HEIGHT)
		if col >= HexPatchPuzzle.COLS or row >= HexPatchPuzzle.ROWS:
			return -1
		return row * HexPatchPuzzle.COLS + col

	## Where a cell sits, in this Control (the probe clicks through it).
	func cell_centre(cell: int) -> Vector2:
		var col := cell % HexPatchPuzzle.COLS
		var row := cell / HexPatchPuzzle.COLS
		return Vector2(ADDRESS_WIDTH + ADDRESS_GAP + (col + 0.5) * CELL_WIDTH, (row + 0.5) * ROW_HEIGHT)

	func _gui_input(event: InputEvent) -> void:
		var motion := event as InputEventMouseMotion
		if motion:
			var over := cell_at(motion.position)
			if over != patch.hovered:
				patch.hovered = over
				queue_redraw()
			return
		var press := event as InputEventMouseButton
		if press and press.pressed and press.button_index == MOUSE_BUTTON_LEFT:
			var cell := cell_at(press.position)
			if cell != -1:
				cell_clicked.emit(cell)
			accept_event()

	func _notification(what: int) -> void:
		if what == NOTIFICATION_MOUSE_EXIT and patch.hovered != -1:
			patch.hovered = -1
			queue_redraw()

	func _draw() -> void:
		var puzzle := patch.puzzle
		if puzzle.cells.is_empty():
			return
		var font := get_theme_default_font()
		var font_size := get_theme_default_font_size()
		var baseline := floorf((ROW_HEIGHT + font.get_ascent(font_size) - font.get_descent(font_size)) * 0.5)
		var partial := puzzle.partial_cells()
		var match_start := puzzle.find_match()
		var length := puzzle.target.size()
		for row in HexPatchPuzzle.ROWS:
			var y := row * ROW_HEIGHT
			var address_ink := RetroToolWindow.INK
			if row == patch.peek_row:
				draw_rect(Rect2(0, y, ADDRESS_WIDTH, ROW_HEIGHT), RetroToolWindow.NAVY)
				address_ink = RetroToolWindow.WHITE
			draw_string(font, Vector2(0, y + baseline), HexPatchPuzzle.address(row),
					HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, address_ink)
			for col in HexPatchPuzzle.COLS:
				var cell := row * HexPatchPuzzle.COLS + col
				var x := ADDRESS_WIDTH + ADDRESS_GAP + col * CELL_WIDTH
				var box := Rect2(x + 1, y + 1, CELL_WIDTH - 2, ROW_HEIGHT - 2)
				var ink := RetroToolWindow.INK
				var in_match := match_start != -1 and cell >= match_start and cell < match_start + length
				# Yellow is the pick and the match; the pick also gets a black
				# frame so it never reads as part of the match. Cyan fill is a
				# partial run; a cyan frame with teal ink is read-only.
				if cell == patch.selected or in_match:
					draw_rect(box, RetroToolWindow.YELLOW)
					if cell == patch.selected:
						draw_rect(box.grow(-1.0), RetroToolWindow.INK, false, 2.0)
				elif puzzle.is_locked(cell):
					draw_rect(box.grow(-1.0), RetroToolWindow.CYAN, false, 2.0)
					ink = RetroToolWindow.TEAL
				elif partial.has(cell):
					draw_rect(box, RetroToolWindow.CYAN)
				elif cell == patch.hovered and not patch.is_done():
					draw_rect(box, RetroToolWindow.LIT)
				var text := HexPatchPuzzle.hex(puzzle.cells[cell])
				var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
				draw_string(font, Vector2(x + floorf((CELL_WIDTH - width) * 0.5), y + baseline), text,
						HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, ink)
			if row == patch.peek_row:
				draw_rect(Rect2(0.5, y + 0.5, size.x - 1, ROW_HEIGHT - 1), RetroToolWindow.NAVY, false, 1.0)


# --- The trace's fill ------------------------------------------------------------

## Navy blocks with gaps between, inside the trough's bevel: only whole
## blocks are drawn, so the bar steps up as the trace climbs.
class TraceFill extends StyleBox:
	const BLOCK := 10.0
	const GAP := 2.0
	const INSET := 3.0
	var colour := RetroToolWindow.NAVY

	func _draw(to_canvas_item: RID, rect: Rect2) -> void:
		var top := rect.position.y + INSET
		var height := rect.size.y - INSET * 2.0
		var x := rect.position.x + INSET
		var end := rect.end.x - INSET
		while x + BLOCK <= end + 0.01:
			RenderingServer.canvas_item_add_rect(to_canvas_item, Rect2(x, top, BLOCK, height), colour)
			x += BLOCK + GAP
