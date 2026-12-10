class_name PickUpInteraction
extends InteractionOption
## "Pick up": takes a GroundItem's item into the party bag and removes it
## from the world. No panel: the bag grows, so it always fits. Free in a
## fight, but only from within reach (a fight skips the walk up to it).
##
## A movable prop or a body is picked up the same way, whole, with what it
## holds (Carried). Anyone can: nothing is too heavy, and it adds no weight.


func is_available(_actor: Unit, target) -> bool:
	if target is MovableProp:
		return target.scene_file_path != "" and not target.in_flight \
				and not target.is_queued_for_deletion() and not Hidden.conceals(target)
	if target is Corpse:
		return target.has_body() and not target.in_flight and not target.is_queued_for_deletion()
	return target is GroundItem and target.instance != null and not target.is_queued_for_deletion()


func springs_traps() -> bool:
	return false


func execute(actor: Unit, target) -> void:
	if target is MovableProp or target is Corpse:
		_carry(actor, target)
		return
	var ground := target as GroundItem
	if ground == null or ground.instance == null:
		return
	if not in_reach(actor, ground):
		SystemLog.print("%s is too far away to pick that up." % LogFormat.unit_name(actor))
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


func _carry(actor: Unit, thing: Node3D) -> void:
	if not in_reach(actor, thing):
		SystemLog.print("%s is too far away to pick that up." % LogFormat.unit_name(actor))
		return
	var carried: Carried = Carried.of(thing)
	if carried == null:
		return
	if not PartyManager.inventory.add(carried.as_item()):
		SystemLog.print("The bag has no room for it.")
		return
	# Before it leaves the world: the witnesses look at where it was.
	CrimeManager.laid_hands(CrimeManager.DESECRATE if thing is Corpse else CrimeManager.THEFT, actor, thing)
	Carried.lift(thing)
	SystemLog.print("%s picks up %s." % [LogFormat.unit_name(actor), carried.label])


static func ground_name(item: ItemInstance) -> String:
	var label: String = item.display_name()
	return "%s x%d" % [label, item.count] if item.count > 1 else label
