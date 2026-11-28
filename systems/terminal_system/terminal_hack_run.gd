class_name TerminalHackRun
extends RefCounted
## One sitting at a TerminalHack: the memory dump, the attempts left, the
## log and the result. Terminal makes one when the player sits down at a
## locked terminal and drops it when they walk away (see TerminalHack).
##
## The dump is COLUMNS x ROWS rows of ROW_LENGTH cells, read as one run of
## CELLS characters: the left column top to bottom, then the right. Words
## are letters; everything else is junk symbols, never letters, so a word
## is any run of letters. A word may carry over the end of a row into the
## next. A bracket pair counts when both ends are on one row with only
## symbols between them; picking its opener spends it.
##
## This knows nothing about the screen or input: TerminalHackGrid draws it
## and Terminal maps keys and clicks onto pick().

enum Stage { PLAYING, GRANTED, LOCKED }

const COLUMNS := 2
const ROWS := 12
const ROW_LENGTH := 12
const CELLS := COLUMNS * ROWS * ROW_LENGTH
## Symbols the junk is drawn from. No letters (a letter would read as part
## of a word) and no dot (what spent words and brackets are filled with).
const JUNK := "!\"#$%&'*+,-/:;=?@\\^_|~()[]{}<>"
const OPENERS := "([{<"
const CLOSERS := ")]}>"
const FILL := "."
## Bracket pairs seeded on purpose, besides any the junk makes by chance.
const SEEDED_PAIRS := 4
## A spent pair gives the attempts back this often; otherwise it removes a
## dud (and gives them back anyway when no duds are left).
const REPLENISH_CHANCE := 0.2
## Of the other words, the share picked to share letters with the
## password: a dump of words with no likeness to it is no puzzle.
const ALIKE_SHARE := 0.6
## The first row's address and the step between rows.
const ADDRESS_LOW := 0xF000
const ADDRESS_HIGH := 0xFE00

var hack: TerminalHack
var stage := Stage.PLAYING
var attempts := TerminalHack.ATTEMPTS
var password := ""
## The dump, one character per cell.
var cells := PackedStringArray()
## The log, oldest first. Each line fits LOG_WIDTH.
var log_lines := PackedStringArray()
## {word, start, alive, tried}, in the order they sit in the dump. A
## word tried and denied stays in the dump (tried), as in the original;
## only a dud cleared by a bracket pair is dotted out (not alive).
var words: Array[Dictionary] = []
var _address := ADDRESS_LOW
var _rng := RandomNumberGenerator.new()

const LOG_WIDTH := 13


## word_count is how many words to hide (TerminalHack.word_count). rng_seed < 0
## draws a fresh dump; a fixed seed always gives the same one.
func _init(for_hack: TerminalHack, word_count: int, rng_seed: int = -1) -> void:
	hack = for_hack
	if rng_seed >= 0:
		_rng.seed = rng_seed
	else:
		_rng.randomize()
	_address = _rng.randi_range(ADDRESS_LOW, ADDRESS_HIGH) & ~0xF
	_choose_words(word_count)
	_lay_out()


func _choose_words(count: int) -> void:
	var lengths: Vector2i = TerminalHack.WORD_LENGTHS[hack.tier]
	var pool: Array = TerminalHackWords.BY_LENGTH[_rng.randi_range(lengths.x, lengths.y)].duplicate()
	_shuffle(pool)
	count = mini(count, pool.size())
	password = pool.pop_back()
	var alike: Array = pool.filter(func(w: String) -> bool: return likeness(w, password) > 0)
	var unlike: Array = pool.filter(func(w: String) -> bool: return likeness(w, password) == 0)
	var picked: Array = [password]
	var want_alike := roundi((count - 1) * ALIKE_SHARE)
	while picked.size() < count and (not alike.is_empty() or not unlike.is_empty()):
		var from: Array = alike if (picked.size() <= want_alike and not alike.is_empty()) or unlike.is_empty() else unlike
		picked.append(from.pop_back())
	_shuffle(picked)
	for word: String in picked:
		words.append({"word": word, "start": -1, "alive": true, "tried": false})


## Junk everywhere, then each word dropped somewhere in its own equal
## share of the dump with at least one symbol either side, then the seeded
## bracket pairs into rows' spare junk.
func _lay_out() -> void:
	cells.resize(CELLS)
	for i in CELLS:
		cells[i] = _junk_char()
	var share := CELLS / words.size()
	for n in words.size():
		var word: String = words[n].word
		var room := share - word.length() - 2
		var start := n * share + 1 + (_rng.randi_range(0, room) if room > 0 else 0)
		words[n].start = start
		for k in word.length():
			cells[start + k] = word[k]
	for _p in SEEDED_PAIRS:
		_seed_pair()


func _junk_char() -> String:
	return JUNK[_rng.randi_range(0, JUNK.length() - 1)]


