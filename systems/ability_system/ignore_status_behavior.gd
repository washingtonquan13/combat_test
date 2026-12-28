class_name IgnoreStatusBehavior
extends StatusBehavior
## Statuses that never take on this unit, without a roll: a spider in a web.
## A surface that does nothing but give them doesn't slow it either
## (SurfaceManager.movement_cost_multiplier_at).

@export var statuses: Array[StatusEffect] = []


func ignores_status(effect: StatusEffect) -> bool:
	return statuses.has(effect)


func describe() -> String:
	var names: PackedStringArray = []
	for status in statuses:
		names.append(status.status_name)
	return "Never %s" % " or ".join(names)
