class_name CanBeArrestedPrerequisite
extends PrerequisiteRule
## "can_be_arrested": in a confrontation (CrimeManager), a Jail keeps
## order for the owner, so the criminal can come quietly
## (CrimeManager.can_be_arrested). docs/systems/crime.md.

const SCRIPT_WORDS: PackedStringArray = ["can_be_arrested"]


func is_satisfied(_character: Character) -> bool:
	return CrimeManager.can_be_arrested()


func is_satisfied_in(_c: Conversation) -> bool:
	return CrimeManager.can_be_arrested()
