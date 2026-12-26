class_name ConeTargeting
extends AbilityTargeting
## A cone breathed or sprayed from the caster: fixed at its origin (the
## caster's mouth, held out along the aim), it can only turn, never move. The target is a Vector3
## that only sets the direction; the cone always reaches its full length.
## A Ctrl height drag pitches it up or down (see resolve_target_point),
## clamped to max_pitch_degrees.
##
## The shape is a ConeShape (shape()): a round, flat far end, end_width
## across at length, joined to a vertical line that hangs from the mouth
## to the caster's feet. So a level breath covers the floor from the feet
## out, with no bare wedge in front of the caster. As the aim pitches up
## or down the line shortens, and by point_pitch_degrees it is a plain
## cone from the mouth. Walls shadow it, checked per target from the
## mouth.
##
## Effects ask units_caught() who it hits, the same scan the preview
## outlines, so the two cannot disagree.

@export var length: float = 9.0
## Width across the far end, at length: sets the half-angle.
@export var end_width: float = 9.0
@export var max_pitch_degrees: float = 60.0
## The pitch, up or down, at which the origin line has shrunk to nothing
## and the cone comes from the mouth alone. Level, the line is whole.
@export var point_pitch_degrees: float = 45.0
@export var requires_line_of_sight: bool = true
@export var los_obstruction_mask: int = 1


func half_angle() -> float:
	return atan2(end_width * 0.5, length)


## Where the cone comes from for an aim at target: the mouth's height, as
## far out from the body's axis as the mouth is, but on the aim's bearing
## rather than the head's, so it does not swing about as the body turns
## (or the head sways) to face the aim. A long-necked body breathes from
## its snout, not its chest; a body with no mouth declared breathes from
## its chest (CharacterModel.Anchor.MOUTH).
func origin(attacker: Unit, target: Vector3) -> Vector3:
	var axis: Vector3 = _axis(attacker)
	return axis + _bearing(attacker, target - axis) * _reach(attacker)


## The unit direction the cone points for an aim at target, from origin,
## pitch clamped.
func direction(attacker: Unit, target: Vector3) -> Vector3:
	var axis: Vector3 = _axis(attacker)
	var flat: Vector3 = _bearing(attacker, target - axis)
	var to: Vector3 = target - (axis + flat * _reach(attacker))
	var limit: float = deg_to_rad(max_pitch_degrees)
	# An aim inside the snout's reach still breathes forward, steeply.
	var pitch: float = clampf(atan2(to.y, maxf(to.dot(flat), 0.001)), -limit, limit)
	return flat * cos(pitch) + Vector3.UP * sin(pitch)


## The volume the cone fills for an aim at target: the one answer to
## what it reaches, for the hit test, the preview and the floor it burns.
func shape(attacker: Unit, target: Vector3) -> ConeShape:
	var from: Vector3 = origin(attacker, target)
	var aim: Vector3 = direction(attacker, target)
	var pitch: float = absf(asin(clampf(aim.y, -1.0, 1.0)))
	var whole: float = maxf(0.0, from.y - attacker.global_position.y)
	var drop: float = whole * (1.0 - smoothstep(0.0, deg_to_rad(point_pitch_degrees), pitch))
	return ConeShape.new(from, aim, length, end_width * 0.5, drop)


## The body's own vertical axis at the mouth's height.
func _axis(attacker: Unit) -> Vector3:
	var mouth: Vector3 = attacker.anchor(CharacterModel.Anchor.MOUTH)
	return Vector3(attacker.global_position.x, mouth.y, attacker.global_position.z)


## How far out from the body's axis the mouth is, flat.
func _reach(attacker: Unit) -> float:
	var mouth: Vector3 = attacker.anchor(CharacterModel.Anchor.MOUTH)
	return Vector2(mouth.x - attacker.global_position.x, mouth.z - attacker.global_position.z).length()


## The flat unit bearing of to, or the body's facing when to is straight
## up or down.
func _bearing(attacker: Unit, to: Vector3) -> Vector3:
	var flat := Vector3(to.x, 0.0, to.z)
	if flat.length_squared() < 0.0001:
		flat = Vector3(attacker.visual_forward().x, 0.0, attacker.visual_forward().z)
		if flat.length_squared() < 0.0001:
			flat = Vector3(0.0, 0.0, -1.0)
	return flat.normalized()


func is_valid_target(attacker: Unit, target) -> bool:
	return check(attacker, target) == Reach.OK


## Any point is a direction to breathe in.
func check(_attacker: Unit, target) -> Reach:
	return Reach.OK if target is Vector3 else Reach.INVALID


