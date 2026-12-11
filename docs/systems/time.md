# Time of day

**Files:** `systems/time_system/game_clock.gd` (142). RoundClock lives in the same folder but is documented in combat.md "Time outside a fight".
**Autoloads owned:** GameClock (project.godot, right after RoundClock)

## Purpose
GameClock is the game's one continuous time of day: a count of clock seconds where a game day is `DAY_SECONDS` (4320) clock seconds, 72 real minutes, so one real second is 20 game seconds. It answers what day it is, what hour, and the moon's phase, and it is saved with the game. The sky and lights read it (sky.md); rest and travel skip it forward.

It does NOT own:
- the 6-second beat that ticks statuses and ages surfaces. That is RoundClock, one clock per world, held in dialogue and cutscenes (combat.md "Time outside a fight"). GameClock is one clock for the whole game.
- a fight's rounds and turns (Encounter). GameClock only listens to them.
- anything gameplay does with the hour. The read API is there for later hooks; nothing reads it for rules yet.

## How it moves
- **Free-run.** `_process` (:56) adds `delta * time_scale`. Never a per-frame constant, so two frame rates give the same time.
- **Held.** It does not move:
  - while the tree is paused (default process mode);
  - while no world is loaded, `WorldManager.context() == null` (the main menu, a load's teardown);
  - during the watched fight (below).
- **In a fight.** While `CombatManager.watched_fight()` is not null (a running fight with a player unit in the focused world), the clock does not free-run. Each of that fight's rounds, from `CombatManager.round_started_in` (:121), adds one round of game time: `RoundClock.ROUND_SECONDS` (6) game seconds, which is 0.3 clock seconds (`clock_seconds_for`, :87). The round is counted when it starts, so round 1 counts too.
  - A fight in a world the player is not looking at does not hold the clock; it free-runs through that fight's rounds.
  - `time_scale` does not apply to rounds or skips.

## State it owns (source of truth)
| State | Where (file:line) | Persisted? (save key) |
|---|---|---|
| Clock seconds since day 0, midnight | game_clock.gd:40 `seconds` | yes, `[clock] milliseconds` |
| Free-run speed | :42 `time_scale` | no (1.0 each run) |

`seconds` is saved as whole milliseconds, an int (:131). ConfigFile writes a float with about 6 significant digits (9720.123 saves as 9720.12), which by day 100 would round the clock to the nearest clock second.

## Derived / cached state
- None. `day()`, `day_fraction()`, `hour()` and `moon_phase()` are computed from `seconds` on every call.

## Public surface
- **Read:**
  - `day() -> int` (:67): whole days since day 0.
  - `day_fraction() -> float` (:72): 0..1 through today, 0 = midnight, 0.5 = noon.
  - `hour() -> float` (:77): 0..24.
  - `moon_phase() -> float` (:82): `fract(days / LUNAR_DAYS)`, days as a float, `LUNAR_DAYS` = 8.
  - `clock_seconds_for(game_seconds)` (static, :87): game seconds to clock seconds.
- **Write:**
  - `advance(clock_seconds)` (:94): jump forward; emits `time_skipped`. Zero or negative is ignored.
  - `advance_to_hour(h)` (:104): forward to the next time the clock reads `h`. Already at `h` exactly is no jump, not a whole day.
  - `seconds` and `time_scale` are plain vars.
- **Debug Time tab** (`debug/debug_time_panel.gd`, party overview, debug builds only): readout (day, clock, sun elevation, moon phase, what moves the clock), jumps to dawn/noon/dusk/midnight and an hour slider (all `advance_to_hour`, so forward like rest), Next day (`advance(DAY_SECONDS)`), and speed pause/1x/10x/60x (`time_scale`, never saved). It never sets or clears a sky pin; a pinned sky shows as pinned in the readout.
- **Signals out:**
  - `day_changed(day)`: the day changed, from any cause (free-run, a round, a skip), and once on every load. No listeners yet.
  - `time_skipped(from_seconds, to_seconds)`: `advance` or `advance_to_hour` jumped. Not emitted by free-run, rounds or a load. `SkyDriver` (sky.md) snaps the sky on it.
- **Signals in:** `CombatManager.round_started_in(encounter, round)`, connected in `_ready`.

## Depends on
- `WorldManager.context()` (:57): is a world loaded.
- `CombatManager.watched_fight()` (:59, :122) and `round_started_in` (:49).
- `RoundClock.ROUND_SECONDS` (:123): one round of game time.
- `SaveManager.register(&"clock", self)` (:53), deferred out of `_ready` as CurrencyManager does, since SaveManager is created later.

## Assumptions and invariants
- One time of day for the whole game, even with a split party in two worlds. The clock follows the fight the player is watching, not every fight.
- Only forward. Nothing winds it back except a load or a new game.
- A round's game time is RoundClock's `ROUND_SECONDS`, the same 6 s a quiet round is.

## Lifecycle
- **Created** with the autoloads; registers its save section on the next idle frame.
- **New game:** `SaveManager.new_game()` calls `load_state({})` on every registrant, which puts the clock at day 0, 09:00 (`START_HOUR`).
- **Save / load:** `[clock] data = {"milliseconds": int}`. A save with no `clock` section loads as `{}`: day 0, 09:00. A load emits `day_changed`.
- **Travel / world teardown:** held while no world is loaded; picks up again when one is.
- **Combat start / end:** see "How it moves". Ending the fight lets it free-run again.
- **Dialogue / cutscene:** not held (RoundClock holds its worlds; this does not). The sky can be pinned (`SkyDriver.pin`, `pinned_hour`); the clock itself still runs.
- **Quarry raid dusk:** `goblin_quarry.gd` `_fall_dusk()`, under the raid cut's black, calls `advance_to_hour(Celestial.DUSK_HOUR)` once and sets `goblin_raid.dusk_fallen`; time then runs live. The flag stops a retried staging from jumping a day further; a save made mid-raid keeps its clock, so a load does not jump again. This replaced the old environment and sun swap (`_go_dusk`).

## Known issues
| # | Issue | Evidence (file:line) | Status |
|---|---|---|---|
| TIME-1 | Not held during dialogue or a cutscene, unlike RoundClock. The sky can now be pinned (step 8 API; cutscene wiring is step 11), but the clock still runs: the raid cinematic starts at 17:42 and the sun sets (-1°) about 70 real seconds later. | game_clock.gd:56 | NEW |

## Tests
- None yet (planned). Verified by a throwaway headless script on 2026-12-11: free-run from two delta splits, advance + `[clock]` ConfigFile round trip, `new_game()` back to day 0 09:00, rounds of a watched fight add 0.3 each while free-run holds, held with no world.
