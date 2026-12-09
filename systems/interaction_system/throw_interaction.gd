class_name ThrowInteraction
extends InteractionOption
## "Throw": arms the one Throw action (ThrowAbility) on a thing lying in
## the world, an item on the ground, a prop that can be moved, a dead
## body or a living one (anyone but the thrower, on their feet or not),
## without
## it passing through the bag. The aim, the cost and the flight are
## ThrowAbility's; this only picks what is thrown.


func is_available(_actor: Unit, target) -> bool:
	if target is Corpse and not target.has_body():
		return false
	if target is Unit:
		return target != _actor and target.is_alive() and not target.is_busy()
	return (target is GroundItem or target is MovableProp or target is Corpse) \
			and not target.in_flight and not target.is_queued_for_deletion()


func springs_traps() -> bool:
	return false


func execute(actor: Unit, target) -> void:
	var refusal: String = ThrowAbility.refusal_for_thing(actor, target)
	if refusal != "":
		SystemLog.print(refusal)
		return
	SelectionManager.select(actor)
	if PlayerInteractionState.get_active_unit() != actor:
		SystemLog.print("It is not %s's turn." % LogFormat.unit_name(actor))
		return
	AbilityManager.arm(ThrowAbility.bound_thing(actor, target))
