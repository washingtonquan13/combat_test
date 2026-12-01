class_name HexPatchPuzzle
extends RefCounted
## The rules of HEX_PATCH, with no window: a 12 x 12 memory dump, a target
## sequence and the read-only bytes. HexPatch draws it and spends the trace.
##
## The target counts only when it reads whole, left to right, inside one
## row. SWAP trades two bytes side by side or one above the other; INJECT
## writes 90 90 at a byte and the one to its right. Read-only bytes take
## neither.
##
## generate() makes a dump that can always be solved: it plants the target,
## scrambles it with a few swaps (and, half the time, blanks its 90 90 so
## INJECT is needed), then puts the read-only bytes where the way back does
## not run. Undoing the scramble costs `solution_cost()`, kept well under
## the 100% trace.

const ROWS := 12
const COLS := 12
const NOP := 0x90
const FIRST_ADDRESS := 0x01A0
## Bytes the target's tail is drawn from: short jumps, compares, moves.
const OPCODES: Array[int] = [0xEB, 0x14, 0x74, 0x75, 0xE9, 0xC3, 0x31, 0xC0,
		0x0F, 0x84, 0xB8, 0x01, 0x3C, 0x48, 0x89, 0xFF]
## The share of the trace the planted solution may cost at most.
const MAX_SOLUTION_SHARE := 50.0

var cells := PackedByteArray()
var locked := PackedByteArray()
var target := PackedByteArray()
## Where the target was planted, and what undoes the scramble: the swaps
## (pairs of cell indices, in order) then, when `needs_inject`, an INJECT
## at `plant` (the planted 90 90).
var plant := 0
var solution_swaps: Array[Vector2i] = []
var needs_inject := false
var inject_charges := 0


static func address(row: int) -> String:
	return "0x0040:%04X" % (FIRST_ADDRESS + row * 0x10)


static func hex(value: int) -> String:
	return "%02X" % value


func generate(rng: RandomNumberGenerator, rules: HexPatchRules) -> void:
	for _attempt in 500:
		if _try_generate(rng, rules):
			return
	push_error("HexPatchPuzzle: no solvable dump after 500 tries")


func is_locked(cell: int) -> bool:
	return locked[cell] != 0


func row_of(cell: int) -> int:
	return cell / COLS


func are_neighbours(a: int, b: int) -> bool:
	var ra := row_of(a)
	var rb := row_of(b)
	return (ra == rb and absi(a - b) == 1) or (a % COLS == b % COLS and absi(ra - rb) == 1)


func can_swap(a: int, b: int) -> bool:
	return are_neighbours(a, b) and not is_locked(a) and not is_locked(b)


func swap(a: int, b: int) -> bool:
	if not can_swap(a, b):
		return false
	var held := cells[a]
	cells[a] = cells[b]
	cells[b] = held
	return true


## The byte INJECT would write over with `cell`, or -1 if it can't.
func inject_pair(cell: int) -> int:
	if cell < 0 or (cell % COLS) == COLS - 1:
		return -1
	if is_locked(cell) or is_locked(cell + 1):
		return -1
	return cell + 1


func can_inject(cell: int) -> bool:
	return inject_charges > 0 and inject_pair(cell) != -1


func inject(cell: int) -> bool:
	if not can_inject(cell):
		return false
	cells[cell] = NOP
	cells[cell + 1] = NOP
	inject_charges -= 1
	return true


## The first cell of the target read whole inside a row, or -1.
func find_match() -> int:
	var length := target.size()
	for row in ROWS:
		for col in COLS - length + 1:
			var start := row * COLS + col
			var whole := true
			for k in length:
				if cells[start + k] != target[k]:
					whole = false
					break
			if whole:
				return start
	return -1


## Cells in a run of two or more that reads as a piece of the target.
func partial_cells() -> Dictionary:
	var lit := {}
	var length := target.size()
	for row in ROWS:
		for col in COLS:
			var start := row * COLS + col
			for offset in length - 1:
				var run := 0
				while col + run < COLS and offset + run < length \
						and cells[start + run] == target[offset + run]:
					run += 1
				if run >= 2:
					for k in run:
						lit[start + k] = true
	return lit


## The row holding the most of the target's bytes (counted as a multiset,
## so two 90s need two 90s); the first such row on a tie.
func peek_row() -> int:
	var best := 0
	var best_count := -1
	for row in ROWS:
		var count := _overlap(row)
		if count > best_count:
			best = row
			best_count = count
	return best


## What undoing the scramble costs on the trace, under `rules`.
func solution_cost(rules: HexPatchRules) -> float:
	return solution_swaps.size() * rules.trace_per_move + (rules.trace_per_inject if needs_inject else 0.0)


