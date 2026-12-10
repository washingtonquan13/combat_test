class_name UseItemInteraction
extends BagVerb
## "Use": an item with a use (ItemDefinition.use), drunk or applied by
## the shown member (ItemUse). Offered wherever using is allowed (not in
## a merchant's grid); greyed when that member can't right now.


func is_available(_actor: Unit, target) -> bool:
	return usable(target)


## The one rule for "this item can be used from here": Use and Pin both
## ask it.
static func usable(target) -> bool:
	var instance: ItemInstance = BagVerb.instance_of(target)
	return target is Item and instance != null and instance.definition.use != null \
			and target.owning_inventory() != null and Item._usable_where(target)


func refusal(actor: Unit, target) -> String:
	return "" if ItemUse.can_use(actor, (target as Item).instance) else "Can't be used right now."


func execute(actor: Unit, target) -> void:
	if not is_available(actor, target) or not ItemUse.can_use(actor, target.instance):
		return
	ItemUse.use(actor, target.instance, target.owning_inventory().get_container())
