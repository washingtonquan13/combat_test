class_name AreaTargeting
extends AbilityTargeting
## Targets a ground point for an area-of-effect ability — target here is
## a Vector3, not a Unit. Checks max_range (straight-line from caster)
## and, optionally, line of sight to the target POINT itself — same
## LineOfSight raycast RangedEnemyTargeting uses for a single unit, aimed
## at a location instead (see LineOfSight.has_clear_shot_to_point).
##
## Deliberately doesn't require the point to be on walkable navmesh the
## way GroundPointTargeting (Jump) does — an AoE center is just where the
## blast goes off, not somewhere the caster needs to stand.
##
## radius is the blast's area of effect — the SINGLE source of truth for
## it, read by every area-based AbilityEffect on the same ability (see
## AreaDamageEffect, AreaApplyStatusEffect) via ability.targeting.radius,
## rather than each effect carrying its own separate radius field. That
## used to be two independently-set numbers that had to be manually kept
## equal to guarantee "the status applies to exactly who the damage
## hits" — now there's structurally only one number to set at all.

@export var max_range: float = 10.0
@export var radius: float = 3.0
@export var requires_line_of_sight: bool = true
@export var los_obstruction_mask: int = 1


func is_valid_target(attacker: Unit, target) -> bool:
	return check(attacker, target) == Reach.OK


func check(attacker: Unit, target) -> Reach:
	if not target is Vector3:
		return Reach.INVALID

	var destination: Vector3 = target

	if attacker.global_position.distance_to(destination) > max_range:
		return Reach.OUT_OF_RANGE

	# Along the cast's own path when it has one (shot: a thrown flask's
	# flight), else the straight line.
	var clear: bool = shot.is_clear(attacker, destination, los_obstruction_mask) if shot \
			else LineOfSight.has_clear_shot_to_point(attacker, destination, los_obstruction_mask)
	if requires_line_of_sight and not clear:
		return Reach.BLOCKED

	return Reach.OK


## Everyone whose edge is within radius of the point, with nothing fixed
## in between (Space.reaches).
func units_caught(attacker: Unit, target, affects_hostiles: bool, affects_allies: bool) -> Array[Unit]:
	if not target is Vector3:
		return []
	return UnitQuery.area_affected(attacker.get_tree(), attacker, target, radius, affects_hostiles, affects_allies)


## Everyone whose edge is within radius of the point, on any side: the
## cast nobody made (Trap; AbilityEffect.apply_from).
func units_around(source: Node3D, point: Vector3) -> Array[Unit]:
	return UnitQuery.area_around(source, point, radius)


## Every prop in the attacker's world whose box reaches into the sphere.
func breakables_caught(attacker: Unit, target) -> Array[Breakable]:
	if not target is Vector3:
		return [] as Array[Breakable]
	return breakables_around(attacker, target)


## Every prop in source's world whose box reaches into the sphere at
## point, by the rule for units (Space.reaches). source is the caster, or the trap when nobody cast it.
func breakables_around(source: Node3D, point: Vector3) -> Array[Breakable]:
	var caught: Array[Breakable] = []
	var context: WorldContext = WorldManager.context_for(source)
	var space: int = Space.of_point(point, source)
	var eye: Variant = LineOfSight.shot_from(source) if source is Unit else null
	for node in source.get_tree().get_nodes_in_group(&"breakables"):
		var prop := node as Breakable
		if prop == null or not prop.is_alive() or WorldManager.context_for(prop) != context:
			continue
		if prop.closest_point(point).distance_to(point) <= radius \
				and Space.reaches(source.get_world_3d(), point, space, prop, eye):
			caught.append(prop)
	return caught


func expects_point_target() -> bool:
	return true


func indicator_ids() -> Array[StringName]:
	return [&"area"]


func describe() -> String:
	var s := "Area target, range %.1f, radius %.1f" % [max_range, radius]
	if requires_line_of_sight:
		s += ", requires line of sight"
	return s
