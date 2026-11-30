extends Node
## R makes camp (Rest.make_camp) wherever the party is, out of combat, or
## breaks the camp it is in (Rest.break_camp). A key read here rather than
## an InputMap action, the same as the hotbar's F swap (dock.gd). Also
## serves the cook's meal into the next fight (Rest.eat_before). Part of
## the rest system; see docs/systems/rest.md.


func _ready() -> void:
	CombatManager.combat_started.connect(Rest.eat_before)


func _unhandled_key_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if event.ctrl_pressed or event.alt_pressed or event.meta_pressed or event.shift_pressed:
		return
	if (event as InputEventKey).physical_keycode != KEY_R:
		return
	get_viewport().set_input_as_handled()
	Rest.rest_key()
