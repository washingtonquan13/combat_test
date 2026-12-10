class_name Encounter
extends Node
## One fight. Owns its own turn order, round count and phase — everything
## that used to be a single set of fields on the CombatManager autoload.
##
## Splitting it out is what allows more than one fight to run at once, and
## more importantly what allows a unit to be in NO fight while another is
## running. Before this, "is combat happening" was a global truth consulted
## in 37 places, so a party member standing outside a battle was still
## bound by its turn order — it could not be commanded at all, which made
## ambushes, flanking and held reserves unreachable rather than merely
## awkward (see ground_click_target._command_move).
##
## A Node rather than a RefCounted, deliberately, for two practical
## reasons: get_tree() is needed on nearly every path (NavigationGrid,
## UnitQuery), and the turn loop leans on call_deferred to keep each turn's
## resolution its own step rather than a nested call frame (see end_turn).
## A RefCounted with a deferred call pending is a freed object waiting to
## happen the moment the owner drops its last reference; a Node's lifetime
## is explicit, and CombatManager parents it.
##
## THREE THINGS THIS MUST NOT DO, because they are cheap to honour now and
## expensive to unpick later:
##
##   - Never touch GameMode. Which mode owns input and the camera is a
##     global, player-facing question; an encounter has no business knowing
##     a camera exists. CombatManager decides mode from whether ANY
##     encounter involves the player (see its own push/pop refcounting).
##   - Never read CombatManager. Dependencies point one way — the manager
##     owns encounters, encounters know nothing above themselves.
##   - Stateless helpers are fine to call directly (SystemLog, LineOfSight,
##     FactionRelations via Unit.is_hostile_to). NavigationGrid is the one
##     exception worth flagging: it holds WORLD state, and it is the single
##     seam that changes when multiple worlds become live. Left as a direct
##     global call here — one implementation doesn't justify an injection
##     layer — but marked so it's found rather than hunted for.
##
## Turn flow is an explicit state machine (see Phase) rather than a bare
## bool plus scattered busy/idle checks — what that replaced was a real bug
## class, not a hypothetical one: a mass-kill AoE fires one died signal per
## corpse, synchronously, in the same call stack, and whichever death
## happened to end combat flipped the bool out from under every death
## handler still to run in that batch, each of which then hit an early
## return and never finished its own cleanup. One authoritative phase
## value, transitioned in exactly one place per edge, is what makes that
## structurally hard to reintroduce.
##
## Deliberately only 4 phases: "awaiting action" and "action resolving"
## collapse into ACTIVE (Unit.is_busy() already answers the difference
## everywhere it's actually asked), and "combat ending" collapses into the
## OUT_OF_COMBAT transition itself (_check_combat_end calling finish() is
## one synchronous call — there is no interval where "ending" is separately
## observable).
enum Phase {
	OUT_OF_COMBAT,  ## Not running. is_running reads false.
	TURN_STARTING,  ## Between _advance_turn beginning and the eventual live unit's turn_started — may loop on itself if tick_statuses kills whoever's up next.
	ACTIVE,         ## A unit's turn is live. See Unit.is_busy() for idle-vs-mid-action.
	TURN_ENDING,    ## end_turn called; waiting on the acting unit to finish anything in flight.
}

signal combat_started(turn_order: Array[Unit])
signal turn_started(unit: Unit)
signal turn_ended(unit: Unit)
## unit gave up its slot to act right after `after`, later this round.
## Not a turn_ended: the turn was not taken, it moved. turn_started for
## whoever is next follows.
signal turn_delayed(unit: Unit, after: Unit)
## The faction of whichever side survived, or &"" on a mutual wipe.
signal combat_ended(winning_faction: StringName)
## Fired every time turn_order wraps back to its start. Nothing here
## consumes it; it exists for anything ageing over ROUNDS rather than turns
## (SurfaceManager, notably).
signal round_started(round_number: int)
signal phase_changed(phase: Phase)
## A unit joining a fight already in progress — a summon, or someone who
## walked into it. Deliberately separate from combat_started (the initial
## roster): anything building its own view of "who is in this fight" off
## that snapshot alone needs a hook for later arrivals.
signal unit_joined_combat(unit: Unit)
## A combatant leaving the fight ALIVE rather than dying out of it — see
## _try_disengage. Distinct from died on purpose: "it got away" and "it is
## dead" are very different facts to UI and quest logic.
signal unit_left_combat(unit: Unit)

