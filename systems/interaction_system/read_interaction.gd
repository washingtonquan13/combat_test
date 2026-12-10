class_name ReadInteraction
extends InteractionOption
## "Read": a book or note lying on the ground (a GroundItem whose item has
## an ItemDefinition.readable), read where it lies without picking it up.
## Opens the reader (ReadableView). Free, in a fight too, and it spends
## nothing; within reach only, like Pick up.


func is_available(_actor: Unit, target) -> bool:
	return target is GroundItem and target.instance != null and target.instance.definition != null \
			and target.instance.definition.readable != null and not target.is_queued_for_deletion()


func springs_traps() -> bool:
	return false


func execute(actor: Unit, target) -> void:
	var ground := target as GroundItem
	if ground == null or ground.instance == null:
		return
	if not in_reach(actor, ground):
		SystemLog.print("%s is too far away to read that." % LogFormat.unit_name(actor))
		return
	# Another screen holding input (a conversation, a trade) comes first.
	if not UIStack.can_open() or GameMode.input_is_taken():
		return
	ReadableView.read(ground.instance.definition.readable)
