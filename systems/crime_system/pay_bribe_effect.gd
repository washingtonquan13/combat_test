class_name PayBribeEffect
extends DialogueEffect
## "pay_bribe": in a confrontation (CrimeManager), the party pays the
## witness to look away (CrimeManager.pay_bribe). The choice shows the
## price. docs/systems/crime.md.

const SCRIPT_WORDS: PackedStringArray = ["pay_bribe"]


func apply(_c: Conversation) -> void:
	CrimeManager.pay_bribe()


func cost_tag(_c: Conversation) -> String:
	return "-%d gold" % CrimeManager.bribe_price()