## How far from every living hostile a combatant must get before it drops
## out. Comfortably larger than CombatManager.AGGRO_PULL_RADIUS so escaping
## and being pulled back in can't oscillate.
const DISENGAGE_DISTANCE: float = 25.0
## The shorter range at which breaking line of sight is enough on its own —
## ducking behind something counts as getting away without outrunning
## anyone.
const DISENGAGE_WITH_COVER_DISTANCE: float = 14.0

var turn_order: Array[Unit] = []
## Full passes through turn_order — 1 for the very first turn, incrementing
## each time _turn_index wraps to 0. Unaffected by delay_turn, which only
## reorders within the same pass.
var round_number: int = 0

var phase: Phase = Phase.OUT_OF_COMBAT:
	set(value):
		if phase == value:
			return
		phase = value
		phase_changed.emit(value)

var is_running: bool:
	get: return phase != Phase.OUT_OF_COMBAT

var current_unit: Unit:
	get:
		if _turn_index >= 0 and _turn_index < turn_order.size():
			return turn_order[_turn_index]
		return null

## See world_3d(). Set from the first combatant adopted and never
## cleared, since a fight does not move worlds.
var _world: World3D = null

var _turn_index: int = -1
## Units that delayed this round and have not reached their new slot.
## Their statuses already ticked when the round first reached them, so
## the new slot skips that tick (see _advance_turn). Unit -> true.
var _waiting: Dictionary = {}

## What this fight was worth, for Progression (read on
## CombatManager.encounter_finished). Kept here, not counted later from
## turn_order, because the dead are released and may be freed before the
## fight ends. A level per foe that died while the fight ran: a unit
## hostile to the player at the moment it died.
var defeated_foe_levels: Array[int] = []
## Whether a player-faction unit fought in this at all: a fight between
## goblins and wolves over the hill is worth nothing to the party.
var player_took_part: bool = false

## Set by CombatManager.start_from_hostile_act — this unit's triggering
## attack already spent an attack action out of combat (see
## UnitCombat._maybe_trigger_combat), so _begin_unit_turn_actions
## re-applies that the first time its own turn starts, undoing the fresh
## has_attacked=false that reset_turn_actions would otherwise hand it.
## Self-clearing: read and nulled the one time it's consumed.
var _skip_first_action_for: Unit = null


## A fight as data: who is in it, in order, and how far through it is.
##
## Units by persistent_id, which is what makes a turn order writable at
## all. A combatant nobody named cannot be written down — an empty id
## means "not persistent" throughout this project — so it is dropped
## here and the fight comes back without it. Named party members and
## authored NPCs survive; an unnamed debug spawn does not.
##
## Per-unit state (hp, statuses, move already spent) is NOT here. That
## belongs to the units and travels with them through AreaState, which
## is what keeps this to the thing only the encounter knows.
func save_state() -> Dictionary:
	var ids: Array = []
	var unnamed: int = 0
	for unit in turn_order:
		if not is_instance_valid(unit):
			continue
		if unit.persistent_id == &"":
			unnamed += 1
			continue
		ids.append(String(unit.persistent_id))
	if unnamed > 0:
		push_warning("Encounter.save_state: %d combatant(s) have no persistent_id and will not come back." % unnamed)

	var waiting: Array = []
	for unit in _waiting:
		if is_instance_valid(unit) and unit.persistent_id != &"":
			waiting.append(String(unit.persistent_id))

	return {
		"turn_order": ids,
		"turn_index": _turn_index,
		"round": round_number,
		"waiting": waiting,
	}


