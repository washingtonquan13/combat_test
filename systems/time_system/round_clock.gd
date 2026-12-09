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
##
## One clock per world: each loaded world counts its own 6 s, and a world
## holds still while a conversation or a cutscene is playing in it, so
## Burning does not tick and surfaces do not age under a dialogue. The
## worlds a conversation holds are its cast's (a bodiless overworld cast
## holds the focused one); a cutscene holds the world its stage stands in.
## Pauses with the tree.

## One round outside combat, in seconds. BG3's turn.
const ROUND_SECONDS: float = 6.0

## A world's quiet round; null is "no world loaded" (the main menu, a bare
## test), whose surfaces SurfaceManager keeps apart.
signal round_passed(context: WorldContext)
signal turn_passed(unit: Unit)

## WorldContext (or null) -> seconds into its current round.
var _elapsed: Dictionary = {}


func _process(delta: float) -> void:
	var worlds: Array = WorldManager.all_contexts()
	if WorldManager.context() == null:
		worlds.append(null)
	var held: Array = _held_worlds()
	for key in _elapsed.keys():
		# A world freed since last frame is still a key here, and asking a
		# typed array about a freed object is an engine error.
		if (typeof(key) == TYPE_OBJECT and not is_instance_valid(key)) or not worlds.has(key):
			_elapsed.erase(key)
	for context in worlds:
		if held.has(context):
			continue
		var t: float = _elapsed.get(context, 0.0) + delta
		if t >= ROUND_SECONDS:
			t -= ROUND_SECONDS
			tick_world(context)
		_elapsed[context] = t


## One quiet round in every world. Tests call it directly.
func tick() -> void:
	var worlds: Array = WorldManager.all_contexts()
	if WorldManager.context() == null:
		worlds.append(null)
	for context in worlds:
		tick_world(context)


## One quiet round in one world: its surfaces age, and each living unit in
## it outside a fight takes a turn.
func tick_world(context: WorldContext) -> void:
	round_passed.emit(context)
	for node in get_tree().get_nodes_in_group(&"units"):
		var unit := node as Unit
		if unit == null or unit.is_queued_for_deletion() or not unit.is_alive() or unit.in_combat():
			continue
		if WorldManager.context_for(unit) != context:
			continue
		unit.tick_statuses()
		if is_instance_valid(unit) and unit.is_alive():
			turn_passed.emit(unit)


## The worlds a running conversation or cutscene is holding still.
func _held_worlds() -> Array:
	var out: Array = []
	var talk: Conversation = Conversations.current
	if talk:
		var bodied: bool = false
		for member in talk.cast.values():
			if member is Node and is_instance_valid(member):
				bodied = true
				out.append(WorldManager.context_for(member))
		if not bodied:
			out.append(WorldManager.context())
	if CinematicDirector.is_active():
		var stage: Node = CinematicDirector.current_stage()
		out.append(WorldManager.context_for(stage) if stage else WorldManager.context())
	return out
