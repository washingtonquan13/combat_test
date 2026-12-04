class_name RestorePoolEffect
extends AbilityEffect
## Restores dice-rolled points to one of the target's pools other than HP
## (FP: a mana potion), clamped at its maximum. HP goes through HealEffect,
## which also runs the Downed rules.

@export var pool: StringName = StatIds.FP
@export var dice_count: int = 2
@export var dice_sides: int = 4
@export var dice_bonus: int = 2


func apply(attacker: Unit, target, ability: Ability, is_critical: bool) -> Dictionary:
	return commit(attacker, target, ability, is_critical, resolve(attacker, target, ability, is_critical))


func resolve(_attacker: Unit, target, _ability: Ability, _is_critical: bool) -> Dictionary:
	if not target is Unit:
		return {}
	var total: int = dice_bonus
	for _i in dice_count:
		total += randi_range(1, dice_sides)
	return {"raw_restore": total}


func commit(_attacker: Unit, target, _ability: Ability, _is_critical: bool, plan: Dictionary) -> Dictionary:
	if plan.is_empty():
		return {}
	var before: int = target.get_pool(pool)
	target.restore_pool(pool, plan.raw_restore)
	var restored: int = target.get_pool(pool) - before
	if restored > 0:
		SystemLog.print("%s regains %d %s." % [LogFormat.unit_name(target), restored, pool])
	return {"restored": restored}


func describe() -> String:
	return "Restores %dd%d+%d %s" % [dice_count, dice_sides, dice_bonus, pool]
