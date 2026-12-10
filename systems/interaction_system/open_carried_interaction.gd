class_name OpenCarriedInteraction
extends BagVerb
## "Open": a crate or body carried in the bag that holds things
## (Carried.contents), opened beside the sheet (CarriedPanel). Nothing
## else opens: a book is read, not opened.


func is_available(_actor: Unit, target) -> bool:
	var instance: ItemInstance = BagVerb.instance_of(target)
	return target is Item and instance != null and instance.carried != null \
			and instance.carried.contents != null


func execute(_actor: Unit, target) -> void:
	var open: PartyOverview = BagVerb.sheet()
	if not is_available(_actor, target) or open == null:
		return
	var carried: Carried = (target as Item).instance.carried
	# The same rule as a chest in the world (Lock.open_for): the key opens
	# it. Picking it still means putting it down.
	if not carried.open_lock(_actor):
		return
	CarriedPanel.open(carried, open, open.get_viewport().get_mouse_position())