## Picks a fight back up where it was left, rather than starting one.
##
## Deliberately not begin(): that rolls initiative, resets the index and
## the round, and announces a beginning. Everything here is already
## decided — the order was rolled once, the round is however far along it
## got, and the unit whose turn it is has already spent whatever it spent
## (restored onto the unit itself, not from here).
func resume(units: Array[Unit], at_index: int, at_round: int, waiting: Array[Unit] = []) -> void:
	turn_order = units.filter(func(u): return is_instance_valid(u) and u.is_alive())
	if turn_order.is_empty():
		return

	for unit in turn_order:
		_adopt(unit)

	_turn_index = clampi(at_index, 0, turn_order.size() - 1)
	round_number = at_round
	_waiting.clear()
	for unit in waiting:
		if turn_order.has(unit):
			_waiting[unit] = true
	phase = Phase.ACTIVE

	SystemLog.print("[b]--- Combat resumed ---[/b]")
	combat_started.emit(turn_order)
	# No reset_turn_actions(): the turn is CONTINUING, and what it has
	# left came back with the unit.
	turn_started.emit(current_unit)


## Builds initiative order and starts. Highest Basic Speed first, then
## the higher DX (GURPS's own tie rule), then a value rolled once per
## unit BEFOREHAND, not inside the comparator — a sort comparator can be
## called more than once for the same pair, and one that re-rolls each
## call gives inconsistent answers, which Godot flags as a bad comparison
## function and can leave the sort broken.
func begin(combatants: Array[Unit], skip_first_action_for: Unit = null) -> void:
	turn_order = combatants.filter(func(u): return is_instance_valid(u) and u.is_alive())

	var tiebreak: Dictionary = {}
	for unit in turn_order:
		tiebreak[unit] = randi_range(1, 6)

	turn_order.sort_custom(func(a: Unit, b: Unit) -> bool:
		for id in [StatIds.BASIC_SPEED, StatIds.DX]:
			if a.get_stat(id) != b.get_stat(id):
				return a.get_stat(id) > b.get_stat(id)
		return tiebreak[a] > tiebreak[b]
	)

	for unit in turn_order:
		_adopt(unit)

	_skip_first_action_for = skip_first_action_for
	_turn_index = -1
	round_number = 0
	_waiting.clear()
	phase = Phase.TURN_STARTING
	SystemLog.print("[b]--- Combat started ---[/b]")
	combat_started.emit(turn_order)
	_advance_turn.call_deferred()


## Claims a unit for this encounter — the per-unit signal wiring plus the
## back-reference that lets any code holding a Unit ask which fight it is
## in without searching every encounter (see Unit.encounter).
## The world this fight is happening in, remembered rather than derived
## on demand: finish() releases and CLEARS turn_order before announcing
## the end, so by the time anyone reacts there is nobody left to ask.
func world_3d() -> World3D:
	return _world


func _adopt(unit: Unit) -> void:
	if _world == null and unit.is_inside_tree():
		_world = unit.get_world_3d()
	unit.encounter = self
	if unit.faction == Unit.PLAYER_FACTION:
		player_took_part = true
	if not unit.died.is_connected(_on_unit_died):
		unit.died.connect(_on_unit_died)
	if not unit.downed_changed.is_connected(_on_unit_downed_changed):
		unit.downed_changed.connect(_on_unit_downed_changed)


## Untyped parameter on purpose. A typed `unit: Unit` is validated at the
## CALL, before the body runs, so passing an already-freed unit errors
## there rather than hitting the guard below — and finish() legitimately
## iterates a turn_order that can contain units freed this same frame
## (death_cleanup_delay of 0 frees immediately). The guard has to be
## reachable to be useful.
func _release(unit) -> void:
	if not is_instance_valid(unit):
		return
	if unit.encounter == self:
		unit.encounter = null
	if unit.died.is_connected(_on_unit_died):
		unit.died.disconnect(_on_unit_died)
	if unit.downed_changed.is_connected(_on_unit_downed_changed):
		unit.downed_changed.disconnect(_on_unit_downed_changed)
	_drop_turn_requests(unit)
	_waiting.erase(unit)


