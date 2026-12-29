extends "res://systems/interaction_system/interact_prompt.gd"
## The live prompt without its question to GameMode: the laboratory is no world of WorldManager's, so the mode there is the main menu.

func _unhandled_input(event: InputEvent) -> void:
	if _candidates.is_empty() or not event.is_action_pressed(&"interact"):
		return
	_candidates.back().activate()
	get_viewport().set_input_as_handled()


func _refresh() -> void:
	visible = not _candidates.is_empty()
	if visible:
		_label.text = _texts[_candidates.back()]


## Another year: the doors of the last one are gone.
func clear() -> void:
	_candidates.clear()
	_texts.clear()
	_refresh()