func _overlap(row: int) -> int:
	var wanted := {}
	for value in target:
		wanted[value] = int(wanted.get(value, 0)) + 1
	var count := 0
	for col in COLS:
		var value := cells[row * COLS + col]
		if int(wanted.get(value, 0)) > 0:
			wanted[value] = int(wanted[value]) - 1
			count += 1
	return count


func _try_generate(rng: RandomNumberGenerator, rules: HexPatchRules) -> bool:
	var length := clampi(rules.sequence_length, 2, COLS)
	inject_charges = maxi(rules.inject_charges, 0)
	# The target: 90 90 then opcodes when INJECT can write its head,
	# otherwise opcodes only. All the opcodes differ.
	var pool := OPCODES.duplicate()
	_shuffle(rng, pool)
	target = PackedByteArray()
	var nop_head := inject_charges > 0 and length >= 3
	if nop_head:
		target.append(NOP)
		target.append(NOP)
	while target.size() < length:
		target.append(pool.pop_back())

	# Junk: anything but a byte of the target.
	var size := ROWS * COLS
	cells.resize(size)
	locked.resize(size)
	locked.fill(0)
	for i in size:
		cells[i] = _junk(rng)

	var plant_row := rng.randi_range(0, ROWS - 1)
	plant = plant_row * COLS + rng.randi_range(0, COLS - length)
	for k in length:
		cells[plant + k] = target[k]
	# The 90 90 head stays where it is: the scramble moves only the opcodes.
	var fixed := {}
	if nop_head:
		fixed[plant] = true
		fixed[plant + 1] = true

	# Decoys: one stray copy of each opcode outside the plant row, never
	# beside another byte of the target, so they make no runs.
	for k in range(2 if nop_head else 0, length):
		for _try in 40:
			var at := rng.randi_range(0, size - 1)
			if row_of(at) == plant_row or not _clear_of_target(at):
				continue
			cells[at] = target[k]
			break

	# The scramble: a short walk of swaps, each moving a byte the walk has
	# already touched (a planted opcode to start with) to a neighbour.
	solution_swaps.clear()
	var touched := {}
	for k in range(2 if nop_head else 0, length):
		touched[plant + k] = true
	var steps := rng.randi_range(maxi(2, length - 2), length)
	var last := Vector2i(-1, -1)
	for _step in steps:
		var moved := false
		for _try in 40:
			var keys := touched.keys()
			var from: int = keys[rng.randi_range(0, keys.size() - 1)]
			var to := _random_neighbour(rng, from)
			if to < 0 or fixed.has(to) or fixed.has(from) or cells[from] == cells[to]:
				continue
			var pair := Vector2i(mini(from, to), maxi(from, to))
			if pair == last:
				continue
			var held := cells[from]
			cells[from] = cells[to]
			cells[to] = held
			touched[to] = true
			solution_swaps.append(pair)
			last = pair
			moved = true
			break
		if not moved:
			return false
	# Undone in reverse order.
	solution_swaps.reverse()

	needs_inject = nop_head and rng.randf() < 0.5
	if needs_inject:
		cells[plant] = _junk(rng)
		cells[plant + 1] = _junk(rng)

	# Read-only bytes anywhere the way back doesn't run.
	var keep := touched.duplicate()
	for k in length:
		keep[plant + k] = true
	var free: Array[int] = []
	for i in size:
		if not keep.has(i):
			free.append(i)
	_shuffle(rng, free)
	for i in mini(rules.locked_byte_count, free.size()):
		locked[free[i]] = 1

	if find_match() != -1:
		return false
	if peek_row() != plant_row:
		return false
	if solution_cost(rules) > MAX_SOLUTION_SHARE:
		return false
	return true


func _junk(rng: RandomNumberGenerator) -> int:
	while true:
		var value := rng.randi_range(0, 255)
		if value != NOP and not target.has(value):
			return value
	return 0


## No byte of the target on either side of `cell`, or in it.
func _clear_of_target(cell: int) -> bool:
	for col in [cell % COLS - 1, cell % COLS, cell % COLS + 1]:
		if col < 0 or col >= COLS:
			continue
		if target.has(cells[row_of(cell) * COLS + col]):
			return false
	return true


func _random_neighbour(rng: RandomNumberGenerator, cell: int) -> int:
	var options: Array[int] = []
	var row := row_of(cell)
	var col := cell % COLS
	if col > 0:
		options.append(cell - 1)
	if col < COLS - 1:
		options.append(cell + 1)
	if row > 0:
		options.append(cell - COLS)
	if row < ROWS - 1:
		options.append(cell + COLS)
	return options[rng.randi_range(0, options.size() - 1)]


func _shuffle(rng: RandomNumberGenerator, items: Array) -> void:
	for i in range(items.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var held = items[i]
		items[i] = items[j]
		items[j] = held
