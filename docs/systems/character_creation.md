# Character Creation

**Files:** `systems/character_creation_system/character_creation.gd` and `.tscn` (the screen), `creation_stage.gd` and `.tscn` (the person on their set), `point_buy_table.gd`, `point_buy_row.tscn`; `mockup/wizard_theme.tres` is the screen's theme, `mockup/wizard_mockup.*` an unwired level-up mockup; data `data/character_creation/attribute_costs.tres`, `skill_costs.tres`, the people in `data/characters/`.
**Autoloads owned:** none (UIScreen node `CharacterCreation` under MainRoot CanvasLayer, MainRoot.tscn:414-418)

## Purpose
Builds the player's character: attributes and skills bought from cost tables, a body and face, a portrait, a name. Hands a `PartyMemberData` to PartyManager as the pending leader and travels to the start area. It does NOT spawn the unit (`StartingParty` does) or persist anything itself. It also has a level-up mode (see Progression).

## Layout
As Baldur's Gate 3's creator, read from its own layout files (2026-12-28). The person stands in the middle all the time (`CreationStage`) and three pages pass over them, sliding in from their side in 0.6 s:
- **Abilities**: tab column and panel on the left, a summary of the build on the right, the whole figure.
- **Appearance**: panel on the right with its tabs at the edge (General: male or female, body type and face; Facial Hair, for men; Portrait), camera close on the face (picking male or female, or a body type, shows the whole figure; picking a face or another tab goes back to it).
- **Naming**: the name.
The buttons between pages are bottom centre, with a line over them saying what is missing: PROCEED waits for every point to be spent, VENTURE FORTH for the name too. The X top right goes back to the title, or cancels a level-up. Level-up shows the abilities page only.

- **A new choice** is a new child of `%Tabs` or `%Looks` in the scene; the tab columns are filled from their children.
- **Who can be picked**: `male_looks` and `female_looks` on the screen, `CharacterPreset`s. The first male one is who a new character starts as.
- **Body type** (2026-12-28): slim, regular or athletic, no sliders; any face with any of them, same height, and face and neck never change. Until one is picked a face wears its own; a picked one stays when the face changes. `CharacterPreset.in_physique` gives the face's preset in that type, and that is the `look` that travels, so saves, corpses and armour need nothing more. A button is dim where the body's files are missing.
- **Beards**: `facial_hairs` on the screen, `BeardStyle`s (unit.md). The colour is the wearer's own. It travels as `PartyMemberData.facial_hair`, saved as `facial_hair_path`.
- **Hair**: `hairs` on the screen, `HairStyle`s (unit.md), for every face. Until one is picked a face wears its own; a picked one stays when the face changes. It travels as `PartyMemberData.hair`, saved as `hair_path`.
- **Colours**: `hair_colours` (for hair, brows and beards, each its own choice) and `eye_colours` on the screen, swatches under the Hair, Facial Hair and General tabs. "Their own" goes back to the face's; brows and beard are the same as the hair until they have their own. They stay when the face changes and travel as `PartyMemberData.colours` (unit.md).
- **Portrait**: `CreationStage` takes a picture of the person whenever they have stood still in a new look for a moment (`portrait_after`), from the front however they are turned: for one frame the lights go round to their front and the screen keeps its last picture. It is the first choice on the Portrait tab and the portrait unless another is picked. Being no file, it travels in the save as WebP (`PartyMemberData.picture_of`, saved as `portrait_picture`). The person's lights must stay on the unit layer, or the portrait camera does not have them.
- **Skin colour**: the choices are `SkinColours.choices` (`data/characters/skin/skin_colours.tres`); "Their own" is the skin as scanned. How it keeps the skin's texture: unit.md.
- **The choice travels** as `PartyMemberData.look` to `Character.look`, saved by path (`look_path`). `Character.worn_look()` is what a body is made from: the chosen look, else the definition's. Corpses remember it (`Corpse._look`).
- **The portrait** is the face's own unless a picture is picked from `assets/portraits/`; choosing another face drops the picked one.
- **CreationStage** has a 3D world of its own: a run of the shelter kit's hall wall, a floor and six lights. The person's lights reach only `Unit.RENDER_LAYER` (the key also the floor, for the shadow); the wall has its own. Drag turns the person, the wheel moves between the two views. Bodies load on another thread (about 1.3 s for the first), are kept while the screen is open, and all go when it closes. About 2.8 ms a frame at 1080p on the RX 5700 XT. Its camera has Emberlight's `OWN_LIGHT_LAYER` (emberlight.md).

