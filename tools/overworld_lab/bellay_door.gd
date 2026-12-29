extends OverworldDoor
## A rough door in Bellay: the live game's marker and prompt, but it leads nowhere. It only says which district it is: each has one.

signal opened(place: String)

@export var place := ""
@export var only_2052 := false


func activate() -> void:
	opened.emit(place)


func _prompt_text() -> String:
	return "Enter %s" % place
