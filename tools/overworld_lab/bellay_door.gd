extends OverworldDoor
## A rough door in Bellay: the live game's marker and prompt, but it leads nowhere. It only says which place it is.

signal opened(place: String)

@export var place := ""
## Where it stands in 1999, for a place whose 2052 spot is built over then: x and z.
@export var spot_1999 := Vector2.INF
@export var only_2052 := false


func activate() -> void:
	opened.emit(place)


func _prompt_text() -> String:
	return "Enter %s" % place
