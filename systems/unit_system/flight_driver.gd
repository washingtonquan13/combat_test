class_name FlightDriver
extends RefCounted
## How a body with a start and a stop for its flying (CharacterModel's
## fly_start_animation, fly_stop_animation) moves through the air, shown and
## paced together: it goes over into its lean as the unit picks up speed,
## and comes out of it as the unit slows onto its point.
##
## Owned by the unit system (docs/systems/unit.md, "Flight"). Made by
## UnitAnimator, asked by UnitMovement for each tick's ground. A body with
## no such clips has none: it flies at its full speed from the first tick.
##
## The pace is read off the clips' own markers, so retiming a clip retimes
## the unit: "go" and "cruise" in the start (speed picks up between them),
## "slow" and "still" in the stop. A trip too short for both, or mostly
## straight up or down, is a drift: the hover holds and the unit eases from
## end to end.

const GO := &"go"
const CRUISE := &"cruise"
const SLOW := &"slow"
const STILL := &"still"

## A route with less than this share of it level is a drift.
const LEVEL_SHARE := 0.4
## The shortest a drift takes, seconds.
const SHORTEST_DRIFT := 0.45
## Crossfades: into the start, out of the hover or a stop; into the stop.
const BLEND_START := 0.2
const BLEND_STOP := 0.12
## An order this many physics ticks after the last one's end goes on from
## the speed the unit had.
const CARRY_TICKS := 2

enum Phase { NONE, RUN, STOP, DRIFT }

var _unit: Unit = null
var _play: Callable
var _hover: String = ""
var _start: String = ""
var _stop: String = ""
var _go: float = 0.0
var _cruise: float = 0.0
var _slow: float = 0.0
var _still: float = 0.0

var _phase: Phase = Phase.NONE
var _time: float = 0.0
var _speed: float = 0.0
var _drift_seconds: float = 0.0
var _last_tick: int = -100


## `play` is UnitAnimator's own (clip, blend), so every clip change goes
## through one place.
func _init(unit: Unit, player: AnimationPlayer, hover: String, start: String, stop: String, play: Callable) -> void:
	_unit = unit
	_play = play
	_hover = hover
	_start = start
	_stop = stop
	var going: Animation = player.get_animation(start)
	var ending: Animation = player.get_animation(stop)
	_go = going.get_marker_time(GO)
	_cruise = going.get_marker_time(CRUISE)
	_slow = ending.get_marker_time(SLOW)
	_still = ending.get_marker_time(STILL)


## Whether `player` has both clips, marked.
static func fits(player: AnimationPlayer, start: String, stop: String) -> bool:
	if start == "" or stop == "" or not player.has_animation(start) or not player.has_animation(stop):
		return false
	var going: Animation = player.get_animation(start)
	var ending: Animation = player.get_animation(stop)
	return going.has_marker(GO) and going.has_marker(CRUISE) and ending.has_marker(SLOW) and ending.has_marker(STILL)


## A move is ordered: `route` metres in all, `level` of them along the
## ground. An order given under way goes on from the speed it has.
func begin(route: float, level: float) -> void:
	var carried: bool = Engine.get_physics_frames() - _last_tick <= CARRY_TICKS and _speed > 0.0
	var top: float = _unit.travel_speed()
	if not carried:
		_speed = 0.0
	if carried and _phase == Phase.RUN and level >= route * LEVEL_SHARE:
		return
	var needs: float = top * ((_cruise - _go) * 0.5 + _stop_seconds())
	if level < route * LEVEL_SHARE or (route < needs and not carried):
		_phase = Phase.DRIFT
		_time = 0.0
		_drift_seconds = maxf(route * 1.5 / maxf(top, 0.01), SHORTEST_DRIFT)
		_play.call(_hover, BLEND_START)
		return
	_phase = Phase.RUN
	_time = _go if carried else 0.0
	_play.call(_start, BLEND_START)


## How far along its route the unit goes this tick, `left` metres from its
## end.
func travel(delta: float, left: float) -> float:
	_last_tick = Engine.get_physics_frames()
	var top: float = _unit.travel_speed()
	var before: float = _time
	_time += delta
	var step: float = 0.0
	match _phase:
		Phase.RUN:
			_speed = minf(maxf(_speed, top * smoothstep(_go, _cruise, _time)), top)
			step = _speed * delta
			if left <= _speed * _stop_seconds():
				_phase = Phase.STOP
				_time = 0.0
				_play.call(_stop, BLEND_STOP)
		Phase.STOP:
			step = left * _share(_stopped(before), _stopped(_time))
		Phase.DRIFT:
			step = left * _share(smoothstep(0.0, _drift_seconds, before), smoothstep(0.0, _drift_seconds, _time))
		_:
			step = top * delta
	# Never faster than it flies, whatever the phase was left at.
	step = minf(minf(step, top * delta), left)
	_speed = step / maxf(delta, 1e-5)
	return step


## The move is over. Cut short at speed, the body still comes out of its
## lean. Returns whether this shows what comes next.
func finish() -> bool:
	var was: Phase = _phase
	_phase = Phase.NONE
	if was == Phase.RUN:
		_play.call(_stop, BLEND_STOP)
	return was == Phase.RUN or was == Phase.STOP


## Something else takes the body (a landing, a cast, a cutscene).
func abandon() -> void:
	_phase = Phase.NONE
	_speed = 0.0


## Seconds of full speed the stop's ground is worth.
func _stop_seconds() -> float:
	return _slow + (_still - _slow) * 0.5


## The share of the stop's ground behind the unit `t` seconds into it: full
## speed until "slow", eased to nothing at "still".
func _stopped(t: float) -> float:
	if t <= _slow:
		return t / _stop_seconds()
	var span: float = _still - _slow
	var u: float = clampf((t - _slow) / span, 0.0, 1.0)
	return (_slow + span * (u - u * u * u + 0.5 * u * u * u * u)) / _stop_seconds()


## The share of what is left that going from `from` to `to` of the whole covers.
func _share(from: float, to: float) -> float:
	return 1.0 if from >= 1.0 else clampf((to - from) / (1.0 - from), 0.0, 1.0)
