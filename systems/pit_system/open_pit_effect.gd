class_name OpenPitEffect
extends AbilityEffect
## Opens a Pit at a ground point (Pathfinder's Create Pit, GURPS numbers).
## Everyone standing there rolls Dodge: a success leaps to the nearest
## ground beside it, a failure falls in. One who can't dodge (asleep,
## Downed) falls.
##
## Kept up as SummonObjectEffect's objects are: `maintained_by` on the
## caster, whose EndSummonedObjectBehavior dismisses the pit; one per
## caster, so a recast closes the old one first.

## The least a caster manages, in metres.
@export var depth := 3.0
@export var skill_name: String = "Spellcasting"
## Every this many levels of the skill above DEEPENS_ABOVE are a metre more,
## up to deepest.
@export var levels_per_metre := 2
@export var deepest := 6.0
@export var maintained_by: StatusEffect

const DEEPENS_ABOVE := 12


## How deep a pit caster opens, by their skill.
func depth_for(caster: Unit) -> float:
	var skill := SkillCalculator.get_skill_level(caster.character, skill_name).skill_level
	return clampf(depth + floori(float(skill - DEEPENS_ABOVE) / levels_per_metre), depth, deepest)


func apply(attacker: Unit, target, ability: Ability, is_critical: bool) -> Dictionary:
	return commit(attacker, target, ability, is_critical, resolve(attacker, target, ability, is_critical))


func resolve(attacker: Unit, target, _ability: Ability, _is_critical: bool) -> Dictionary:
	var rolls := {}
	if target is Vector3:
		for unit in Pit.over(attacker, target):
			rolls[unit] = _dodge(unit)
		Pit.prepare(rolls.keys())
	return {"dodges": rolls}


func _dodge(unit: Unit) -> Dictionary:
	return SuccessRoll.roll_vs(unit.dodge_target()) if unit.can_dodge() else {}


func commit(attacker: Unit, target, _ability: Ability, _is_critical: bool, plan: Dictionary) -> Dictionary:
	if not target is Vector3 or attacker == null:
		return {}
	if maintained_by and attacker.has_status(maintained_by):
		attacker.remove_status(maintained_by)
	var pit := Pit.new()
	pit.name = "Pit"
	pit.depth = depth_for(attacker)
	pit.caster = attacker
	pit.upkeep_status = maintained_by
	attacker.get_parent().add_child(pit)
	pit.global_position = target
	SystemLog.print("%s opens a pit, %.0f m deep." % [LogFormat.unit_name(attacker), pit.depth])
	var dodged: Array[Unit] = []
	for unit in Pit.over(pit, target):
		# One who walked in since the cast began rolls now.
		var roll: Dictionary = plan.get("dodges", {}).get(unit, _dodge(unit))
		if roll.get("success", false):
			dodged.append(unit)
		if not roll.is_empty():
			SystemLog.print("%s dodges the pit: %d vs %d, %s." % [LogFormat.unit_name(unit), roll.roll, roll.target,
					"made it" if roll.success else "failed"])
	if not pit.open(dodged):
		pit.queue_free()
		return {}
	pit.add_to_group(SummonObjectEffect.GROUP)
	if maintained_by:
		attacker.apply_status(maintained_by, attacker)
	return {"summoned_object": pit}


func describe() -> String:
	return "Opens a pit %.0f to %.0f m deep, by %s. Those on it dodge or fall in" % [depth, deepest, skill_name]
