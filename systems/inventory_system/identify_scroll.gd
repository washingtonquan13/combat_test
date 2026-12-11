class_name IdentifyScroll
extends ItemDefinition
## Crafting currency: dragged onto an unidentified item, reveals it — and
## its affixes start working (see GearState.identified). Only gear is
## ever unidentified.


func can_apply_to(target: ItemInstance) -> bool:
	return target.gear != null and not target.gear.identified


func apply_to(target: ItemInstance) -> void:
	target.gear.identify()
