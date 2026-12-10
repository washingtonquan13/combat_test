class_name ReturnStolenEffect
extends DialogueEffect
## "return_stolen": in a confrontation (CrimeManager), the party hands back
## everything in the bag stolen from the owner of what was taken
## (CrimeManager.give_back). docs/systems/crime.md.

const SCRIPT_WORDS: PackedStringArray = ["return_stolen"]


func apply(_c: Conversation) -> void:
	CrimeManager.give_back()
