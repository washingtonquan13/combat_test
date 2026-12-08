class_name PickUpInteraction
extends InteractionOption
## "Pick up": takes a GroundItem's item into the party bag and removes it
## from the world. No panel: the bag grows, so it always fits. Free in a
## fight, but only from within reach (a fight skips the walk up to it).


func is_available(_actor: Unit, target) -> bool:
	return target is GroundItem and target.instance != null and not target.is_queued_for_deletion()


func springs_traps() -> bool:
	return false


func execute(actor: Unit, target) -> void:
	var ground := target as GroundItem
	if ground == null or ground.instance == null:
		return
	if not in_reach(actor, ground):
		SystemLog.print("%s is too far away to pick that up." % LogFormat.unit_name(actor))
		return
	var item: ItemInstance = ground.instance
	if not PartyManager.inventory.add(item):
		SystemLog.print("The bag has no room for it.")
		return
	ground.instance = null
	SystemLog.print("%s picks up %s." % [LogFormat.unit_name(actor), ground_name(item)])
	ground.queue_free()


static func ground_name(item: ItemInstance) -> String:
	var label: String = item.display_name()
	return "%s x%d" % [label, item.count] if item.count > 1 else label