## Puts one opener and its closer 1-4 cells apart on one row, where the
## cells between are all junk. Gives up quietly after a few tries.
func _seed_pair() -> void:
	for _try in 40:
		var row := _rng.randi_range(0, COLUMNS * ROWS - 1)
		var width := _rng.randi_range(2, 5)
		var at := row * ROW_LENGTH + _rng.randi_range(0, ROW_LENGTH - width)
		var clear := true
		for k in width:
			if _is_letter(cells[at + k]):
				clear = false
				break
		if not clear:
			continue
		var kind := _rng.randi_range(0, OPENERS.length() - 1)
		cells[at] = OPENERS[kind]
		cells[at + width - 1] = CLOSERS[kind]
		return


## Letters in the same place in both words.
static func likeness(a: String, b: String) -> int:
	var same := 0
	for k in mini(a.length(), b.length()):
		if a[k] == b[k]:
			same += 1
	return same


static func _is_letter(c: String) -> bool:
	return c >= "A" and c <= "Z"


func _shuffle(items: Array) -> void:
	for i in range(items.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var swap: Variant = items[i]
		items[i] = items[j]
		items[j] = swap


## The address shown beside dump row (0 .. COLUMNS * ROWS - 1).
func address(row: int) -> String:
	return "0x%04X" % (_address + row * ROW_LENGTH)


## The live word over cell i, or -1.
func word_at(i: int) -> int:
	for n in words.size():
		var start: int = words[n].start
		if words[n].alive and i >= start and i < start + (words[n].word as String).length():
			return n
	return -1


## The cell where the bracket pair opened at i closes, or -1: i holds an
## opener, its closer is later on the same row, and only symbols come
## between (a letter or a dot ends the search).
func pair_end(i: int) -> int:
	var kind := OPENERS.find(cells[i])
	if kind < 0:
		return -1
	var row_end := (i / ROW_LENGTH + 1) * ROW_LENGTH
	for j in range(i + 1, row_end):
		var c := cells[j]
		if _is_letter(c) or c == FILL:
			return -1
		if c == CLOSERS[kind]:
			return j
	return -1


## The cells one pick at i covers, as (first, one past the last): the
## whole word, a bracket pair, or the one cell.
func span_at(i: int) -> Vector2i:
	if i < 0 or i >= CELLS:
		return Vector2i(-1, -1)
	var n := word_at(i)
	if n >= 0:
		var start: int = words[n].start
		return Vector2i(start, start + (words[n].word as String).length())
	var end := pair_end(i)
	return Vector2i(i, end + 1) if end >= 0 else Vector2i(i, i + 1)


func span_text(span: Vector2i) -> String:
	return "".join(cells.slice(span.x, span.y))


## Picks what is at cell i. True if anything changed (a guess, or a pair
## spent); picking a lone symbol only logs it, as the original does.
func pick(i: int) -> bool:
	if stage != Stage.PLAYING or i < 0 or i >= CELLS:
		return false
	var n := word_at(i)
	if n >= 0:
		_guess(n)
		return true
	var end := pair_end(i)
	if end >= 0:
		_spend_pair(i, end)
		return true
	_log(">" + cells[i])
	_log(">ERROR")
	return true


func _guess(n: int) -> void:
	var word: String = words[n].word
	_log(">" + word)
	if word == password:
		stage = Stage.GRANTED
		_log(">ACCEPTED.")
		_log(">LOADING...")
		hack.record_hacked()
		return
	attempts -= 1
	_log(">DENIED.")
	_log(">MATCH %d/%d" % [likeness(word, password), password.length()])
	words[n].tried = true
	if attempts <= 0:
		stage = Stage.LOCKED
		_log(">LOCKED OUT.")
		hack.record_locked()


func _spend_pair(open: int, close: int) -> void:
	_log(">" + span_text(Vector2i(open, close + 1)))
	for k in range(open, close + 1):
		cells[k] = FILL
	var duds: Array[int] = []
	for n in words.size():
		if words[n].alive and words[n].word != password:
			duds.append(n)
	# Clear an untried dud first: one already denied tells nothing more.
	var untried := duds.filter(func(d: int) -> bool: return not words[d].tried)
	if not untried.is_empty():
		duds.assign(untried)
	if duds.is_empty() or _rng.randf() < REPLENISH_CHANCE:
		attempts = TerminalHack.ATTEMPTS
		_log(">TRIES RESET.")
	else:
		_remove(duds[_rng.randi_range(0, duds.size() - 1)])
		_log(">DUD CLEARED.")


func _remove(n: int) -> void:
	words[n].alive = false
	var start: int = words[n].start
	for k in (words[n].word as String).length():
		cells[start + k] = FILL


func _log(line: String) -> void:
	while line.length() > LOG_WIDTH:
		log_lines.append(line.left(LOG_WIDTH))
		line = line.substr(LOG_WIDTH)
	log_lines.append(line)


## The two lines over the dump.
func status_lines() -> PackedStringArray:
	match stage:
		Stage.GRANTED:
			return PackedStringArray(["PASSWORD ACCEPTED", "OPENING SESSION..."])
		Stage.LOCKED:
			return PackedStringArray(["TERMINAL LOCKED", "CONTACT YOUR SYSTEM CUSTODIAN"])
	var first := "!! LAST TRY BEFORE LOCKOUT !!" if attempts == 1 else "SECURITY OVERRIDE: ENTER PASSWORD"
	# TerminalHackGrid draws a block per attempt after the second line.
	return PackedStringArray([first, "TRIES LEFT:"])