## Forgets an end_turn that was waiting on unit's became_idle. Such a
## request belongs to that unit's turn only: once the turn has moved on
## or the unit has left, firing it would end whoever is acting by then.
func _drop_turn_requests(unit) -> void:
	if not is_instance_valid(unit):
		return
	if unit.became_idle.is_connected(end_turn):
		unit.became_idle.disconnect(end_turn)


## Injects a unit into this running fight — a summon, or someone who walked
## in. Slots in right after after_unit (defaults to whoever is acting,
## since that's the summoner in the common case) rather than re-rolling
## into initiative order: simpler bookkeeping, and summoning gives
## near-immediate tempo instead of a slot that might land far away.
##
## Does NOT reset_turn_actions — that happens once, when its own turn
## naturally comes up, same as any other combatant.
func add_unit(unit: Unit, after_unit: Unit = null) -> void:
	if phase == Phase.OUT_OF_COMBAT or turn_order.has(unit):
		return

	_adopt(unit)

	var insert_index: int = _turn_index + 1
	if after_unit:
		var after_index: int = turn_order.find(after_unit)
		if after_index != -1:
			insert_index = after_index + 1

	turn_order.insert(insert_index, unit)

	# Inserting AT OR BEFORE the current slot pushes whoever sits there one
	# place further along — without this, current_unit silently starts
	# pointing at the wrong combatant.
	if insert_index <= _turn_index:
		_turn_index += 1

	unit_joined_combat.emit(unit)


## The inverse, with the same _turn_index correction for the same reason:
## removing an entry at or before the current slot shifts everything after
## it down one.
##
## Deliberately does NOT clear temporary faction hostility (FactionRelations
## clears that when combat properly ends). Something you ran away from is
## still angry with you when you come back.
func remove_unit(unit: Unit) -> void:
	var index: int = turn_order.find(unit)
	if index == -1:
		return

	turn_order.remove_at(index)
	if index <= _turn_index:
		_turn_index -= 1

	_release(unit)
	unit_left_combat.emit(unit)
	_check_combat_end()


func finish(winning_faction: StringName = &"") -> void:
	if winning_faction == &"":
		SystemLog.print("[b]--- Combat ended: mutual wipe ---[/b]")
	else:
		SystemLog.print("[b]--- Combat ended: %s wins ---[/b]" % LogFormat.faction_name(winning_faction))

	phase = Phase.OUT_OF_COMBAT
	for unit in turn_order:
		# Anyone still Downed when the fight ends survives it, stable but
		# still down.
		if is_instance_valid(unit) and unit.is_downed():
			unit.stabilize()
		_release(unit)
	turn_order.clear()
	_turn_index = -1
	combat_ended.emit(winning_faction)


## Call once the acting unit is done (attacked, moved, passed).
##
## If it still has something in flight (mid-move, or an async ability
## effect like Jump's arc), the request is ACCEPTED but deferred: this
## connects to became_idle and re-calls itself, rather than cutting the
## action off or silently dropping the request.
##
## Advancing then goes through call_deferred rather than a direct call: if
## the next unit resolves instantly (AI already in reach, attacks, ends its
## turn immediately), calling _advance_turn synchronously would nest that
## whole resolution inside this frame — and several units doing that
## back-to-back gives an effectively recursive chain with no base case.
func end_turn() -> void:
	if phase != Phase.ACTIVE:
		return

	var unit: Unit = current_unit
	if not unit:
		return

	if unit.is_busy():
		if not unit.became_idle.is_connected(end_turn):
			unit.became_idle.connect(end_turn, CONNECT_ONE_SHOT)
		return

	# Something thrown or blown about is still moving: the turn waits
	# until it lies still, however long that is.
	var rolling: MovableProp = MovableProp.moving_with(unit)
	if rolling:
		if not rolling.stopped.is_connected(end_turn):
			rolling.stopped.connect(end_turn, CONNECT_ONE_SHOT)
		return

	phase = Phase.TURN_ENDING

	turn_ended.emit(unit)
	_try_disengage(unit)
	_advance_turn.call_deferred()


