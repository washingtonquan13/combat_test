class_name Space
## Which space a thing is in. Everything is in the ordinary world (0) until
## something puts it in another: a pit, by the pit's instance id. Two things
## can stand at one place and share nothing, because they are in different
## spaces; a pit's mouth is the one way across.
##
## The ordinary world needs no code: what is in a pit is on a physics layer
## nothing out here looks at, and in a grid of its own (NavigationGrid reads
## the same meta). So only what crosses, or looks from inside, asks here.

const KEY := &"space"
const WORLD := 0
## Physics layers for pits. Only pits that overlap need different ones.
const LAYERS: Array[int] = [1 << 23, 1 << 24, 1 << 25, 1 << 26, 1 << 27, 1 << 28]
## All of them.
const PITS := 63 << 23
## The render layer that goes with each: a pit's walls and who is in it.
const LOOKS: Array[int] = [1 << 2, 1 << 3, 1 << 4, 1 << 5, 1 << 6, 1 << 7]
const ALL_LOOKS := 0b11111100
## The ordinary grid's sight of a mouth: nothing collides with it.
const NAV_LAYER := 1 << 29
## How far above a mouth a flying body counts as in it (swept_in).
const OVER_MOUTH := 1.2


static func of(thing: Object) -> int:
	return thing.get_meta(KEY, WORLD) if thing != null else WORLD


static func pit(space: int) -> Pit:
	return instance_from_id(space) as Pit if space != WORLD else null


## The physics layer standing for "solid" in a space.
static func solid(space: int) -> int:
	var hole := pit(space)
	return hole.layer if hole != null else 1


## A mask meant for the ordinary world, as it reads in a space.
static func mask_in(space: int, mask: int) -> int:
	return (mask & ~1) | solid(space) if mask & 1 else mask


static func enter(thing: Node3D, space: int) -> void:
	if space != WORLD and pit(space) == null:
		space = WORLD # it closed meanwhile
	if of(thing) == space:
		return
	var from := solid(of(thing))
	var to := solid(space)
	if space == WORLD:
		thing.remove_meta(KEY)
	else:
		thing.set_meta(KEY, space)
	if thing.has_method("swap_solid"):
		thing.swap_solid(from, to)
	var bodies: Array[Node] = thing.find_children("*", "PhysicsBody3D", true, false)
	bodies.append(thing)
	for body in bodies:
		if body is PhysicsBody3D:
			body.collision_layer = swapped(body.collision_layer, from, to)
			body.collision_mask = swapped(body.collision_mask, from, to)


static func swapped(mask: int, from: int, to: int) -> int:
	return (mask & ~from) | to if mask & from else mask


## The space a point is in for someone looking at it: down a pit, if they
## are in it or stand over its mouth, else what is ordinarily there.
static func of_point(point: Vector3, seen_by: Node3D) -> int:
	if _meant != null:
		return _meant
	var own := of(seen_by)
	var here := pit(own)
	if here != null and here.holds(point):
		return own
	# Another pit is looked into from this one's mouth.
	var eye := maxf(seen_by.global_position.y, here.global_position.y) if here != null else seen_by.global_position.y
	for hole: Pit in seen_by.get_tree().get_nodes_in_group(Pit.GROUP):
		if hole != here and hole.get_world_3d() == seen_by.get_world_3d() and hole.holds(point) and eye > hole.global_position.y - 1.0:
			return hole.get_instance_id()
	return WORLD


## The space a thing let go of at a point in the air falls into: a pit's when
## it is over the mouth.
static func below(point: Vector3, seen_by: Node3D) -> int:
	var here := pit(of(seen_by))
	if here != null and here.over_mouth(point, 3.0):
		return of(seen_by)
	for hole: Pit in seen_by.get_tree().get_nodes_in_group(Pit.GROUP):
		if hole != here and hole.get_world_3d() == seen_by.get_world_3d() and hole.over_mouth(point, 3.0) and point.y > hole.global_position.y - 0.1:
			return hole.get_instance_id()
	return WORLD


