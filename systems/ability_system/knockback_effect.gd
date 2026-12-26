class_name KnockbackEffect
extends AbilityEffect
## Shove: sends the TARGET flying directly away from the caster, the way
## Jump flies the jumper (ArcFlight: same curve, same bypass of
## move_and_slide() and path-finding). How far is the caster's ST through
## the jump formula (ArcFlight.strength_distance), a placeholder until
## Shove gets its own ST-vs-weight rule. distance_from_strength off falls
## back to the fixed distance.
##
## Where it lands: for a GROUNDED target the spot is snapped onto a valid
## supported cell (NavigationGrid.nearest_valid_point), so it can't land
## inside a wall, in the void or inside another unit; with nowhere valid
## nearby it stays put. A FLYING target keeps its altitude and isn't
## snapped. A wall on the way (ArcFlight.clear_fraction) stops it short
## against the wall, where it drops; landing far below where it was hurts
## (ArcFlight.take_fall).
##
## Doesn't touch anyone's move_remaining: being shoved isn't the target's
## own movement. Area3D overlaps (Grease and the like) still fire, since
## the physics engine sees the shape move whatever moved it.
##
## With nobody casting it (AbilityRunner, an AreaTargeting: a Hydrosphere's
## water pulse) it shoves everyone in the area straight out from the
## middle, the fixed `distance` (there is no ST to read).

@export var distance_from_strength: bool = true
## See ArcFlight.StrengthRule.
@export var strength_rule: ArcFlight.StrengthRule = ArcFlight.StrengthRule.ROUNDED
## Used when distance_from_strength is off.
@export var distance: float = 3.0
## The flight itself is Jump's: its peak (jump.tres flight_arc_height
## 1.5 m) and its time (ArcFlight.duration, by distance), so a shoved
## body flies like a jumper does.
@export var arc_height: float = 1.5


func push_distance(attacker: Unit) -> float:
	if not distance_from_strength:
		return distance
	return ArcFlight.strength_distance(attacker.get_stat_unhalved(StatIds.ST), strength_rule)


func apply(attacker: Unit, target, _ability: Ability, _is_critical: bool) -> Dictionary:
	if not target is Unit:
		return {}
	var destination = landing_point(attacker, target)
	if destination == null:
		return {}
	var actual_distance: float = target.global_position.distance_to(destination)
	if actual_distance > 0.001:
		ArcFlight.fly(target, destination, arc_height)
	return {"knockback_distance": actual_distance}


## Where target would land shoved by attacker, or null when they stand on
## the same spot (no direction to push). A wall on the way stops it short
## (_stop_short).
func landing_point(attacker: Unit, target: Unit):
	return landing_from(attacker.global_position, target, push_distance(attacker))


## Where target would land shoved `push` metres straight away from `from`.
func landing_from(from: Vector3, target: Unit, push: float):
	var to: Vector3 = target.global_position
	var offset: Vector3 = to - from
	offset.y = 0.0
	if offset.length() < 0.001:
		return null
	var direction: Vector3 = offset.normalized()
	var landing: Vector3 = _land(target, to + direction * push)
	var clear: float = ArcFlight.clear_fraction(target, to, landing, arc_height)
	if clear >= 1.0:
		return landing
	return _stop_short(target, direction, (landing - to).length() * clear)


## Where target ends up shoved toward a wall `reach` metres away along
## direction: back off it by its radius and land below there (it may
## drop). Stays put when even that path is blocked.
func _stop_short(target: Unit, direction: Vector3, reach: float) -> Vector3:
	var to: Vector3 = target.global_position
	var short: float = reach - target.radius
	if short <= 0.05:
		return to
	var landing: Vector3 = _land(target, to + direction * short)
	if ArcFlight.clear_fraction(target, to, landing, arc_height) < 1.0:
		return to
	return landing


## A flying target stays at its height; a grounded one comes down on the
## nearest valid cell (NavigationGrid), or stays put with none. The snap
## starts from the ground under point, not point itself: its search only
## reaches a few metres, so off a high ledge it would find nothing.
func _land(target: Unit, point: Vector3) -> Vector3:
	var to: Vector3 = target.global_position
	if target.is_flying():
		return Vector3(point.x, to.y, point.z)
	var tree: SceneTree = target.get_tree()
	var clearance: float = target.radius + target.avoidance_margin
	# Off the edge of a pit it comes down on the pit's floor.
	var hole := Space.pit(Space.of_point(point + Vector3.DOWN * 0.5, target))
	if hole == null:
		hole = Space.pit(Space.of(target)) # in one already, its wall stops it
	if hole != null:
		point = hole.keep_in(Vector3(point.x, hole.global_position.y - hole.depth, point.z))
		var down: Dictionary = Space.as_if(target, hole.get_instance_id(),
				NavigationGrid.nearest_valid_point.bind(tree, point, clearance, false, target))
		return down.point if down.found else to
	point.y = NavigationGrid.ground_height_at(tree, point, target)
	var snap: Dictionary = NavigationGrid.nearest_valid_point(tree, point, clearance, false, target)
	return snap.point if snap.found else to


## Nobody cast it: everyone in the area, out from point (see the header).
func apply_from(source: Node3D, point: Vector3, ability: Ability) -> Dictionary:
	var targeting := ability.targeting as AreaTargeting
	if targeting == null:
		return {}
	var shoved: Array[Unit] = []
	for unit in targeting.units_around(source, point):
		var destination = landing_from(point, unit, distance)
		if destination == null or unit.global_position.distance_to(destination) <= 0.001:
			continue
		ArcFlight.fly(unit, destination, arc_height)
		shoved.append(unit)
	return {"shoved": shoved}


func can_apply_from() -> bool:
	return true


func describe() -> String:
	if distance_from_strength:
		return "Knockback by ST"
	return "Knockback %.1fm" % distance
