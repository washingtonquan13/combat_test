# Shop (merchants and the trade screen)

**Files:** `systems/shop_system/` — `shop.gd` (Resource), `shop_screen.gd` (UIScreen), `open_shop_effect.gd` (DialogueEffect). Merchants: `data/shops/<id>.tres` (one so far: `townsperson.tres`). Item worth: `ItemDefinition.value` (inventory.md).
**Autoloads owned:** none.

## Purpose
Owns buying and selling with a merchant. The screen copies BG3's: the merchant's stock on the left, the party bag on the right, and two offer grids between them, "You buy" and "You sell". Out of the stock or the bag, a click offers one item from a stack and Shift+click the whole stack; a drag into the matching offer works too. A click on an offered item puts it back whole. Trade settles the balance in gold and swaps the offers. Reset puts the offers back, and so does any close. NOT responsible for item data or the grid widgets (inventory.md), gold (CurrencyManager, inventory.md), or the night that restocks a merchant (rest.md). A merchant is reached only through dialogue: there is no Trade interaction option on a unit.

## State it owns (source of truth)
| State | Where (file:line) | Persisted? (save key) |
|---|---|---|
| What a merchant restocks to: stock, purse, rates, grid size | `data/shops/<id>.tres` (shop.gd exports) | authored, never written |
| What a merchant holds now: `{stock, gold, nights}` | shop.gd `remember` | yes, flag `shop/<id>` |
| The two offers while the screen is up | shop_screen.gd `buying`, `selling` | no; emptied back on every close |
| The open screen | shop_screen.gd `static var active` | no |
| Where each stock and bag item sat when the screen opened or last traded | shop_screen.gd `_homes` | no |
| Which stack each single offered copy came off | shop_screen.gd `_origin` | no |

## Derived / cached state
- `ShopScreen.stock` and `purse` are a working copy of the merchant's flag for as long as the screen is up. Written back by `trade()` and on close (`_finish`).
- Prices are worked out on demand: `value_of_one` = `definition.value` × the rarity multiplier (1/2/4/6; an unidentified copy counts as normal, so the price doesn't give its rarity away); to buy, × `sells_at` (1.0); to sell, × `buys_at` (0.5); at least 1 per copy, times the stack count. Value 0: the merchant won't take it.
- The bag grid on the screen is a second `Inventory` view of `PartyManager.inventory`. The party screen's own view is untouched.

## Public surface
- **Calls in:** `ShopScreen.begin(shop) -> bool` from `OpenShopEffect.apply` (refused while another screen holds input). `GameMode` reads `ShopScreen.active`. Dialogue script word: `trade <shop id>` (loads `data/shops/<id>.tres`).
- **Shop:** `value_of_one(item)` (static), `price_to_buy(item)`, `price_to_sell(item)`, `will_buy(item)`, `flag_name()`, `current() -> {stock: ItemContainer, gold}`, `remember(container, purse)`.
- **ShopScreen:** `move(instance, whole_stack, from)`, `balance()`, `why_not()`, `trade()`, plus `stock`, `purse`, `buying`, `selling`, `bag`.
- **Signals in:** each grid's `Inventory.item_clicked`; each container's `item_added`/`item_removed` (to refresh the totals); `CombatManager.combat_starting` (closes the screen when the party enters a fight, before any autosave).
- **Signals out:** none.

## Depends on
- `Inventory` hooks (inventory.md): `accepts`, `allow_use`, `tooltip_note`, `item_clicked`; `ItemTooltip.add_note`.
- `ItemContainer` (`add`, `place`, `remove`, `has_instance`, `cell_of`, `save_state`, `load_state`), `ItemInstance.copy`.
- `PartyManager.inventory`; `CurrencyManager.has_gold`, `spend_gold`, `add_gold`.
- `FlagManager` (`shop/<id>`, and `Rest.NIGHTS_FLAG` to know when to restock).
- `UIStack`, `UIScreen`, `WorldManager.current_world()` (the CanvasLayer goes under it).
- `Conversation.end` (OpenShopEffect closes the talk, then opens the screen a frame later).

## Assumptions and invariants
- An item is in exactly one of the four grids. Each offer's `accepts` takes only its own side's goods, so a drag can't move goods across without a trade. The stock and the bag accept no drops at all: an offer goes back by a click, Reset or a close.
- The merchant's grids don't allow use: no right-click menu, and no rune or awl dropped on their items.
- Plain copies (not gear, so no `GearState`: no rarity, affixes, sockets or runes; `ShopScreen._plain`) top up a matching stack when a trade lands them in the bag or the stock. Inside an offer nothing tops up anything: every offered item keeps its own cells, so it can go back as itself. Anything not plain always takes its own cells.
- Trade checks room on trial copies before anything moves. A trade that can't finish doesn't start.
- One screen at a time (`active`). While it is up, `GameMode.current_mode()` is `TRADING` and `input_is_taken()` is true, so saving is refused and nothing else opens.
- Nothing moves within the stock or the bag while trading: they take no drops, and the bag can't be used from this screen (equipping would drop the old piece into a free cell). A whole offered item goes back to its home cell, which nothing else takes (`_free_cell` skips the homes of items still on offer). A single copy goes back onto the stack it came off (`_origin`), rarity or not: that stack stays in its grid, or is itself offered whole and goes home first, so it is always there to take the copy, and never past its maximum. So a close always returns every offer. Should a return ever fail regardless, that is a bug: the item is lost with the screen and an error is logged.

## Lifecycle
Opened from dialogue. Lives on a CanvasLayer under the current world, from `begin` until Escape, the Close button or the party entering a fight. Every close cancels a drag in the air, returns both offers (whole items to the cell they left first, then single copies back onto their stack), then remembers the merchant. A fight closes it on `combat_starting`, which fires both when a fight is built around the party (before the autosave) and when a party member joins a running one, so the save never sees a trade half-done. A whole night's sleep (`Rest.sleep`, which increments `rest/nights`) restocks every merchant the next time they are opened: authored stock and purse, and the party's sold goods gone. New game and load go through the flags.

## Known issues
| # | Issue | Evidence (file:line) | Status |
|---|---|---|---|
| SHOP-1 | No price breakdown on hover (the mockup's Owlcat-style tooltip): the tooltip shows one price line. | shop_screen.gd `_grid` note | NEW |
| SHOP-2 | No haggling: rates are fixed per merchant, with no skill, reputation or faction effect. | shop.gd `sells_at`, `buys_at` | NEW |
| SHOP-3 | Restock is all-or-nothing on any whole night; there is no per-item timer. | shop.gd `current` | NEW |

## Tests
- tests/project/test_shop.gd: the screen opens with the authored stock; a click offers one; the balance is buy minus sell; the trade moves gold and items both ways; a fight starting closes the screen (so its autosave isn't refused), empties both offers and frees it; an untraded bag item goes back to its own cell, and a single copy off a magic stack rejoins that stack; the merchant keeps what was traded when reopened; a night later they are restocked.
