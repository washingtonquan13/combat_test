# Detection

**Files:** `systems/detection_system/`:
- `detection_manager.gd` (374)
- `unit_awareness.gd` (77)

**Autoloads owned:** `DetectionManager` (project.godot:44)

## Purpose
Lets out-of-combat NPCs notice player-controlled units before anyone is hit. An observer either has spotted you or hasn't (UNAWARE/AWARE, as in BG3); there is no suspicious state and no hearing-driven investigation. Spotting needs range, the cone (or `proximity_radius`) and line of sight; then obscurity decides (BG3's three tiers, rolled in 3d6):
- not sneaking: spotted unless HEAVY;
- sneaking: HEAVY unseen; CLEAR or within `proximity_radius` spotted; LIGHT a Quick Contest of Stealth against Perception, once per 6 s round (`_spots`, `_wins_stealth_contest`, detection_manager.gd:215-265; the verdict is the static `sneaker_hides`, 256-265).

On AWARE of a hostile, the observer starts combat (`_react_to`, 332-349). While any fight runs, it also pulls nearby hostile latecomers into that fight within `HEARING_RADIUS` (144-183). It does NOT handle units leaving combat (Encounter disengage, encounter.gd:514-541), AI behaviour once combat starts (`ai.md`), or faction relations (`faction_relations.gd`, which it only reads through `is_hostile_to`).

