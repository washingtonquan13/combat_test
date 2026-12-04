extends Node
## The game's one clock outside fights. A fight keeps its own time
## (Encounter: a round per lap of the turn order, a turn per unit); away
## from one, a round is ROUND_SECONDS of real time, BG3's rule, and every
## unit not in a running fight takes a turn on it.
##
## What a quiet round does:
##  - `round_passed`: SurfaceManager ages each world with no fight running.
##  - each living unit outside a fight ticks its statuses (Burning, Bless,
##    a summon's duration run out the same as they do in a fight), then
##    `turn_passed(unit)`: SurfaceManager re-applies what the surfaces it
##    stands in give, as it does at the start of a fight turn.
## Units in a world where a fight runs but who are not in it still go by
## this clock; the fight's own units go by the fight's.

## One round outside combat, in seconds. BG3's turn.
const ROUND_SECONDS: float = 6.0

signal round_passed
signal turn_passed(unit: Unit)


func _ready() -> void:
	var timer := Timer.new()
	timer.wait_time = ROUND_SECONDS
	timer.autostart = true
	timer.timeout.connect(tick)
	add_child(timer)


## One quiet round. Called by the timer; tests call it directly.
func tick() -> void:
	round_passed.emit()
	for node in get_tree().get_nodes_in_group(&"units"):
		var unit := node as Unit
		if unit == null or unit.is_queued_for_deletion() or not unit.is_alive() or unit.in_combat():
			continue
		# The same order as a fight turn (Encounter._advance_turn): the
		# statuses tick, then the surfaces underfoot give theirs again.
		unit.tick_statuses()
		if is_instance_valid(unit) and unit.is_alive():
			turn_passed.emit(unit)
