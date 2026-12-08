class_name ShatterEffect
extends AbilityEffect
## What a thrown item that breaks does where it lands (ThrowAbility, an
## ItemDefinition with breaks_when_thrown): the effects of its own use (a
## potion's drink) on everyone in the throw's area, whatever their side.
## The area is the ability's AreaTargeting, like every area effect.

## The broken item's use effects, each applied to each unit caught.
var inner: Array[AbilityEffect] = []
## What broke, for the log.
var label: String = ""


func apply(attacker: Unit, target, ability: Ability, is_critical: bool) -> Dictionary:
	return commit(attacker, target, ability, is_critical, resolve(attacker, target, ability, is_critical))


## Who is caught and what each effect rolls for them, decided at the throw.
func resolve(attacker: Unit, target, ability: Ability, _is_critical: bool) -> Dictionary:
	if not target is Vector3 or not ability.targeting is AreaTargeting:
		return {}
	var affected: Array = []
	for unit in ability.targeting.units_around(attacker, target):
		var plans: Array = []
		for effect in inner:
			plans.append(effect.resolve(attacker, unit, ability, false))
		affected.append({"unit": unit, "plans": plans})
	return {"affected": affected}


## Anyone freed before it lands is skipped.
func commit(attacker: Unit, _target, ability: Ability, _is_critical: bool, plan: Dictionary) -> Dictionary:
	if plan.is_empty():
		return {}
	SystemLog.print("%s's %s breaks." % [LogFormat.unit_name(attacker), label])
	var affected: Array = []
	for entry in plan.affected:
		if not is_instance_valid(entry.unit):
			continue
		for i in inner.size():
			inner[i].commit(attacker, entry.unit, ability, false, entry.plans[i])
		affected.append({"unit": entry.unit})
	return {"affected": affected}


func describe() -> String:
	return "Breaks: %s" % ", ".join(inner.map(func(effect: AbilityEffect) -> String: return effect.describe()))
