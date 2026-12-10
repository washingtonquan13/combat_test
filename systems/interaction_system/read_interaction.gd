class_name ReadInteraction
extends InteractionOption
## "Read": a book or note (an item with an ItemDefinition.readable), in
## the bag or lying on the ground, where it is read without picking it
## up. Opens the reader (ReadableView). Free, in a fight too, and it
## spends nothing; on the ground within reach only, like Pick up; in the
## bag it needs no body.


func is_available(_actor: Unit, target) -> bool:
	var instance: ItemInstance = BagVerb.instance_of(target)
	return instance != null and instance.definition.readable != null


func springs_traps() -> bool:
	return false


func execute(actor: Unit, target) -> void:
	if not is_available(actor, target):
		return
	if target is GroundItem:
		if not in_reach(actor, target):
			SystemLog.print("%s is too far away to read that." % LogFormat.unit_name(actor))
			return
		# Another screen holding input (a conversation, a trade) comes first.
		if not UIStack.can_open() or GameMode.input_is_taken():
			return
	# Out of the bag the reader opens over the sheet.
	ReadableView.read(BagVerb.instance_of(target).definition.readable)
