# Detection

**Files:** `systems/detection_system/`:
- `detection_manager.gd` (446)
- `unit_awareness.gd` (77)

**Autoloads owned:** `DetectionManager` (project.godot:44)

## Purpose
Lets out-of-combat NPCs notice player-controlled units before anyone is hit. An observer either has spotted you or hasn't (UNAWARE/AWARE, as in BG3); there is no suspicious state and no hearing-driven investigation. Spotting needs range, the cone and line of sight (no near circle where facing stops mattering: BG3 has none); then obscurity decides (BG3's three tiers, rolled in 3d6):
- not sneaking: spotted unless HEAVY;
- sneaking: HEAVY unseen; CLEAR spotted, however close; LIGHT a Quick Contest of Stealth against Perception, once per 6 s round (`_spots`, `_wins_stealth_contest`, detection_manager.gd:219-318; the verdict is the static `sneaker_hides`, 309-318).

**Hide** (data/abilities/hide.tres, `HideEffect`, BG3's Hide action; every party member has it, as Jump and Shove): out of combat it toggles sneaking, the same as X. In combat it costs the attack action and is the same three tiers asked of everyone outside the unit's own side (its faction: for a party member, every unit not in the party, neutrals as well as hostiles) that could see the unit, as if it were sneaking (`spotted_by_any(unit, true)`, 263-274, which re-rolls this round's contest). Unseen by all of them, it gets the Hidden status (data/statuses/hidden.tres) and crouches:
- hostiles can't single it out (`Unit.can_target_hostile`, unit.gd:1174; the AI's target lists and `UnitCombat.use_ability`, unit_combat.gd:249); an area still catches it (`UnitQuery.area_affected` is untouched);
- +4 to hit (OutgoingAttackModifierBehavior on the status);
- every 0.2 s sweep in a fight checks it again (`_check_hidden`, 290-293), so moving into clear light reveals it (`reveal`, 278-283);
- an attack-action ability reveals it when it finishes, after the +4 has applied (unit_combat.gd:463); standing up, going Downed or dying drops it, and so does a failed Hide while Hidden (`HiddenBehavior`, `HideEffect`); a save brings it back wired (`StatusBehavior.on_restore`);
- the fight ending drops it (415-421); the unit stays sneaking.

**Invisible** (data/statuses/invisible.tres, group `invisible`; given by the Invisibility ability, data/abilities/invisibility.tres, touch range, the Tiefling Wizard has it; one spell, as GURPS's: 5 FP to cast, 3 FP a minute to maintain): a status whose `InvisibleBehavior` conceals the unit (`Unit.is_invisible()`, from `StatusManager.conceals()`). While invisible:
- no one spots it, in any light, however close (`_spots` returns false for an invisible subject), so Hide always succeeds and sneaking is never caught;
- hostiles can't single it out (`Unit.can_target_hostile`, as Hidden); areas still catch it;
- the sight mask draws it to no one's eyes (`SightMask._update_units`), and an invisible non-party unit can't be clicked (`GroundClickTarget`);
- an invisible party member stays drawn to the player, as BG3 draws it: every surface swapped for invisible_shimmer.gdshader, so only the outermost layer shows, as the world behind it faintly darkened (optional refraction, off by default), its edges drawn as bright near-white fresnel lines; cast on it, the body first flashes white for 0.6 s and fades to the lines (a load shows the lines without the flash) (`Unit.refresh_invisible_look` -> `InvisibleLook`, owner: the unit system); the eye films and hair soft-edge pass are not drawn, cut-out surfaces keep their holes (hair cut low, at 0.08, to keep its full shape), the body skin keeps its hide mask (no feet through boots), and the own materials come back when it ends;
- +4 to hit (OutgoingAttackModifierBehavior on the status).

What ends it belongs to the status, not to the code using abilities: `UnitCombat.use_ability` tells the unit's statuses which ability it used once the use's rolls are decided and before its effects land (`StatusBehavior.on_ability_used`), so the breaking attack keeps its +4 and casting Invisibility on oneself never ends the new status. `InvisibleBehavior.ends_on_action` would drop the status on any attack-action ability except Hide; it is off on Invisible (GURPS: attacking doesn't break it). Invisible is maintained (statuses.md, Maintenance): no countdown, 3 FP from its caster every minute, ending when the caster can't pay or is gone, dead or Downed.

On AWARE of a hostile, the observer starts combat (`_react_to`). A non-hostile (neutral, townsfolk) that catches a party member sneaking, out of a fight, warns it off instead (`_catches_sneaker`, `_warn_off`): the sighting counts as any other (awareness noticed), a line from `WARNINGS` floats over its head (`OverheadLine.say`, routines.md), and the sneaker stops sneaking. It rolls for a sneaker even one it already knows, so a neutral that saw you walk still catches you crouching; one observer warns at most once per `WARN_COOLDOWN` (15 s). Seen walking openly, a non-hostile does nothing. While any fight runs, it also pulls nearby hostile latecomers into that fight within `HEARING_RADIUS` (146-185). It does NOT handle units leaving combat (Encounter disengage, encounter.gd:514-541), AI behaviour once combat starts (`ai.md`), or faction relations (`faction_relations.gd`, which it only reads through `is_hostile_to`).

## State it owns (source of truth)
| State | Where (file:line) | Persisted? (save key) |
|---|---|---|
| Per-unit awareness `state` (UNAWARE/AWARE) | unit_awareness.gd:17, 29 | no |
| `subject` (who is noticed) | unit_awareness.gd:31 | no |
| `last_known_position` | unit_awareness.gd:35 | no |
| `hidden_from` (sneakers who won this round's contest) | unit_awareness.gd:40 | no; cleared on `RoundClock.round_passed` for that world (detection_manager.gd:426-429) |
| `Unit.sneaking` | unit.gd (`is_sneaking()`) | no; set by the sneak toggle (`toggle_sneak`, X: `SelectionManager.toggle_selected_sneaking`, commandable units; in a fight it only stands a sneaking unit up); its setter emits `sneaking_changed`, on which UnitAnimator swaps the unit into its set's crouch (`LocomotionSet.sneak`), by its `enter` and `exit` clips, a weapon in hand or not (the crouch comes before the weapon's guard, `UnitAnimator._idle`). Open: the crouch is made for empty hands, so a drawn blade rests close to the face; a body with no `LocomotionSet` has no crouch |
| Hidden (status) | `Unit.is_hidden()` (unit.gd:1166), one shared hidden.tres (`hidden_status()`, 254) | no (indefinite, `stopped`; dropped when the fight ends) |
| Scan timer `_elapsed` | detection_manager.gd:59 | no |
| `enabled` toggle | detection_manager.gd:62 | no (tests disable it: ai_test_case.gd:85) |
| Tuning constants | detection_manager.gd:41-54 (listed below) | code |

The tuning constants are:
- `SCAN_INTERVAL` 0.2 (41)
- `HEARING_RADIUS` 22 (47), used only to pull latecomers into a running fight
- `OBSTRUCTION_MASK` (54)

Range and cone are per unit (`max_sight_range`, `vision_cone_degrees`). The awareness object hangs off each unit as `Unit.awareness`.

## Derived / cached state
- None cached. Each scan re-reads `UnitQuery.living_units`, combat membership, and faction hostility (detection_manager.gd:92-129).
- Obscurity is read live from existing systems, nothing new is stored (`obscurity_at`, 353-359): HEAVY is a sight-blocking cloud at the point (`SurfaceManager.cloud_at`, lifted by `Shadows.LIFT`), LIGHT is `Shadows.is_shadowed` (sun shadow, darkness toward the sun, or another unit's shadow), else CLEAR. `obscurity_for` (366-377) lowers darkness and shadow one tier for an observer with Dark Vision; fog is unaffected.
- `hidden_from` caches a won contest for the rest of the round, so a sneaker in shadow is rolled against once per 6 s round, not once per 0.2 s sweep.

## Public surface
- **Calls in**
  - `scan()` runs from `_physics_process` every 0.2 s (detection_manager.gd:70-77, 4e171c70). Tests also call it directly. It returns at once while `CinematicDirector.is_active()` (detection_manager.gd:86-90): the ambush's units are walked into view by a cutscene and must not start the fight early (6f345c96), and the caller starts that fight itself once `play()` returns. The gate is deliberate, but it is global: it also stops `_draw_in_latecomers` and noticing in every world, not only the one playing the scene (C-5 below).
  - `obscurity_at(point, context, ignore)` (353) and `obscurity_for(observer, subject)` (366). The movement line (movement_indicator.gd `_pattern_at`) uses `obscurity_at` to dash LIGHT and HEAVY stretches, asking at ground level with the mover as `ignore`, the same question detection asks of a unit's feet.
  - `sneaker_hides(stealth, perception)` (309, static): the Quick Contest's verdict on two `SuccessRoll.roll_vs` results.
  - `spotted_by_any(subject, fresh)` (263): would anyone outside the subject's faction in its world spot it if it sneaked (neutrals too, not only hostiles); `fresh` forgets this round's won contests first. Hide asks it fresh, the sweep not.
  - `reveal(unit)` (278): drops Hidden and stands the unit up.
  - `catch_in_the_act(observer, subject)`: the observer notices the subject (awareness, `awareness_changed`), and the subject stops sneaking and is revealed. No warning line and no fight of its own; the caller decides what follows (a failed pickpocket turns the victim hostile, interaction.md). `_catches_sneaker` shares the noticing step (`_notices`).
  - `UnitAwareness.is_aware_of(unit)` (unit_awareness.gd:66-67).
- **Signals out**
  - `awareness_changed(observer, subject, state)` (detection_manager.gd:57) has no listener in the UI. The sneak cones (sight.md, `vision_cones.gd`) draw what each NPC could see, not what it has noticed.
  - Two calls go out to CombatManager:
    - `start_combat_from_hostile_act` (402)
    - `add_unit_to_combat` (181)
- **Signals in**
  - `CombatManager.combat_ended_in_world` triggers `_on_combat_ended_in_world` (detection_manager.gd:66, 415). This resets every awareness in that world.
  - `RoundClock.round_passed(context)` triggers `_on_round_passed` (67, 426-429), clearing `hidden_from` in that world.

## Depends on
- `UnitQuery.living_units` (detection_manager.gd:92-129).
- CombatManager calls:
  - `any_combat_running` / `all_encounters` (96, 146-185)
  - `combat_running_in_world_of` (392)
  - `add_unit_to_combat` (181)
  - `start_combat_from_hostile_act` (402)
- `LineOfSight.can_see_from` raycast (227; line_of_sight.gd): the sight rules, not the shot rule. A movable crate or barrel (SightTags.SEE_THROUGH, set by `MovableProp._ready`) is looked past, BG3-style, and a prop tagged as blocking sight hides what is behind it; the blocker boxes are gathered once a frame per world (`_sight_blockers`, 437-446).
- `SuccessRoll` for the Stealth vs Perception Quick Contest (rolled at 299-300, judged by `sneaker_hides` at 309-318; success_roll.gd).
- Stealth skill via `_stealth_of` (342).
- `Shadows.is_shadowed` and `SurfaceManager.cloud_at` for obscurity (353-377).
- `Unit.visual_forward()` for the cone (326-336). Using it avoids the facing-offset gotcha.
- `Unit.is_hostile_to` (176, 386).

## Assumptions and invariants
- Only out-of-combat, non-player units observe (108-113). Only player-controlled units in the same world are subjects (118-127).
- The scan for an observer stops after its first escalation (128-129).
- A sleeper sees nothing: `_spots` returns false first for an observer that `Unit.is_asleep()` (holding a routine's sleep activity, routines.md), so it neither spots in the sweep nor counts against Hide. Ending the activity (a move, a fight it is drawn into, a cutscene) wakes it.
- Sight checks run cheapest first: range, then cone, then raycast, then obscurity, then (sneakers in LIGHT only) the contest (219-244, 246-318).
- Only a sneaker in LIGHT is ever rolled for; everyone else is decided.
- Awareness only rises. It never decays over time. The only reset is a fight ending in that world (unit_awareness.gd:73-77; detection_manager.gd:415). A won Stealth contest (`hidden_from`) lasts one round.
- The world-scoping is correct: latecomers must share the encounter's world (174), and the reset uses `combat_ended_in_world` rather than the global `combat_ended`.
- **Pits (pits.md):** sight into or out of a pit goes through its mouth (`LineOfSight`). A fight is heard by the mouth (`Space.hears`): its distance is measured that way, and it does not go on through a floor to whoever is under or over the one the mouth is in. `CombatManager` uses the same for who is pulled in with an attacker or target. Shadow and clouds at a point are those of the space it is in; down a pit the sun comes in by the mouth.
- Scanning is gated only on `enabled` and on a running cutscene (`CinematicDirector.is_active()`, 89-90); dialogue and mode are not gated.

## Lifecycle
- **Creation:** autoload `_ready` connects `combat_ended_in_world` and `RoundClock.round_passed` (65-67). Scanning starts immediately.
- **Exploration:** a tick every 0.2 s calls `scan` and `_consider` for each observer (191-212). The tick also calls `_react_to` on escalation (385-402).
  - A hostile observer reaching AWARE starts combat, unless a fight is already running in that world (`combat_running_in_world_of`, which makes `_react_to` return).
  - A non-hostile observer and a sneaking subject skip `_consider`: `_catches_sneaker` rolls once and, on a sighting, warns the sneaker off (no fight).
- **Combat:**
  - Combatants stop observing (112-113).
  - `_draw_in_latecomers` adds hostile units within hearing range of a combatant in the same world (146-185).
  - Hidden combatants are checked against every unit outside their faction each sweep (`_check_hidden`, 290-293).
- **Combat end in a world:** all awareness in that world resets (415).
- **Save / load / new game:** awareness is not saved. It comes back UNAWARE (unit_awareness.gd has no save_state).
- **World travel:** subjects are filtered to the same world, so other worlds are not scanned against the player.
- **Dialogue / cutscene:** a cutscene stops scanning in every world (C-5 below); dialogue is not gated (issue 3).

## Known issues
| # | Issue | Evidence (file:line) | Status |
|---|---|---|---|
| 1 | The report that "detection is O(n^2) every 0.2 s" does not match the code. The main loop costs (out-of-combat NPC observers) x (player units in the same world), with an early distance reject. The extra cost while any fight runs is `_draw_in_latecomers`, at (all units) x (combatants across all encounters). A perf test enforces 2 ms/sweep for 12 observers x 4 party. | detection_manager.gd:92-129, 146-185, 220-224; tests/detection/test_detection_perf.gd:18 | NOT REPRODUCED. Review 11-15 adds: the cutscene gate also stops `_draw_in_latecomers` in every world (C-5) |
| 2 | Awareness locks onto the first subject it identifies, even a neutral one. `notice` returns false once AWARE of anyone. Noticing a non-hostile unit therefore blocks later hostile detection until a fight ends in that world. | unit_awareness.gd:53-63; detection_manager.gd:191-202 | NEW |
| 3 | The header claimed gating by mode, dialogue and cutscene, but the tick checked only `enabled`. Detection could start a fight during dialogue or a cutscene. | detection_manager.gd:24, 70-77, 86-90 | HALF FIXED: `scan()` returns while `CinematicDirector.is_active()` (86-90), and the header (:24) now says it runs in every mode; dialogue is still not gated. Review 11-15, see C-5 |
| 4 | A SUSPICIOUS state with `subject == null` (from hearing) passes the `subject != null` guard. It re-emits `awareness_changed` on every hearing tick. | (removed) | FIXED: SUSPICIOUS and hearing-driven noticing deleted (BG3 has neither) |
| 5 | Awareness never decays and is never reset outside a fight ending. | unit_awareness.gd:73-77; detection_manager.gd:415 | OPEN for AWARE of a neutral (issue 2); the SUSPICIOUS half is gone with the state |
| 6 | Awareness is not saved. Reloading clears awareness and this round's won contests. | unit_awareness.gd (no save_state) | NEW |
| 7 | `obscurity_at` is a stub that always returns CLEAR, so the stealth and obscurity path is untested in practice. | detection_manager.gd:353-377 | FIXED: three tiers from shadows and clouds; tests/detection/test_obscurity.gd |

### Review 2026-11-15 (HEAD 14cb4ad9)
| id | Issue | Evidence | Cause | Sustainable fix | Root | Size | Status |
|---|---|---|---|---|---|---|---|
| C-5 | Detection is switched off in every world while any cutscene plays: `scan()` returns first thing while `CinematicDirector.is_active()`, before `_draw_in_latecomers`. It names one caller's need, it is global (a fight in an unfocused world gets no latecomers and no NPC there can notice the other party group for as long as a cutscene plays in the focused world), and it covers cutscenes only, so detection.md #3 is half open (dialogue is not gated; the header at :24 no longer claims it is). | detection_manager.gd:86-90, 96 | 6f345c96: ambush units are walked into view by the scene and must not start the fight early. | The scene, not detection, says who is out of play: `CinematicDirector`/`SceneCast` marks its tracked units (and their world) as staged, and `scan()` skips observers and subjects for which `unit.is_staged()` (or `CinematicDirector.is_staging(world)`) holds; the same hook serves dialogue (`Conversations.current` participants). Other worlds keep scanning. | R1 | M | INTENTIONAL; document why: ambush needs no detection during its cutscene (6f345c96); the global scope is the R1 defect, not the gate |
| C-18 | Combat end forgets all awareness in the world, even with another fight running there: an NPC scrap ends and every unit in that world, including observers about to join the party's fight on suspicion, is reset. Minor. | detection_manager.gd:415-421 | The same "a fight ended" means "all fights ended" assumption, at world scale. | Reset only `encounter.turn_order` members and units whose awareness subject was in that encounter (needs C-7's named signal, combat.md). | R1 | S (after C-7) | BUG |
| CINE-14 | same as C-5 in part (cinematics.md): cinematic_cues.gd:39, 80-87 reads `current_world()` on any `combat_started`; C-5 is the detection side of the same cutscene gate | cinematic_cues.gd:39, 80-87 | | | R1 | | see cinematics.md |

## Tests
- tests/detection/test_detection.gd (`_neutral_observer_does_not_attack`: a neutral catching a sneaker warns it off, no fight)
- tests/detection/test_obscurity.gd (world-backed: the three tiers, Dark Vision, the once-a-round contest)
- tests/detection/test_detection_perf.gd (budget at :18)
- tests/detection/test_join_leave_combat.gd
- tests/combat/test_encounters.gd:224
- ai_test_case.gd:85 disables detection for AI tests.

**Gaps:**
- No test covers a neutral subject lock (issue 2).
- No test covers mode gating (issue 3).
- No test covers save and reload of awareness.
