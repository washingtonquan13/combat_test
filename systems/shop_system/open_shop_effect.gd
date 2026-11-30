class_name OpenShopEffect
extends DialogueEffect
## Ends the conversation and opens the trade screen (ShopScreen) with a
## merchant (Shop). Written "trade <shop>" in a dialogue file, the shop
## by its file name in SHOPS_DIR. See docs/systems/shop.md.

## What this is called in a dialogue file (see DialogueScript).
const SCRIPT_WORDS: PackedStringArray = ["trade"]

const SHOPS_DIR: String = "res://data/shops"

@export var shop: Shop


func apply(c: Conversation) -> void:
	c.end(&"trade")
	# Ending closes the dialogue screen at once (DialogueOverlay follows
	# the conversation's changed signal), so by the end of this frame,
	# when the deferred call runs, nothing blocks the trade screen.
	ShopScreen.begin.call_deferred(shop)


func ends_conversation() -> bool:
	return true


func authoring_problem() -> String:
	return "" if shop else "'trade' has no shop."


## "trade townsperson": a merchant by its file name in SHOPS_DIR.
func read_script(_word: String, args: PackedStringArray, _where: String) -> String:
	var path: String = "%s/%s.tres" % [SHOPS_DIR, args[0]] if args.size() == 1 else ""
	if path == "" or not ResourceLoader.exists(path):
		return "'trade' is followed by the name of one shop in %s." % SHOPS_DIR
	shop = load(path) as Shop
	return "" if shop else "'%s' is not a shop." % args[0]