## State it owns (source of truth)
| State | Where (file:line) | Persisted? (save key) |
|---|---|---|
| Per-unit awareness `state` (UNAWARE/AWARE) | unit_awareness.gd:17, 29 | no |
| `subject` (who is noticed) | unit_awareness.gd:31 | no |
| `last_known_position` | unit_awareness.gd:35 | no |
| `hidden_from` (sneakers who won this round's contest) | unit_awareness.gd:40 | no; cleared on `RoundClock.round_passed` for that world (detection_manager.gd:371-374) |
| `Unit.sneaking` | unit.gd (`is_sneaking()`) | no; set by the sneak toggle (`toggle_sneak`, X: `SelectionManager.toggle_selected_sneaking`, commandable units; in a fight it only stands a sneaking unit up); its setter emits `sneaking_changed`, on which UnitAnimator swaps the unit into its set's crouch (`LocomotionSet.sneak`) |
| Scan timer `_elapsed` | detection_manager.gd:58 | no |
| `enabled` toggle | detection_manager.gd:61 | no (tests disable it: ai_test_case.gd:85) |
| Tuning constants | detection_manager.gd:41-53 (listed below) | code |

The tuning constants are:
- `SCAN_INTERVAL` 0.2 (41)
- `HEARING_RADIUS` 22 (47), used only to pull latecomers into a running fight
- `OBSTRUCTION_MASK` (53)

Range, cone and near circle are per unit (`max_sight_range`, `vision_cone_degrees`, `proximity_radius`). The awareness object hangs off each unit as `Unit.awareness`.

## Derived / cached state
- None cached. Each scan re-reads `UnitQuery.living_units`, combat membership, and faction hostility (detection_manager.gd:91-127).
- Obscurity is read live from existing systems, nothing new is stored (`obscurity_at`, 300-306): HEAVY is a sight-blocking cloud at the point (`SurfaceManager.cloud_at`, lifted by `Shadows.LIFT`), LIGHT is `Shadows.is_shadowed` (sun shadow, darkness toward the sun, or another unit's shadow), else CLEAR. `obscurity_for` (313-324) lowers darkness and shadow one tier for an observer with Dark Vision; fog is unaffected.
- `hidden_from` caches a won contest for the rest of the round, so a sneaker in shadow is rolled against once per 6 s round, not once per 0.2 s sweep.

## Public surface
- **Calls in**
  - `scan()` runs from `_physics_process` every 0.2 s (detection_manager.gd:69-76, 4e171c70). Tests also call it directly. It returns at once while `CinematicDirector.is_active()` (detection_manager.gd:85-89): the ambush's units are walked into view by a cutscene and must not start the fight early (6f345c96), and the caller starts that fight itself once `play()` returns. The gate is deliberate, but it is global: it also stops `_draw_in_latecomers` and noticing in every world, not only the one playing the scene (C-5 below).
  - `obscurity_at(point, context, ignore)` (300) and `obscurity_for(observer, subject)` (313). The movement line (movement_indicator.gd `_pattern_at`) uses `obscurity_at` to dash LIGHT and HEAVY stretches, asking at ground level with the mover as `ignore`, the same question detection asks of a unit's feet.
  - `sneaker_hides(stealth, perception)` (256, static): the Quick Contest's verdict on two `SuccessRoll.roll_vs` results.
  - `UnitAwareness.is_aware_of(unit)` (unit_awareness.gd:66-67).
- **Signals out**
  - `awareness_changed(observer, subject, state)` (detection_manager.gd:56) has no listener in the UI. The sneak cones (sight.md, `vision_cones.gd`) draw what each NPC could see, not what it has noticed.
  - Two calls go out to CombatManager:
    - `start_combat_from_hostile_act` (349)
    - `add_unit_to_combat` (179)
- **Signals in**
  - `CombatManager.combat_ended_in_world` triggers `_on_combat_ended_in_world` (detection_manager.gd:65, 362). This resets every awareness in that world.
  - `RoundClock.round_passed(context)` triggers `_on_round_passed` (66, 371-374), clearing `hidden_from` in that world.

## Depends on
- `UnitQuery.living_units` (detection_manager.gd:91-127).
- CombatManager calls:
  - `any_combat_running` / `all_encounters` (95, 144-183)
  - `combat_running_in_world_of` (338)
  - `add_unit_to_combat` (179)
  - `start_combat_from_hostile_act` (349)
- `LineOfSight.has_clear_shot_from` raycast (224; line_of_sight.gd).
- `SuccessRoll` for the Stealth vs Perception Quick Contest (rolled at 245-247, judged by `sneaker_hides` at 256-265; success_roll.gd).
- Stealth skill via `_stealth_of` (289).
- `Shadows.is_shadowed` and `SurfaceManager.cloud_at` for obscurity (300-324).
- `Unit.visual_forward()` for the cone (273-283). Using it avoids the facing-offset gotcha.
- `Unit.is_hostile_to` (174, 333).

## Assumptions and invariants
- Only out-of-combat, non-player units observe (106-111). Only player-controlled units in the same world are subjects (116-125).
- The scan for an observer stops after its first escalation (126-127).
- Sight checks run cheapest first: range, then cone, then raycast, then obscurity, then (sneakers in LIGHT only) the contest (215-240, 243-265).
- Only a sneaker in LIGHT is ever rolled for; everyone else is decided.
- Awareness only rises. It never decays over time. The only reset is a fight ending in that world (unit_awareness.gd:73-77; detection_manager.gd:362). A won Stealth contest (`hidden_from`) lasts one round.
- The world-scoping is correct: latecomers must share the encounter's world (172), and the reset uses `combat_ended_in_world` rather than the global `combat_ended`.
- Scanning is gated only on `enabled` and on a running cutscene (`CinematicDirector.is_active()`, 88-89); dialogue and mode are not gated.

## Lifecycle
- **Creation:** autoload `_ready` connects `combat_ended_in_world` and `RoundClock.round_passed` (64-66). Scanning starts immediately.
- **Exploration:** a tick every 0.2 s calls `scan` and `_consider` for each observer (189-210). The tick also calls `_react_to` on escalation (332-349).
  - A hostile observer reaching AWARE starts combat, unless a fight is already running in that world (`combat_running_in_world_of`, which makes `_react_to` return).
- **Combat:**
  - Combatants stop observing (110-111).
  - `_draw_in_latecomers` adds hostile units within hearing range of a combatant in the same world (144-183).
- **Combat end in a world:** all awareness in that world resets (362).
- **Save / load / new game:** awareness is not saved. It comes back UNAWARE (unit_awareness.gd has no save_state).
- **World travel:** subjects are filtered to the same world, so other worlds are not scanned against the player.
- **Dialogue / cutscene:** a cutscene stops scanning in every world (C-5 below); dialogue is not gated (issue 3).

## Known issues
| # | Issue | Evidence (file:line) | Status |
|---|---|---|---|
| 1 | The report that "detection is O(n^2) every 0.2 s" does not match the code. The main loop costs (out-of-combat NPC observers) x (player units in the same world), with an early distance reject. The extra cost while any fight runs is `_draw_in_latecomers`, at (all units) x (combatants across all encounters). A perf test enforces 2 ms/sweep for 12 observers x 4 party. | detection_manager.gd:91-127, 144-183, 216-220; tests/detection/test_detection_perf.gd:18 | NOT REPRODUCED. Review 11-15 adds: the cutscene gate also stops `_draw_in_latecomers` in every world (C-5) |
| 2 | Awareness locks onto the first subject it identifies, even a neutral one. `notice` returns false once AWARE of anyone. Noticing a non-hostile unit therefore blocks later hostile detection until a fight ends in that world. | unit_awareness.gd:53-63; detection_manager.gd:189-200 | NEW |
| 3 | The header claimed gating by mode, dialogue and cutscene, but the tick checked only `enabled`. Detection could start a fight during dialogue or a cutscene. | detection_manager.gd:24, 69-76, 85-89 | HALF FIXED: `scan()` returns while `CinematicDirector.is_active()` (85-89), and the header (:24) now says it runs in every mode; dialogue is still not gated. Review 11-15, see C-5 |
| 4 | A SUSPICIOUS state with `subject == null` (from hearing) passes the `subject != null` guard. It re-emits `awareness_changed` on every hearing tick. | (removed) | FIXED: SUSPICIOUS and hearing-driven noticing deleted (BG3 has neither) |
| 5 | Awareness never decays and is never reset outside a fight ending. | unit_awareness.gd:73-77; detection_manager.gd:362 | OPEN for AWARE of a neutral (issue 2); the SUSPICIOUS half is gone with the state |
| 6 | Awareness is not saved. Reloading clears awareness and this round's won contests. | unit_awareness.gd (no save_state) | NEW |
| 7 | `obscurity_at` is a stub that always returns CLEAR, so the stealth and obscurity path is untested in practice. | detection_manager.gd:300-324 | FIXED: three tiers from shadows and clouds; tests/detection/test_obscurity.gd |

### Review 2026-11-15 (HEAD 14cb4ad9)
| id | Issue | Evidence | Cause | Sustainable fix | Root | Size | Status |
|---|---|---|---|---|---|---|---|
| C-5 | Detection is switched off in every world while any cutscene plays: `scan()` returns first thing while `CinematicDirector.is_active()`, before `_draw_in_latecomers`. It names one caller's need, it is global (a fight in an unfocused world gets no latecomers and no NPC there can notice the other party group for as long as a cutscene plays in the focused world), and it covers cutscenes only, so detection.md #3 is half open (dialogue is not gated; the header at :24 no longer claims it is). | detection_manager.gd:85-89, 95 | 6f345c96: ambush units are walked into view by the scene and must not start the fight early. | The scene, not detection, says who is out of play: `CinematicDirector`/`SceneCast` marks its tracked units (and their world) as staged, and `scan()` skips observers and subjects for which `unit.is_staged()` (or `CinematicDirector.is_staging(world)`) holds; the same hook serves dialogue (`Conversations.current` participants). Other worlds keep scanning. | R1 | M | INTENTIONAL; document why: ambush needs no detection during its cutscene (6f345c96); the global scope is the R1 defect, not the gate |
| C-18 | Combat end forgets all awareness in the world, even with another fight running there: an NPC scrap ends and every unit in that world, including observers about to join the party's fight on suspicion, is reset. Minor. | detection_manager.gd:362-366 | The same "a fight ended" means "all fights ended" assumption, at world scale. | Reset only `encounter.turn_order` members and units whose awareness subject was in that encounter (needs C-7's named signal, combat.md). | R1 | S (after C-7) | BUG |
| CINE-14 | same as C-5 in part (cinematics.md): cinematic_cues.gd:39, 80-87 reads `current_world()` on any `combat_started`; C-5 is the detection side of the same cutscene gate | cinematic_cues.gd:39, 80-87 | | | R1 | | see cinematics.md |

## Tests
- tests/detection/test_detection.gd
- tests/detection/test_obscurity.gd (world-backed: the three tiers, Dark Vision, the once-a-round contest)
- tests/detection/test_detection_perf.gd (budget at :18)
- tests/detection/test_join_leave_combat.gd
- tests/combat/test_encounters.gd:224
- ai_test_case.gd:85 disables detection for AI tests.

**Gaps:**
- No test covers a neutral subject lock (issue 2).
- No test covers mode gating (issue 3).
- No test covers save and reload of awareness.
