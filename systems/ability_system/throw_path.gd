class_name ThrowPath
extends ShotPath
## A thrown thing's flight as the throw's rule: clear when
## ThrowAbility.flight_path, the sweep the aim preview draws, reaches
## what was aimed at. The throw's targeting holds one, so a throw the
## preview shows stopped is refused and one it shows clear over a low
## wall is allowed.

var _throw: WeakRef


func _init(throw: ThrowAbility = null) -> void:
	_throw = weakref(throw)


func is_clear(attacker: Unit, target, _obstruction_mask: int = 1) -> bool:
	var throw: ThrowAbility = _throw.get_ref()
	if throw == null:
		return true
	if throw.thing is Unit:
		# A living unit flies ArcFlight's arc, cut where it meets a wall
		# (ThrowAbility._launch_unit); the aim is the straight line's.
		return LineOfSight.has_clear_path(attacker,
				PackedVector3Array([LineOfSight.shot_from(attacker), LineOfSight.shot_to(target, attacker)]),
				1, LineOfSight.bodies_of(target), LineOfSight.space_of(target, attacker))
	return not throw.flight_path(attacker, target)["stopped"]


func points(attacker: Unit, target, _obstruction_mask: int = 1) -> PackedVector3Array:
	var throw: ThrowAbility = _throw.get_ref()
	return throw.flight_path(attacker, target)["points"] if throw else PackedVector3Array()
