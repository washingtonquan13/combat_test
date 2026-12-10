class_name HoldsStolenPrerequisite
extends PrerequisiteRule
## "holds_stolen": in a confrontation (CrimeManager), the party's bag has
## something stolen from the owner of what was taken, so "give it back" is
## an answer. docs/systems/crime.md.

const SCRIPT_WORDS: PackedStringArray = ["holds_stolen"]


func is_satisfied(_character: Character) -> bool:
	return CrimeManager.holds_stolen()


func is_satisfied_in(_c: Conversation) -> bool:
	return CrimeManager.holds_stolen()
