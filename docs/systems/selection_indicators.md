# Selection & indicators

**Files:**
- `systems/selection_system/`: selection_manager.gd (362), drag_select_box.gd (142).
- `systems/indicator_system/`:
  - indicator_base.gd (live/draw contract + line meshes only)
  - ground_click_target.gd (ClickRouter: the one Cursor, the one Aim, the draw loop)
  - movement_indicator.gd (649)
  - seeking_indicator.gd (148)
  - area_indicator.gd (132)
  - aerial_area_indicator.gd (131)
  - line_of_sight_indicator.gd (107)
  - jump_indicator.gd (72)
  - hit_chance_indicator.gd — serves `hit_chance` (idle and aiming intents): "NN%" beside the cursor over a unit the click would attack with a to-hit roll, from `Unit.hit_chance`, plus one line per resistible status the ability applies ("Sleep NN%" = hit chance × `status_land_chance`). Its Label is TacticalUI/HitChanceLabel in MainRoot, styled there (uncommitted)
  - alignment_grid.gd (62)
- `systems/interaction_system/`: cursor.gd (Cursor: what the mouse is over this frame), aim.gd (Aim: what the player is aiming, built from the Cursor).
- Scene nodes: MainRoot.tscn:82-108. The Indicators parent holds UnitAimFacing, Movement, LineOfSight, Jump, Area, AerialArea, VisionCones (sight.md), Seeking, HitChance and NavDebugOverlay.

**Autoloads owned:** SelectionManager (project.godot autoload list, first entry).

## Purpose
- **SelectionManager** holds which player units are selected.
- **DragSelectBox** turns a mouse rectangle into a select() call. It draws only when `box_select` (Alt) is held at the press (2026-11-17; before, any left drag was a box). Shift (`select_additive`) still adds. Alt is also `highlight_interactables` by default (interaction.md), so holding it to box-select also lights what can be used, as in BG3.
- **Hold-to-move** (owner: ClickRouter, `_can_hold_move` / `_hold_move_tick`), as in Baldur's Gate 3: a left press on bare ground with nothing armed (idle intent, not a unit, interactable or movable prop, no Alt), held `HOLD_MOVE_AFTER` 0.25 s or dragged past `CLICK_DRAG_THRESHOLD`, sends the selection to the cursor's ground point through `command_move`, again every `HOLD_MOVE_EVERY` 0.1 s that the point has moved `HOLD_MOVE_STEP` 0.15 m, until release; the release is then no click. Each unit sent is marked `UnitLocomotion.held` (`_set_held`, kept in `_held_units`) before its order, so held orders steer it rather than end with a stop; `_end_hold_move` clears it, and the last point becomes an ordinary end (unit.md, Locomotion). Out of combat only: if any unit it would send is in a fight, the press stays a click. It ends when the intent stops being idle.
- **ClickRouter** (ground_click_target.gd) decides what a world click *means* through a stack of intents: idle, locked, aiming, pushed. It also switches indicators live or off.
- **Mouse ray past units and faded walls** (owner: ClickRouter, `_raycast_past_units`): the ground ray is re-cast past each Unit it meets, and past any wall the camera has faded out of the way (in `WallCutaway.SEE_THROUGH`, see camera.md), so a click lands on the floor or unit the player sees behind it (2026-12-01).
- **ClickRouter owns "where is the player aiming".** Each frame, in `_process`:
  1. derive the intent; on change `_apply_intent` + `intent_changed`;
  2. `cursor = resolve_cursor(intent)`: the one raycast for ground/unit/interactable, plus the Ctrl height drag (holds the ground point only when `intent.drags_height()`, height snapped to 0.25 m);
  3. `intent.steer(router, cursor)`: AimingIntent writes `AbilityManager.set_aim_height_override` (its only writer), IdleIntent sets fliers' altitude;
  4. `aim = Aim.build(cursor, intent)`: caster = `ClickRouter.active_unit()`, point = `targeting.resolve_target_point(ground)`, hostile;
  5. `draw(aim)` on every live intent-driven indicator.
  Clicks re-resolve the cursor in `_unhandled_input` (input runs before process).
