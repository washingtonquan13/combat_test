class_name PinItemInteraction
extends BagVerb
## "Pin to hotbar" / "Unpin": puts the item's type on the shown member's
## hotbar, or takes it off. Needs no body: the pins are kept on the
## Character, so it works on the overworld too.


func is_available(_actor: Unit, target) -> bool:
	return UseItemInteraction.usable(target) and BagVerb.member() != null


func label_for(_actor: Unit, target) -> String:
	var shown: Character = BagVerb.member()
	var pinned: bool = shown != null and (target as Item).instance.definition in shown.pinned_items
	return "Unpin" if pinned else "Pin to hotbar"


func execute(actor: Unit, target) -> void:
	if not is_available(actor, target):
		return
	var shown: Character = BagVerb.member()
	var definition: ItemDefinition = (target as Item).instance.definition
	if definition in shown.pinned_items:
		shown.unpin_item(definition)
	else:
		shown.pin_item(definition)
