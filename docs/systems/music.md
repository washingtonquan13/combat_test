# Music & audio

**Files:**
- `systems/music_system/music_manager.gd` (425), `music_cues.gd` (flag-driven cues, data in `music/cues.json`).
- `systems/audio_system/`: sfx_cue.gd (22), sfx_layer.gd (41).
- The consumer of SfxCue is `systems/unit_system/unit_sfx.gd`.
- The director is `addons/sfzplayer/runtime/music_director.gd` (866, class SfzMusicDirector). This doc covers it only as far as MusicManager uses it.
- Debug: `debug/debug_music_panel.gd` (93).

**Autoloads owned:** MusicManager (project.godot:37). Music, the sfizz director, is at project.godot:36 and is owned by the addon.

## Purpose
- **MusicManager** decides *what* music is wanted. It works from live game state: no world means the title; otherwise the focused area's id plus a moment (exploration, combat or negotiation). It turns that into `Music.go_to()` calls (music_manager.gd header :1-39, `_reconcile` :310-328, `wanted_moment` :360-366). It also chooses what to preload.
- **The director** owns all of the following, along with every timing decision (music_manager.gd:5-10):
  - fades
  - bar-aligned transitions
  - ensemble loading
  - resume positions
- **SfxCue and SfxLayer** are fire-and-forget layered one-shot sounds. They are data on abilities, statuses, surfaces and cinematic beats (sfx_cue.gd:1-14; ability.gd:117, 139; status_effect.gd:36-94; surface.gd:82-84; sound_beat.gd:13).

- **The shelter.** Every shelter floor has its own area entries in `music/transitions.json`, on the `bunker` ensemble (ambience: hum, pads, a bowed vibraphone, a far lead; written in sfpp_test; the plant clanks and glass chime were cut 12-01 as sounding out of place). F1 to B2 play `bunker-upper`, B3 to B7 `bunker-home`, B8 to B10 `bunker-deep`; combat is band/low-end and negotiation decadence, as elsewhere. The three share `bunker-theme.score` by `include:`. The director keys on the area, not the score, so going between two floors on the same score restarts it under the stairs' fade to black.

- **The quarry.** `goblin_quarry.exploration` is `quarry-ground` on the `quarry` ensemble (since 12-23): orchestra only, an eight-bar ground bass stepping down from C under a 3-3-2 cello ostinato, and one tune passed from solo cello to violins to horns. It loops from the ground's first entry; the four-bar intro is heard once. Its instruments are the `crimson` library (`registry/crimson.json`), whose SFZ wrappers live in the git-ignored `samples/crimson/` and are baked to `samples/pinst5_d25/crimson/`. It has no intensity layers, so a nearby threat no longer changes the exploration music there. `quarry-wastes` stays on disk, unused.

