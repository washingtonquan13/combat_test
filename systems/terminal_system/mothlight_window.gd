class_name MothlightWindow
extends DeskWindow
## Mothlight, the desktop's one game: rows of moths drift side to side and
## creep down towards the player's lantern, dropping dust. It borrows the
## marching rows of the old fixed-screen shooters; the rest is its own. Every so often
## one can't help itself and flutters down at the light, weaving as it
## comes: shot on the way it is worth double, and if it reaches the lantern
## it smothers it; missed, it flutters back up to its place. The lantern slides along the bottom and fires one spark
## at a time; folding paper screens soak up hits from both sides. Clear the
## swarm and a faster one comes, with fresh screens.
##
## Keys: Left/Right or A/D move, Space (or W, Up) fires and starts. The
## game pauses whenever its window is behind another, closed, or the player
## gets up (go_idle); Space carries on. The high score lasts the session.

const SIZE := Vector2(400, 380)
## The three kinds, pale, green and amber: what each is worth and its
## colour. A swarm mixes them at random, a few amber ones in each.
## The green is darker than the pale, so the two part by lightness too.
const MOTH_COLOURS: Array[Color] = [Color(0.86, 0.79, 0.62), Color(0.38, 0.62, 0.48), Color(0.88, 0.58, 0.4)]
const MOTH_POINTS: Array[int] = [5, 15, 40]

## Each kind's left half, two wingbeats; the right half mirrors it. "#" is
## body and wing, "o" an eye spot on the wing, "." nothing.
const _HALVES := [
	[
		["...#..", "....##", "##..##", "###o##", "######", ".#####", "..##.#", "...#.."],
		["...#..", "....##", "....##", ".##o##", "######", "######", ".##..#", "......"],
	],
	# The green kind is a hawk moth: no feelers, wings swept back.
	[
		[".....#", "#....#", "##..##", ".##o##", "..####", "...###", "....##", "....#."],
		[".....#", ".....#", "#...##", "###o##", ".#####", "...###", "....##", "....#."],
	],
	[
		["....#.", "...#.#", "#..###", "######", ".##o##", "...###", "....##", ".....#"],
		["....#.", "...#.#", "...###", ".#####", "###o##", "#..###", "....##", ".....#"],
	],
]

static var high_score := 0
static var _textures := {}

var _field: Field


func _init() -> void:
	super("Mothlight", SIZE)
	var r := content_rect()
	_field = Field.new()
	_field.position = r.position
	_field.size = r.size
	add_child(_field)


## A moth's picture as rows of characters, twelve wide and eight tall.
static func moth_rows(kind: int, frame: int) -> Array:
	var rows: Array = []
	for half: String in _HALVES[kind][frame]:
		rows.append(half + half.reverse())
	return rows


## A moth's picture, one texture pixel to a dot, made once.
static func moth_texture(kind: int, frame: int) -> Texture2D:
	var key := kind * 2 + frame
	if not _textures.has(key):
		var rows := moth_rows(kind, frame)
		var image := Image.create_empty(rows[0].length(), rows.size(), false, Image.FORMAT_RGBA8)
		for y in rows.size():
			for x in rows[y].length():
				match rows[y][x]:
					"#":
						image.set_pixel(x, y, MOTH_COLOURS[kind])
					"o":
						image.set_pixel(x, y, PcIcons.PAPER)
		_textures[key] = ImageTexture.create_from_image(image)
	return _textures[key]


func set_active(on: bool) -> void:
	super.set_active(on)
	if not on:
		_field.pause()


func focus_content() -> void:
	_field.grab_focus()


func go_idle() -> void:
	_field.pause()


## Closing the window or logging off ends the game; its score still counts.
func on_closed() -> void:
	_field.to_title()


