class_name ProneBehavior
extends StatusBehavior
## Classic tactical-RPG "prone" rule: melee attacks against a prone
## target are EASIER to land (bonus), ranged attacks are HARDER
## (penalty) — a prone target is a bigger melee target but a smaller,
## harder-to-hit ranged one.
##
## Only affects attacks made AGAINST the prone unit, not the prone
## unit's own offense — that's a deliberate scope choice, not an
## oversight; add a second behavior if you also want prone to worsen the
## unit's own attacks.
##
## Getting up (2026-12-18, BG3's rule): prone has no countdown - it lasts
## until the unit stands, which it does by itself at the start of its next
## turn (on_turn_start), paying half its move for it in a fight. Outside
## one it stands on the next quiet round (RoundClock). Something else that
## keeps it from acting (Sleep, Stun) keeps it down too. Standing marks the
## status (StatusManager.stood_up_from) so the surface it lies in doesn't
## roll to knock it straight back down on that same turn start
## (SurfaceManager._on_turn_started): it gets up and can walk out, and
## only slips again if it steps into new grease or ice.

@export var melee_bonus: int = 4
@export var ranged_penalty: int = -4


func modify_incoming_attack_to_hit(_defender: Unit, _attacker: Unit, ability: Ability) -> int:
	if ability.targeting is MeleeEnemyTargeting:
		return melee_bonus
	elif ability.targeting is RangedEnemyTargeting:
		return ranged_penalty
	return 0


## No countdown: see the header.
func on_apply(_unit: Unit, active: ActiveStatus) -> void:
	active.stopped = true


## Stands up: the tick that follows (StatusManager.tick_turn_start) runs
## the status out, so it is removed the normal way (its get_up motion).
func on_turn_start(unit: Unit, active: ActiveStatus) -> void:
	if unit.status_prevents_turn(active.effect):
		return
	if unit.in_combat() and unit.is_my_turn():
		unit.move_remaining = maxf(0.0, unit.move_remaining - unit.move_per_turn() * 0.5)
	active.stopped = false
	active.turns_remaining = 0
	unit.stood_up_from(active.effect)


func describe() -> String:
	return "Prone: +%d to melee attacks against, %d to ranged attacks against" % [melee_bonus, ranged_penalty]
