class_name FpDrainBehavior
extends StatusBehavior
## Maintenance: the status lasts while its caster keeps paying for it.
## Each spell sets how often it charges (every_seconds: 6 s, a minute, an
## hour), counted in the owner's turns, which are 6 s each (fight turns, or
## RoundClock's rounds outside a fight); each charge is fp_per_turn
## per stack to whoever cast it (ActiveStatus.caster), not to whoever it
## is on: casting Fly on someone else drains the caster. A status the
## rules put on with no caster bills its owner.
##
## A maintained status has no countdown (its timer is stopped on apply);
## it ends when the caster can't pay, or is gone, dead or Downed. Ending is
## unit.remove_status(active.effect) with voluntary false, so a flier's
## forced grounding runs through the machinery already built for it:
## StatusManager.remove() -> ForceLandOnExpireBehavior.on_remove() ->
## Unit.land(false) -> fall damage.

## FP per charge, per stack.
@export var fp_per_turn: int = 1
## How often it charges, in seconds of game time; rounded to whole 6 s
## turns (RoundClock.ROUND_SECONDS), at least one. 6: every turn,
## 60: every minute, 3600: every hour.
@export var every_seconds: int = 6

const COUNT: StringName = &"maintain_turns"


func on_apply(_unit: Unit, active: ActiveStatus) -> void:
	active.stopped = true


func on_turn_start(unit: Unit, active: ActiveStatus) -> void:
	var payer: Unit = active.find_caster(unit) if active.cast else unit
	if payer == null or not payer.is_alive() or payer.is_downed():
		unit.remove_status(active.effect)
		return
	var turns: int = int(active.tally.get(COUNT, 0)) + 1
	active.tally[COUNT] = turns
	if turns % every_turns() != 0:
		return
	var cost: int = fp_per_turn * active.stacks
	if payer.get_pool(StatIds.FP) < cost:
		unit.remove_status(active.effect)
		return
	payer.spend_pool(StatIds.FP, cost)


## Turns between charges.
func every_turns() -> int:
	return maxi(roundi(every_seconds / RoundClock.ROUND_SECONDS), 1)


func describe() -> String:
	var turns: int = every_turns()
	if turns == 1:
		return "Maintained: %d FP per turn from the caster" % fp_per_turn
	var span: String = "%d turns" % turns
	if every_seconds % 3600 == 0:
		span = "hour" if every_seconds == 3600 else "%d hours" % (every_seconds / 3600)
	elif every_seconds % 60 == 0:
		span = "minute" if every_seconds == 60 else "%d minutes" % (every_seconds / 60)
	return "Maintained: %d FP every %s from the caster" % [fp_per_turn, span]