## Who `unit` could wait for right now: everyone still to act this
## round, in order. Empty means it cannot delay at all.
##
## The rule is Wrath of the Righteous's (and Pathfinder's): you delay
## INSTEAD of acting, so only before spending anything this turn, and
## only to a slot later in this same round. Picking somebody moves you to
## right after them. Nobody after you means there is nowhere to go, which
## is what stops the last unit in the order from delaying onto itself
## for a fresh turn forever.
##
## Busy counts as spent: something is already in flight.
func delay_targets(unit: Unit) -> Array[Unit]:
	var targets: Array[Unit] = []
	if phase != Phase.ACTIVE or unit == null or unit != current_unit:
		return targets
	if unit.is_busy() or unit.has_spent_turn():
		return targets
	for i in range(_turn_index + 1, turn_order.size()):
		var other: Unit = turn_order[i]
		if is_instance_valid(other) and other.is_alive():
			targets.append(other)
	return targets


func can_delay(unit: Unit) -> bool:
	return not delay_targets(unit).is_empty()


## Moves `unit` to right after `after` and hands the turn on. The move is
## permanent: from next round on, unit acts in its new place (the
## Pathfinder rule, where a delay sets your new initiative).
##
## Not an extra turn and not a free tick. Whoever steps into the vacated
## slot gets a normal turn start through _advance_turn (actions reset,
## statuses ticked, a downed unit's roll). The delayer keeps the status
## tick it already had this round, so its new slot skips it (_waiting).
##
## Deferred like end_turn, and for the same reason: the next unit may be
## AI that resolves at once. Until then the delayer is still current,
## in TURN_ENDING, so nothing else can act in the gap.
func delay_turn(unit: Unit, after: Unit) -> bool:
	if not delay_targets(unit).has(after):
		return false
	phase = Phase.TURN_ENDING
	_waiting[unit] = true
	SystemLog.print("%s waits until after %s." % [LogFormat.unit_name(unit), LogFormat.unit_name(after)])
	turn_delayed.emit(unit, after)
	_move_after.call_deferred(unit, after)
	return true


func _move_after(unit: Unit, after: Unit) -> void:
	if phase == Phase.OUT_OF_COMBAT:
		return
	# Either may have died or left in the frame between; with nobody to
	# wait for, the delay is a plain end of turn.
	var from: int = turn_order.find(unit)
	if from == -1 or not turn_order.has(after) or not is_instance_valid(after) or not after.is_alive():
		_waiting.erase(unit)
		_advance_turn()
		return
	turn_order.remove_at(from)
	turn_order.insert(turn_order.find(after) + 1, unit)
	# The slot unit left now holds whoever was next, so the advance starts
	# there rather than one past it.
	_advance_turn(true)


## reset_turn_actions plus immediately re-consuming the attack action if
## this is _skip_first_action_for. BOTH places a turn actually begins route
## through here, so a triggering attacker's turn-skip can't apply on one
## path and silently not the other.
func _begin_unit_turn_actions(unit: Unit) -> void:
	unit.reset_turn_actions()
	if unit == _skip_first_action_for:
		unit.has_attacked = true
		# The opener counts as the first attack: Extra Attack's are still
		# to come (whatever the opener was; it is not remembered here).
		unit.extra_attacks_left = unit.extra_attacks()
		_skip_first_action_for = null


