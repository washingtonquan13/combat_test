class_name PickUpInteraction
extends InteractionOption
## "Pick up": takes a GroundItem's item into the party bag and removes it
## from the world. No panel: the bag grows, so it always fits. Free in a
## fight, but only from within reach (a fight skips the walk up to it).
##
## A movable prop or a body is picked up the same way, whole, with what it
## holds (Carried). Anyone can: nothing is too heavy, and it adds no weight.


func is_available(_actor: Unit, target) -> bool:
	return Liftable.baggable(target)


func springs_traps() -> bool:
	return false


func execute(actor: Unit, target) -> void:
	if not Liftable.baggable(target):
		return
	if not in_reach(actor, target):
		SystemLog.print("%s is too far away to pick that up." % LogFormat.unit_name(actor))
		return
	var carried: Carried = Liftable.carried(target)
	if carried:
		_carry(actor, target, carried)
		return
	var ground := target as GroundItem
	if ground == null:
		return
	var item: ItemInstance = ground.instance
	var whose: StringName = item.owner_id
	if not PartyManager.inventory.add(item):
		SystemLog.print("The bag has no room for it.")
		return
	ground.instance = null
	SystemLog.print("%s picks up %s." % [LogFormat.unit_name(actor), ground_name(item)])
	ground.queue_free()
	CrimeManager.took_item(actor, item, whose)


func _carry(actor: Unit, thing: Node3D, carried: Carried) -> void:
	var item: ItemInstance = carried.as_item()
	if not PartyManager.inventory.add(item):
		SystemLog.print("The bag has no room for it.")
		return
	# Before it leaves the world: the witnesses look at where it was.
	CrimeManager.took_thing(actor, thing, item)
	Carried.lift(thing)
	SystemLog.print("%s picks up %s." % [LogFormat.unit_name(actor), carried.label])


static func ground_name(item: ItemInstance) -> String:
	var label: String = item.display_name()
	return "%s x%d" % [label, item.count] if item.count > 1 else label
