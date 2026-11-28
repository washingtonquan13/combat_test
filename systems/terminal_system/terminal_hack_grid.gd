class_name TerminalHackGrid
extends Control
## A TerminalHackRun drawn on a TerminalScreen in place of its body text:
## two status lines, then the dump's rows (address, cells, address, cells)
## with the log in a column on the right and the cell under the cursor
## echoed on its last line, as the original screen lays it out.
##
## Every character sits in a fixed cell, so the columns line up whatever
## the face (DotGothic16 is proportional). The span under the cursor (a
## word, a bracket pair, or one symbol) is drawn as letters cut out of a
## phosphor block, like a selected menu line.
##
## TerminalScreen owns this and shows it for show_hack(); Terminal moves
## the cursor and turns picks into TerminalHackRun.pick().

## A cell's width on the 640x480 design grid. 56 cells fill the body.
const CELL := 10.0
## Rows over the dump: two status lines and a blank one.
const HEAD_ROWS := 3
## Where each piece of a dump row starts, in cells.
const LEFT_ADDRESS := 0
const LEFT_CELLS := 7
const RIGHT_ADDRESS := 21
const RIGHT_CELLS := 28
const LOG_AT := 42
## An attempt's block after "TRIES LEFT:", in cells (width, gap).
const BLOCK := Vector2(1.4, 0.8)

var run: TerminalHackRun = null
## The dump cell under the cursor.
var cursor := 0

var _font: Font
## The page's font size and line height (setup), and the ones drawn with:
## shrunk together when the dump's rows don't fit this control's height.
var _base_font_size := 16
var _base_line := 20.0
var _font_size := 16
var _scale := 1.0
var _line := 20.0
var _typed := 0
var _typing := false


func setup(font: Font, font_size: int, line: float, page_scale: float) -> void:
	_font = font
	_base_font_size = font_size
	_base_line = line
	_scale = page_scale
	_fit()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_fit()


## The status lines and the dump take HEAD_ROWS + ROWS lines, more than a
## page of body text holds; the line height and font shrink in step until
## they fit, and cells shrink with them so the columns keep their shape.
func _fit() -> void:
	var lines := HEAD_ROWS + TerminalHackRun.ROWS
	var shrink := 1.0
	if size.y > 0.0:
		shrink = minf(1.0, size.y / (lines * _base_line))
	_line = _base_line * shrink
	_font_size = maxi(1, floori(_base_font_size * shrink))
	queue_redraw()


## Starts typing run's screen out, cursor at the top left.
func show_run(for_run: TerminalHackRun) -> void:
	run = for_run
	cursor = 0
	_typed = 0
	_typing = true
	queue_redraw()


func finish_typing() -> bool:
	if not _typing:
		return false
	_typing = false
	queue_redraw()
	return true


func is_typing() -> bool:
	return _typing


func refresh() -> void:
	queue_redraw()


func _process(delta: float) -> void:
	if not _typing or not visible:
		return
	_typed += maxi(1, int(TerminalScreen.TYPE_RATE * delta))
	if _typed >= _type_total():
		_typing = false
	queue_redraw()


## Characters to type: the status lines and every dump row.
func _type_total() -> int:
	if run == null:
		return 0
	var total := 0
	for line in run.status_lines():
		total += line.length()
	# Each row: two six-character addresses and two runs of cells.
	return total + TerminalHackRun.ROWS * TerminalHackRun.COLUMNS * (6 + TerminalHackRun.ROW_LENGTH)


func _cell_w() -> float:
	return CELL * _scale * (_line / _base_line)


## The dump cell drawn at (visual row, visual column 0-23), the two
## columns side by side.
static func cell_index(row: int, column: int) -> int:
	var side := column / TerminalHackRun.ROW_LENGTH
	return (side * TerminalHackRun.ROWS + row) * TerminalHackRun.ROW_LENGTH + column % TerminalHackRun.ROW_LENGTH


## Where dump cell i is drawn: (visual row, visual column 0-23).
static func cell_place(i: int) -> Vector2i:
	var row := i / TerminalHackRun.ROW_LENGTH
	var side := row / TerminalHackRun.ROWS
	return Vector2i(row % TerminalHackRun.ROWS, side * TerminalHackRun.ROW_LENGTH + i % TerminalHackRun.ROW_LENGTH)


func _cell_rect(i: int) -> Rect2:
	var place := cell_place(i)
	var side := place.y / TerminalHackRun.ROW_LENGTH
	var x := (RIGHT_CELLS if side == 1 else LEFT_CELLS) + place.y % TerminalHackRun.ROW_LENGTH
	return Rect2(x * _cell_w(), (HEAD_ROWS + place.x) * _line, _cell_w(), _line)


## The dump cell under page_position (this viewport's pixels), or -1.
func index_at(page_position: Vector2) -> int:
	if run == null or _typing:
		return -1
	var local := page_position - get_global_rect().position
	var row := int(floorf(local.y / _line)) - HEAD_ROWS
	if local.y < 0.0 or row < 0 or row >= TerminalHackRun.ROWS:
		return -1
	var x := int(floorf(local.x / _cell_w()))
	if x >= LEFT_CELLS and x < LEFT_CELLS + TerminalHackRun.ROW_LENGTH:
		return cell_index(row, x - LEFT_CELLS)
	if x >= RIGHT_CELLS and x < RIGHT_CELLS + TerminalHackRun.ROW_LENGTH:
		return cell_index(row, TerminalHackRun.ROW_LENGTH + x - RIGHT_CELLS)
	return -1


