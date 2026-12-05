class_name PostRoutine
extends Routine
## Stands one spot: walks there, turns to face along this node's -Z, then
## holds its activity (a guard's folded arms, a crouch at the fire, sleep).
## Pulled away (a fight, a cutscene), the unit walks back when it is over.
## Author the node where the unit stands in the scene, facing its way, and
## the unit takes the post at once without a step.

## The activity loop held at the post; empty is the plain idle.
@export var clip: String = ""
## One-shots into and out of clip.
@export var enter: String = ""
@export var exit: String = ""
## The activity is sleep: the unit sees nothing while it holds it, so it
## spots no one until something wakes it (a fight, a cutscene).
@export var asleep: bool = false

const THERE: float = 0.8
const RETRY: float = 1.0

var _posted: bool = false
var _retry: float = 0.0


func _resume() -> void:
	_posted = false
	_retry = 0.0


func _halted() -> void:
	_posted = false


func _step(seconds: float) -> void:
	if _posted or walking():
		return
	# Still holding it (a screen paused the routine, nothing moved it):
	# already at the post, no turn and no enter clip again.
	if holding(clip):
		_posted = true
		return
	var flat := Vector2(global_position.x - unit.global_position.x, global_position.z - unit.global_position.z)
	if flat.length() <= THERE:
		if not turning():
			face(-global_basis.z)
		# Held once the turn is done, so a held pose never spins.
		if _faced():
			hold(clip, enter, exit, asleep)
			_posted = true
		return
	_retry -= seconds
	if _retry <= 0.0:
		_retry = RETRY
		walk_to(global_position)


func _faced() -> bool:
	var forward: Vector3 = unit.visual_forward()
	forward.y = 0.0
	var want: Vector3 = -global_basis.z
	want.y = 0.0
	return forward.length() > 1e-3 and want.length() > 1e-3 \
			and rad_to_deg(forward.normalized().angle_to(want.normalized())) <= FACED_DEGREES * 2.0