- **A throw is aimed with its arc** (2026-12-09): `ThrowAbility.indicator_ids()` swaps `line_of_sight` for `flight`, and `JumpIndicator` draws `ThrowAbility.flight_path(thrower, target)`: the curve `fly_to` lets the thing go on (`MovableProp.launch_point` from `flight_start` up to the point it meets the target, `flight_via`; what happens after the hit, the drop, is not drawn, 2026-12-10), swept piece by piece against the world and cut at the first hit (2026-12-10: a ball the size of the thing, `ThrowAbility._swept_radius`, the larger of its half-width and half-height since it tumbles, riding the curve on its base; 0.1 m for an item out of the hand; Godot's `cast_motion`). The same sweep is the throw's rule: its targeting holds a `ThrowPath` (`AbilityTargeting.shot`), so a throw drawn stopped is refused as BLOCKED and a lob over a low wall the straight eye line would refuse is allowed. Red when the throw is refused or the curve stops more than `FLIGHT_STOP_SLACK` (0.6 m) short of the aim point, the out-of-reach colour beyond range. A thrown living unit is drawn on its scripted arc. A thrown potion keeps its blast ring from `AreaIndicator`, which leaves its own straight aim line out for any ability that asks for `flight`. Limits: the ball is taller than a wide flat prop, so such a prop is refused under a beam it would in truth clear; after the first impact the flight is physics and nothing is drawn; a thrown living unit keeps the straight-line rule. The trace owner is the ability, not the indicator. **A bow's aim line is its arc**: `LineOfSightIndicator` draws `targeting.shot.points()` when the targeting has a shot (combat.md, `ArcShot`). Tests: `tests/project/test_a_throw_shows_the_arc_it_flies.gd`, `tests/project/test_shots_and_throws_fly_their_own_path.gd`.
- **Indicators only draw.** No raycasts, no mouse/Ctrl reads, no validity rules of their own. Colours come from `targeting.check()` (a Reach: OK / OUT_OF_RANGE / BLOCKED / INVALID; `is_valid_target` is `check() == OK`); the movement path from `Unit.preview_route()`, which mirrors `move_to`'s ladder/flight/query order.
- Before 2026-11-04 each indicator raycast for itself through a shared static cache, the Ctrl-held point was a static written by whichever live indicator ran first, and range/LoS colour rules were copied per indicator: three owners of the aim, which is why the movement preview kept old behaviour after the targeting change.

None of these validate or execute actions. Execution goes to CombatManager, AbilityManager and the unit's own commands (combat.md, abilities.md).

## State it owns (source of truth)
| State | Where (file:line) | Persisted? (save key) |
|---|---|---|
| `selected_units: Array[Unit]` | selection_manager.gd:19 | No |
| ClickRouter intent stack (pushed intents over a derived base intent) | ground_click_target.gd:129-153 | No |
| ClickRouter `_last` applied intent | ground_click_target.gd:113, 161-162 | No |
| Each indicator's live flag and owned meshes | indicator_base.gd | No |
| This frame's `cursor` / `aim`, and `_held_ground` (Ctrl drag) | ground_click_target.gd | No |

## Derived / cached state
- **Movement preview cache.** `_preview_*` on UnitMovement: the find_path answer keyed by start cell, destination cell and flying. It is not invalidated when other units move, so the preview can be stale until the cursor or unit changes cell; `move_to` always searches fresh.
- **Active unit.** `ClickRouter.active_unit()` reads PlayerInteractionState and drops units outside the focused world; it is `Aim.caster`.
- **The selection array itself.** It is emitted by reference on every selection_changed, so listeners hold the live array, not a copy (selection_manager.gd:17, 94-96).

## Public surface
- **Calls in**
  - **SelectionManager:**
    - select (selection_manager.gd:53-69) keeps player-controlled units only.
    - add (76-83), deselect (86-91), deselect_all (94-96).
    - Callers:
      - DragSelectBox (drag_select_box.gd:126-142)
      - UnitPortrait (unit_portrait.gd:139-164)
      - WorldManager._leave_focused (world_manager.gd:379)
      - unit_death.gd:74-75
  - **ClickRouter:** intent() (129-139), push_intent / pop_intent (144-153) from DebugSpawner (debug_spawner.gd:60, 69) and ability arming, click_unit (239-260), use_ground_targeted (267-284), command_move (305-337).
  - **Indicators:** set_live, hide_visuals, serves and draw(aim), driven by ClickRouter (`_apply_intent` for live, `_process` for draw) through the `indicators` group. The nav overlay serves `""` and keeps its own `_process`; the nav overlay reads `router.cursor`.
- **Signals out**
  - SelectionManager.selection_changed goes to AbilityHotbar (ability_hotbar.gd:55-62) and others.
  - A non-additive select() of a unit that is already in a group still emits: dropping the others is a change. Before this, the hotbar stayed on whichever unit was first.
- **Signals in**
  - SelectionManager listens to CombatManager.turn_started, world-scoped (selection_manager.gd:43-47).
  - ClickRouter listens to WorldManager.world_focused, which resets `_last` (ground_click_target.gd:113, 161-162).

## Depends on
- WorldManager:
  - `focused_camera` is used by the drag box (drag_select_box.gd:91).
  - `context()` is used for world filtering (drag_select_box.gd:97-106; indicator_base.gd:242; selection_manager.gd:44).
- CameraDirector.has_control gates the drag box (drag_select_box.gd:51).
- PlayerInteractionState.get_active_unit (ClickRouter.active_unit).
- NavigationGrid.update_occupancy and FormationPlanner for group moves (ground_click_target.gd:305-337).

## Assumptions and invariants
- **Indicators, ClickRouter and DragSelectBox are attention nodes.** WorldManager reparents them into the focused world's viewport (main_root.gd:41-44; world_manager.gd:230-239). They only ever raycast and render in *one* world: the focused one. This is a deliberate "one focused world" assumption, and it still holds, because only one world is on screen.
- **ClickRouter sets process_priority -10** so it runs before nodes that read its cursor (nav overlay). Intent-driven indicators no longer process; the router draws them after the intent is applied.
- **Freed selection entries are not cleaned up proactively.**
  - Only `_clear_all_except` filters freed entries (selection_manager.gd:347-362), and only when the next select or deselect happens.
  - Only unit_death removes a unit (unit_death.gd:74-75). Despawn, `_disembody` (world_manager.gd:410-427) and the debug-panel removal (debug_spawn_panel.gd:146-151) leave dangling entries.
  - Every reader must guard with is_instance_valid. Readers that do:
    - area_exit.gd:84
    - player_interaction_state.gd:70-72
    - ground_click_target.gd:308
- **Weapon-set swap (F) is handled here, not by the router** (`selection_manager.gd:217-221,239-245`): weapon sets were built with the dock hotbar and the key went where the selected units are (f31df5fe). Tab cycling is also here (`:223-231`).
- Router cites at HEAD: intent `ground_click_target.gd:256-280`, world focus `:288-289`, `click_unit` `:866-902`, `use_ground_targeted` `:909-933`. Not described above: `click_feedback.gd`, `aoe_shell.gd` + shader, `cone_indicator.gd`, `hit_chance_indicator.gd`, `indicator_palette.gd`, `ClickAnswer` and the context cursor, the latched height plane and Ctrl-wheel, the arc cursor, press/release clicks, body-sized pick areas (8cdf7f8e), the pre-combat selection snapshot and restore, and the "selection never empty" rule (c4d350c7).
- Cone preview: `cone_indicator.gd` passes `ConeTargeting.shape()` to `AoeShell.show_cone(shape)`, which shows `ConeShape.mesh()` in `ConeShape.frame()` and rebuilds the mesh only when `mesh_key()` (length, radius, drop, pitch) changes. The shell's floor cut line so starts at the caster's feet on a level aim.
- **The selection is world-agnostic storage.** Nothing stops it from holding units in a non-focused world. The turn hook filters (selection_manager.gd:64-72), and travel empties it (world_manager.gd:379).

## Lifecycle
- **Boot.** The SelectionManager autoload has an empty selection. Indicators and ClickRouter are MainRoot nodes. They are registered as attention nodes in main_root.gd:41-44 and move into each focused world's viewport.
- **Travel and world switch.** `_leave_focused` calls deselect_all (world_manager.gd:379). The attention nodes are reparented (world_manager.gd:230-239). ClickRouter's `_last` resets on world_focused (ground_click_target.gd:161-162).
- **Load.** `_tear_down_worlds` → `_leave_focused` → deselect_all (world_manager.gd:343-353, 375-381). The units are then freed by `_disembody`, after the selection is already empty, so this path is safe.
- **Combat.** A turn starting in the focused world selects the acting unit (selection_manager.gd:64-72). Turns elsewhere leave the selection alone.
- **Dialogue and cutscene.** The drag box is off when CameraDirector lacks control (drag_select_box.gd:51). The indicators follow ClickRouter's intent.
- **New game and save.** Nothing is saved, and nothing is reset beyond what travel does.

## Known issues
| # | Issue | Evidence (file:line) | Status |
|---|---|---|---|
| 1 | IdleIntent.flying_units_for_altitude (moved from movement_indicator) guards each selected unit with is_instance_valid before `is_flying()`. | idle_intent.gd | FIXED |
| 2 | AbilityHotbar's refresh passes each selected entry to a typed `_in_view(candidate: Unit)`, which errors on a freed one. This is the same root cause as issue 1. | ui/hotbar/dock.gd (was ability_hotbar.gd:163-164, file gone; ui scope to confirm) | NEW |
| 3 | Root cause of issues 1 and 2: the selection is never pruned when a unit leaves the tree. Only the next select or deselect filters it. | selection_manager.gd:347-362; unit_death.gd:75 | CONFIRMED; review 11-15: still open, see ABIL-10 |
| 4 | (was: static `_raycast_cache` shared across worlds) | removed with the cache 2026-11-04 | FIXED |
| 5 | deselect_all emits selection_changed even when nothing was selected, so listeners re-run on every travel. | selection_manager.gd:342-344 | NEW (minor); review 11-15: still open, see ABIL-19 |

### Review 2026-11-15 (HEAD 14cb4ad9)
| id | Issue | Evidence | Cause | Sustainable fix | Root | Size | Status |
|---|---|---|---|---|---|---|---|
| ABIL-10 | Selection and indicators hold units that can be freed (a dismissed summon, an unloaded area); the next `_clear_all_except` touches the freed instance. `drag_select_box`, `click_feedback._held` and `seeking_indicator._last_query_unit` also cache units | `selection_manager.gd:347-362`; `drag_select_box.gd:119-121,129-130`; `click_feedback.gd:89`; `seeking_indicator.gd:45-49` | Nothing removes a unit from `selected_units` when it leaves the tree; death is covered (`unit_death.gd:75`), a free without death is not. | `select()` connects the unit's `tree_exiting` to `deselect` (the pre-combat snapshot does the same); other holders listen to `selection_changed` instead of caching. | R5 | S | KNOWN (#3): see row 3 above |
| ABIL-11 | Weapon-set swap input (F key) lives in SelectionManager, a second input handler for unit commands with its own gating | `selection_manager.gd:217-221,239-245` | Weapon sets (BG3-style) were built with the dock hotbar (f31df5fe) and the key went where the selected units were. | If it moves, unit-command keys go through the router's intent (`IdleIntent` handles F, `AimingIntent` ignores or disarms first). | - | S | INTENTIONAL; document why: weapon sets and the dock hotbar built together, F swap beside the selection (f31df5fe) |
| ABIL-14 | "Who does this ability catch" is answered by type tests and duck-typed field probes in the indicators; the union across effects can differ from what each effect applies | `indicator_base.gd:106-119`; `aerial_area_indicator.gd:75-79`; `hit_chance_indicator.gd:67`; `line_of_sight_indicator.gd:57,90`; `ability.gd:243`; `area_indicator.gd:87-104` | The indicators were written against the effect and targeting classes as they existed, and each new class added a test instead of a virtual. | Virtuals on the model: `AbilityEffect.catches(caster, unit)`, `AbilityTargeting.sight_mask()`, `Ability.preview_shape()`; indicators stop importing effect classes. | R8, R4 | M | BUG (latent: a new effect or targeting class is silently drawn wrong) |
| ABIL-19 | `deselect_all` can leave nobody selected (and always emits `selection_changed`) | `ground_click_target.gd:781-782`; `selection_manager.gd:342-344` | The "selection never empty" rule (c4d350c7) is enforced in the click and box paths only, not in `SelectionManager`. | Decide the rule in `SelectionManager`: either `deselect_all` is the one documented exception, or it reselects the leader. | - | S | DECISION NEEDED: the selection-never-empty rule (c4d350c7) says selection is never empty; is this path the deliberate exception? |
| ABIL-20 | `alignment_grid.gd` (62 lines) is a UI Control for demon alignment, not a world indicator, and sits in `systems/indicator_system/` | `systems/indicator_system/alignment_grid.gd` | Placed beside the indicators when written. | Move under `ui/` or the demon system and drop it from this doc's file list. | - | S | LEFTOVER |
| ABIL-D | Doc text was behind the code (file sizes, selection cites, router cites, hotbar file renamed, undocumented mechanics) | rows and bullets edited in place | | | - | S | DOC DRIFT; fixed in doc |

## Tests
- tests/combat/test_selection_is_a_node.gd
- tests/interaction/test_intent_has_one_owner.gd (ClickRouter intent stack; router moves before the indicator it lit is drawn, same frame)
- tests/interaction/test_height_drag_holds_ground.gd (Ctrl hold only for intents that drag height; release frees it)
- tests/world/test_avatar_indicator_faces_camera.gd
- tests/world/test_attention.gd (attention-node reparenting)

Gaps: no test frees a selected unit outside the death path (issues 1-3), and nothing covers the individual indicators.