## The space a body flying a curve is swept in over the piece from..to, being
## in `space` and bound for `goal`. A body has width and the floor is not cut,
## so it is the pit's from a little above the mouth. In and out by the mouth
## alone: under the ground's level a pit is left by nothing.
static func swept_in(space: int, from: Vector3, to: Vector3, goal: int) -> int:
	var hole := pit(space)
	if hole != null and (hole.over_mouth(to, OVER_MOUTH) or from.y < hole._ground_at_mouth(from) + 0.05):
		return space
	hole = pit(goal)
	return goal if hole != null and hole.over_mouth(to, OVER_MOUTH) and from.y > hole.global_position.y - 0.6 else WORLD


static var _meant: Variant = null

## Runs `what` with every point it names taken to be in `space`: an order from
## someone who pointed at a place and so knows which of two it is (the player's
## click, a walk up to a thing). Null leaves of_point to work it out.
static func meaning(space: Variant, what: Callable) -> Variant:
	var before: Variant = _meant
	_meant = space
	var answer: Variant = what.call()
	_meant = before
	return answer


## Runs `what` with a unit taken to be in `space`, for a question about
## somewhere it is not yet (the far end of a climb, where a jump lands).
static func as_if(unit: Object, space: int, what: Callable) -> Variant:
	var own := of(unit)
	if own == space:
		return what.call()
	_mark(unit, space)
	var answer: Variant = what.call()
	_mark(unit, own)
	return answer


static func _mark(unit: Object, space: int) -> void:
	if space == WORLD:
		unit.remove_meta(KEY)
	else:
		unit.set_meta(KEY, space)


## A straight line from one space to another, as the pieces it runs in:
## [from, to, space] each. Through a mouth where it meets one, else all of
## it where it starts, where the floor or the pit's wall will stop it.
static func pieces(from: Vector3, from_space: int, to: Vector3, to_space: int) -> Array:
	from_space = _out(from, from_space)
	if from_space != WORLD:
		var up: Variant = pit(from_space).crossing(from, to) if pit(from_space) else null
		if up == null:
			return [[from, to, from_space]]
		return [[from, up, from_space]] + pieces(up + Vector3.UP * 0.02, WORLD, to, to_space)
	var down: Variant = pit(to_space).crossing(from, to) if pit(to_space) else null
	if down == null:
		return [[from, to, WORLD]]
	return [[from, down + Vector3.UP * 0.02, WORLD], [down, to, to_space]]


## `pieces` along a line with corners (an arc), which may leave a pit and
## come down in it again.
static func pieces_along(points: PackedVector3Array, from_space: int, to_space: int) -> Array:
	var way := []
	for i in range(1, points.size()):
		way.append_array(pieces(points[i - 1], from_space, points[i], to_space))
		from_space = way[-1][2]
	return way


## Whether pieces got to where they were going, and not only to the same place
## in another space.
static func arrives(way: Array, to_space: int) -> bool:
	return way[-1][2] == _out(way[-1][1], to_space)


## intersect_ray across spaces: the first thing hit, {} when the way is
## clear, or {blocked = true} when nothing is hit but there is no way there.
static func ray(world: World3D, from: Vector3, from_space: int, to: Vector3, to_space: int, mask: int, exclude: Array) -> Dictionary:
	from_space = _out(from, from_space)
	to_space = _out(to, to_space)
	var way := pieces(from, from_space, to, to_space)
	for piece: Array in way:
		var query := PhysicsRayQueryParameters3D.create(piece[0], piece[1], mask_in(piece[2], mask))
		query.exclude = exclude
		var hit := world.direct_space_state.intersect_ray(query)
		if not hit.is_empty():
			return hit
	return {} if arrives(way, to_space) else {blocked = true, position = way[-1][1], collider = null, rid = RID()}


