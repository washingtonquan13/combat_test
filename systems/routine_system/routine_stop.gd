class_name RoutineStop
extends Marker3D
## One stop on a PatrolRoutine's round: where to stand, how long, facing
## which way, doing what. The marker's -Z is the way the unit faces there.

## Seconds stood here, picked between the two each visit.
@export var wait_min: float = 2.0
@export var wait_max: float = 4.0
## Faces along the marker's -Z on arriving; off keeps the walk's facing.
@export var face: bool = true
## An activity loop held while stood here (UnitAnimator.play_activity);
## empty is the plain idle.
@export var clip: String = ""
## One-shots into and out of clip.
@export var enter: String = ""
@export var exit: String = ""


func facing() -> Vector3:
	return -global_basis.z
