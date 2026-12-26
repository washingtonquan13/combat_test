# Routines (NPC ambient behaviour)

**Files:** `systems/routine_system/` — `routine.gd` (276), `patrol_routine.gd` (122), `post_routine.gd` (63), `wander_routine.gd` (47), `routine_stop.gd` (20), `banter_group.gd` (168), `overhead_line.gd` (250: every unit's one overhead line, shared by banter, barks and story lines), `barks.gd` (52: pools of short in-character lines for game events). Hooks in `systems/unit_system/unit.gd` (strolling, `is_gazing_at`), `unit_animator.gd` (activities), `face_driver.gd` (`hush(text)`), `unit_movement.gd` (stroll speed; only walks begun in combat are billed, and a walk begun outside one stops when its walker joins one), `simple_locomotion.gd`, `unit_locomotion.gd` (stroll speed and gait).
**Autoloads owned:** none.

## Purpose
What an NPC does while nothing else asks anything of it: walks a patrol, stands a post holding an activity (folded arms, a crouch at a fire, asleep), wanders about a spot, or trades overheard lines with other NPCs (BG3's overhead banter). Routines are nodes in an area scene that point at their unit. They never fight, never talk to the player, and never save anything: they only drive a unit nobody else is driving, and stand down the moment anything else wants it. A screen over the game (a conversation, a trade, a lock) only pauses them.

## State it owns (source of truth)
| State | Where (file:line) | Persisted? (save key) |
|---|---|---|
| STOPPED / PAUSED / RUNNING | `routine.gd` `_state` | No: recomputed every tick from `state_now()` |
| Patrol position on its round, phase, wait left, failed tries | `patrol_routine.gd` `_at`, `_way`, `_phase`, `_left`, `_tries` | No: on resume the patrol picks the nearest stop |
| Post taken | `post_routine.gd` `_posted` | No |
| Wander pause | `wander_routine.gd` `_paused`, `_left` | No |
| Banter line shown, cooldown, done-once, heads it turned | `banter_group.gd` `_line`, `_rest`, `_done`, `_looking` | No: a `once` exchange can play again after a load |
| Units in an exchange now | `banter_group.gd` `_in_exchange` (static) | No |
| The line a face is mouthing | `face_driver.gd` `_saying` | No |
| The unit's stroll flag | `unit.gd` `strolling` | No |
| The unit's held activity loop | `unit_animator.gd` `_activity` | No: the routine holds it again after a load |

## Derived / cached state
- `UnitAnimator._idle()` returns the activity in place of the idle while the unit is out of combat, so every one-shot (a hit, a turn) comes back to it.
- `Unit.travel_speed()` and `Unit.is_strolling()` read `strolling` but ignore it while `in_combat()`, so a stroll cannot slow a unit in a fight even if the flag is left set.

## Public surface
- **Calls in:** `BanterGroup.holds(unit)` (static), read by `routine.gd`. Nothing else from other systems. A routine is authored in an area `.tscn`: `unit_path` plus `from_flag` / `until_flag`, `stroll`, `glance_radius`.
  - `PatrolRoutine`: `RoutineStop` children (Marker3D, `-Z` = facing), `ping_pong`.
  - `PostRoutine`: `clip`, `enter`, `exit`, `asleep` (the activity is sleep: while held, `Unit.is_asleep()` and the unit sees nothing: no spotting, no sneak cone). The post is the routine node's own transform (`-Z` = facing): the unit walks there, turns to face, then holds `clip`. A unit already holding `clip` (a sleeper on load) takes it where it lies.
  - `WanderRoutine`: `radius`, `pause_min` / `pause_max`, `idle_clips` (`""` = plain idle).
  - `BanterGroup`: `speakers` (NodePaths), `lines` (`"<n>: text"`), `radius`, `cooldown`, `once`, `from_flag` / `until_flag`.
- **Unit and animator API it uses:**
  - `Unit.strolling`, `travel_speed()`, `is_strolling()`, `stroll_speed` (export, 1.4 m/s; on a body with a locomotion set the walk clip sets the pace and a stroll only never breaks into the run), `gaze_at`, `stop_gazing`, `is_gazing_at`.
  - `UnitAnimator.play_activity(loop, enter, asleep)`, `end_activity(exit)` (returns the exit's seconds), `activity()`, `is_asleep()`, `stroll_animation` (export, for bodies with no locomotion set).
- **Signals in:** `Unit.movement_started` / `movement_finished` (a walk the routine did not issue is not its own).
- **Signals out:** none.

## Depends on
- `GameMode.current_mode()`: runs in EXPLORATION; pauses in DIALOGUE, NEGOTIATION, LOOTING, TERMINAL, LOCKPICKING, TRADING, PICKPOCKETING; stands down in anything else (`routine.gd` `state_now`). Banter talks only in EXPLORATION (`banter_group.gd` `_all_free`).
- `FlagManager.get_flag` for `from_flag` / `until_flag`.
- `PartyManager.leader` for glances and the banter trigger.
- `UnitAnimator.is_claimed_for_cutscene()`, `Unit.in_combat()`, `is_player_controlled()`, `is_downed()`.
- `FaceDriver.of(unit).talk/hush` for the banter mouth.
- The `Scene` animation library (`assets/scene_animations.tres`, from `tools/kimodo/make_scene_animations.gd`) for `Scene/Sleep` and `Scene/Sleep_Wake`. It is mounted on the mannequin and on `cc_female_model.tscn` / `cc_male_model.tscn`. A body without the clip warns and holds the plain idle.

## Assumptions and invariants
- One routine per unit. Two routines on one unit fight over it.
- Glances and banter need the leader's company, not only distance (`Space.joined`): a pit shares its air with what is above ground, never with the room it reaches down into (pits.md).
- A routine never overrides another driver: it checks `state_now()` every 0.2 s and stands down (stops its own walk, clears `strolling`, lets the activity go) on death, downed, the player's control, combat, a cutscene claim, a flag, or a mode it does not know.
- A screen mode only pauses it: its own walk stops, the activity and its place in its round are kept, and it carries on when the screen closes (`_unpaused`: a patrol walks the stopped leg again without counting a failed try, and turns again a turn the pause cut). It does not turn the head back: the screen owns the head now. A routine stood down and then paused (a cutscene straight into a conversation) is taken up afresh (`_resume`) when it runs.
- A routine or a banter undoes only what it did itself: a head is turned back only if it still looks where that routine or exchange turned it (`Unit.is_gazing_at`), and a mouth is closed only if it still says that exchange's line (`FaceDriver.hush(text)`).
- A unit in a banter exchange is the banter's: its routine neither walks nor glances until the exchange ends (`BanterGroup.holds`), and a glance it had turned is turned back when the exchange takes the unit. An exchange starts only between speakers standing still.
- Moving ends an activity (`UnitAnimator._on_movement_started` clears `_activity`), so a body never slides in a held pose.
- Walks are to points on the ground; an unreachable post or wander point is retried after 1 s, not forced. A patrol stop that fails 3 times is given up: the patrol warns and counts it reached where the unit stands.
- A stroll is never billed to a fight: `unit_movement.gd` bills only walks begun in combat, and any walk begun outside a fight stops where its walker stands once the walker is in one (`_step`), so nothing walks on, free, through a fight.
- Overhead text (2026-12-07, BG3's overhead speech): each unit has at most one `OverheadLine` (`OverheadLine.of(unit)`, a fixed-size billboard `Label3D`, no depth test, that mouths the line on the speaker's face). It is speech only, never system text: a roll's result goes to SystemLog. It is not logged, not chosen, not saved.
  - `OverheadLine.say(unit, text, priority, mouth, seconds)` returns a token (0: not said); the line stays up `reading_seconds(text)` (1.8 s + 0.055 s a character) unless `seconds` is given. `is_current(unit, token)` and `hush(unit, token)` let an owner check or take down only its own line.
  - Priority (`OverheadLine.Priority`): BANTER < REMARK < WARNING < STORY. A line of the same or higher priority replaces the one up; a lower one is dropped, never queued (L4D, TLOU and Halo drop stale barks the same way).
  - Barks (REMARK, WARNING) have a 6 s per-speaker cooldown (`BARK_COOLDOWN`); within it only a higher bark than the last may cut in. BANTER and STORY are paced by their owners.
  - Layout: once a frame every line up is laid out in screen space like a VBoxContainer across speakers: lowest on screen first, each label pushed up (4 px gap) above any already placed that it would overlap, so lines never cover each other. A line jumps up at once and settles back down slowly when room frees. Lines with their head behind the camera are skipped.
  - `Barks.say(unit, pool)` picks a line from a named pool (`found_secret` REMARK, `found_trap`, `warn_off`, `trespass`, `guards` and `thief` WARNING), never the same line twice running. Hidden things, detection's neutral warn-off, an owner finding a theft, a TrespassArea's warning and a witness calling the guards (crime.md) use it (the warn-off keeps its own 15 s cooldown on top).
  - Banter speaks at BANTER: if its line isn't said, or is replaced by something more important, the exchange ends (`BanterGroup._stop`).

## Lifecycle
- Created with the area scene. Nothing is saved: after a load or re-entry, each routine resumes from wherever its unit stands (a patrol from its nearest stop).
- `until_flag` set (in the quarry: `goblin_camp.ambush_played`, `goblin_raid.begun`) ends the routine for good: it stands down once and never resumes.
- Combat start: the unit is `in_combat()`, the routine stands down; the activity is ended with its exit clip if the body is free.
- Cutscene: the animator is claimed, the routine stands down; on release it resumes.
- Conversation, trade, loot, lock, terminal: the routine pauses (walk stopped, activity kept) and carries on after.

## Known issues
| # | Issue | Evidence (file:line) | Status |
|---|---|---|---|
| ROUT-1 | A sleeping unit noticed the party like an awake one. Decided 12-05: sleepers are blind. | `post_routine.gd` `asleep`, `detection_manager.gd` `_spots`, `vision_cones.gd` `_observers` | FIXED |
| ROUT-2 | A `once` banter replays after a load, since nothing is saved. An exchange cut short (a fight, a speaker leaving) is not used up. | `banter_group.gd` `_done` | NEW |

## Tests
- `tests/detection/test_detection.gd` `_blind_while_asleep`: a sleeper notices no one in plain view; woken, it does.
- `tests/combat/test_a_walk_a_fight_catches_stops_free.gd`: a walk begun outside a fight stops, unbilled, when the fight starts.
