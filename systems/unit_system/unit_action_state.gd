class_name UnitActionState
extends RefCounted
## Owns the per-turn action economy for ONE unit — move budget, the
## once-per-turn attack flag, and busy-tracking (is anything currently
## in flight: movement, or an async ability effect like Jump's arc).
## Owned by that Unit (see Unit._action_state), same pattern as
## StatusManager: Unit exposes a small set of forwarding
## properties/methods (move_remaining, has_attacked, is_busy(),
## can_act(), etc.) that just delegate here, so nothing outside Unit
## needs to know this component exists at all — every existing caller
## keeps reading/writing unit.move_remaining, calling unit.is_busy(),
## etc. exactly as before.
##
## is_busy()/can_act() intentionally query _owner.is_moving() and
## _owner.status_prevents_turn() rather than owning movement or status
## state themselves — those live in Unit (movement, for now) and
## StatusManager (status) respectively. This component only owns the
## action-ECONOMY bookkeeping; it composes the OTHER subsystems' current
## state into its own is_busy()/can_act() answers rather than duplicating
## what they already know. That composition-over-ownership is also what
## keeps this safe to build before Unit's movement code has been
## extracted into its own component too — this only ever asks Unit
## through its stable public is_moving() method, never reaches into
## Unit's internals directly, so it doesn't care when or whether that
## extraction happens later.

signal became_idle()

var move_remaining: float = 0.0
var has_attacked: bool = false
## Attacks still to make this turn after the action went on one: Extra
## Attack (StatusBehavior.extra_attacks). Only attacks may use them
## (Ability.is_attack); the action went on something else, there are none.
var extra_attacks_left: int = 0
## Walked (or jumped) any distance this turn. With has_attacked, what
## has_spent_turn() reads. Not set by forfeit_move: a status taking the
## move away is not the unit acting.
var has_moved: bool = false

var _owner: Unit
var _busy_count: int = 0


func _init(owner: Unit) -> void:
	_owner = owner


## Called by CombatManager when this unit's turn begins. Refills the
## move budget from `move` and clears the attack flag.
func reset_turn_actions(move_stat: float) -> void:
	move_remaining = move_stat
	has_attacked = false
	extra_attacks_left = 0
	has_moved = false


## Spends the attack action on ability. The first use takes the action;
## if it was an attack, `extra` more attacks may follow it this turn,
## from any weapon or limb (Multi-Strike always). Each of those takes one.
func spend_action(ability: Ability, extra: int) -> void:
	if not has_attacked:
		has_attacked = true
		extra_attacks_left = extra if ability.is_attack() else 0
	elif ability.is_attack() and extra_attacks_left > 0:
		extra_attacks_left -= 1


## Whether this unit has done anything with its turn yet: moved or used
## its attack action. Free actions (swapping weapons, toggles) don't
## count. Asked by delay, which is only allowed before acting.
func has_spent_turn() -> bool:
	return has_attacked or has_moved


## Whether this unit has anything currently in flight — movement (asked
## of the owner directly, see this file's header), or any async ability
## effect that's bracketed itself with begin_busy().
func is_busy() -> bool:
	return _owner.is_moving() or _busy_count > 0


## Call when starting an async action (an ability's animation, etc.)
## that CombatManager should wait for before letting the turn end. Must
## be paired with a later end_busy() call once that action finishes.
func begin_busy() -> void:
	_busy_count += 1


func end_busy() -> void:
	_busy_count = max(_busy_count - 1, 0)
	check_idle()


## Public (not a private _check_idle) since movement code outside this
## component — currently still living directly in Unit — needs to call
## this whenever _moving flips to false, since that's a change in
## is_busy()'s answer this component has no other way to learn about
## (is_moving() is polled, not pushed).
func check_idle() -> void:
	if not is_busy():
		became_idle.emit()


## Whether this unit is currently free to take a NEW action at all — not
## busy, and not prevented by an active status effect. Queries the
## owner's status_prevents_turn() the same composition-over-ownership
## way is_busy() queries is_moving() — see this file's header.
func can_act() -> bool:
	return not is_busy() and not _owner.status_prevents_turn()


## A NON-MOVEMENT action in flight — an ability animation, a dice roll,
## anything bracketed by begin_busy()/end_busy().
##
## Split out of is_busy() because that one predicate was answering two
## different questions and only one of them should include walking.
## "Do not end the turn yet" must include it: a unit still crossing the
## floor has not finished its move. "Cannot be given an order" must not:
## a walking unit is exactly when the player most wants to say something
## else, and conflating the two is what made click-to-move ignore every
## click until the last one landed.
func is_acting() -> bool:
	return _busy_count > 0


## Whether the player can give this unit an order. Movement-permissive
## by design — see is_acting(). Distinct from can_act(), which stays
## strict and is what ability use asks.
func can_be_commanded() -> bool:
	return not is_acting() and not _owner.status_prevents_turn()


## Whether `distance` could be covered without exceeding the remaining
## budget.
func can_move(distance: float) -> bool:
	return distance <= move_remaining + 0.001


## Deducts distance already moved from the remaining budget this turn.
## Clamped so overshoot (e.g. rounding) can't push it negative.
func spend_move(distance: float) -> void:
	move_remaining = max(move_remaining - distance, 0.0)
	if distance > 0.0:
		has_moved = true


## Takes the rest of this turn's move away without the unit having
## moved: a status rooting or felling it. Unlike spend_move, the turn
## still counts as untouched (has_spent_turn).
func forfeit_move() -> void:
	move_remaining = 0.0


func has_move_remaining() -> bool:
	return move_remaining > 0.0
