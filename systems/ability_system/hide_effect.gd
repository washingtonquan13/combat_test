class_name HideEffect
extends AbilityEffect
## BG3's Hide. Out of a fight it is sneaking's toggle for the one using it,
## what X does for the selection. In a fight it rolls: every living unit
## outside the hider's side (not just hostiles: a neutral watching sees it
## too) in the same world that could see the unit is asked, by the sweep's own
## rules with the unit sneaking (DetectionManager.spotted_by_any): heavy
## obscurity hides, clear light spots, light obscurity
## is a Quick Contest of Stealth against Perception. Spotted by none: the
## unit is Hidden (data/statuses/hidden.tres, HiddenBehavior) and crouches;
## spotted, a unit already Hidden is revealed.
##
## Owned by the detection system (docs/systems/detection.md, "Hide").


func apply(attacker: Unit, _target, _ability: Ability, _is_critical: bool) -> Dictionary:
	if not attacker.in_combat():
		attacker.sneaking = not attacker.is_sneaking()
		return {"sneaking": attacker.is_sneaking()}
	if DetectionManager.spotted_by_any(attacker, true):
		SystemLog.print("%s fails to hide." % LogFormat.unit_name(attacker))
		# Hiding again and seen: no longer hidden.
		DetectionManager.reveal(attacker)
		return {"hidden": false}
	attacker.apply_status(DetectionManager.hidden_status())
	SystemLog.print("%s is hidden." % LogFormat.unit_name(attacker))
	return {"hidden": true}


func describe() -> String:
	return "Out of combat: sneak or stand. In combat: a Stealth roll against every enemy that could see you; unseen by all, you are Hidden"
