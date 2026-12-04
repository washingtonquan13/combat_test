# Rest

**Files:** `systems/rest_system/`:
- `rest.gd` (Rest, static rules and the camp);
- `night.gd` (Night, one night's jobs and rolls; pure rules, no scene);
- `bed.gd` + `bed.tscn` (Bed, an InteractableProp: a bedroll or an inn bed);
- `sleep_interaction.gd` + `data/interactions/sleep.tres` (the right-click Sleep verb);
- `night_screen.gd` (NightScreen, the UIScreen where jobs are picked);
- `rest_key.gd` (the `make_camp` action, R by default and rebindable in Settings (settings.md); a node in MainRoot.tscn; also eats the meal at a fight's start);
- `rest_spot.gd` (RestSpot, the inn door's corona on the deprecated Morrow map).

Scenes: `world/inn.tscn` + `data/areas/inn.tres` (the inn, a GameArea), `world/camp.tscn` + `world/camp.gd` (Camp, a BattleField), `data/areas/camp.tres`, `world/inn_rest_spot.tscn`. Data: `data/items/camp_supplies.tres`, `data/statuses/well_fed.tres`.
**Autoloads owned:** none.

## Purpose
Owns resting: where a night is slept, what each member does with it, what it restores, what it costs, and the camp it is slept at. A rest is a night slept in a bed. Nothing about the party's state gates it: whoever is alive sleeps, the Downed included. NOT responsible for the overworld's random encounters or the odds a camp is found (the overworld owns those, see areas_bootstrap.md "Random encounters"), for the fight itself (BattleField spawns it, combat runs it), for the item, skill and pool mechanics it uses (inventory.md, skills.md, stats.md), or for any time of day (there is no clock; a rest costs supplies or gold, never time).

- **Beds.** A Bed (`bed.tscn`) is right-click only: Sleep (`SleepInteraction`) logs why it can't (`Rest.sleep_blocked`) or opens the NightScreen. `kind` is `"camp"` (a bedroll) or `"inn"`; `price` is the gold an inn bed costs.
- **The night screen.** One row per living member, each with a job picker showing the odds of its roll (`Night.odds`, from `SuccessRoll.chances`; "can't" when the skill can't be used), then Sleep or Cancel. A fight starting closes it.
- **Jobs** (`Night`, GURPS-shaped):
  - **Sleep:** FP back whole. HP back as the bed's share of the maximum (`BED_SHARE`: camp 0.5, hungry 0.25, inn 0.75), plus an HT roll: made, another `RECOVERY_SHARE` (0.25); critical, everything missing.
  - **Tend wounds** (Medicine): made, every sleeper's HT roll is at +`TEND_BONUS` (2); critical, twice that; critical failure, minus it. With several tending, the best result counts.
  - **Cook** (Survival, camp with supplies only): made, the party is fed (`Rest.FED_FLAG`).
  - **Keep watch** (Perception, camp only): only matters when an ambush is coming.
  - A member who works takes half the bed's share, no HT roll, and half their missing FP.
  - The Downed can only sleep (`Night.offered_to`).
- **Fed.** The flag is eaten at the start of the party's next fight (`Rest.eat_before`, from `CombatManager.combat_started` in rest_key.gd): Well Fed (HT +1, Will +1, 10 turns) on every party member in it. A fight with no party member in it leaves the meal waiting. The inn always serves the meal.
- **Inn:** an area (`world/inn.tscn`), entered by its door on the overworld (`Inn/Door` on the tile world). Beds cost 10 gold a night, the meal is served, it is never ambushed, and it can be slept in again. The street door is an AreaExit back to the overworld, arriving at the inn's door.
- **Camp:** R anywhere else, out of combat, in EXPLORATION or OVERWORLD. `plan_camp()` spends one Camp Supplies if there is one, asks the world being left for an ambush (`rest_ambush()`, duck-typed), writes `CAMP_FLAG`, and remembers where each member stood. The screen goes black and the camp area loads. Arriving takes no rest: the night is slept at a bedroll, once per camp. Without supplies the night is hungry (the hungry share, and sleepers get at most half their FP maximum back).
- **Ambush at camp:** if the plan carries one, the night is rolled with it coming. A made watch roll spots it: nothing is restored, the fight comes (`Camp.ambush_now`), and once it is won the night can be slept again (`rested` stays false). Unspotted, the night is cut short (`INTERRUPTED_SHARE`, half of everything), the fight comes after, and the camp is spent. Either way the party stays at camp after.
- **Break camp:** R at camp, slept or not (refused in combat). Leaving unslept still costs the supplies spent, and the camp's ambush never comes. Refused too while an ambush is walking in (`OverworldEncounters.pending()`), which also refuses a second night in that window. Back to the area camp was made in (the overworld if that is unknown), each member where they stood.
- **A whole night** (not spotted, not cut short) repopulates the overworld (`OverworldEncounters.clear_all()`) and fills every unfielded, living demon.
- The dead (`has_died`) are not touched.

## State it owns (source of truth)
| State | Where (file:line) | Persisted? (save key) |
|---|---|---|
| The camp under way: `{from, supplied, ambush, rested}` | rest.gd `CAMP_FLAG` | yes, flag `rest/camp` |
| The meal waiting for the next fight | rest.gd `FED_FLAG` | yes, flag `rest/fed` |
| How many whole nights have been slept (a merchant restocks after one, shop.md) | rest.gd `NIGHTS_FLAG`, raised in `sleep` | yes, flag `rest/nights` |
| Where each member stood when camp was made | rest.gd `_stood` | no (REST-4) |
| The jobs picked for a night | night.gd `jobs` | no (lives as long as the screen) |

Supplies are ordinary items in `PartyManager.inventory`; gold is CurrencyManager's; pools are the units'. A pending camp ambush is the encounters' own flag (`OverworldEncounters.PENDING_FLAG`).

## Derived / cached state
- None beyond the above.

## Public surface
- **Rest:** `rest_key()`, `plan_camp()`, `make_camp()`, `break_camp()`, `camp()`, `blocked_reason()`, `sleep_blocked(bed)`, `night_in(bed)`, `sleep(bed, night, rng)`, `eat_before(turn_order)`, `has_supplies()`, `supplies_count()`.
- **Night:** `offered()`, `offered_to(unit)`, `job_of(unit)`, `recovery_target(unit, tend_bonus)`, `jobs`, `skill_of(unit, job)`, `odds(unit, job)`, `resolve(rng) -> {spotted, interrupted, fed, lines}`.
- **NightScreen:** `begin(bed) -> bool`.
- **Camp:** `ambush_now(ambush)`.
- **Calls out to a world:** `rest_ambush() -> Dictionary` (`{group, district}` or `{}`) on the world being left, if it has one (overworld.gd).
- **Read by Shop:** `NIGHTS_FLAG`, so a merchant restocks after a whole night (shop.md `Shop.current`).
- **Signals:** none. Results go to the SystemLog.

## Depends on
- `CombatManager.any_combat_running()`, `combat_started`; `GameMode.current_mode()`; `UIStack`.
- `WorldManager.travel_area`, `behind_black`, `load_area`, `current_world`, `current_area`; `AreaDatabase.find`.
- `FlagManager` (`CAMP_FLAG`, `FED_FLAG`, and `PENDING_FLAG` for the ambush).
- BattleField (`_start_pending`, `_won`), which Camp extends. InteractableProp and InteractionOption, which Bed and SleepInteraction extend.
- `SkillCalculator.get_skill_level`, `SuccessRoll.roll_vs` / `chances`; `Unit.heal`, `restore_pool`, `apply_status`.
- `CurrencyManager.has_gold`, `spend_gold`.
- `PartyManager.members`, `PartyManager.inventory` (`has`, `consume`, `items`).
- `DemonRoster.all_owned()`, `is_fielded()`, `OwnedDemon.fill_pools()`.
- `OverworldEncounters.clear_all()`, and `pick_fight()` through the overworld's `rest_ambush`.
- StartingParty gives 3 Camp Supplies (`STARTING_COUNT`, starting_party.gd), as part of giving every item in `data/items/`.

## Assumptions and invariants
- A night is party-wide: every living member in `PartyManager.members`, whichever group or world it is in.
- R is read as a physical key (like the hotbar's F), not an InputMap action, so it can't be rebound.
- One camp scene for every place camp is made; one inn.

## Lifecycle
RestKey lives as long as MainRoot. A NightScreen lives from Sleep until Sleep, Cancel, Escape or a fight, on a CanvasLayer under its bed. A camp lasts from `plan_camp` to `break_camp`; a load or Retry at camp comes back to it through the flag (a pending ambush is started again).

## Known issues
| # | Issue | Evidence (file:line) | Status |
|---|---|---|---|
| REST-1 | Feedback is the SystemLog only; there is no other sign a night was slept. | rest.gd `sleep` | NEW |
| REST-2 | ~~Supplies can only be got from the starting gift; nothing sells or drops them yet.~~ SOLVED: the townsperson sells them (data/shops/townsperson.tres, shop.md). | starting_party.gd | FIXED |
| REST-3 | Camp made from an exploration area is never ambushed: only the overworld has `rest_ambush()`. | rest.gd `plan_camp` | NEW |
| REST-4 | Where members stood is not saved; a load at camp breaks it to the area's ordinary arrival point. | rest.gd `_stood` | NEW |
| REST-5 | A bed is right-click Sleep only; a left-click on it does nothing. | bed.gd | NEW |
| REST-6 | The inn is a grey-box: proto blocks, no innkeeper. On the tile world its door looks like any other. | world/inn.tscn | NEW |
| REST-7 | A made watch roll restores nothing before the fight, so the party meets it weaker than after an unspotted night; its only payoff is the night after. No surprise or first-turn edge yet. | night.gd `resolve` | NEW |

## Tests
- test_a_rest_restores_the_party.gd (an inn bed is paid for, gives back at least its share, picks up the Downed, serves the meal, clears counts, and is refused without gold; a bedroll needs a camp; a hungry night gives back at least a quarter, and a worker less with no HT roll; one night per camp; with supplies one is spent and the night gives back at least half).
- test_a_random_encounter_is_fought.gd `_camp` (arriving takes no rest; a bedroll night with nobody on watch is cut short, then the ambush spawns there; won, the party stays at camp with nothing pending).
