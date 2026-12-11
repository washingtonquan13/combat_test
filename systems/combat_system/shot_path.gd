class_name ShotPath
extends RefCounted
## The path a shot or a throw travels when it is not the straight line
## from the eye (LineOfSight): an arrow's arc (ArcShot), a thrown thing's
## flight (ThrowPath). A targeting that holds one (AbilityTargeting.shot)
## asks it whether the way is clear, and the aim preview draws its
## points, so the rule, the AI (which asks the targeting) and the line on
## screen are one answer.


## Whether a shot from attacker reaches target with nothing in its way.
func is_clear(_attacker: Unit, _target, _obstruction_mask: int = 1) -> bool:
	return true


## The path to draw for a shot at target: the one is_clear traced.
func points(_attacker: Unit, _target, _obstruction_mask: int = 1) -> PackedVector3Array:
	return PackedVector3Array()
