class_name WanderRoutine
extends Routine
## Ambles about this node: a few steps somewhere within radius, a pause,
## again. Each pause may hold one of idle_clips.

@export var radius: float = 3.0
## Seconds paused between ambles, picked between the two.
@export var pause_min: float = 3.0
@export var pause_max: float = 8.0
## Activity loops a pause may hold, picked at random; empty or "" in the
## list is the plain idle.
@export var idle_clips: PackedStringArray = PackedStringArray()

var _left: float = 0.0
var _paused: bool = false


func _resume() -> void:
	_paused = false
	_left = 0.0


func _halted() -> void:
	_paused = false


func _step(seconds: float) -> void:
	if walking():
		return
	if not _paused:
		_paused = true
		_left = randf_range(pause_min, maxf(pause_min, pause_max))
		if not idle_clips.is_empty():
			hold(idle_clips[randi() % idle_clips.size()])
		return
	_left -= seconds
	if _left > 0.0:
		return
	_left = release()
	if _left > 0.0:
		return
	var angle: float = randf() * TAU
	var reach: float = sqrt(randf()) * radius
	if walk_to(global_position + Vector3(cos(angle), 0.0, sin(angle)) * reach):
		_paused = false
	else:
		_left = 1.0