## State it owns (source of truth)
| State | Where (file:line) | Persisted? (save key) |
|---|---|---|
| Attribute values, skill values, chosen look, picked portrait, open page | character_creation.gd | No (screen-local) |
| Cost tables (min/max/default/pool, cost dict) | point_buy_table.gd:21-28; data/character_creation/*.tres | Content |
| Built leader record (handoff) | written to PartyManager.pending_leader (character_creation.gd:450; party_manager.gd:88) | No - consumed by StartingParty (:687 sets it), then persisted as the leader's party data by the party system |

## Derived / cached state
- Remaining points / affordability computed from tables (character_creation.gd:164-171 and the cost rows); attribute rows from `StatDatabase.get_bought()`; derived-stat preview via `StatDatabase.value_of` (`_preview_value`); the record carries a `stats` dict.
- Skill rows built once from SkillDatabase in `_ready` (:164-171); portrait grid built once from disk (:177, :538-564).
- `PartyManager.pending_leader` is a cache between this screen and `StartingParty.bootstrap` (starting_party.gd:52-54).

## Public surface
- **Calls in**: main_menu.gd:85-89 Start -> `SaveManager.new_game()` then push `character_creation`; `reset()` (character_creation.gd:202-227) from visibility_changed and SaveManager.new_game_started (:190-191); tests call `reset()` (tests/world/test_a_new_game_is_new.gd:358-359).
- **Signals out**: none.
- **Signals in**: `visibility_changed` (:157), `SaveManager.new_game_started` (:190-191).

## Depends on
- SkillDatabase (character_creation.gd:144-146), StatDatabase (stats.md), PartyManager.pending_leader (:687), WorldManager.travel_area (:693), SaveManager signal (:190-191), UIStack back to main_menu (:793-800), DirAccess on `res://assets/portraits/` (:538-564).
- GameMode reports CHARACTER_CREATION while the screen is open (group `character_creation` :156; game_mode.gd:137-138, :159-161).

## Assumptions and invariants
- Confirm requires exactly 0 points remaining (point_buy_table.gd:49-54; character_creation.gd:366-378).
- Every purchasable value has a cost entry; missing keys cost 0 (point_buy_table.gd:31-32) - issue 2.
- The start area is the `start_area` var, `&"shelter_b7"`, the shelter floor with the player's room (character_creation.gd:104, travelled to at :693; 2026-12-01, before that `goblin_quarry`). The recorded demos in tools/ set it to `&"goblin_quarry"` before confirming, because their scripts are written against the quarry. `pending_leader` is consumed by `StartingParty.bootstrap` (starting_party.gd:52-54), called from four area scripts (areas_bootstrap.md, WLD-13) - hard-coded single-start assumption (review 11-15 corrected this from test_arena).
- The PC uses `player_character.tres` and a fixed ability list (character_creation.gd:643, :665-669).
- Skill `levels_purchased = relative + 1` (character_creation.gd:684) must match SkillDatabase's level convention.

## Lifecycle
- Screen exists for the whole session under MainRoot; reset each time it becomes visible and on new_game_started.
- **New game**: main menu -> SaveManager.new_game (clears pending_leader, save_manager.gd:605; emits new_game_started :637) -> screen. Back returns to main menu (:788-795).
- **Confirm** (character_creation.gd:624-695):
  1. build PartyMemberData from attribute/skill values and portrait;
  2. attach hard-coded definition (:643) and abilities (:665-669);
  3. skills as `levels_purchased = relative + 1` (:684);
  4. `PartyManager.pending_leader = record` (:687);
  5. `WorldManager.travel_area(start_area)` (:693, shelter_b7 by default); StartingParty consumes it (starting_party.gd:52-54).
- **Shortcuts**: auto-fill (:463-481) and debug quick create (:97-98, :499-504).
- **Debug start-area picker** (2026-12-20): `%StartAreaPicker`, an OptionButton in the DEBUG box (debug builds only), sets `start_area` from `DEBUG_START_AREAS` (shelter, the quarry or the shelter kit's test level), so BEGIN ADVENTURE or QUICK CREATE lands a new game straight in the quarry. Untouched, it leaves `start_area` alone, so the demos that set it still work.
- **Save / load**: nothing saved here; a load before StartingParty consumes pending_leader leaves it dangling until next new_game.
- **Combat / dialogue / cutscene**: not reachable (blocks_input_below, closes_on_cancel=false, MainRoot.tscn:414-418).

## Known issues
| # | Issue | Evidence (file:line) | Status |
|---|---|---|---|
| 1 | Start area hard-coded to `&"test_arena"`; pending_leader only consumed there, so changing the start area silently drops the created character. | character_creation.gd:104, :693; starting_party.gd:52-54; party_manager.gd:88 | NEW; review 11-15: risk reduced, still open: the start area is now `goblin_quarry` and `pending_leader` is consumed by StartingParty (world scope), not by one area; the start area is still a literal in a UI screen, see DLG-26 |
| 2 | `cost_for` returns 0 for values missing from the table - a gap in the .tres makes that step free instead of failing. | point_buy_table.gd:31-32 | NEW |
| 3 | Portrait pictures are listed with DirAccess, so an export may show none. The face's own portrait stands in (2026-12-28), so a new game no longer depends on it. | character_creation.gd `_build_portrait_grid` | OPEN, minor; see DLG-21 |
| 4 | Dead guard `if SaveManager.has_signal("new_game_started")` - the signal exists. | character_creation.gd:190, :348; save_manager.gd:106 | NEW (cosmetic); review 11-15: still open |
| 5 | Hard-coded definition and ability list for the PC. | character_creation.gd:643, :665-669 | NEW; review 11-15: still open, see DLG-26 |
| 6 | Level-up wizard is a static mockup, not wired. | mockup/wizard_mockup.gd | NEW (scope note); review 11-15: obsolete, level-up now exists (character_creation.gd:51-62, :312-323, :697-741), opened from party_overview.gd:454 via `Progression.open_level_up`; the mockup is still unwired |
| 7 | The people to pick from are the same ones the shelter's residents and crowds wear, so the player can meet their own face. | data/characters/ (`anyone`, `any_man`, `townsperson`) | OPEN: needs more heads |
| 8 | The portrait was the face's own picture, whatever was chosen. | creation_stage.gd `_take_portrait` | FIXED 2026-12-28 |
| 9 | Skin tone multiplied the colour, which tinted lips, redness and pores along with the skin; refused by the user. | skin_colours.gd, skin.gdshader | FIXED 2026-12-28 |
| 11 | The women's regular and athletic bodies were hard to tell apart, and all the women too broad. Shoulders narrowed and the three types drawn apart; everyone rebuilt. | reports/body_lab/bodyshape/settings | FIXED 2026-12-29 |
| 10 | Lips, ears, flush and palms follow the skin colour by one measured average (two dark people, five light), in a straight line between light and dark; nobody can choose them, and soles do not follow at all. Wanted: a mask for each area (lips, flush, ears, palms and soles), each with its own colour rule. Makeup needs the same lip and cheek masks, so do both together. | skin_colours.gd, tone_map.py, skin.gdshader | OPEN, for later |

### Review 2026-11-15 (HEAD 14cb4ad9)
Progression has no doc of its own yet. It lives in `systems/progression_system/` (progression.gd 206, progression_table.gd 65), data `data/progression/progression.tres`, autoload `Progression` (project.godot:40), save key `progression`. It grants party XP and levels (progression.gd:83-111, from `UnitDefinition.level` via encounter.gd:600) and opens this screen in level-up mode through `Progression.open_level_up` (takes a Unit or a Character, called from party_overview.gd). Level-up works on the member's `Character`, so it runs on the overworld with no body; it refuses only while that member's own body is in a running fight. The Abilities tab also lists ADVANTAGES (2026-12-09): every advantage in `data/advantages` the member has below its `max_level`, one level per pick, written by `UnitAdvantages.set_level` on confirm. An advantage spends an ability pick; this is a placeholder rule until advantages get a cost of their own (owner: `character_creation.gd`, `_picked_advantages`). Character creation offers no advantages yet. Skills and attributes have no cap at level-up (2026-12-09, `LEVEL_UP_CAP` 99 in `_highest`): each +1 costs a plain point. Creation keeps the tables' caps (skills +8, attributes 18), since the tables have no price past them. The level-up mode reuses the point-buy rows (character_creation.gd:51-62, :312-323, :697-741); it was built that way at a first cut (acd94dff), and progression is paused. The rows DLG-22 to DLG-25 below cover progression.

| id | Issue | Evidence | Cause | Sustainable fix | Root | Size | Status |
|---|---|---|---|---|---|---|---|
| DLG-21 | The portrait grid lists source images and an export has only `*.png.import`, so it would be empty there. Since 2026-12-28 Confirm no longer needs a picked portrait. Unverified (no export run). | character_creation.gd:539-546, :586-589, :752-753, :175 | The grid lists the folder with DirAccess and `load(path)` on source files, so in an export it is empty and the auto-fill finds nothing. | Strip `.import` before the extension check (as the catalog's remap strip), or author a `PortraitSet` resource. Add an export smoke test. | R6 | S | BUG |
| DLG-22 | Level-up is a flag inside the creation screen with its own cost model: `_level_up_member != null` branches cost "1 per +1" in level-up and use the table in creation, `_spend_round_robin` is only right in creation mode, and `Progression.open_level_up` finds the screen by group and `has_method`. | character_creation.gd:205-219, :424-426, :439-441, :447-450, :582-584, :624-626, :794-796, :772-781, :156; progression.gd:163-167; game_mode.gd:137 | acd94dff reused the point-buy rows for level-up instead of making a second screen. | A `PointBuySession` (values, floors, pool, cost function) with two constructors; the screen renders a session and never asks which mode it is. | R7 | M | INTENTIONAL; document why: progression paused at a first cut (acd94dff) |
| DLG-23 | Level-up writes onto the member's Character in a fixed order: points are spent first (`:704`), then stats, and the new SkillInstance is parented to the screen for one line so `add_skill` can reparent it. A failure after the spend loses the points. Abilities are compared by `ability_name`. | character_creation.gd:704, :712-718, :734-735, :738, :699-701, :305; progression_table.gd:63 | Character has no `learn_skill` that makes the instance itself. | `Character.learn_skill(skill, levels)` creates the instance; apply the writes, then spend. | R5 | S | BUG (quick fix; commented as a workaround in the code) |
| DLG-24 | Progression reads create state: `member_id` mints a `persistent_id` on any Unit asked about and `_points_of` inserts an entry, via `has_unspent` called by stats_column.gd:108 for whatever unit the sheet shows. Opening the sheet on an enemy mints an id. | progression.gd:116-121, :153-156, :176-177; ui/stats_column.gd:108 | A query was written as a lookup-or-create. | `has_unspent` and `unspent` return zeros for a unit with no id; only `_grant_level_to_party` and `spend` create. | R4 | S | BUG (quick fix; comment at progression.gd:114-115) |
| DLG-25 | Who levels: members present at the moment of the level, nobody after. Unspent points are a running total, so a companion recruited at level 4 is three bundles behind for good, and the quest turn-in grants no XP. | progression.gd:100-111, :13-14, :83-92 | Points are granted by event to `PartyManager.everyone()` plus `fallen` at that instant, not derived from level. | Store only what was spent per member and derive available as `(level - joined_level_floor) * bundle - spent`; give `.dlg` an `xp <n>` effect word. | R2 | M | INTENTIONAL; document why: progression paused at a first cut (acd94dff); the header says "no back-pay yet" |
| DLG-26 | Chargen still hard-codes the start area, the body and the abilities. Row 1's risk is reduced (StartingParty consumes `pending_leader`), the dead guard remains. | character_creation.gd:104, :643, :665-669, :190, :348 | The demo start was fixed in code rather than data. | A `NewGameDefinition` resource read by `SaveManager.new_game`. | - | S | INTENTIONAL; document why: demo start fixed (f52cf9cb) |
| WLD-13 | same as DLG-26 (character_creation.md) | | | | R7 | | see areas_bootstrap.md |

## Tests
`test_a_new_game_is_new` (the form is blank on a second visit), `test_level_up` (level-up mode), `test_the_starting_party_has_bodies` (every face comes in every body type; a chosen look in another type is the body worn, and a save keeps it). Point-buy validity has none.