## The space of whatever a collider belongs to: its own, or that of the thing
## it is a part of (a unit's pick area).
static func holder(part: Node) -> int:
	while part != null:
		if part.has_meta(KEY):
			return part.get_meta(KEY)
		part = part.get_parent()
	return WORLD


## The pieces ([from, to, space]) of a line nobody knows the far space of: a
## look or a fall. Down from the ordinary world it goes into the first open
## mouth it meets; from inside a pit, out by its mouth.
static func through(world: World3D, from: Vector3, to: Vector3, space := WORLD) -> Array:
	if space != WORLD:
		return pieces(from, space, to, WORLD) if to.y > from.y else [[from, to, space]]
	var way := [[from, to, WORLD]]
	if to.y >= from.y:
		return way
	var nearest := INF
	for hole: Pit in (Engine.get_main_loop() as SceneTree).get_nodes_in_group(Pit.GROUP):
		var down: Variant = hole.crossing(from, to) if hole.get_world_3d() == world and is_instance_valid(hole._solid) else null
		if down != null and from.distance_to(down) < nearest:
			nearest = from.distance_to(down)
			way = [[from, down + Vector3.UP * 0.02, WORLD], [down, to, hole.get_instance_id()]]
	return way


## The one pick: the first thing a mouse ray (or a look straight down) meets,
## going on into a pit where it crosses the mouth. intersect_ray's answer with
## the thing's `space` added, {} for nothing. What is in a space the ray is not
## in is never met, but for what of a pit's stands out of its mouth.
static func pick(world: World3D, from: Vector3, to: Vector3, mask: int, exclude: Array[RID] = [], areas := false, space := WORLD) -> Dictionary:
	var way := through(world, from, to, space)
	for i in way.size():
		var hole := pit(way[i + 1][2]) if i + 1 < way.size() else null
		var hit := _pick_piece(world, way[i], mask, exclude, areas, hole)
		if not hit.is_empty():
			return hit
	return {}


static func _pick_piece(world: World3D, piece: Array, mask: int, exclude: Array[RID], areas: bool, into: Pit) -> Dictionary:
	var passed: Array[RID] = exclude.duplicate()
	var query := PhysicsRayQueryParameters3D.create(piece[0], piece[1], mask_in(piece[2], mask), passed)
	query.collide_with_areas = areas
	query.collide_with_bodies = not areas
	for i in 32:
		var hit := world.direct_space_state.intersect_ray(query)
		if hit.is_empty():
			return hit
		hit.space = holder(hit.collider)
		var met: bool = hit.space == piece[2]
		if met and into != null and not areas: # a bump of the uncut ground in the mouth
			met = not (Pit._is_ground(hit.collider) and into.over_mouth(hit.position, Pit.SLAB))
		elif not met and hit.space != WORLD:
			met = pit(hit.space) != null and hit.position.y >= pit(hit.space).global_position.y
		if met:
			return hit
		passed.append(hit.rid)
		query.exclude = passed
	return {}


## Whether a unit's hand gets to a point in a space. Both in the ordinary
## world: that is for the caller's own distance to say. In a pit with it: no
## further than `reach` from its body, height and all (it may be on a ladder).
## In another space: that, in a straight line by the mouth, with nothing solid
## but units and `skip` in the way.
static func hand(unit: Unit, to: Vector3, space: int, reach := INF, skip: Array[RID] = []) -> bool:
	if of(unit) == space and space == WORLD:
		return true
	var feet := unit.global_position
	var near := Vector3(feet.x, clampf(to.y, feet.y, feet.y + unit.height), feet.z)
	if near.distance_to(to) - unit.radius > reach:
		return false
	if of(unit) == space:
		return true
	var passed: Array[RID] = [unit.get_rid()]
	passed.append_array(skip)
	for i in 32:
		var hit := ray(unit.get_world_3d(), unit.anchor(CharacterModel.Anchor.CHEST), of(unit), to + Vector3.UP * 0.1, space, 1, passed)
		if hit.is_empty():
			return true
		if not hit.collider is Unit:
			return false
		passed.append(hit.rid)
	return false