## `stay`: a delay just moved the acting unit out of _turn_index, so the
## next unit is already AT that index, and reaching it is not a new round.
func _advance_turn(stay: bool = false) -> void:
	if phase == Phase.OUT_OF_COMBAT:
		return

	# Read off turn_order, not current_unit: the outgoing unit may have
	# been freed, and a typed getter can't hand that back.
	if _turn_index >= 0 and _turn_index < turn_order.size():
		_drop_turn_requests(turn_order[_turn_index])

	# Captured before turn_order is reassigned — filter() returns a NEW
	# array, so this keeps the original unfiltered ordering (and the index
	# to resume from) even after turn_order is replaced below.
	var pre_filter_order: Array[Unit] = turn_order
	var search_start: int = _turn_index if stay else _turn_index + 1

	# is_instance_valid guards a unit whose node was already freed
	# (death_cleanup_delay == 0 frees immediately) — this array is this
	# encounter's own snapshot, not tied to the "units" group, so it doesn't
	# automatically stop referencing a freed node.
	turn_order = turn_order.filter(func(u): return is_instance_valid(u) and u.is_alive())

	if _check_combat_end():
		return

	# Walk forward from where the finished turn left off, in the ORIGINAL
	# pre-filter order, taking the first unit still alive — correct however
	# many died this pass, including whoever just acted. Deriving the new
	# index from that unit's post-filter position instead broke when it died
	# in the same synchronous batch as someone EARLIER in turn_order (an AoE
	# catching its own caster and a nearby ally — AreaDamageEffect's
	# affects_allies supports exactly that): the stale index landed one slot
	# short and silently skipped whoever should have gone next. Needs no
	# special case for the first call either — _turn_index starts at -1, so
	# search_start is already 0.
	var next_unit: Unit = null
	for i in range(pre_filter_order.size()):
		var candidate: Unit = pre_filter_order[(search_start + i) % pre_filter_order.size()]
		if is_instance_valid(candidate) and candidate.is_alive():
			next_unit = candidate
			break

	_turn_index = turn_order.find(next_unit)
	if _turn_index == 0 and not stay:
		round_number += 1
		round_started.emit(round_number)

	var unit: Unit = current_unit
	if unit == null:
		return
	phase = Phase.TURN_STARTING
	_begin_unit_turn_actions(unit)
	# A unit reaching the slot it delayed to already ticked this round.
	if not _waiting.erase(unit):
		unit.tick_statuses()

	# tick_statuses can kill the unit outright (a Bleeding tick) or, through
	# that death, end the fight — re-check rather than assuming the state
	# from a few lines up still holds.
	if phase == Phase.OUT_OF_COMBAT:
		return
	if not is_instance_valid(unit) or not unit.is_alive():
		_advance_turn.call_deferred()
		return

	# A Downed unit's turn is just its roll (tick_statuses above already
	# made it, and killed it on the third mark toward death) — it never
	# gets turn_started, so nothing (player input, CombatAI) tries to act.
	if unit.is_stable():
		SystemLog.print("%s is down, but stable." % LogFormat.unit_name(unit))
		_advance_turn.call_deferred()
		return
	if unit.is_downed():
		_advance_turn.call_deferred()
		return

	_log_and_emit_turn_started(unit)


## Shared by both places a turn starts, and the one place ACTIVE is
## entered from.
func _log_and_emit_turn_started(unit: Unit) -> void:
	phase = Phase.ACTIVE
	SystemLog.print("[u]%s's turn[/u]" % LogFormat.unit_name(unit))
	turn_started.emit(unit)


