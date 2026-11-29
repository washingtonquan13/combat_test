class_name NegotiatedGoldPrerequisite
extends PrerequisiteRule
## Requires the party to afford THIS negotiation's own rolled amount
## (the conversation's gold variable) rather than a fixed authored
## number — the counterpart to GoldPrerequisite for choices that pay
## SacrificeNegotiatedGoldEffect's own dynamic cost. Needed because that
## amount is rolled per-encounter from the demon's rank: a fixed
## GoldPrerequisite.minimum_amount could authorize a choice the player
## actually can't afford once the real (higher) roll comes back, letting
## SacrificeNegotiatedGoldEffect silently no-op instead of paying.
## No exported fields, same reasoning SacrificeNegotiatedGoldEffect has
## none — there's nothing to author, the amount is never fixed.

## What this is called in a dialogue file (see DialogueScript).
const SCRIPT_WORDS: PackedStringArray = ["can_pay_gold"]


func is_satisfied(_character: Character) -> bool:
	return false


func is_satisfied_in(c: Conversation) -> bool:
	return CurrencyManager.has_gold(int(c.vars.get("gold", 0)))
