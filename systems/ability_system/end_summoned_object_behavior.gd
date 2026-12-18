class_name EndSummonedObjectBehavior
extends StatusBehavior
## On the caster of a summoned object (SummonObjectEffect.maintained_by):
## the object goes when this status does - the caster ending it from the
## portrait, running out of FP, Downed at their turn start, a recast.
## Summoned objects are not saved (as spawned units are not): a status
## restored from a save with no object left takes itself off.

func on_remove(unit: Unit, active: ActiveStatus, _voluntary: bool = false) -> void:
	for thing in SummonObjectEffect.of_caster(unit):
		if "upkeep_status" in thing and thing.upkeep_status == active.effect and thing.has_method("dismiss"):
			thing.dismiss()


func on_restore(unit: Unit, active: ActiveStatus) -> void:
	unit.remove_status.call_deferred(active.effect)


func describe() -> String:
	return "Ends the summoned object when it comes off"