## hand, to a thing: whatever is its own is not in the way.
static func hand_to(unit: Unit, thing: Node3D, reach := INF) -> bool:
	if of(unit) == WORLD and of(thing) == WORLD:
		return true
	var own: Array[RID] = []
	for body in thing.find_children("*", "CollisionObject3D", true, false) + [thing]:
		if body is CollisionObject3D:
			own.append(body.get_rid())
	return hand(unit, thing.global_position, of(thing), reach, own)


## The space a point of something in `space` is in: a head over the mouth is
## out in the ordinary world, whoever's feet are still inside.
static func _out(point: Vector3, space: int) -> int:
	var hole := pit(space)
	return space if hole != null and point.y < hole._ground_at_mouth(point) else WORLD


## Where a thing is as the ordinary world has it: at its pit's mouth, if it
## is in one.
static func outside(thing: Node3D) -> Vector3:
	var hole := pit(of(thing))
	return hole.global_position if hole != null else thing.global_position


## How far apart two things are, going by the mouth when they are in
## different spaces: standing at one place on either side of a pit's wall is
## not being close.
static func distance(a: Node3D, b: Node3D) -> float:
	return _length(a.global_position, of(a), b.global_position, of(b))


static func _length(from: Vector3, from_space: int, to: Vector3, to_space: int) -> float:
	if from_space == to_space:
		return from.distance_to(to)
	if from_space == WORLD:
		return _length(to, to_space, from, from_space)
	if _out(from, from_space) == WORLD:
		return _length(from, WORLD, to, to_space)
	var hole := pit(from_space)
	# Up through the mouth and down again is as long as straight on up.
	var high := hole.global_position.y
	var through: Variant = hole.crossing(from, Vector3(to.x, high + absf(to.y - high), to.z))
	if through != null:
		return from.distance_to(through) + _length(through, WORLD, to, to_space)
	var least := INF
	for i in 16:
		var edge := hole.global_position + hole._rim(TAU * i / 16, 0.0)
		edge.y = hole._ground_at_mouth(edge)
		least = minf(least, from.distance_to(edge) + _length(edge, WORLD, to, to_space))
	return least


## Whether noise made by one is heard by the other, `reach` metres off. It
## comes out of a pit by the mouth, and does not go on through a floor to
## whoever is under or over the one the mouth is in.
static func hears(a: Node3D, b: Node3D, reach: float) -> bool:
	if distance(a, b) > reach:
		return false
	if of(a) == of(b):
		return true
	var low := outside(a)
	var high := outside(b)
	if low.y > high.y:
		var swap := low
		low = high
		high = swap
	if high.y - low.y < 1.0:
		return true
	var query := PhysicsRayQueryParameters3D.create(low + Vector3.UP * 0.5, Vector3(low.x, high.y + 0.05, low.z), 1, Pit._unit_rids(a))
	return a.get_world_3d().direct_space_state.intersect_ray(query).is_empty()


## Whether two things are in one another's company at all, for the rules that
## go by distance alone (who hears a fight, whom an idler looks round at). A
## pit shares its air with what is above ground, never with the room it
## reaches down into.
static func joined(a: Node3D, b: Node3D) -> bool:
	if of(a) == of(b):
		return true
	for pair: Array in [[a, b], [b, a]]:
		var hole := pit(of(pair[0]))
		var beyond := pit(of(pair[1]))
		if hole != null and (beyond if beyond != null else pair[1]).global_position.y < hole.global_position.y - 1.0:
			return false
	return true


## What a burst or a blow goes past: bodies, and props that can be moved. Only
## what is fixed (a wall, a floor, a shut door, a pit's side) stops one.
static func gives_way(body: Object) -> bool:
	return body is Unit or body is MovableProp or (body is Node and body.is_in_group(MovableProp.MOVING_GROUP))


