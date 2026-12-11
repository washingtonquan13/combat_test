class_name RangedEnemyTargeting
extends AbilityTargeting
## Ranged range + line-of-sight check. Same edge-to-edge distance
## convention as MeleeEnemyTargeting, plus an optional raycast (see
## LineOfSight) that melee targeting has no equivalent concept of —
## exactly the kind of field that used to sit unused on every melee
## ability before the component split, and now simply doesn't exist
## anywhere near melee abilities at all.

@export var max_range: float = 8.0
@export var requires_line_of_sight: bool = true
## Physics layer LoS raycasts treat as blocking (walls/terrain — not
## units; see LineOfSight's doc comment for why units don't block shots).
@export var los_obstruction_mask: int = 1


func is_valid_target(attacker: Unit, target) -> bool:
	return check(attacker, target) == Reach.OK


func check(attacker: Unit, target) -> Reach:
	if target is Vector3 and aims_at_ground:
		if maxf(attacker.global_position.distance_to(target) - attacker.radius, 0.0) > max_range:
			return Reach.OUT_OF_RANGE
		if requires_line_of_sight and not _has_shot(attacker, target):
			return Reach.BLOCKED
		return Reach.OK
	if target is Breakable:
		if not target.is_alive():
			return Reach.INVALID
		if target.gap_from(attacker) > max_range:
			return Reach.OUT_OF_RANGE
		if requires_line_of_sight and not _has_shot(attacker, target):
			return Reach.BLOCKED
		return Reach.OK
	if not target is Unit:
		return Reach.INVALID
	if attacker.edge_distance_to(target) > max_range:
		return Reach.OUT_OF_RANGE
	if requires_line_of_sight and not _has_shot(attacker, target):
		return Reach.BLOCKED
	return Reach.OK


## Whether the shot reaches target: along its own path when it has one
## (shot: an arrow's arc, a throw's flight), else the straight line.
func _has_shot(attacker: Unit, target) -> bool:
	if shot:
		return shot.is_clear(attacker, target, los_obstruction_mask)
	if target is Vector3:
		return LineOfSight.has_clear_shot_to_point(attacker, target, los_obstruction_mask)
	if target is Breakable:
		return LineOfSight.has_clear_shot_to_breakable(attacker, target, los_obstruction_mask)
	return LineOfSight.has_clear_shot(attacker, target, los_obstruction_mask)


func approach_range() -> float:
	return max_range


func targets_single_enemy() -> bool:
	return true


func indicator_ids() -> Array[StringName]:
	return [&"line_of_sight"]


func describe() -> String:
	var s := "Ranged, range %.1f" % max_range
	if requires_line_of_sight:
		s += ", requires line of sight"
	return s
