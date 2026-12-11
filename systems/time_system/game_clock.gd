extends Node
## The game's time of day: one continuous count of clock seconds. A game
## day is DAY_SECONDS of real time (72 minutes), so one real second is 20
## game seconds. The sky reads it; rest and travel skip it forward.
##
## How it moves:
##  - Out of a fight it free-runs: `_process` adds `delta * time_scale`.
##    Never a per-frame constant, so the rate does not depend on frame rate.
##  - It holds while the tree is paused (the default process mode) and
##    while no world is loaded (`WorldManager.context()` is null: the main
##    menu, a load's teardown).
##  - While the fight the player is watching runs
##    (`CombatManager.watched_fight()`), it does not free-run. Each of that
##    fight's rounds (`CombatManager.round_started_in`) advances it by one
##    round of game time, `RoundClock.ROUND_SECONDS` game seconds (0.3
##    clock seconds). A fight in a world the player is not looking at does
##    not hold it.
##
## RoundClock is a different thing: the 6-second beat that ticks statuses
## and ages surfaces, per world. This is the calendar time of day, one
## for the whole game. See docs/systems/time.md.
##
## Persisted as the `clock` section (save_state / load_state).

## A day changed, from any cause: free-run, a round, a skip, a load.
signal day_changed(day: int)
## advance() or advance_to_hour() moved the clock in one jump.
signal time_skipped(from_seconds: float, to_seconds: float)

## Clock seconds in one game day: 72 real minutes.
const DAY_SECONDS: float = 4320.0
## Game seconds in one game day.
const GAME_DAY_SECONDS: float = 86400.0
## Game days in one lunar month (moon_phase()).
const LUNAR_DAYS: float = 8.0
## Where a new game (or a save with no `clock` section) starts: day 0.
const START_HOUR: float = 9.0

## Clock seconds since day 0, midnight. The one piece of state.
var seconds: float = START_HOUR / 24.0 * DAY_SECONDS
## Free-run speed. 1.0 is the real rate; rounds and skips ignore it.
var time_scale: float = 1.0


## Deferred for the reason CurrencyManager gives: this autoload is created
## before SaveManager, whose identifier is not resolvable yet here.
func _ready() -> void:
	_register_persistence.call_deferred()
	CombatManager.round_started_in.connect(_on_round_started_in)


func _register_persistence() -> void:
	SaveManager.register(&"clock", self)


func _process(delta: float) -> void:
	if WorldManager.context() == null:
		return
	if CombatManager.watched_fight() != null:
		return
	_set_seconds(seconds + delta * time_scale)


# --- Read ------------------------------------------------------------

## Whole game days since day 0.
func day() -> int:
	return int(floor(seconds / DAY_SECONDS))


## How far through today, 0..1; 0 is midnight, 0.5 noon.
func day_fraction() -> float:
	return fposmod(seconds, DAY_SECONDS) / DAY_SECONDS


## Hour of today, 0..24.
func hour() -> float:
	return day_fraction() * 24.0


## The moon's phase, 0..1 over LUNAR_DAYS, from days as a float.
func moon_phase() -> float:
	return fposmod(seconds / DAY_SECONDS / LUNAR_DAYS, 1.0)


## Clock seconds for `game_seconds` of game time.
static func clock_seconds_for(game_seconds: float) -> float:
	return game_seconds * DAY_SECONDS / GAME_DAY_SECONDS


# --- Write -----------------------------------------------------------

## Jump forward by `clock_seconds` (rest, travel). Negative is refused.
func advance(clock_seconds: float) -> void:
	if clock_seconds <= 0.0:
		return
	var from: float = seconds
	_set_seconds(seconds + clock_seconds)
	time_skipped.emit(from, seconds)


## Jump forward to the next time the clock reads hour `h` (0..24). Already
## at `h` exactly is no jump, not a whole day.
func advance_to_hour(h: float) -> void:
	var target: float = fposmod(h, 24.0) / 24.0 * DAY_SECONDS
	advance(fposmod(target - fposmod(seconds, DAY_SECONDS), DAY_SECONDS))


# --- Internals -------------------------------------------------------

func _set_seconds(value: float) -> void:
	var before: int = day()
	seconds = value
	if day() != before:
		day_changed.emit(day())


## One round of the watched fight is one round of game time. Rounds of a
## fight the player is not watching do not move the clock; it free-runs
## through them instead.
func _on_round_started_in(encounter: Encounter, _round_number: int) -> void:
	if encounter == CombatManager.watched_fight():
		_set_seconds(seconds + clock_seconds_for(RoundClock.ROUND_SECONDS))


# --- Save ------------------------------------------------------------

## Whole milliseconds as an int, not the float: ConfigFile writes a float
## with about 6 significant digits (9720.123 is saved as 9720.12), which
## by day 100 would round the clock to the nearest clock second.
func save_state() -> Dictionary:
	return {"milliseconds": int(round(seconds * 1000.0))}


## {} (a save with no `clock` section, or a new game) is day 0, 09:00.
## Emits day_changed, as a load is an external change to the day.
func load_state(state: Dictionary) -> void:
	if state.has("milliseconds"):
		seconds = int(state["milliseconds"]) / 1000.0
	else:
		seconds = START_HOUR / 24.0 * DAY_SECONDS
	day_changed.emit(day())
