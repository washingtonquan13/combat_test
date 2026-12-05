class_name PatrolRoutine
extends Routine
## Walks its RoutineStop children in order, round and round (or there and
## back with ping_pong), standing a while at each.

@export var ping_pong: bool = false

## Arriving within this many metres of a stop is being there.
const THERE: float = 0.8
## Seconds before a walk that would not start is tried again.
const RETRY: float = 1.0
## Walks to a stop that fail this many times in a row: the stop is taken
## where the unit stands, and the round goes on.
const TRIES: int = 3

enum Phase { GOING, STANDING, LEAVING }

var _stops: Array[RoutineStop] = []
var _at: int = 0
var _way: int = 1
var _phase: Phase = Phase.GOING
var _left: float = 0.0
var _tries: int = 0
var _held: bool = false


func _ready() -> void:
	super._ready()
	for child in get_children():
		if child is RoutineStop:
			_stops.append(child)
	if _stops.is_empty():
		push_warning("patrol_routine.gd: %s has no RoutineStop children." % name)
		set_process(false)


func _resume() -> void:
	var best: float = INF
	for i in _stops.size():
		var d: float = _stops[i].global_position.distance_to(unit.global_position)
		if d < best:
			best = d
			_at = i
	_go()


func _halted() -> void:
	_phase = Phase.GOING
	_left = 0.0
	_tries = 0
	_held = false


## The walk a pause stopped is walked again, not counted a failed try; a
## turn it stopped is turned again before the activity is held.
func _unpaused() -> void:
	if _phase == Phase.GOING:
		_go()
	elif _phase == Phase.STANDING and not _held and _stops[_at].face:
		face(_stops[_at].facing())


func _step(seconds: float) -> void:
	_left -= seconds
	match _phase:
		Phase.GOING:
			if walking():
				return
			if _flat_distance(_stops[_at].global_position) > THERE:
				if _left <= 0.0:
					_tries += 1
					if _tries >= TRIES:
						push_warning("patrol_routine.gd: %s can't reach stop %s; taking it where it stands." % [name, _stops[_at].name])
						_arrive()
					else:
						_go()
				return
			_arrive()
		Phase.STANDING:
			# The activity once the turn is done, so a held pose never spins.
			if not _held and not turning():
				var stop: RoutineStop = _stops[_at]
				hold(stop.clip, stop.enter, stop.exit)
				_held = true
			if _left <= 0.0:
				_left = release()
				_phase = Phase.LEAVING
		Phase.LEAVING:
			if _left <= 0.0:
				_next()
				_go()


func _go() -> void:
	if _phase != Phase.GOING:
		_tries = 0
	_phase = Phase.GOING
	_left = RETRY
	if not walk_to(_stops[_at].global_position) and _flat_distance(_stops[_at].global_position) <= THERE:
		_arrive()


func _arrive() -> void:
	var stop: RoutineStop = _stops[_at]
	_tries = 0
	_held = false
	if stop.face:
		face(stop.facing())
	_left = randf_range(stop.wait_min, maxf(stop.wait_min, stop.wait_max))
	_phase = Phase.STANDING


func _next() -> void:
	if _stops.size() < 2:
		return
	if ping_pong and (_at + _way >= _stops.size() or _at + _way < 0):
		_way = -_way
	_at = posmod(_at + _way, _stops.size())


func _flat_distance(point: Vector3) -> float:
	return Vector2(point.x - unit.global_position.x, point.z - unit.global_position.z).length()
