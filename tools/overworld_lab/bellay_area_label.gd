extends "res://ui/area_label.gd"
## The live district label without its question to GameMode (see bellay_prompt.gd).

func _refresh() -> void:
	visible = _corner.text != "" or _banner.visible


## Outside every district no name stands in the corner. A banner still up fades by itself.
func leave() -> void:
	_corner.text = ""
	_corner.visible = false


func show_area(display_name: String, announce: bool) -> void:
	_corner.visible = true
	super(display_name, announce)
