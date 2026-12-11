class_name Shop
extends Resource
## One merchant: what they stock, the gold they hold, and their rates.
## Authored in data/shops/<id>.tres; opened from dialogue (OpenShopEffect)
## onto the trade screen (ShopScreen). What they hold now (stock sold
## down, the party's goods bought in, their purse) is per save, a
## FlagManager flag, so the Resource itself never changes. A whole night's
## rest (Rest.sleep) restocks them to what is authored here. See
## docs/systems/shop.md.

const FLAG_PREFIX := "shop/"
## A rarer copy is worth more than its definition's value.
const RARITY_MULTIPLIER: Dictionary = {
	GearState.Rarity.NORMAL: 1,
	GearState.Rarity.MAGIC: 2,
	GearState.Rarity.RARE: 4,
	GearState.Rarity.UNIQUE: 6,
}

@export var id: StringName = &""
@export var display_name: String = "Merchant"
## What a restock fills the grid with: item -> how many.
@export var stock: Dictionary[ItemDefinition, int] = {}
## The purse a restock gives back.
@export var gold: int = 100
@export var grid_width: int = 10
@export var grid_height: int = 13
## The party pays value × this to buy.
@export var sells_at: float = 1.0
## The merchant pays value × this to buy from the party.
@export var buys_at: float = 0.5


## One copy's worth, before any rate: its definition's value scaled by
## its rarity. Unidentified, it is priced as a normal copy, so the price
## doesn't give its rarity away.
static func value_of_one(item: ItemInstance) -> int:
	if item == null or item.definition == null:
		return 0
	var rarity: GearState.Rarity = item.gear.rarity if item.gear and item.gear.identified \
			else GearState.Rarity.NORMAL
	return item.definition.value * int(RARITY_MULTIPLIER.get(rarity, 1))


## Gold the party pays for the whole of item.
func price_to_buy(item: ItemInstance) -> int:
	var one := value_of_one(item)
	return 0 if one <= 0 else maxi(1, roundi(one * sells_at)) * item.count


## Gold the merchant pays for the whole of item.
func price_to_sell(item: ItemInstance) -> int:
	var one := value_of_one(item)
	return 0 if one <= 0 else maxi(1, roundi(one * buys_at)) * item.count


## Worth nothing, the merchant won't take it.
func will_buy(item: ItemInstance) -> bool:
	return value_of_one(item) > 0


func flag_name() -> String:
	return FLAG_PREFIX + String(id)


## What the merchant holds now: {"stock": ItemContainer, "gold": int}.
## Restocked when it was never opened or a whole night has passed since.
func current() -> Dictionary:
	var container := ItemContainer.new(grid_width, grid_height)
	var saved: Variant = FlagManager.get_flag(flag_name(), null)
	var nights: int = int(FlagManager.get_flag(Rest.NIGHTS_FLAG, 0))
	if saved is Dictionary and int(saved.get("nights", -1)) >= nights:
		container.load_state(saved.get("stock", {}))
		return {"stock": container, "gold": int(saved.get("gold", gold))}
	for definition: ItemDefinition in stock:
		_fill(container, definition, stock[definition])
	return {"stock": container, "gold": gold}


## Remembers what the merchant holds now, for this night.
func remember(container: ItemContainer, purse: int) -> void:
	FlagManager.set_flag(flag_name(), {
		"stock": container.save_state(),
		"gold": purse,
		"nights": int(FlagManager.get_flag(Rest.NIGHTS_FLAG, 0)),
	})


## count of definition, in stacks no bigger than it allows; gear one to a
## copy.
static func _fill(container: ItemContainer, definition: ItemDefinition, count: int) -> void:
	var per_stack: int = 1 if definition is GearItem else maxi(1, definition.maximum_stack_count)
	while count > 0:
		var stack := mini(count, per_stack)
		if not container.add(ItemInstance.new(definition, stack)):
			push_warning("Shop: no room for %s in the stock grid." % definition.item_name)
			return
		count -= stack