## Whether nothing fixed is between two points. `passed` are bodies to ignore.
static func clear(world: World3D, from: Vector3, from_space: int, to: Vector3, to_space: int, mask := 1, passed: Array = []) -> bool:
	var ignored := passed.duplicate()
	while true:
		var hit := ray(world, from, from_space, to, to_space, mask, ignored)
		if hit.is_empty():
			return true
		if hit.has("blocked") or not gives_way(hit.collider):
			return false
		ignored.append(hit.rid)
	return false


## How far a burst wells up from where it goes off, and so over what is low.
const BURST_RISE := 1.0
## How far off the surface it struck a burst or a blow is measured from.
const OFF_SURFACE := 0.15
## How far out to a body's sides it can be caught, as a share of its radius.
const FLANK := 0.7


## Where a target can be caught from `from`: a unit's feet, chest, head and tail
## and either side of each, or a Breakable's middle, top and nearest point.
static func ends(target: Node, from: Vector3) -> Array[Vector3]:
	var points: Array[Vector3] = []
	if target is Breakable:
		var middle: Vector3 = target.aim_point()
		return [middle, target.closest_point(middle + Vector3.UP * 100.0), target.closest_point(from)]
	for part: Vector4 in target.body_shape().samples():
		points.append_array(flanks(part, from))
	return points


## The middle of a part of a body (UnitBody.samples) and its two sides.
static func flanks(part: Vector4, from: Vector3) -> Array[Vector3]:
	var middle := Vector3(part.x, part.y, part.z)
	var side := (middle - from).cross(Vector3.UP).normalized() * part.w * FLANK
	return [middle, middle + side, middle - side]


## The space a target is in: a Breakable's is its prop's.
static func of_target(target: Node) -> int:
	return of(target.prop()) if target is Breakable else of(target)


## Whether something bursting at a point gets to a unit or a Breakable: past
## nothing fixed, and into or out of a pit only by its mouth. `toward`: the
## eye of whoever aimed it, the side of a wall it struck that it bursts on.
static func reaches(world: World3D, point: Vector3, space: int, target: Node, toward: Variant = null) -> bool:
	var from := point + Vector3.UP * 0.1
	if toward != null:
		var off: Vector3 = from + (toward - from).limit_length(OFF_SURFACE)
		var query := PhysicsRayQueryParameters3D.create(off, from, solid(_out(off, space)))
		query.hit_from_inside = true
		var hit := world.direct_space_state.intersect_ray(query)
		if hit.is_empty() or hit.position.distance_to(from) < 0.05 or gives_way(hit.collider):
			from = off
	var passed := LineOfSight.bodies_of(target)
	var into := of_target(target)
	for start: Vector3 in [from, from + Vector3.UP * BURST_RISE]:
		if start != from and not clear(world, from, space, start, space):
			break
		for end in ends(target, start):
			if clear(world, start, space, end, into, 1, passed):
				return true
	return false


## Whether a blow struck by hand gets to a unit, a Breakable or a spot: from
## the striker's chest or head (or tail), or leaning out over what is low.
static func blow_reaches(attacker: Unit, target: Variant) -> bool:
	var world := attacker.get_world_3d()
	var own := of(attacker)
	var into := of_point(target, attacker) if target is Vector3 else of_target(target)
	var passed := [] if target is Vector3 else LineOfSight.bodies_of(target)
	passed.append(attacker.get_rid())
	var starts := attacker.body_shape().sight_points()
	var head := attacker.anchor(CharacterModel.Anchor.HEAD)
	var middle: Vector3 = target if target is Vector3 else ends(target, head)[0]
	var lean := head.lerp(Vector3(middle.x, head.y, middle.z), 0.5)
	if clear(world, head, own, lean, own, 1, passed):
		starts.append(lean)
	for start in starts:
		var there: Array[Vector3] = []
		if target is Vector3:
			there.append(target + Vector3.UP * 0.1 + (start - target).limit_length(OFF_SURFACE))
		else:
			there = ends(target, start)
		for end in there:
			if clear(world, start, own, end, into, 1, passed):
				return true
	return false