## The playfield: draws everything and runs the game while it is played.
class Field extends Control:
	enum State { TITLE, PLAYING, DIMMED, BANNER, OVER }

	const COLUMNS := 8
	const ROWS := 5
	## A moth is drawn two screen pixels to a dot.
	const MOTH_SIZE := Vector2(24, 16)
	const COLUMN_PITCH := 30.0
	const ROW_PITCH := 22.0
	const TOP := 34.0
	const STEP := 4.0
	const DROP := 8.0
	const LANTERN_SIZE := Vector2(24, 21)
	## The lantern is drawn on a 16x14 grid, scaled up to LANTERN_SIZE.
	const LANTERN_SCALE := 1.5
	const SPARK_SIZE := Vector2(3, 8)
	const MOTE_SIZE := Vector2(4, 6)
	## The ground line's height above the field's bottom; lives sit under it.
	const GROUND := 16.0
	const LANTERN_SPEED := 150.0
	const SPARK_SPEED := 300.0
	const DUST_SPEED := 120.0
	const MAX_DUST := 3
	const CELL := 4.0
	## A folding paper screen, in cells: three panels of four, the middle
	## one standing taller. "#" paper, "." nothing.
	const SCREEN := ["....####....", "############", "############", "############", "############"]
	const LIVES := 3
	const DIM_TIME := 1.2
	## How long "WAVE n" shows between swarms.
	const BANNER_TIME := 1.4
	const DIVE_SPEED := 70.0
	## How far a diving moth weaves either side of its line, and how fast.
	const DIVE_WEAVE := 26.0
	const DIVE_RATE := 3.2
	const DUST_COLOUR := Color(0.56, 0.5, 0.44)
	const SPARK_TRAIL := 3
	const WOOD := Color(0.42, 0.3, 0.2)
	## Screen paper: dimmer and warmer than the moths and the spark.
	const PAPER_LIT := Color(0.62, 0.52, 0.36)

	var state := State.TITLE
	var paused := false
	var score := 0
	var lives := LIVES
	var wave := 1
	var _rng := RandomNumberGenerator.new()
	## Alive moths by row and column; the formation's offset and heading.
	var _alive: Array[PackedByteArray] = []
	## Each moth's kind, by row and column, dealt at random per swarm.
	var _kinds: Array[PackedByteArray] = []
	var _offset := Vector2.ZERO
	var _heading := 1.0
	var _frame := 0
	var _step_left := 0.0
	var _lantern_x := 0.0
	var _left := false
	var _right := false
	var _spark := Vector2.INF
	## Falling dust: x, y, and the phase of its own side-to-side drift.
	var _dust: Array[Vector3] = []
	var _dust_left := 1.0
	var _screens: Array[PackedByteArray] = []
	var _screen_at: Array[Vector2] = []
	var _dim_left := 0.0
	## Seconds of play, for the swarm's flutter and the dust's drift.
	var _time := 0.0
	## The moth flying at the lantern: its slot in the swarm (-1 for none),
	## where it is, and the x it weaves about.
	var _diver := Vector2i(-1, -1)
	var _diver_at := Vector2.ZERO
	var _diver_line := 0.0
	var _diver_phase := 0.0
	var _dive_left := 0.0
	## A missed diver flies back up to its slot before it rejoins.
	var _diver_home := false
	## The score line, remade only when the score changes.
	var _hud_score := -1
	var _hud_hi := -1
	var _score_text := ""
	var _hi_text := ""
	var _hi_width := 0.0

	func _init() -> void:
		focus_mode = Control.FOCUS_ALL
		mouse_filter = Control.MOUSE_FILTER_STOP
		clip_contents = true
		# Losing the keyboard (a click on the desk, the menu) stops the game,
		# so the swarm never plays on against a lantern that can't move.
		focus_exited.connect(pause)

	func _ready() -> void:
		set_process(false)

	## Stops the clock; Space carries on.
	func pause() -> void:
		if state == State.PLAYING or state == State.DIMMED or state == State.BANNER:
			paused = true
		_left = false
		_right = false
		set_process(false)
		queue_redraw()

	## Back to the title, keeping the score for the high score.
	func to_title() -> void:
		MothlightWindow.high_score = maxi(MothlightWindow.high_score, score)
		state = State.TITLE
		paused = false
		_left = false
		_right = false
		_dust.clear()
		_spark = Vector2.INF
		_diver = Vector2i(-1, -1)
		_diver_home = false
		set_process(false)
		queue_redraw()

	## How much harder this wave is than the first; levels off at wave 7.
	func _hardness() -> float:
		return float(mini(wave - 1, 6))

	func _gui_input(event: InputEvent) -> void:
		var key := event as InputEventKey
		if key == null or key.echo:
			return
		match key.physical_keycode:
			KEY_LEFT, KEY_A:
				_left = key.pressed
			KEY_RIGHT, KEY_D:
				_right = key.pressed
			KEY_SPACE, KEY_UP, KEY_W:
				if key.pressed:
					_on_fire()
			_:
				return
		accept_event()

	func _on_fire() -> void:
		if paused:
			paused = false
			# Keys held through the pause still count.
			_left = Input.is_physical_key_pressed(KEY_LEFT) or Input.is_physical_key_pressed(KEY_A)
			_right = Input.is_physical_key_pressed(KEY_RIGHT) or Input.is_physical_key_pressed(KEY_D)
			set_process(true)
		elif state == State.TITLE or state == State.OVER:
			_new_game()
		elif state == State.PLAYING and _spark == Vector2.INF:
			_spark = Vector2(_lantern_x + (LANTERN_SIZE.x - SPARK_SIZE.x) * 0.5, _lantern_top() - SPARK_SIZE.y)
		queue_redraw()

	func _new_game() -> void:
		_rng.randomize()
		score = 0
		lives = LIVES
		wave = 1
		_time = 0.0
		_lantern_x = (size.x - LANTERN_SIZE.x) * 0.5
		_new_wave()
		state = State.PLAYING
		paused = false
		set_process(true)

	func _new_wave() -> void:
		_build_screens()
		_alive.clear()
		_kinds.clear()
		for row in ROWS:
			var line := PackedByteArray()
			line.resize(COLUMNS)
			line.fill(1)
			_alive.append(line)
			var kinds := PackedByteArray()
			for column in COLUMNS:
				var roll := _rng.randf()
				kinds.append(2 if roll < 0.15 else (1 if roll < 0.5 else 0))
			_kinds.append(kinds)
		# Each swarm starts a little lower, down to four drops.
		_offset = Vector2(16, TOP + DROP * mini(wave - 1, 4))
		_heading = 1.0
		_frame = 0
		_step_left = 0.5
		_spark = Vector2.INF
		_dust.clear()
		_dust_left = 1.5
		_diver = Vector2i(-1, -1)
		_diver_home = false
		_dive_left = _rng.randf_range(3.0, 5.0)

	func _build_screens() -> void:
		_screens.clear()
		_screen_at.clear()
		var width := SCREEN[0].length() * CELL
		for i in 3:
			var cells := PackedByteArray()
			for line: String in SCREEN:
				for c in line:
					cells.append(1 if c == "#" else 0)
			_screens.append(cells)
			_screen_at.append(Vector2(roundf(size.x * (i + 1) / 4.0 - width * 0.5), _lantern_top() - 48))

	func _lantern_top() -> float:
		return size.y - GROUND - 2 - LANTERN_SIZE.y

	func _remaining() -> int:
		var n := 0
		for line in _alive:
			for alive in line:
				n += alive
		return n + (1 if _diver.x >= 0 else 0)

	## Where a moth in the swarm is: its slot, bobbing a little on its own.
	func _moth_rect(row: int, column: int) -> Rect2:
		var bob := roundf(sin(_time * 5.0 + column * 0.9 + row * 1.7) * 1.5)
		return Rect2(_offset + Vector2(column * COLUMN_PITCH, row * ROW_PITCH + bob), MOTH_SIZE)

	func _kind(row: int, column: int) -> int:
		return _kinds[row][column]

	func _process(delta: float) -> void:
		if state == State.DIMMED or state == State.BANNER:
			_dim_left -= delta
			if _dim_left <= 0.0:
				if lives <= 0:
					_game_over()
				else:
					if state == State.BANNER:
						_new_wave()
					state = State.PLAYING
				queue_redraw()
			elif state == State.DIMMED:
				queue_redraw()
			return
		if state != State.PLAYING:
			set_process(false)
			return
		var move := (1.0 if _right else 0.0) - (1.0 if _left else 0.0)
		_lantern_x = clampf(_lantern_x + move * LANTERN_SPEED * delta, 4.0, size.x - 4.0 - LANTERN_SIZE.x)
		_time += delta
		# Each step can end the game, clear the swarm or blow the lantern
		# out; the rest of the frame then waits.
		_move_spark(delta)
		if state == State.PLAYING:
			_move_swarm(delta)
		if state == State.PLAYING:
			_move_diver(delta)
		if state == State.PLAYING:
			_move_dust(delta)
		queue_redraw()

	func _move_spark(delta: float) -> void:
		if _spark == Vector2.INF:
			return
		# In steps no longer than a screen cell, so a slow frame can't carry
		# the spark through a row of paper or a moth.
		var travel := SPARK_SPEED * delta
		while travel > 0.0:
			var step := minf(travel, CELL)
			travel -= step
			_spark.y -= step
			if _spark_hits():
				return

	## True when the spark is spent: off the top, into paper, or into a moth.
	func _spark_hits() -> bool:
		var bolt := Rect2(_spark, SPARK_SIZE)
		if bolt.end.y < 24:
			_spark = Vector2.INF
			return true
		if _hit_screen(bolt):
			_spark = Vector2.INF
			return true
		if _diver.x >= 0 and Rect2(_diver_at, MOTH_SIZE).intersects(bolt):
			score += MOTH_POINTS[_kind(_diver.x, _diver.y)] * 2
			_diver = Vector2i(-1, -1)
			_spent()
			return true
		for row in ROWS:
			for column in COLUMNS:
				if _alive[row][column] and _moth_rect(row, column).intersects(bolt):
					_alive[row][column] = 0
					score += MOTH_POINTS[_kind(row, column)]
					_spent()
					return true
		return false

	## The spark hit a moth: it is used up, and the last moth brings the
	## next wave after its banner.
	func _spent() -> void:
		_spark = Vector2.INF
		if _remaining() == 0:
			wave += 1
			_dust.clear()
			state = State.BANNER
			_dim_left = BANNER_TIME

	func _move_swarm(delta: float) -> void:
		_step_left -= delta
		if _step_left > 0.0:
			return
		# Fewer moths step faster, and so does each new swarm.
		var count := _remaining()
		if count == 0:
			return
		_step_left = (0.03 + 0.55 * count / float(ROWS * COLUMNS)) / (1.0 + 0.15 * _hardness())
		_frame = 1 - _frame
		var lowest := -INF
		var low := INF
		var high := -INF
		for row in ROWS:
			for column in COLUMNS:
				if _alive[row][column]:
					var r := _moth_rect(row, column)
					low = minf(low, r.position.x)
					high = maxf(high, r.end.x)
					lowest = maxf(lowest, r.end.y)
		# A diver's slot keeps its place in the march, so it has room to
		# come back to.
		if _diver.x >= 0:
			var slot := _moth_rect(_diver.x, _diver.y)
			low = minf(low, slot.position.x)
			high = maxf(high, slot.end.x)
		var next_low := low + STEP * _heading
		var next_high := high + STEP * _heading
		if next_low < 4.0 or next_high > size.x - 4.0:
			_offset.y += DROP
			_heading = -_heading
			lowest += DROP
		else:
			_offset.x += STEP * _heading
		# Moths eat through the paper they fly into, and reaching the lantern
		# puts it out.
		for row in ROWS:
			for column in COLUMNS:
				if _alive[row][column]:
					_hit_screen(_moth_rect(row, column), true)
		if lowest >= _lantern_top():
			lives = 0
			_game_over()

	## Now and then one of the lowest moths, most likely one near the lantern,
	## leaves the swarm and weaves down at it. Missed, it flutters back up
	## into its place.
	func _move_diver(delta: float) -> void:
		if _diver.x < 0:
			_dive_left -= delta
			if _dive_left <= 0.0:
				_dive_left = _rng.randf_range(4.0, 7.0) / (1.0 + 0.2 * _hardness())
				_start_dive()
			return
		if _diver_home:
			var slot := _moth_rect(_diver.x, _diver.y).position
			_diver_phase += DIVE_RATE * delta
			_diver_at = _diver_at.move_toward(slot, DIVE_SPEED * 1.6 * delta)
			if _diver_at.distance_to(slot) < 1.0:
				_alive[_diver.x][_diver.y] = 1
				_diver = Vector2i(-1, -1)
			return
		var aim := _lantern_x + (LANTERN_SIZE.x - MOTH_SIZE.x) * 0.5
		# Its line bends towards the light; the weave swings about it.
		_diver_line = move_toward(_diver_line, aim, 40.0 * delta)
		_diver_phase += DIVE_RATE * delta
		_diver_at.y += DIVE_SPEED * (1.0 + 0.1 * _hardness()) * delta
		_diver_at.x = clampf(_diver_line + sin(_diver_phase) * DIVE_WEAVE, 2.0, size.x - 2.0 - MOTH_SIZE.x)
		var body := Rect2(_diver_at, MOTH_SIZE)
		_hit_screen(body, true)
		if body.intersects(Rect2(Vector2(_lantern_x, _lantern_top()), LANTERN_SIZE)):
			_blow_out()
		elif _diver_at.y > size.y - GROUND - MOTH_SIZE.y:
			# Missed: it turns at the ground and flies back to its place.
			_diver_home = true

	func _start_dive() -> void:
		var aim := _lantern_x + LANTERN_SIZE.x * 0.5
		var best := Vector2i(-1, -1)
		var best_gap := INF
		for column in COLUMNS:
			for row in range(ROWS - 1, -1, -1):
				if _alive[row][column]:
					var gap := absf(_moth_rect(row, column).get_center().x - aim) + _rng.randf_range(0.0, 40.0)
					if gap < best_gap:
						best_gap = gap
						best = Vector2i(row, column)
					break
		# The last moth stays put, so a wave always ends with a shot.
		if best.x < 0 or _remaining() <= 1:
			return
		_diver = best
		_diver_at = _moth_rect(best.x, best.y).position
		_diver_line = _diver_at.x
		_diver_phase = 0.0
		_diver_home = false
		_alive[best.x][best.y] = 0

	func _blow_out() -> void:
		_dust.clear()
		_spark = Vector2.INF
		# A diver in flight goes back to its place while the lantern is out.
		if _diver.x >= 0:
			_alive[_diver.x][_diver.y] = 1
			_diver = Vector2i(-1, -1)
		_dive_left = _rng.randf_range(3.0, 5.0)
		lives -= 1
		state = State.DIMMED
		_dim_left = DIM_TIME

	func _move_dust(delta: float) -> void:
		_dust_left -= delta
		if _dust_left <= 0.0 and _dust.size() < MAX_DUST:
			_dust_left = _rng.randf_range(0.6, 1.4) / (1.0 + 0.2 * _hardness())
			_drop_dust()
		var lantern := Rect2(Vector2(_lantern_x, _lantern_top()), LANTERN_SIZE)
		for i in range(_dust.size() - 1, -1, -1):
			_dust[i].y += DUST_SPEED * delta
			var mote := Rect2(_dust_drawn(i), MOTE_SIZE)
			if mote.position.y > size.y or _hit_screen(mote):
				_dust.remove_at(i)
			elif mote.intersects(lantern):
				_blow_out()
				return

	## Dust drifts side to side as it falls.
	func _dust_drawn(i: int) -> Vector2:
		var mote := _dust[i]
		return Vector2(mote.x + roundf(sin(mote.y * 0.12 + mote.z) * 2.0), mote.y)

	## Dust falls from the lowest moth of a column, more often one over the
	## lantern.
	func _drop_dust() -> void:
		var columns: Array[int] = []
		for column in COLUMNS:
			for row in ROWS:
				if _alive[row][column]:
					columns.append(column)
					break
		if columns.is_empty():
			return
		var column: int = columns[_rng.randi_range(0, columns.size() - 1)]
		if _rng.randf() < 0.4:
			var aim := _lantern_x + LANTERN_SIZE.x * 0.5
			for c in columns:
				if absf(_moth_rect(0, c).get_center().x - aim) < absf(_moth_rect(0, column).get_center().x - aim):
					column = c
		for row in range(ROWS - 1, -1, -1):
			if _alive[row][column]:
				var r := _moth_rect(row, column)
				_dust.append(Vector3(r.get_center().x - MOTE_SIZE.x * 0.5, r.end.y, _rng.randf() * TAU))
				return

	## Tears the paper `box` touches. A shot stops at the first cell it
	## meets (and says so); a moth tears every cell under it.
	func _hit_screen(box: Rect2, every := false) -> bool:
		var columns := SCREEN[0].length()
		for i in _screens.size():
			var at := _screen_at[i]
			var area := Rect2(at, Vector2(columns, SCREEN.size()) * CELL)
			if not area.intersects(box):
				continue
			var hit := false
			for cell in _screens[i].size():
				if _screens[i][cell] == 0:
					continue
				var r := Rect2(at + Vector2(cell % columns, cell / columns) * CELL, Vector2.ONE * CELL)
				if r.intersects(box):
					_screens[i][cell] = 0
					hit = true
					if not every:
						# A shot tears a ragged hole: the cell and one beside it.
						var side := cell + (1 if _rng.randf() < 0.5 else -1)
						if side >= 0 and side < _screens[i].size() and side / columns == cell / columns:
							_screens[i][side] = 0
						return true
			if hit:
				return true
		return false

	func _game_over() -> void:
		state = State.OVER
		MothlightWindow.high_score = maxi(MothlightWindow.high_score, score)
		_dust.clear()
		_spark = Vector2.INF
		set_process(false)
		queue_redraw()

	func _draw() -> void:
		var font := get_theme_default_font()
		var fs := DesktopOs.FONT_SIZE
		draw_rect(Rect2(Vector2.ZERO, size), PcIcons.NIGHT)
		if _hud_score != score or _hud_hi != MothlightWindow.high_score:
			_hud_score = score
			_hud_hi = MothlightWindow.high_score
			_score_text = "SCORE %05d" % score
			_hi_text = "HI %05d" % maxi(MothlightWindow.high_score, score)
			_hi_width = font.get_string_size(_hi_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_string(font, Vector2(6, 18), _score_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, PcIcons.PAPER)
		draw_string(font, Vector2(roundf(size.x * 0.5 - _hi_width * 0.5), 18), _hi_text,
				HORIZONTAL_ALIGNMENT_LEFT, -1, fs, DesktopOs.SUN_RAY)
		draw_rect(Rect2(0, size.y - GROUND, size.x, 1), DesktopOs.TITLE_B)
		if state == State.TITLE:
			_draw_title()
			return
		# Spare lanterns stand unlit under the ground line, at the right, at
		# full size so every dot lands on a pixel.
		var in_play := state == State.PLAYING or state == State.DIMMED or state == State.BANNER
		for i in lives - (1 if in_play else 0):
			_draw_lantern(Vector2(size.x - 22 - i * 20, size.y - GROUND + 1), 1.0, true)
		for i in _screens.size():
			_draw_screen(i)
		for row in ROWS:
			for column in COLUMNS:
				if _alive[row][column]:
					draw_texture_rect(MothlightWindow.moth_texture(_kind(row, column), _frame), _moth_rect(row, column), false)
		if _diver.x >= 0:
			draw_texture_rect(MothlightWindow.moth_texture(_kind(_diver.x, _diver.y), int(_diver_phase * 2.0) % 2),
					Rect2(_diver_at.round(), MOTH_SIZE), false)
		if _spark != Vector2.INF:
			# A white-hot head with a fading trail under it.
			for t in SPARK_TRAIL:
				draw_rect(Rect2(_spark + Vector2(1, SPARK_SIZE.y + t * 4), Vector2(1, 3)),
						Color(DesktopOs.SUN, 0.6 - t * 0.18))
			draw_rect(Rect2(_spark, SPARK_SIZE), DesktopOs.SUN)
			draw_rect(Rect2(_spark + Vector2(1, 0), Vector2(1, 4)), Color.WHITE)
		for i in _dust.size():
			# A dull grey-brown fleck, darker at its foot.
			var mote := _dust_drawn(i)
			draw_rect(Rect2(mote, MOTE_SIZE), DUST_COLOUR)
			draw_rect(Rect2(mote + Vector2(0, MOTE_SIZE.y - 2), Vector2(MOTE_SIZE.x, 2)), DUST_COLOUR.darkened(0.35))
		if state == State.DIMMED:
			# Blown out: the lantern flickers while the next is lit.
			if int(_dim_left * 10.0) % 2 == 0:
				_draw_lantern(Vector2(_lantern_x, _lantern_top()), LANTERN_SCALE, true)
		elif state == State.PLAYING or state == State.BANNER:
			_draw_lantern(Vector2(_lantern_x, _lantern_top()), LANTERN_SCALE)
		if state == State.BANNER and not paused:
			_draw_centred(["WAVE %d" % wave], size.y * 0.5 - 12, DesktopOs.SUN)
		if state == State.OVER or paused:
			# The field dims behind the notice, so it never hides a moth unseen.
			draw_rect(Rect2(Vector2.ZERO, size), Color(PcIcons.NIGHT, 0.72))
		if state == State.OVER:
			_draw_centred(["THE LIGHT GOES OUT", "", "SPACE to play again"], size.y * 0.5 - 24)
		elif paused:
			_draw_centred(["PAUSED", "SPACE to carry on"], size.y * 0.5 - 12)

	func _draw_title() -> void:
		var font := get_theme_default_font()
		var big := DesktopOs.FONT_SIZE * 2
		var name_width := font.get_string_size("MOTHLIGHT", HORIZONTAL_ALIGNMENT_LEFT, -1, big).x
		draw_string(font, Vector2(roundf((size.x - name_width) * 0.5), 66), "MOTHLIGHT",
				HORIZONTAL_ALIGNMENT_LEFT, -1, big, DesktopOs.SUN)
		# The three kinds sit round the lantern's glow, which fades outwards.
		var centre := Vector2(size.x * 0.5, 128)
		for k in 4:
			draw_circle(centre, 34.0 - k * 7.0, Color(DesktopOs.SUN, 0.045))
		for kind in 3:
			var angle := -PI * 0.5 + kind * TAU / 3.0
			var at := centre + Vector2(cos(angle), sin(angle)) * 40.0 - MOTH_SIZE * 0.5
			draw_texture_rect(MothlightWindow.moth_texture(kind, kind % 2), Rect2(at.round(), MOTH_SIZE), false)
		_draw_lantern((centre - LANTERN_SIZE * 0.5).round(), LANTERN_SCALE)
		_draw_centred(["Amber moths are worth the most.", "Shoot a diving moth for double."], 202)
		_draw_centred(["SPACE to start"], 256, DesktopOs.SUN)
		_draw_centred(["Move: Left/Right or A/D", "Fire: Space, Up or W"], 288)

	func _draw_centred(lines: Array, top: float, colour := PcIcons.PAPER) -> void:
		var font := get_theme_default_font()
		var fs := DesktopOs.FONT_SIZE
		for i in lines.size():
			var w := font.get_string_size(lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			var at := Vector2(roundf((size.x - w) * 0.5), top + i * 22.0)
			if lines[i] != "":
				draw_rect(Rect2(at + Vector2(-4, -17), Vector2(w + 8, 22)), PcIcons.NIGHT)
			draw_string(font, at, lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, colour)

	## The lantern: a ring handle, a cap, a glowing glass and a base.
	func _draw_lantern(at: Vector2, scale_by: float, out := false) -> void:
		var s := scale_by
		var glass := DesktopOs.TITLE_IDLE_A if out else DesktopOs.SUN
		var metal := Color(0.5, 0.45, 0.36)
		if not out:
			for k in 2:
				draw_circle(at + Vector2(8, 8) * s, (11.0 - k * 4.0) * s, Color(DesktopOs.SUN, 0.07))
		draw_rect(Rect2(at + Vector2(5, 0) * s, Vector2(6, 2) * s), metal)
		draw_rect(Rect2(at + Vector2(3, 2) * s, Vector2(10, 2) * s), metal)
		draw_rect(Rect2(at + Vector2(4, 4) * s, Vector2(8, 7) * s), glass)
		draw_rect(Rect2(at + Vector2(7, 5) * s, Vector2(2, 5) * s), DesktopOs.SUN_RAY if not out else metal)
		draw_rect(Rect2(at + Vector2(2, 11) * s, Vector2(12, 3) * s), metal)

	func _draw_screen(i: int) -> void:
		var columns := SCREEN[0].length()
		var at := _screen_at[i]
		for cell in _screens[i].size():
			if _screens[i][cell]:
				var r := Rect2(at + Vector2(cell % columns, cell / columns) * CELL, Vector2.ONE * CELL)
				# Thin paper the lantern's light shows through, in wooden frames.
				draw_rect(r, PAPER_LIT)
				var x := cell % columns
				if x % 4 == 0:
					draw_rect(Rect2(r.position, Vector2(1, CELL)), WOOD)
				if x % 4 == 3:
					draw_rect(Rect2(r.position + Vector2(CELL - 1, 0), Vector2(1, CELL)), WOOD)
				if cell < columns or _screens[i][cell - columns] == 0:
					draw_rect(Rect2(r.position, Vector2(CELL, 1)), WOOD)
