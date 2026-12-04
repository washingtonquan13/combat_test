extends Node
## The make_camp action (R by default, rebindable in Settings) makes camp
## (Rest.make_camp) wherever the party is, out of combat, or breaks the
## camp it is in (Rest.break_camp). Also
## serves the cook's meal into the next fight (Rest.eat_before). Part of
## the rest system; see docs/systems/rest.md.


func _ready() -> void:
	CombatManager.combat_started.connect(Rest.eat_before)


func _unhandled_key_input(event: InputEvent) -> void:
	if not event.is_action_pressed(&"make_camp", false, true):
		return
	get_viewport().set_input_as_handled()
	Rest.rest_key()