## Moves the cursor a visual step, skipping the rest of the span it is on
## (one press crosses a whole word). Stops at the dump's edges.
func move(step: Vector2i) -> void:
	if run == null:
		return
	var at := cell_place(cursor)
	var span := run.span_at(cursor)
	var width := TerminalHackRun.ROW_LENGTH * TerminalHackRun.COLUMNS
	while true:
		at += Vector2i(step.y, step.x)
		if at.x < 0 or at.x >= TerminalHackRun.ROWS or at.y < 0 or at.y >= width:
			return
		var i := cell_index(at.x, at.y)
		if i < span.x or i >= span.y:
			cursor = i
			queue_redraw()
			return


func set_cursor(i: int) -> void:
	if i >= 0 and i != cursor:
		cursor = i
		queue_redraw()


func _draw() -> void:
	if run == null or _font == null:
		return
	var budget := _type_total() if not _typing else _typed
	var status := run.status_lines()
	for r in status.size():
		var line := status[r].left(budget)
		budget -= line.length()
		_text(line, Vector2(0, r * _line), TerminalScreen.PHOSPHOR)
	if budget > 0 and run.stage == TerminalHackRun.Stage.PLAYING:
		var x := (status[1].length() + 1) * _cell_w()
		for k in run.attempts:
			draw_rect(Rect2(x + k * (BLOCK.x + BLOCK.y) * _cell_w(), 1.0 * _line + _line * 0.15,
					BLOCK.x * _cell_w(), _line * 0.6), TerminalScreen.PHOSPHOR)
	var span := run.span_at(cursor) if not _typing and run.stage == TerminalHackRun.Stage.PLAYING else Vector2i(-1, -1)
	for r in TerminalHackRun.ROWS:
		if budget <= 0:
			break
		var y := (HEAD_ROWS + r) * _line
		budget = _cells(run.address(r), LEFT_ADDRESS, y, budget, TerminalScreen.DIM)
		budget = _dump_row(r, budget, span)
		budget = _cells(run.address(TerminalHackRun.ROWS + r), RIGHT_ADDRESS, y, budget, TerminalScreen.DIM)
		budget = _dump_row(TerminalHackRun.ROWS + r, budget, span)
	if not _typing:
		_draw_log(span)


## Draws text from cell `at` on one row, one character a cell, as far as
## budget goes; returns what is left of budget.
func _cells(text: String, at: int, y: float, budget: int, color: Color) -> int:
	for k in mini(text.length(), budget):
		_char(text[k], Rect2((at + k) * _cell_w(), y, _cell_w(), _line), color)
	return budget - text.length()


func _dump_row(row: int, budget: int, span: Vector2i) -> int:
	for k in TerminalHackRun.ROW_LENGTH:
		if budget <= 0:
			return 0
		var i := row * TerminalHackRun.ROW_LENGTH + k
		var rect := _cell_rect(i)
		if i >= span.x and i < span.y:
			draw_rect(rect, TerminalScreen.SELECTED_BAR)
			_char(run.cells[i], rect, Color(TerminalScreen.SELECTED_TEXT), true)
		else:
			_char(run.cells[i], rect, TerminalScreen.PHOSPHOR)
		budget -= 1
	return budget


## The log, newest at the bottom, ending just over the echo line, which
## shows what the cursor is on.
func _draw_log(span: Vector2i) -> void:
	var rows := TerminalHackRun.ROWS - 1
	var lines := run.log_lines.slice(maxi(0, run.log_lines.size() - rows))
	var top := HEAD_ROWS + rows - lines.size()
	for k in lines.size():
		_cells(lines[k], LOG_AT, (top + k) * _line, 99, TerminalScreen.PHOSPHOR)
	var echo := ">"
	if span.x >= 0:
		echo += run.span_text(span).left(TerminalHackRun.LOG_WIDTH - 1)
	var y := (HEAD_ROWS + rows) * _line
	_cells(echo, LOG_AT, y, 99, TerminalScreen.PHOSPHOR)
	# A block cursor after the echo.
	draw_rect(Rect2((LOG_AT + echo.length()) * _cell_w(), y + _line * 0.1, _cell_w() * 0.8, _line * 0.75),
			TerminalScreen.PHOSPHOR)


func _text(text: String, at: Vector2, color: Color) -> void:
	_cells(text, 0, at.y, text.length(), color)


func _char(c: String, rect: Rect2, color: Color, cut_out := false) -> void:
	if c == " " or c.is_empty():
		return
	var base := Vector2(rect.position.x, rect.position.y + (_line - _font.get_height(_font_size)) * 0.5 + _font.get_ascent(_font_size))
	if cut_out:
		# As on a selected menu line: a one-dot outline in the letters' own
		# colour, or the bar's bloom fills them in.
		draw_string_outline(_font, base, c, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, _font_size,
				roundi(_scale), color)
	draw_string(_font, base, c, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, _font_size, color)
