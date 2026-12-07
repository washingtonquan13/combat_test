class_name InvisibleBehavior
extends StatusBehavior
## What makes Invisible invisible: no eye sees the unit (conceals, read by
## Unit.is_invisible). Detection never spots it, so it goes unnoticed and
## Hide from it always holds; the party's sight mask never shows a unit
## that isn't the party's; no hostile can single it out, and the player
## can't click it. An area still catches it. A party member stays
## drawn to the player, see-through and shimmering (InvisibleLook).
##
## What ends it besides its turns is the status's own rule, set here per
## status, never by the ability that breaks it:
##   - ends_on_action: using an action, an attack or a cast, ends it once
##     the use's rolls are made, so that attack still has the edge (the
##     status's OutgoingAttackModifierBehavior). Hide doesn't end it.
##   - off (Invisibility, as GURPS's spell): nothing the unit does ends
##     it; it lasts while its caster maintains it (FpDrainBehavior).
##
## Owned by the detection system (docs/systems/detection.md, "Invisible").

## Using an action (Ability.uses_attack_action) ends the status.
@export var ends_on_action: bool = true


func conceals() -> bool:
	return true


## Cast: a party member flashes white, then shows its see-through lines
## (InvisibleLook).
func on_apply(unit: Unit, _active: ActiveStatus) -> void:
	unit.refresh_invisible_look(true)


## Loaded back: the lines, no flash.
func on_restore(unit: Unit, _active: ActiveStatus) -> void:
	unit.refresh_invisible_look()


func on_remove(unit: Unit, _active: ActiveStatus, _voluntary: bool = false) -> void:
	unit.refresh_invisible_look()


func on_ability_used(unit: Unit, active: ActiveStatus, ability: Ability) -> void:
	if ends_on_action and ability.uses_attack_action and not ability.hides():
		unit.remove_status(active.effect)


func describe() -> String:
	if ends_on_action:
		return "Invisible: no one sees you; attacking or casting ends it"
	return "Invisible: no one sees you, even as you attack or cast"
