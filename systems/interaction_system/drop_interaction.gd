class_name DropInteraction
extends BagVerb
## "Drop": out of the bag (or off the body) to the shown member's feet
## (GroundItem.drop_at_feet). Needs a body to drop it by: greyed on the
## overworld.


func is_available(_actor: Unit, target) -> bool:
	return target is Item and BagVerb.instance_of(target) != null


func refusal(actor: Unit, _target) -> String:
	return "" if is_instance_valid(actor) else "No one is here to drop it."


func execute(actor: Unit, target) -> void:
	if not is_available(actor, target) or not is_instance_valid(actor):
		return
	var instance: ItemInstance = (target as Item).instance
	target.detach_from_current_location()
	GroundItem.drop_at_feet(instance, actor)
