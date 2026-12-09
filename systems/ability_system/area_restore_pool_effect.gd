class_name AreaRestorePoolEffect
extends AbilityEffect
## RestorePoolEffect over an area: everyone the ability's AreaTargeting
## catches gets `pool` back, rolled once per unit (a mana potion broken
## on the ground). Sides as AreaHealEffect: allies only unless told.

@export var pool: StringName = StatIds.FP
@export var dice_count: int = 2
@export var dice_sides: int = 4
@export var dice_bonus: int = 2
@export var affects_hostiles: bool = false
@export var affects_allies: bool = true


func apply(attacker: Unit, target, ability: Ability, _is_critical: bool) -> Dictionary:
	var area := ability.targeting as AreaTargeting
	if area == null:
		return {}
	return _restore(area.units_caught(attacker, target, affects_hostiles, affects_allies))


## Nobody cast it: everyone in the area, any side.
func apply_from(source: Node3D, point: Vector3, ability: Ability) -> Dictionary:
	var area := ability.targeting as AreaTargeting
	if area == null:
		return {}
	return _restore(area.units_around(source, point))


func can_apply_from() -> bool:
	return true


func _restore(units: Array[Unit]) -> Dictionary:
	var affected: Array = []
	for unit in units:
		var before: int = unit.get_pool(pool)
		unit.restore_pool(pool, roll())
		var restored: int = unit.get_pool(pool) - before
		affected.append({"unit": unit, "restored": restored})
		if restored > 0:
			SystemLog.print("%s regains %d %s." % [LogFormat.unit_name(unit), restored, pool])
	return {"affected": affected}


func roll() -> int:
	var total: int = dice_bonus
	for _i in dice_count:
		total += randi_range(1, dice_sides)
	return total


func describe() -> String:
	return "Restores %dd%d+%d %s (area)" % [dice_count, dice_sides, dice_bonus, pool]