- **Fights.** Every area's fights, 17 `*.combat` entries, play one fixed track, `quarry-losing` on the `quarryfight` ensemble (since 12-25, the user's choice): a 44-second loop that starts with the fight, does not react to it, and hands back to exploration at the end. The goblin raid is the exception: `music/cues.json` gives it `warband-battle`. `low-end` on the `band` ensemble, the earlier fight music outside the quarry, is no longer used by any area. Tested by `tests/music/test_every_fight_plays_one_track.gd`.
- **Reactive fight music: not in use.** From 12-23 to 12-25 the quarry played `quarry-fight`, which turned between five moods and marked big blows. The director and `MusicManager` still support both for an area that lists `moods` and `hits` in `music/transitions.json`, but none does and the tests for them went with the piece (last in `c5d335d6`). How it worked:
  - **Moods** are the director's. An area lists `moods` in `music/transitions.json`, each an intensity level of the piece; `Music.set_mood()` lands one on the next beat (an eighth note here, 0.15 s), about 0.15 to 0.3 s after it is asked for, wherever the phrase is. Moods with different tunes have a level between them (`into`) that lasts to the next bar line: drums, bass, choir and brass are already in the new mood, and the violins run up or down to the first note of its tune. Even is level 0, because every piece starts at level 0.
  - **Which mood** is `MusicManager._follow_fight`'s, from `fight_balance()`: the share of its full HP the party's side has left, less the foes' share, with the downed, the dead and fled foes at nothing, less `TROUBLE_PULL` (0.55) times the share of the party in trouble: down or dead counts whole, a third of full HP or less counts half, and the leader counts for two. Without that, dead foes kept the music rising while the hero died, and losing was never reached in eight trial fights (12-23). The lines between moods are `MOOD_LINES` (0.12 and 0.35 either side of level), and a mood is left `MOOD_SLACK` nearer to even than it is entered. Nothing is timed in seconds, because a turn changes notes in one piece and has nothing to finish: a mood, better or worse, is heard on the next beat (good news waiting for the next chord was tried on 12-23 and felt late).
  - **Blows** have a weight: the share of full HP taken, at least 0.75 (`FALL_WEIGHT`) when it finishes someone, and 0.5 more when critical. All of one frame are one blow. `Music.hit("strike" or "wound", weight)` turns it into a size by the `sizes` in `music/quarry-hits.json`: from 0.1 a single stroke on the next beat (`light`), from 0.4 the brass and drums, from 0.75 the choir, high strings and timpani with them, from 1.25 the low brass and violins an octave wider (`layer:` levels 0 to 2 of the hit's section). A chord (two bars) has one big hit at most: further blows add their weight to it and it grows on the next beat. One of the party falling is `sure`: if a hit is already sounding, it also gets one of its own on the next chord. A big hit is heard on the next beat: where the bar's own accent, which the full chord waits for, is up to three beats further off, drums and low strings (`first`) sound ahead of it. The mood turns before the blow is marked, so a darker one is already in the new mood's chord. `took_damage` does not say whether the hit was critical, so `Unit.last_hit_critical` does.
  - `quarry-fight`, `quarry-hits` and its map are generated together in sfpp_test (`tools/compose/quarry_fight.py`, then `quarry_hits.py`); change the chords and all three must be made again. Any other area gets moods by listing them in the table; one without them behaves as before.
  - To hear a score against a fight without filming one, write the fight down: sfpp_test's `tools/compose/fight_story.py` holds a list of who is hit when, works out moods and hits by the rules above, and prints the renderer's arguments. It copies the rules from here: change them together. It also tries one rule the game does not have, for want of music written for it: a phrase with no blow in it thins the piece out, the next ones build it up, and a blow brings the tune back.
  - Each instrument plays as many timelines at once as it is given (the piece, and every hit still ringing). The native player makes a slot the first time it is used, about 0.9 MB each; 256 (`SfzTimeline.SLOTS`) is what an op's one byte can name. How many notes sound at once is still each instrument's `voices`.

- **Loudness.** Each score's trim is data in `scores/loudness.json`, read by the addon's `SfzLoudness` when a score starts. A score's `level:` header sets the loudness it is measured to: `foreground` (default) is -16 LUFS, for battle music; `background` is -22, for exploration music, which sits under the world. `ambient` is -28, for room tone that should barely be noticed. The exploration scores (sealed-ward-lament, decadence, long-time-way, quarry-ground, quarry-wastes) are background; the shelter's (bunker-upper, bunker-home, bunker-deep) are ambient. The trims are measured in sfpp_test by `tools/loudness_fix.py` and copied here; this project has no copy of that tool.

## State it owns (source of truth)
| State | Where (file:line) | Persisted? (save key) |
|---|---|---|
| `_loading` (between load_started and load_finished) | music_manager.gd:90, 245-252 | No |
| `_reported_missing`, the set of music names already warned about | music_manager.gd:52, 248-250 | No |
| `_threat_seen_msec`, `_poll_elapsed` (combat-preload hold timer) | music_manager.gd:65-67, 96-123 | No |
| Music.preload_hold = SCORES, memory_budget = 256 MB (set on the director at boot) | music_manager.gd:87-90; music_director.gd:78, 81 | No |
| Director: current `area`, `positions` (resume points), preloaded slot | music_director.gd:106, 112, 280-281 | No |

The fight's roster and mood (`_roster`, `_turned_at`, `_marked_at`, `_struck_at`) are not saved either: a restored fight opens on even and turns at the next check (`THREAT_POLL`).

Nothing about music is saved. On load it is re-derived from state (music_manager.gd:245-252). That is still true, but there is now runtime state that matters and is lost on a load: `_fight_music` (the piece each running fight started with, :101), `_carried` (:94) and the exploration intensity that follows the threat poll (:144-157). See CINE-13 below.

## Derived / cached state
- **The wanted music.** It is never stored. It is always recomputed from `WorldManager.current_area()`, `Conversations.current.presentation` and `CombatManager.a_watched_fight_is_running()` (music_manager.gd:197-221). The name is now cue first (`music_for`, :336-346, from `music/cues.json` through `music_cues.gd`: a cue names flags that must hold and the piece to play), then `"<area id>.<moment>"`, built in one place, `music_area()` (:230-231). AreaValidator reuses it (area_validator.gd:102-103).
- **The next-likely preload.**
  - Exploration preloads combat; combat preloads negotiation; negotiation preloads combat (music_manager.gd:389-399).
  - The preload runs only after the transition lands and PRELOAD_DELAY (3 s) passes (245-258).
- **Combat ensemble hold.**
  - Trigger: a hostile within `max_sight_range` of a party member in the focused world, polled every 0.5 s (music_manager.gd:132-225).
  - On trigger: the full ENSEMBLE is loaded.
  - Release: 10 s after no hostile is within 1.25× range (56-63, 118-123).

## Public surface
- **Calls in**
  - `play_main_menu()` (music_manager.gd:155), called from main_menu.gd:58.
  - `music_area()` (149), called from AreaValidator and tests.
  - `a_hostile_is_in_range()` (129), called from tests/detection/test_combat_music_range.gd.
  - `SfxCue.play(context, pos)` (sfx_cue.gd:19), called from unit_sfx.gd:196, cinematic_stage.gd:635 and surface_manager.gd:81.
- **Signals out**
  - `requested(music)` (music_manager.gd:44, 408). Listened to by tests (test_a_split_party_survives_a_save.gd:96-110; conversation_driver.gd:1184-1195).
- **Signals in**
  - Each of these calls `_reconcile` (music_manager.gd:76-86):
    - CombatManager.combat_started (urgent only if the fight is on screen, 177-190)
    - CombatManager.combat_ended
    - Conversations.began and ended
    - WorldManager.world_focused
  - SaveManager.load_started and load_finished set and clear `_loading`.

## Depends on
- Music director API:
  - go_to (music_director.gd:298)
  - preload_area (220)
  - release_preload (260)
  - preloaded (280)
  - is_busy (163)
  - table and area (110-112)
- WorldManager.current_area and context (music_manager.gd:110, 130, 184, 200; world_manager.gd:920, 936)
- GameMode.current_mode (music_manager.gd:204)
- Conversations.current (216)
- CombatManager.a_watched_fight_is_running (219; combat_manager.gd:437)
- UnitQuery.living_units (133)
- The transitions table, music/transitions.json, through `Music.table.has_area` (114, 247, 254).

## Assumptions and invariants
- **Only a fight in the world on SCREEN is scored.** This is the "one focused world" rule, stated deliberately and implemented correctly. `a_watched_fight_is_running` is world-scoped, and combat_started is urgent only when it is on screen (music_manager.gd:174-190, 211-221). Not stale.
- **Signal order cannot matter.** The state is re-derived on every signal, and asking for the playing area again is a no-op in the director (music_manager.gd:193-196; music_director.gd:306-307).
- **No requests during a load.** `_reconcile` and `_hold_combat_if_near` both return while `_loading` is set (music_manager.gd:108, 198). The coroutine in `_go()` does *not* check `_loading` (issue 1).
- **An area missing from the table keeps the previous music, with one warning** (music_manager.gd:247-251; area_validator.gd:97-105).
- **SFX never blocks.** The layer delay is an internal await (sfx_layer.gd:24-29).
- **The main_root.gd header says the area's music starts from MusicManager's `world_loaded` handler** (main_root.gd:17-20). That is STALE. MusicManager listens to `world_focused` (music_manager.gd:113).

## Lifecycle
- **Boot.** `_ready` wires the signals and sets the director's hold and budget (music_manager.gd:75-93). The title music is not preloaded (91-93).
- **Title.** MainMenu → play_main_menu → `_reconcile`. With no area and Mode MAIN_MENU, the target is `"main_menu"` (music_manager.gd:200-206). Character creation keeps whatever is playing (202-203).
- **New game and travel.** world_focused → `_reconcile` → `<area>.exploration`, with a combat preload after 3 s.
- **Load.** load_started suppresses every intermediate world's focus (music_manager.gd:159-166). load_finished reconciles once for the final state (168-171).
- **Combat.** Combat starts and ends with a reconcile. The combat ensemble may already be held from proximity (104-123).
- **Dialogue.** Only `presentation == &"negotiation"` changes the moment (music_manager.gd:216-218). Ordinary dialogue leaves the music alone.
- **Cutscene.** Cutscene SFX go through SfxCue (cinematic_stage.gd:632-635). MusicManager now also has a scene hook: a stage can export `music` (the piece for the scene) and `music_carries_on` (keep it playing after the scene), and `GameArea.arrival_scene()` (game_area.gd:62) names the stage an area plays on arrival, so `_scene_music()` (music_manager.gd:272-291, 375-383) asks for the scene's piece instead of the area's own. `CinematicDirector.play` holds the first frame while a begun transition loads (`hold_start`, cinematic_director.gd:74-79, 118-119, 333-345). The area's arrival timing is cinematics.md CINE-5.
- **Story state.** `MusicCues` (music_cues.gd, music/cues.json) maps flags to pieces, e.g. the raid piece while `goblin_raid.begun` holds and `goblin_raid.broken` does not. MusicManager listens to `FlagManager.flag_changed` (music_manager.gd:120, 263-265) and reconciles. Music follows story state, not units or zones (2be9e020). A fight keeps the piece it started with (`_fight_music`, recorded the first time `music_for` is asked with a watched fight, :336-346): the music does not change mid-fight when a flag flips, again by design (2be9e020).
- **Exploration intensity.** Exploration music follows the threat poll: the same poll that holds the combat ensemble also raises or lowers the exploration layer (music_manager.gd:72-79, 144-171).
- **Save.** Nothing is saved.

## Known issues
| # | Issue | Evidence (file:line) | Status |
|---|---|---|---|
| 1 | The fire-and-forget preload in `_go()` survives a load into the same area id. The coroutine sleeps PRELOAD_DELAY, then checks only `Music.area == music and not Music.is_busy()`, not `_loading`. A save loaded within 3 s of a transition into the same area preloads mid-load. | music_manager.gd:407-425 (no `_loading` check after the timer, :423-425) vs 108, 198 | CONFIRMED; review 11-15: still true (lines moved) |
| 2 | Unit SFX are parented to `WorldManager.spawn_parent()`, which is the *focused* world, not the unit's own world. A fight running off-screen plays its impact and status sounds as 3D players in the on-screen world, at the off-screen unit's coordinates. surface_manager.gd:61-81 does the same. | unit_sfx.gd:193-196; world_manager.gd:962-963 | NEW; review 11-15: still open (not re-checked in the cinematics scope) |
| 3 | SfxLayer awaits `context.get_tree()` for its delay, then calls `context.add_child`. If the context (a world) is freed during the delay, for example by travel, the spawn hits a freed node. | sfx_layer.gd:25-36 | NEW (minor); review 11-15: still open |
| 4 | The debug music panel calls `Music.go_to` and `Music.silence` directly, bypassing MusicManager. The next reconcile silently overrides it. This is a second writer of the director, debug only. | debug_music_panel.gd:30, 65 | NEW (minor); review 11-15: still open |
| 5 | The main_root.gd header names the wrong signal (`world_loaded`) as the music trigger. | main_root.gd:17-20; music_manager.gd:113 | NEW (doc); review 11-15: still open |

### Review 2026-11-15 (HEAD 14cb4ad9)
| id | Issue | Evidence | Cause | Sustainable fix | Root | Size | Status |
|---|---|---|---|---|---|---|---|
| CINE-13 | `music_for()` is a query that writes: it records `_fight_music[fight]` when asked with a watched fight, and it is called from `_reconcile`, `_hold_combat_if_near` (:183) and `_next_likely` (:392-398), so the first of those to run after a fight starts decides that fight's piece. "A fight keeps the piece it started with" is false across save/load (stated at :334-335): the per-fight memory is not saved. `_carried` is cleared by any `_reconcile` (:314), including one caused by an unrelated cue flag. Also, the cue in music/cues.json:3 matches every fight in the quarry between `begun` and `broken`, not only the raid (stated as intended in 2be9e020: "wherever the fight is and however it starts"). Open question for build scope: `MusicCues.load_from` returns no cues silently if `music/cues.json` is not in the export include filter (music_cues.gd:35-37). | music_manager.gd:336-346, 349-353, 94, 101, 183, 314, 392-398; music/cues.json:3; music_cues.gd:35-37 | 2be9e020 | Decide on `combat_started` only and store the piece on the Encounter (it already has `save_state`, encounter.gd:140-160), so a save carries it and a load needs no memory here; make `music_for` a pure query. | R2 | S | INTENTIONAL; document why: music follows story state; a fight keeps the piece it started with (2be9e020); the unsaved per-fight memory is still R2 |
| CINE-16 | same as CINE-16 (cinematics.md): music.md cites and body drift (every `music_manager.gd:` line reference was stale; file is now 425 lines) | see cinematics.md | | | - | | DOC DRIFT (fixed in doc for the mapped cites; other line references in this doc may still be off) |

## Tests
- tests/detection/test_combat_music_range.gd (range predicate)
- tests/music/test_fight_music_turns.gd (moods and hits in the director, the hits map against its score, the mood thresholds)
- tests/music/test_fight_music_follows_the_fight.gd (from a fight's blows and HP to its music)
- tests/music/test_music_outlives_a_stall.gd (director under a game-thread stall)
- tests/world/test_a_split_party_survives_a_save.gd:96-110 (a load asks for exactly one piece)
- tests/conversation/conversation_driver.gd:1184-1195 (negotiation music requested)

Gaps:
- No test covers the preload-after-load race (issue 1).
- No test covers SFX world scoping (issue 2).
- Nothing exercises the hold or release timer (RELEASE_AFTER).
