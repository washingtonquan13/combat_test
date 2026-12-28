class_name LookColours
extends Resource
## The colours chosen for one person (Character.colours). Null is the body's
## own; a beard without a colour takes the hair's. The unit system owns it
## (docs/systems/unit.md).

@export var hair: HairColour = null
@export var beard: HairColour = null
@export var eyes: EyeColour = null


func for_beard() -> HairColour:
	return beard if beard else hair


## By path, as every look in a save. `colours` may be null.
static func to_save(colours: LookColours) -> Dictionary:
	var written := {}
	if colours:
		for part: String in ["hair", "beard", "eyes"]:
			var colour: Resource = colours.get(part)
			if colour:
				written[part] = colour.resource_path
	return written


## Null when nothing was chosen, or none of it is there any more.
static func from_save(written: Dictionary) -> LookColours:
	var colours := LookColours.new()
	colours.hair = _load(written, "hair") as HairColour
	colours.beard = _load(written, "beard") as HairColour
	colours.eyes = _load(written, "eyes") as EyeColour
	return colours if colours.hair or colours.beard or colours.eyes else null


static func _load(written: Dictionary, part: String) -> Resource:
	var path := String(written.get(part, ""))
	return load(path) if path != "" and ResourceLoader.exists(path) else null