## Drops a unit that has genuinely got away — far enough from every living
## hostile that none of them can see it. Checked at the end of its own
## turn, the only moment its position is settled.
##
## Per-character, the same rule BG3 uses: you leave a fight by putting
## distance and cover between yourself and everyone in it, and you leave
## alone rather than dragging the party out with you.
##
## This is what makes FleeBehavior mean anything. It scored retreats
## correctly long before this existed, but nothing could end a fight except
## a total wipe — so a demon that decided to run had nowhere to run TO, and
## jogged in place until something killed it.
func _try_disengage(unit: Unit) -> void:
	if phase == Phase.OUT_OF_COMBAT or not is_instance_valid(unit) or not unit.is_alive():
		return
	if turn_order.size() <= 1:
		return

	for other in turn_order:
		if other == unit or not is_instance_valid(other) or not other.is_alive():
			continue
		# Someone lying Downed isn't watching anybody.
		if other.is_downed():
			continue
		if not unit.is_hostile_to(other):
			continue
		var distance: float = unit.distance_to(other)
		if distance >= DISENGAGE_DISTANCE:
			continue
		# Short of that, cover finishes the job. Requiring BOTH distance and
		# no-line-of-sight at every range was the first version of this rule
		# and it was wrong — across open ground nobody could ever escape,
		# because a clear sightline persists long past any sane running
		# distance.
		if distance >= DISENGAGE_WITH_COVER_DISTANCE and not LineOfSight.has_clear_shot(other, unit):
			continue
		return

	SystemLog.print("%s slips away from the fight." % LogFormat.unit_name(unit))
	remove_unit(unit)


## Ends the moment no two living combatants are still hostile to each
## other, rather than waiting for one side to be wiped out. Without it, one
## side dying just left the other cycling turns forever with nothing to do
## — not a crash, but an unrecoverable stall with no way back to player
## control.
##
## Relation-based (pairwise is_hostile_to), not faction-tag-based: counting
## distinct faction strings meant a non-hostile bystander pulled into the
## same turn_order could keep a finished fight running forever.
func _check_combat_end() -> bool:
	var living: Array[Unit] = []
	for unit in turn_order:
		if is_instance_valid(unit) and unit.is_alive():
			living.append(unit)

	# A Downed unit can't fight but can still be finished off, so a pair
	# keeps the fight going as long as at least one of them is standing.
	# Two Downed units can't do anything to each other.
	for i in living.size():
		for j in range(i + 1, living.size()):
			if living[i].is_downed() and living[j].is_downed():
				continue
			if living[i].is_hostile_to(living[j]):
				return false  # somebody here still wants to fight somebody else here

	var standing: Array[Unit] = living.filter(func(u): return not u.is_downed())
	var winners: Array[Unit] = standing if not standing.is_empty() else living
	finish(winners[0].faction if not winners.is_empty() else &"")
	return true


func _on_unit_died(unit: Unit) -> void:
	if phase == Phase.OUT_OF_COMBAT:
		return

	# Before the end check: finish() runs inside it.
	if FactionRelations.is_hostile(unit.faction, Unit.PLAYER_FACTION):
		defeated_foe_levels.append(unit.definition.level if unit.definition != null else 1)

	# Check win/loss the instant anyone dies rather than at the next turn
	# boundary — a death on someone else's turn would otherwise leave the
	# fight "running" with a side already eliminated.
	if _check_combat_end():
		return

	# If whoever is acting dies mid-turn, move along instead of waiting on
	# an end_turn that may never come.
	#
	# Gated on ACTIVE specifically, NOT TURN_STARTING: tick_statuses (called
	# from _advance_turn while still TURN_STARTING) can itself kill the unit
	# it just ticked, and _advance_turn already re-checks for exactly that.
	# Without this gate BOTH fire for the same death, queuing two deferred
	# advances instead of one, which silently skips the next unit entirely.
	# Confirmed by testing summon expiry — not hypothetical.
	if phase == Phase.ACTIVE and current_unit != null and not current_unit.is_alive():
		_advance_turn.call_deferred()


## Going Downed can end the fight (the last one standing on a side just
## went down) and, mid-turn, ends that unit's turn. Getting picked up
## needs nothing here: a picked-up unit simply gets its next turn.
func _on_unit_downed_changed(unit: Unit) -> void:
	if phase == Phase.OUT_OF_COMBAT or not unit.is_downed():
		return
	if _check_combat_end():
		return
	if phase == Phase.ACTIVE and unit == current_unit:
		end_turn.call_deferred()

