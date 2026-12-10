class_name ThrowInteraction
extends InteractionOption
## "Throw": arms the one Throw action (ThrowAbility) on an item in the
## bag, or on a thing lying in the world without it passing through the
## bag: whatever says it can be thrown (Liftable), an item on the ground,
## a prop that can be moved, a dead body or a living one. The aim, the
## cost and the flight are ThrowAbility's; this only picks what is thrown.


func is_available(_actor: Unit, target) -> bool:
	if target is Item:
		return BagVerb.instance_of(target) != null
	return Liftable.throwable(target, _actor)


## In the bag it is always offered, greyed with why not.
func refusal(actor: Unit, target) -> String:
	if not target is Item:
		return ""
	if target.owning_inventory() == null:
		return "Take it off first."
	return ThrowAbility.refusal_for(actor, target.instance)


func springs_traps() -> bool:
	return false


func execute(actor: Unit, target) -> void:
	var from_bag: bool = target is Item
	var why: String = refusal(actor, target) if from_bag else ThrowAbility.refusal_for_thing(actor, target)
	if why != "":
		SystemLog.print(why)
		return
	# Only for the member being commanded: in a fight, whoever's turn it is.
	SelectionManager.select(actor)
	if PlayerInteractionState.get_active_unit() != actor:
		SystemLog.print("It is not %s's turn." % LogFormat.unit_name(actor))
		return
	if not from_bag:
		AbilityManager.arm(ThrowAbility.bound_thing(actor, target))
		return
	AbilityManager.arm(ThrowAbility.bound(actor, target.instance, target.owning_inventory().get_container()))
	# The sheet closes, so the next click in the world throws it.
	var open: PartyOverview = BagVerb.sheet()
	if open:
		open.close()
