class_name AreaDamageEffect
extends AbilityEffect
## Deals dice-rolled damage to every unit within radius of a ground
## point — target here is a Vector3 (an AoE center), not a single Unit,
## pairing with AreaTargeting the same way MoveCasterEffect pairs with
## GroundPointTargeting. Rolls its own damage dice per affected unit,
## same sibling-class pattern as DamageEffect/StDamageEffect rather than
## trying to share dice fields across effect types.
##
## radius is NOT set here — it's read from ability.targeting.radius (see
## AreaTargeting), the single source of truth shared with any other
## area-based effect on the same ability (AreaApplyStatusEffect, etc.),
## so a status and the damage that triggers it structurally cannot
## disagree about how big the blast is.
##
## Friendly-fire safe by default (affects_allies=false, affects_hostiles
## =true) — flip affects_allies on for something genuinely
## indiscriminate. "Ally"/"hostile" here is relative to the CASTER
## (attacker.is_hostile_to), not any fixed side.
##
## Distance check is edge-to-edge (unit.global_position minus their own
## radius), not center-to-center — a unit whose edge is inside the blast
## radius is caught by it, matching the edge-based convention used
## everywhere else in this project (reach, ranged max_range, etc.).
##
## Who is caught is the targeting shape's own answer (AbilityTargeting.
## units_caught): a sphere for AreaTargeting, a cone for ConeTargeting.
## AreaHealEffect/AreaApplyStatusEffect ask the same question; only what
## happens to each matched unit differs.

@export var dice_count: int = 2
@export var dice_sides: int = 6
@export var dice_bonus: int = 0
## GURPS damage type (B379): what DR lets through is multiplied by its
## wounding multiplier.
@export var wound_type: DamageResolver.WoundType = DamageResolver.WoundType.CRUSHING
## GURPS armor divisor (B378): the target's DR is divided by it. 1 is
## none; (2), (3), (5), (10) penetrate; (0.5), (0.2), (0.1) are stopped
## more easily than usual.
@export var armor_divisor: float = 1.0
@export var affects_hostiles: bool = true
@export var affects_allies: bool = false


func apply(attacker: Unit, target, ability: Ability, is_critical: bool) -> Dictionary:
	return commit(attacker, target, ability, is_critical, resolve(attacker, target, ability, is_critical))


## Who the blast catches and what each takes, decided when it is cast.
func resolve(attacker: Unit, target, ability: Ability, _is_critical: bool) -> Dictionary:
	if not target is Vector3:
		return {}

	if not ability.targeting:
		return {}

	var affected: Array = []

	for unit in ability.targeting.units_caught(attacker, target, affects_hostiles, affects_allies):
		var raw_damage: int = roll_damage()
		var applied: int = DamageResolver.injury(raw_damage, unit, wound_type, armor_divisor, false, false, null, true)
		affected.append({"unit": unit, "raw_damage": raw_damage, "damage": applied})

	var total_damage: int = 0
	for entry in affected:
		total_damage += entry.damage

	# Props caught are hurt at the blast too: rolled now, through their
	# own DR and vulnerabilities, like a unit.
	var props: Array = []
	for prop in ability.targeting.breakables_caught(attacker, target):
		var raw: int = roll_damage()
		var amount: int = DamageResolver.injury(raw, prop, wound_type, armor_divisor, false, false, null, true)
		props.append({"prop": prop, "raw_damage": raw, "damage": amount})
		total_damage += amount

	return {"affected": affected, "breakables": props, "damage": total_damage}


## Anyone freed before the blast lands is skipped.
func commit(attacker: Unit, target, _ability: Ability, _is_critical: bool, plan: Dictionary) -> Dictionary:
	if plan.is_empty():
		return {}
	for entry in plan.affected:
		if is_instance_valid(entry.unit):
			# The blast shoves outward from its middle.
			var middle: Vector3 = entry.unit.global_position
			if target is Vector3:
				middle = target
			elif target is Node3D and is_instance_valid(target) and target != entry.unit:
				middle = target.global_position
			elif attacker:
				middle = attacker.global_position
			entry.unit.take_damage(entry.damage, false, Blow.struck(entry.unit, middle, entry.raw_damage, wound_type))
	for entry in plan.get("breakables", []):
		if is_instance_valid(entry.prop):
			entry.prop.struck_by(attacker)
			entry.prop.take_damage(entry.damage)
	return plan


## Nobody cast it (a trap): everyone in the sphere is hit, any side.
func apply_from(source: Node3D, point: Vector3, ability: Ability) -> Dictionary:
	var targeting := ability.targeting as AreaTargeting
	if targeting == null:
		return {}
	var affected: Array = []
	var props: Array = []
	var total_damage: int = 0
	for unit in targeting.units_around(source, point):
		var raw_damage: int = roll_damage()
		var applied: int = DamageResolver.injury(raw_damage, unit, wound_type, armor_divisor, false, false, null, true)
		affected.append({"unit": unit, "raw_damage": raw_damage, "damage": applied})
		total_damage += applied
	for prop in targeting.breakables_around(source, point):
		if prop == source:
			continue
		var raw: int = roll_damage()
		var amount: int = DamageResolver.injury(raw, prop, wound_type, armor_divisor, false, false, null, true)
		props.append({"prop": prop, "raw_damage": raw, "damage": amount})
		total_damage += amount
	return commit(null, point, ability, false, {"affected": affected, "breakables": props, "damage": total_damage})


func can_apply_from() -> bool:
	return true


func roll_damage() -> int:
	var total: int = 0
	for _i in dice_count:
		total += randi_range(1, dice_sides)
	return total + dice_bonus


func describe() -> String:
	return "%dd%d+%d %s damage" % [dice_count, dice_sides, dice_bonus, DamageResolver.describe(wound_type, armor_divisor)]


## Per-target average, NOT scaled by how many units the blast would
## actually catch — AiScorer scores one (ability, target) candidate at a
## time (see that file's own header on why multi-target AoE candidate
## generation is out of scope for this pass), so this answers "how much
## would ONE hit unit expect to take," same shape as every sibling
## damage effect's expected_damage().
func expected_damage(_attacker: Unit, target: Unit = null, _location: HitLocation = null) -> float:
	return DamageResolver.expected_injury(dice_count, dice_sides, dice_bonus, target, wound_type, armor_divisor, false, null, true)
