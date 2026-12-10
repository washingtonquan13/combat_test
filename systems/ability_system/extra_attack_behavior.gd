class_name ExtraAttackBehavior
extends StatusBehavior
## More attacks a turn (GURPS Extra Attack, B53), always as if with the
## Multi-Strike enhancement: any extra attack may come from the same
## weapon or limb as the last. See UnitActionState.spend_action.

## Extra attacks one level gives. Each level adds as many again.
@export var attacks: int = 1


func at_level(level: int) -> StatusBehavior:
	if level == 1:
		return self
	var scaled: ExtraAttackBehavior = duplicate()
	scaled.attacks = attacks * level
	return scaled


func extra_attacks() -> int:
	return attacks


func describe() -> String:
	return "+%d attack%s a turn, any weapon or limb" % [attacks, "" if attacks == 1 else "s"]
