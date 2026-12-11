class_name DamageEffect
extends AbilityEffect
## Deals dice-rolled damage, minus target's DR. To-hit is
## NOT rolled here — that's Ability/Unit.use_ability()'s job, resolved
## once before ANY of an ability's effects run (see use_ability's doc
## comment for why: a missed attack should skip every effect, not just
## damage specifically — rolling to-hit per-effect would let a multi-
## effect ability apply its OTHER effects even on a miss, which is wrong).

@export var dice_count: int = 1
@export var dice_sides: int = 6
@export var dice_bonus: int = 0
## GURPS damage type (B379): what DR lets through is multiplied by its
## wounding multiplier.
@export var wound_type: DamageResolver.WoundType = DamageResolver.WoundType.CRUSHING
## GURPS armor divisor (B378): the target's DR is divided by it. 1 is
## none; (2), (3), (5), (10) penetrate; (0.5), (0.2), (0.1) are stopped
## more easily than usual.
@export var armor_divisor: float = 1.0


func apply(attacker: Unit, target, ability: Ability, is_critical: bool) -> Dictionary:
	return commit(attacker, target, ability, is_critical, resolve(attacker, target, ability, is_critical))


func resolve(attacker: Unit, target, ability: Ability, _is_critical: bool) -> Dictionary:
	if not (target is Unit or target is Breakable):
		return {}

	var raw_damage: int = roll_damage()
	var applied: int = DamageResolver.injury(raw_damage, target, wound_type, armor_divisor, false, false, attacker.hit_location_for(ability) if target is Unit else null)
	return {"raw_damage": raw_damage, "damage": applied}


func commit(attacker: Unit, target, _ability: Ability, _is_critical: bool, plan: Dictionary) -> Dictionary:
	if plan.is_empty():
		return {}
	if target is Breakable:
		target.struck_by(attacker)
	if target is Unit:
		target.take_damage(plan.damage, false, Blow.struck(target, attacker.global_position,
				plan.raw_damage, wound_type, attacker))
	else:
		target.take_damage(plan.damage)
	return plan


func roll_damage() -> int:
	var total: int = 0
	for _i in dice_count:
		total += randi_range(1, dice_sides)
	return total + dice_bonus


func describe() -> String:
	return "%dd%d+%d %s damage" % [dice_count, dice_sides, dice_bonus, DamageResolver.describe(wound_type, armor_divisor)]


func expected_damage(_attacker: Unit, target: Unit = null, location: HitLocation = null) -> float:
	return DamageResolver.expected_injury(dice_count, dice_sides, dice_bonus, target, wound_type, armor_divisor, false, location)


func located_wound_type(_attacker: Character) -> int:
	return wound_type


func harms() -> bool:
	return true
