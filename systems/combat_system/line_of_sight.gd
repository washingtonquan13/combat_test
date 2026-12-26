class_name LineOfSight
extends RefCounted
## BG3-style line of sight: a physics raycast from the attacker's eye to
## the body or spot aimed at (shot_from / shot_to), blocked only by
## walls/terrain (obstruction_mask) — not by other units. Units
## deliberately don't block shots here, matching how BG3 itself behaves:
## an ally or enemy standing between you and your target doesn't prevent
## you from shooting past them, only the environment does.
##
## Indicators draw shot_from -> shot_to, the segment the rule traces, so a
## line on screen can never disagree with the answer it is coloured by.

## How near the end of the ray a wall may be met and still be the thing
## aimed at rather than cover. A shot at a wall (an arrow loosed into it,
## a Fire Bolt at a wall face) ends ON that wall, so the ray always meets
## it at the very end, and without this every wall the player aimed at
## read as blocking.
const STRUCK_SURFACE_SLACK: float = 0.1

## How far above an aimed point the ray is traced to. An aimed point lies
## ON the floor, and a ray grazing the floor towards it meets every
## centimetre of unevenness on the way; ending it this far up lets a
## bump that small pass while a crate or a pit lip still blocks. Too
## small to see: the indicator line ends at the point itself.
const SURFACE_CLEARANCE: float = 0.1


## Where a shot leaves the attacker: its eye anchor (CharacterModel.Anchor
## .EYE, "where this body sees from, and where its shots originate"). An
## explicit eye_height above the feet wins, for a caller that means a
## fixed one.
static func shot_from(attacker: Unit, eye_height: float = NAN) -> Vector3:
	if is_nan(eye_height):
		return attacker.anchor(CharacterModel.Anchor.EYE)
	return attacker.global_position + Vector3(0, eye_height, 0)


## Where a shot at target lands. A Vector3 is exactly where it was aimed.
## A Unit aimed at a `location` (the skull) is that part
## (UnitBody.strike_point) when the attacker can see it; otherwise, or
## with none, its first point (UnitBody.sight_points: chest, then head,
## then down a tail) the attacker can see - a man behind a low wall is
## shot in the head, a dragon round a corner in the tail - or its chest
## when none is clear or no attacker is given. The one answer the rule
## traces and every indicator and missile follows, so the line on screen
## is the line tested.
static func shot_to(target, attacker: Unit = null, obstruction_mask: int = 1, location: HitLocation = null) -> Vector3:
	if target is Breakable:
		return target.aim_point()
	if not target is Unit:
		return target
	var body := target as Unit
	if location:
		var part: Vector3 = body.body_shape().strike_point(location)
		if attacker == null or _clear(attacker, shot_from(attacker), part, obstruction_mask, [body.get_rid()], null, Space.of(body)):
			return part
	if attacker:
		var seen = _first_visible(attacker, shot_from(attacker), body, obstruction_mask)
		if seen != null:
			return seen
	return body.anchor(CharacterModel.Anchor.CHEST)


## The space a target is in: a prop's for a Breakable, and for a spot the one
## the attacker sees there.
static func space_of(target, attacker: Node3D) -> int:
	if target is Vector3:
		return Space.of_point(target, attacker)
	return Space.of_target(target)


## Whether any part of target can be seen from the attacker's eye (see
## shot_to for the order they are tried in).
static func has_clear_shot(
	attacker: Unit,
	target: Unit,
	obstruction_mask: int = 1,
	eye_height: float = NAN
) -> bool:
	return _first_visible(attacker, shot_from(attacker, eye_height), target, obstruction_mask) != null


## Whether the attacker can SEE any part of target: has_clear_shot by the
## sight rules (SightTags) rather than the shot's. A collider tagged
## see-through is looked past, and a prop tagged as blocking sight stops
## the eye even where a shot would pass. What hides units in the dark
## (SightMask) and what detection asks (can_see_from); targeting still
## asks has_clear_shot.
static func can_see(attacker: Unit, target: Unit, obstruction_mask: int = 1) -> bool:
	var blockers := SightTags.blocker_boxes(attacker.get_tree(), attacker.get_world_3d())
	return _first_visible(attacker, shot_from(attacker), target, obstruction_mask, blockers) != null


## can_see from an eye already found, with the SightTags blocker boxes
## already gathered - for a detection sweep, which asks this for many
## pairs and should not walk the BLOCKS group for each one.
static func can_see_from(attacker: Unit, from: Vector3, target: Unit, obstruction_mask: int, sight_blockers: Array[AABB]) -> bool:
	return _first_visible(attacker, from, target, obstruction_mask, sight_blockers) != null


## The first of target's sight points with a clear line from from, or null.
## The chest alone first: in the open it is the answer, and detection asks
## this for every observer and subject each sweep - the rest of the body
## is only built when the chest is hidden.
## sight_blockers non-null asks by the sight rules (see can_see).
static func _first_visible(attacker: Unit, from: Vector3, target: Unit, obstruction_mask: int, sight_blockers = null):
	var exclude: Array = [target.get_rid()]
	var chest: Vector3 = target.anchor(CharacterModel.Anchor.CHEST)
	if _clear(attacker, from, chest, obstruction_mask, exclude, sight_blockers, Space.of(target)):
		return chest
	var points: Array[Vector3] = target.body_shape().sight_points()
	for i in range(1, points.size()):
		if _clear(attacker, from, points[i], obstruction_mask, exclude, sight_blockers, Space.of(target)):
			return points[i]
	return null