func expects_point_target() -> bool:
	return true


func takes_aim_height() -> bool:
	return true


## Without a height drag the cone aims level: the point under the cursor
## raised to chest height, so it follows the ground (down a step, up a
## ramp) without nosing into the floor at close range.
func resolve_target_point(click_position: Vector3) -> Vector3:
	if AbilityManager.has_aim_height_override:
		click_position.y = AbilityManager.aim_height_override
	else:
		click_position.y += AIM_LIFT
	return click_position


## Roughly chest height on a human, for the level aim above.
const AIM_LIFT: float = 1.3


## Who a cone aimed at target catches: any of a unit's body points
## (UnitBody.samples: feet, chest, head, and down any tail) inside the
## cone, widened by the radius of the part it lies in, with no wall
## between it and the origin. Never the caster.
func units_caught(attacker: Unit, target, affects_hostiles: bool, affects_allies: bool) -> Array[Unit]:
	var caught: Array[Unit] = []
	if not target is Vector3:
		return caught
	var cone: ConeShape = shape(attacker, target)
	var from: Vector3 = _source(attacker, cone)
	for unit in UnitQuery.living_units_near(attacker):
		if unit == attacker:
			continue
		var is_hostile: bool = attacker.is_hostile_to(unit)
		if is_hostile and not affects_hostiles:
			continue
		if not is_hostile and not affects_allies:
			continue
		if _catches(attacker, unit, cone, from):
			caught.append(unit)
	return caught


## Every prop in the attacker's world the cone touches, in sight of its
## origin (walls shadow it as they do a unit). Touching is judged at the
## prop's nearest point to the cone's middle line and to its floor line,
## each taken as far out as the prop is.
func breakables_caught(attacker: Unit, target) -> Array[Breakable]:
	var caught: Array[Breakable] = []
	if not target is Vector3:
		return caught
	var cone: ConeShape = shape(attacker, target)
	var from: Vector3 = _source(attacker, cone)
	var context: WorldContext = WorldManager.context_for(attacker)
	for node in attacker.get_tree().get_nodes_in_group(&"breakables"):
		var prop := node as Breakable
		if prop == null or not prop.is_alive() or WorldManager.context_for(prop) != context:
			continue
		var out: float = clampf((prop.aim_point() - cone.top).dot(cone.aim) / length, 0.0, 1.0)
		var middle: Vector3 = cone.top.lerp(cone.end(), out)
		var low: Vector3 = cone.foot().lerp(cone.end(), out)
		if not cone.contains(prop.closest_point(middle)) and not cone.contains(prop.closest_point(low)):
			continue
		if not _clear(attacker, prop, from, Space.ends(prop, from)):
			continue
		caught.append(prop)
	return caught


func _catches(attacker: Unit, unit: Unit, cone: ConeShape, from: Vector3) -> bool:
	for sample in unit.body_shape().samples():
		# The part's radius widens what grazes it.
		if cone.contains(Vector3(sample.x, sample.y, sample.z), sample.w) \
				and _clear(attacker, unit, from, Space.flanks(sample, from)):
			return true
	return false


## Where walls shadow the cone from: its top, or the body's own axis when
## the snout is through a wall it stands against.
func _source(attacker: Unit, cone: ConeShape) -> Vector3:
	var axis: Vector3 = _axis(attacker)
	var space: int = Space.of(attacker)
	return cone.top if Space.clear(attacker.get_world_3d(), axis, space, cone.top, space, los_obstruction_mask) else axis


## Whether the cone gets from from to any of points on target. Only what is
## fixed shadows it (Space.clear): bodies and crates are breathed past, a
## cloud that blocks sight does not stop fire, and a pit is reached into and
## out of by its mouth alone, whatever the cone goes through otherwise.
func _clear(attacker: Unit, target: Node, from: Vector3, points: Array[Vector3]) -> bool:
	var mask: int = los_obstruction_mask if requires_line_of_sight else 0
	var passed: Array = LineOfSight.bodies_of(target)
	for point in points:
		if Space.clear(attacker.get_world_3d(), from, Space.of(attacker), point, Space.of_target(target), mask, passed):
			return true
	return false


## Close enough that the cone reaches past the target, not just to it.
func approach_range() -> float:
	return length * 0.7


func indicator_ids() -> Array[StringName]:
	return [&"cone"]


func describe() -> String:
	var s := "Cone, %.0f m long, %.0f m wide at the end" % [length, end_width]
	if requires_line_of_sight:
		s += ", blocked by walls"
	return s
