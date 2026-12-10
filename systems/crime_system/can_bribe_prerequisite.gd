class_name CanBribePrerequisite
extends PrerequisiteRule
## "can_bribe": in a confrontation (CrimeManager), the party has the gold
## for the bribe (CrimeManager.bribe_price). docs/systems/crime.md.

const SCRIPT_WORDS: PackedStringArray = ["can_bribe"]


func is_satisfied(_character: Character) -> bool:
	return CurrencyManager.has_gold(CrimeManager.bribe_price())


func is_satisfied_in(_c: Conversation) -> bool:
	return CurrencyManager.has_gold(CrimeManager.bribe_price())