## Whether the middle of a Breakable's box can be seen: the prop's own
## collision body is not cover for itself.
static func has_clear_shot_to_breakable(attacker: Unit, target: Breakable, obstruction_mask: int = 1) -> bool:
	return _clear(attacker, shot_from(attacker), target.aim_point(), obstruction_mask, bodies_of(target), null, space_of(target, attacker))


## The collision bodies a shot at target passes through rather than
## meets as cover: the target's own.
static func bodies_of(target) -> Array:
	var bodies: Array = []
	if target is Unit:
		bodies.append(target.get_rid())
	elif target is Breakable:
		var prop := (target as Breakable).prop()
		if prop is CollisionObject3D:
			bodies.append((prop as CollisionObject3D).get_rid())
		for body in prop.find_children("*", "CollisionObject3D", true, false) if prop else []:
			bodies.append((body as CollisionObject3D).get_rid())
	return bodies


## The points a shot at target may end on, in the order they are tried
## (see shot_to): a body's chest and then the rest of it, a prop's
## middle, a spot lifted clear of the floor it lies on.
static func aim_points(target) -> Array[Vector3]:
	var ends: Array[Vector3] = []
	if target is Breakable:
		ends.append(target.aim_point())
	elif target is Unit:
		ends.append(target.anchor(CharacterModel.Anchor.CHEST))
		var rest: Array[Vector3] = target.body_shape().sight_points()
		for i in range(1, rest.size()):
			ends.append(rest[i])
	elif target is Vector3:
		ends.append(target + Vector3(0, SURFACE_CLEARANCE, 0))
	return ends


## _clear for a shot that curves (ArcShot): whether `points`, traced
## piece by piece, meets nothing solid before its end. Bodies are stepped
## past as on the straight line, and only a surface met at the very end
## is the thing aimed at. `to_space` is the target's (space_of); left out, it
## is what the attacker sees at the end.
static func has_clear_path(attacker: Unit, points: PackedVector3Array, obstruction_mask: int = 1, extra_exclude: Array = [], to_space := -1) -> bool:
	if points.size() < 2:
		return true
	var space_state := attacker.get_world_3d().direct_space_state
	var exclude: Array = [attacker.get_rid()]
	exclude.append_array(extra_exclude)
	var end: Vector3 = points[points.size() - 1]
	if to_space < 0:
		to_space = Space.of_point(end, attacker)
	var way := Space.pieces_along(points, Space.of(attacker), to_space)
	if not Space.arrives(way, to_space):
		return false
	for piece: Array in way:
		var query := PhysicsRayQueryParameters3D.create(piece[0], piece[1])
		query.collision_mask = Space.mask_in(piece[2], obstruction_mask)
		while true:
			query.exclude = exclude
			var result := space_state.intersect_ray(query)
			if result.is_empty():
				break
			if result.collider is Unit:
				exclude.append(result.rid)
				continue
			if result.position.distance_to(end) <= STRUCK_SURFACE_SLACK + SURFACE_CLEARANCE:
				return not SurfaceManager.blocks_sight(attacker, points[0], end)
			return false
	return not SurfaceManager.blocks_sight(attacker, points[0], end)


## Line of sight from the attacker's eye to point itself, not to a point
## an eye-height above it: low cover in front of the spot blocks, and a
## spot under a low overhang that the eye can see is not refused.
static func has_clear_shot_to_point(
	attacker: Unit,
	point: Vector3,
	obstruction_mask: int = 1,
	eye_height: float = NAN,
	extra_exclude: Array = []
) -> bool:
	return _clear(attacker, shot_from(attacker, eye_height), point + Vector3(0, SURFACE_CLEARANCE, 0), obstruction_mask, extra_exclude, null, Space.of_point(point, attacker))


static func _clear(attacker: Unit, from: Vector3, to: Vector3, obstruction_mask: int, extra_exclude: Array, sight_blockers = null, to_space := -1) -> bool:
	if to_space < 0:
		to_space = Space.of_point(to, attacker)
	if sight_blockers:
		for piece: Array in Space.pieces(from, Space.of(attacker), to, to_space):
			if piece[2] == Space.WORLD and SightTags.crosses(sight_blockers, piece[0], piece[1]):
				return false
	var exclude: Array = [attacker.get_rid()]
	exclude.append_array(extra_exclude)

	# Units share layer 1 with the walls, so a body met on the way is
	# stepped past rather than read as cover. So is, for sight, a collider
	# tagged see-through.
	while true:
		var result := Space.ray(attacker.get_world_3d(), from, Space.of(attacker), to, to_space, obstruction_mask, exclude)
		if result.has("blocked"):
			return false
		if result.is_empty():
			# Clear of walls; a cloud that blocks sight (Fog) still can.
			return not SurfaceManager.blocks_sight(attacker, from, to)
		var looked_past: bool = sight_blockers != null and SightTags.is_see_through(result.collider)
		if not result.collider is Unit and not looked_past:
			# The surface the shot was aimed at, not something in front of it.
			if result.position.distance_to(to) <= STRUCK_SURFACE_SLACK + SURFACE_CLEARANCE:
				return not SurfaceManager.blocks_sight(attacker, from, to)
			return false
		exclude.append(result.rid)
	return true
