class_name MovableProp
extends InteractableProp
## A prop the player can pick up and set down somewhere else, BG3-style:
## press on it, drag, release where the ghost shows white (see PropDrag).
##
## Who may move it and how far are GURPS rules, read off the mover's
## strength:
## - Weight: up to a one-handed lift, MAX_LIFT_BL x Basic Lift (B353).
## - Distance: the throwing distance for that weight (B355), ST x the
##   table's multiplier for weight / BL. A light crate goes a long way, a
##   heavy one barely leaves the mover's side. Both the prop and the spot
##   it is set down must be within it.
##
## Still a StaticBody3D, so the navigation grid bakes it as an obstacle
## (and its top as somewhere to stand); moving it re-bakes the grid.
##
## A drop doesn't teleport it: it is thrown there along arc_point(), the same
## curve PropDrag draws while it is held, so the line shows the path it
## will take.
##
## Once it is down, physics has it (let_go): it tumbles, slides or rolls
## from there until it lies still on something that holds it, and only
## then is it a still obstacle again (_settle). A blast shoves it the same
## way (shove_from). While it moves, a RigidBody3D beside it carries its
## shapes and this node follows that body; this node is off every
## collision layer meanwhile, so the grid does not see it: the grid is
## re-baked once when it starts moving and once where it stops.
##
## It always stops by itself, because what it can be given is limited,
## not because a clock runs out: a speed ceiling (MAX_SPEED), no bounce,
## a capped shove (SHOVE_MAX_SPEED) and a drag on rolling (ROLL_DAMP). One
## that drops out of the level is removed (FALL_OUT_DROP).
##
## Where it was put down is saved: save_state() records its transform
## (see AreaState), so a box moved and left stays moved. Saved while it
## moves, it carries on from there at the speed it had.

## One-handed lift (B353): 2 x BL.
const MAX_LIFT_BL: float = 2.0

## Throwing distance (B355): weight / BL up to the first column, distance
## = ST x the second, in yards.
const THROW_TABLE: Array = [
	[0.05, 3.5], [0.10, 2.5], [0.15, 2.0], [0.20, 1.5], [0.25, 1.2],
	[0.30, 1.1], [0.40, 1.0], [0.50, 0.8], [0.75, 0.7], [1.0, 0.6],
	[1.5, 0.4], [2.0, 0.3], [2.5, 0.25], [3.0, 0.2], [4.0, 0.15],
	[5.0, 0.12], [6.0, 0.1], [7.0, 0.09], [8.0, 0.08], [9.0, 0.07],
	[10.0, 0.06], [12.0, 0.05],
]

const METRES_PER_YARD: float = 0.9144

## The physics bodies of props that are moving (_let_go).
const MOVING_GROUP: StringName = &"moving_prop_bodies"

## The flight's peak above the straight line between its ends: a floor,
## plus a share of the distance, capped so a long toss stays readable.
const ARC_MIN_HEIGHT: float = 0.3
const ARC_HEIGHT_PER_METRE: float = 0.1
const ARC_MAX_HEIGHT: float = 1.5

## Flight time: a floor, plus this much per metre, capped.
## Thrown with no rotation to arrive in, it turns over forwards this
## fast (radians a second).
const THROW_TUMBLE: float = 2.0
## A thrown one's touches don't count for this long after it leaves: it
## starts out resting on the ground it is thrown from.
const LAUNCH_GRACE: float = 0.1
## A thrown one passes through everything until it is this close to where
## it was aimed (plus half its own width): the aim arc already refused any
## throw something solid would stop (ThrowAbility.flight_path), so what
## it would brush on the way (a ledge, a rock, a unit's shoulder) can't
## knock it off the path it was shown on. Physics still flies it.
const SOLID_NEAR: float = 0.75

## A thrown one (fly_to) has touched something for the first time.
signal landed
## It was moving by physics and no longer is: it lies still, or it left
## the world. A fight's turn waits on this (Encounter.end_turn).
signal stopped

## Every MovableProp is in this group (ShovePropsEffect finds them by it).
const GROUP: StringName = &"movable_props"

## Nothing moves faster than this, whatever hit it, so no fall or launch
## lasts long: thrown straight up at it, a prop is down again in 3 s.
const MAX_SPEED: float = 15.0
## Radians a second, the same ceiling for turning.
const MAX_SPIN: float = 25.0
## What it loses each second moving, and turning. The turning one is the
## drag on a rolling barrel: on the flat it stops within a few metres,
## on a real slope gravity beats it and it rolls to the bottom.
const SLIDE_DAMP: float = 0.1
const ROLL_DAMP: float = 0.8
const FRICTION: float = 0.8
## It lies still: slower than this (m/s, and rad/s turning) and touching
## something, for SETTLE_SECONDS.
const SETTLE_SPEED: float = 0.1
const SETTLE_SPIN: float = 0.5
const SETTLE_SECONDS: float = 0.4
## A blast's push (kg m/s) at its middle: the speed it gives is this over
## the prop's mass, never more than SHOVE_MAX_SPEED, and SHOVE_EDGE of
## that at the blast's rim. SHOVE_LIFT is how much of the push is upward.
const SHOVE_PUSH: float = 120.0
const SHOVE_MAX_SPEED: float = 7.0
const SHOVE_EDGE: float = 0.4
const SHOVE_LIFT: float = 0.6
## This far below where it started moving, it has left the level.
const FALL_OUT_DROP: float = 60.0
const KG_PER_LB: float = 0.4536

@export var weight_lb: float = 10.0
## The cells it takes up carried in a bag (Carried).
@export var bag_size: Vector2i = Vector2i(2, 2)

const STATE_ID: StringName = &"placed_props"

## True while it is in the air after a drop or moving by physics; it
## can't be picked up again until it lies still.
var in_flight: bool:
	get:
		return _arcing or is_moving()
	set(value):
		_arcing = value
## Put down out of a bag, so not one the area authored: saved by records().
var placed: bool = false
## What its area changed on this one copy of its scene (Carried.tweaks_of),
## kept so it is still changed after a trip through a bag.
var tweaks: Array = []

## Where the flight in progress will set it down (global), so a save taken
## mid-air records where it is going rather than a point in the air.
var _landing: Transform3D
## Thrown (fly_to) and not yet touched anything.
var _arcing: bool = false
## Seconds since it was thrown, and who threw it.
var _air: float = 0.0
var _thrower: Node3D = null
## Where a throw in progress was aimed (the body it meets, or the landing),
## the seconds it takes to get there, and the collision mask its moving
## body gets back once it is near (_solidify); -1 while it is solid.
var _aim: Vector3
var _aim_time: float = 0.0
## Thrown at a body (fly_to's via): it stops at the first one it meets
## near there and drops (_solidify).
var _at_body: bool = false
var _ghost_mask: int = -1

## The body that carries it while physics moves it (let_go), or null.
var _tumble: RigidBody3D = null
## Seconds it has lain still, its scale, the layers it is on at rest, and
## where it started moving and the highest it has been since.
var _still: float = 0.0
var _size: Vector3 = Vector3.ONE
var _layer: int = 1
var _from_y: float = 0.0
var _peak_y: float = 0.0
## [linear, angular] it was saved moving at, taken up again in _ready.
var _resume: Array = []

## Every prop physics is moving right now, in any world.
static var _moving: Array[MovableProp] = []


func _init() -> void:
	add_to_group(GROUP)


## BG3: a crate, barrel or chest you can move never blocks an enemy's eye,
## even stacked into a wall. Shots and movement still stop at it.
func _ready() -> void:
	SightTags.mark_see_through(self)
	set_physics_process(false)
	if _resume.size() == 2:
		let_go.call_deferred(_resume[0], _resume[1])
		_resume = []


func _exit_tree() -> void:
	_arcing = false
	if _tumble:
		_end_tumble()
		stopped.emit()


## Its own verbs, then Throw (ThrowInteraction) and Pick up
## (PickUpInteraction, into the bag) unless it is hidden.
func get_interactions(actor: Unit) -> Array[InteractionOption]:
	var result: Array[InteractionOption] = super(actor)
	if Hidden.conceals(self):
		return result
	for option: InteractionOption in [load(GroundItem.THROW_PATH), load(GroundItem.PICK_UP_PATH)]:
		if option.is_available(actor, self):
			result.append(option)
	return result


## Every prop in world that was put down out of a bag, as a list a save
## can hold. The area did not author these, so its own walk never meets
## them (WorldManager).
static func records(world: Node) -> Array:
	var list: Array = []
	for prop: MovableProp in world.find_children("*", "MovableProp", true, false):
		if prop.placed and not prop.is_queued_for_deletion():
			var carried: Carried = Carried.of(prop)
			if carried:
				list.append(carried.to_dict())
	return list


## Puts records() back into a world just built.
static func restore(world: Node, list: Array) -> void:
	for entry in list:
		var carried: Carried = Carried.from_dict(entry)
		var prop: MovableProp = carried._make_prop() if carried else null
		if prop:
			world.add_child(prop, true)


## Why mover can't pick this up, or "" when they can.
func refusal_for(mover: Unit) -> String:
	if mover == null:
		return "No one to move it"
	if _arcing:
		return "Still in the air"
	if is_moving():
		return "Still moving"
	if weight_lb > mover.basic_lift() * MAX_LIFT_BL:
		return "Too heavy to lift"
	if _horizontal_distance(mover.global_position, global_position) > reach_for(mover):
		return "Too far away"
	return ""


## How far from mover this can be moved, in metres.
func reach_for(mover: Unit) -> float:
	return throw_reach(mover, weight_lb)


## How far `thrower` throws a thing of `weight` lb, metres: the table's
## distance for their strength, times their Super Throw. Every throw's
## range comes from here; damage never does (ThrowAbility.improvised).
static func throw_reach(thrower: Unit, weight: float) -> float:
	return throw_distance(thrower.get_stat_unhalved(StatIds.ST), thrower.basic_lift(), weight) * thrower.throw_distance_multiplier()


static func throw_distance(st: float, basic_lift: float, weight: float) -> float:
	var ratio: float = weight / maxf(basic_lift, 0.01)
	for row in THROW_TABLE:
		if ratio <= row[0]:
			return st * row[1] * METRES_PER_YARD
	return 0.0


## Whether a spot is within mover's reach.
func in_reach(mover: Unit, point: Vector3) -> bool:
	return _horizontal_distance(mover.global_position, point) <= reach_for(mover)


## The transform this prop would have resting on point: its lowest
## collision point on point, turned to basis (its own rotation if none).
## The lowest point is found for that rotation, so a prop tipped onto
## its side rests on its side.
func resting_transform(point: Vector3, basis = null) -> Transform3D:
	var t: Transform3D = global_transform
	if basis is Basis:
		t.basis = basis
	t.origin = point + Vector3(0, -_bottom_under(t.basis), 0)
	return t


## A held prop may be turned about any axis, not just the vertical
## (PropDrag.next_axis): it has shapes, so it rests on whatever is lowest.
func tips() -> bool:
	return true


## Puts it down at point (turned to basis, if given) and lets go of it
## there (let_go): on the flat it stays, on a slope it goes.
func place_at(point: Vector3, basis = null) -> void:
	var was: AABB = grid_aabb()
	global_transform = resting_transform(point, basis)
	_let_go(Vector3.ZERO, Vector3.ZERO, was)


## The world-space box around every shape the navigation grid scans of this
## prop: each CollisionShape3D child with a shape, disabled or not, as the
## grid's own scan takes them.
func grid_aabb() -> AABB:
	var box := AABB(global_position, Vector3.ZERO)
	for child in get_children():
		if child is CollisionShape3D and child.shape != null:
			box = box.merge(child.global_transform * child.shape.get_debug_mesh().get_aabb())
	return box


## The root of the world this prop is in, as its WorldContext registered it
## with the grid; itself when no context claims it (a test scene), which
## names the same world.
func _world_root() -> Node:
	var ctx: WorldContext = WorldManager.context_for(self)
	if ctx and ctx.world_root and ctx.contains(self):
		return ctx.world_root
	return self


## Throws it from where it is to come down on point. It is let go to
## physics (let_go) at launch_velocity(), so gravity alone carries it
## there: nothing slows it and no speed limit holds it until it first
## touches something. It turns to basis on the way if one is given, and
## tumbles forwards (THROW_TUMBLE) if not. `by`, the thrower, can't be hit
## until then. The first touch emits landed and takes the fall if it came
## down far enough (_take_fall); after it, it slides, rolls and settles
## like any prop physics is moving.
##
## With `via` (a throw at a body: ThrowAbility) it is let go to pass that
## point instead, its base there, and physics carries it on: it meets the
## body and drops by it, or flies past one it misses.
func fly_to(point: Vector3, basis = null, by: Node3D = null, via = null) -> void:
	if _tumble:
		_end_tumble()
	var from: Vector3 = global_position
	var start_box: AABB = grid_aabb()
	_landing = resting_transform(point, basis)
	var to: Vector3 = _landing.origin
	var spin: Vector3 = turn_rate(global_basis, _landing.basis, launch_time(from, to))
	var flat := Vector3(to.x - from.x, 0.0, to.z - from.z)
	if not basis is Basis and flat.length() > 0.01:
		spin = Vector3.UP.cross(flat.normalized()) * THROW_TUMBLE
	_arcing = true
	_air = 0.0
	_let_go(launch_velocity(from, via if via is Vector3 else to) + step_lift(), spin, start_box, true)
	if _tumble == null:
		# Nothing for physics to hold: it is simply there.
		_arcing = false
		global_transform = _landing
		landed.emit()
		return
	if by is PhysicsBody3D:
		_tumble.add_collision_exception_with(by)
		_thrower = by
	# Through everything until near where it was aimed (SOLID_NEAR).
	_aim = via if via is Vector3 else to
	_at_body = via is Vector3
	_aim_time = launch_time(from, _aim)
	_ghost_mask = _tumble.collision_mask
	_tumble.collision_mask = 0


## A thrown one passing through everything (fly_to) turns solid again
## once it is within SOLID_NEAR of where it was aimed, or its flight time
## there is up, and only where it overlaps nothing, so physics never has
## to shove it out of something. When its time is up inside a body (the
## unit it was thrown at, met at the chest), that body is let pass and it
## drops through to the ground; inside the level itself, it is put where
## it was going (_landing), which is clear.
func _solidify() -> void:
	var box: AABB = grid_aabb()
	var near: float = SOLID_NEAR + maxf(box.size.x, box.size.z) * 0.5
	var due: bool = _air >= _aim_time
	if not due and _tumble.global_position.distance_to(_aim) > near:
		return
	var inside: Array[CollisionObject3D] = _overlapping()
	if _at_body and inside.any(func(t): return t is PhysicsBody3D and not t is StaticBody3D):
		# The hit: it meets the body it was thrown at and drops there, as in
		# BG3, rather than flying on through and past them.
		var v: Vector3 = _tumble.linear_velocity
		_tumble.linear_velocity = Vector3(0.0, minf(v.y, 0.0), 0.0)
		due = true
	if not inside.is_empty():
		if not due:
			return
		var level: bool = false
		for thing in inside:
			if thing is PhysicsBody3D and not thing is StaticBody3D:
				_tumble.add_collision_exception_with(thing)
			else:
				level = true
		if level:
			_tumble.global_transform = Transform3D(_landing.basis.orthonormalized(), _landing.origin)
			_tumble.linear_velocity = Vector3.ZERO
			global_transform = _landing
	_tumble.collision_mask = _ghost_mask
	_ghost_mask = -1


## What the moving body's shapes, where they are now, overlap among the
## things it collides with (not itself or the thrower).
func _overlapping() -> Array[CollisionObject3D]:
	var found: Array[CollisionObject3D] = []
	var space: PhysicsDirectSpaceState3D = _tumble.get_world_3d().direct_space_state
	var exclude: Array[RID] = [_tumble.get_rid(), get_rid()]
	if is_instance_valid(_thrower) and _thrower is CollisionObject3D:
		exclude.append(_thrower.get_rid())
	for child in _tumble.get_children():
		var shape := child as CollisionShape3D
		if shape == null or shape.shape == null:
			continue
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = shape.shape
		query.transform = shape.global_transform
		query.collision_mask = _ghost_mask
		query.exclude = exclude
		for hit in space.intersect_shape(query, 8):
			var thing := hit.collider as CollisionObject3D
			if thing and not found.has(thing):
				found.append(thing)
	return found


## A thrown one's first touch: it is slowed and held under the speed
## limits from here on, the thrower can be hit again, and it takes the
## fall from where it was thrown.
func _touch_down() -> void:
	_arcing = false
	var drop: float = _from_y - global_position.y
	_peak_y = global_position.y
	if is_instance_valid(_tumble):
		_tumble.linear_damp_mode = RigidBody3D.DAMP_MODE_COMBINE
		_tumble.angular_damp_mode = RigidBody3D.DAMP_MODE_COMBINE
		_tumble.linear_damp = SLIDE_DAMP
		_tumble.angular_damp = ROLL_DAMP
		if is_instance_valid(_thrower):
			_tumble.remove_collision_exception_with(_thrower)
	_thrower = null
	landed.emit()
	_take_fall(drop)


## Whether physics is moving it right now.
func is_moving() -> bool:
	return _tumble != null


## True while it flies a throw or a drop (fly_to), not while it merely
## settles where it was put: one just put down can still be thrown.
func is_arcing() -> bool:
	return _arcing


## The first prop physics is still moving in the world `node` is in, or
## null when all of them lie still.
static func moving_with(node: Node3D) -> MovableProp:
	if not is_instance_valid(node) or not node.is_inside_tree():
		return null
	var world: World3D = node.get_world_3d()
	for prop in _moving:
		if is_instance_valid(prop) and prop.is_inside_tree() and prop.get_world_3d() == world:
			return prop
	return null


## Hands it to physics where it is, moving at velocity and turning at
## spin: it leaves the grid now and comes back where it stops (_settle).
## One already moving is given the push on top of what it has.
func let_go(velocity: Vector3 = Vector3.ZERO, spin: Vector3 = Vector3.ZERO) -> void:
	_let_go(velocity, spin, grid_aabb())


## let_go, for one the grid last saw at `was`. `thrown`: nothing slows it
## and no speed limit holds it (fly_to), until _touch_down.
func _let_go(velocity: Vector3, spin: Vector3, was: AABB, thrown: bool = false) -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		return
	if _tumble:
		_tumble.linear_velocity = (_tumble.linear_velocity + velocity).limit_length(MAX_SPEED)
		_tumble.angular_velocity = (_tumble.angular_velocity + spin).limit_length(MAX_SPIN)
		_still = 0.0
		return
	var mine: Array[CollisionShape3D] = shapes()
	if mine.is_empty():
		# Nothing for physics to hold: it stays where it was put.
		NavigationGrid.invalidate_region(_world_root(), was.merge(grid_aabb()))
		return
	_size = global_basis.get_scale()
	var body := RigidBody3D.new()
	body.name = String(name) + "Moving"
	body.mass = maxf(weight_lb * KG_PER_LB, 1.0)
	body.linear_damp = 0.0 if thrown else SLIDE_DAMP
	body.angular_damp = 0.0 if thrown else ROLL_DAMP
	if thrown:
		# Replace, so the world's own damping doesn't bend the arc either.
		body.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
		body.angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	body.continuous_cd = true
	# Whether it lies still is decided here (_physics_process), not by the
	# engine putting it to sleep.
	body.can_sleep = false
	body.contact_monitor = true
	body.max_contacts_reported = 4
	var material := PhysicsMaterial.new()
	material.friction = FRICTION
	material.bounce = 0.0
	body.physics_material_override = material
	for shape in mine:
		var twin := CollisionShape3D.new()
		twin.shape = shape.shape
		# A physics body can't be scaled, so the prop's scale goes on its shapes.
		twin.transform = Transform3D(Basis.from_scale(_size)) * shape.transform
		body.add_child(twin)
	get_parent().add_child(body)
	body.global_transform = Transform3D(global_basis.orthonormalized(), global_position)
	body.linear_velocity = velocity if thrown else velocity.limit_length(MAX_SPEED)
	body.angular_velocity = spin.limit_length(MAX_SPIN)
	# A prop in flight or tumbling never moves the camera (CRPGCamera).
	body.add_to_group(MOVING_GROUP)
	_tumble = body
	_still = 0.0
	_from_y = global_position.y
	_peak_y = _from_y
	# The prop itself rides along inside it and is no touch.
	body.add_collision_exception_with(self)
	_layer = collision_layer
	# Off every layer: the body beside it is what things hit now, and the
	# grid's bake passes over it.
	collision_layer = 0
	_moving.append(self)
	NavigationGrid.invalidate_region(_world_root(), was.merge(grid_aabb()))
	set_physics_process(true)


## A blast at centre reaching radius shoves it away and up: SHOVE_PUSH
## over its mass, capped, and less toward the rim.
func shove_from(centre: Vector3, radius: float) -> void:
	var away: Vector3 = grid_aabb().get_center() - centre
	var near: float = clampf(1.0 - away.length() / maxf(radius, 0.01), 0.0, 1.0)
	var flat := Vector3(away.x, 0.0, away.z)
	flat = flat.normalized() if flat.length() > 0.01 else Vector3.ZERO
	var speed: float = minf(SHOVE_PUSH / maxf(weight_lb * KG_PER_LB, 1.0), SHOVE_MAX_SPEED) \
			* lerpf(SHOVE_EDGE, 1.0, near)
	var push: Vector3 = (flat + Vector3.UP * SHOVE_LIFT).normalized() * speed
	# Turning over forwards, the way it is going.
	let_go(push, Vector3.UP.cross(flat) * speed)


## Follows the body physics is moving, holds it under the ceilings, and
## settles once it lies still: slow, and touching something, for
## SETTLE_SECONDS. In the air, or still rolling down a slope, it is not.
func _physics_process(delta: float) -> void:
	if not is_instance_valid(_tumble):
		_tumble = null
		set_physics_process(false)
		return
	var speed: float = _tumble.linear_velocity.length()
	var turning: float = _tumble.angular_velocity.length()
	if not _arcing and speed > MAX_SPEED:
		_tumble.linear_velocity = _tumble.linear_velocity * (MAX_SPEED / speed)
	if turning > MAX_SPIN:
		_tumble.angular_velocity = _tumble.angular_velocity * (MAX_SPIN / turning)
	global_transform = Transform3D(_tumble.global_basis * Basis.from_scale(_size), _tumble.global_position)
	_peak_y = maxf(_peak_y, global_position.y)
	if global_position.y < _from_y - FALL_OUT_DROP:
		_fall_out()
		return
	if _arcing:
		_air += delta
		if _ghost_mask >= 0:
			_solidify()
			return
		if _air >= LAUNCH_GRACE and _tumble.get_contact_count() > 0:
			_touch_down()
		return
	var lying: bool = speed <= SETTLE_SPEED and turning <= SETTLE_SPIN and _tumble.get_contact_count() > 0
	_still = _still + delta if lying else 0.0
	if _still >= SETTLE_SECONDS:
		_settle()


## It lies still: a still obstacle again where it is, baked into the grid
## there, and hurt by the drop if it came down far (_take_fall).
func _settle() -> void:
	var drop: float = _peak_y - global_position.y
	_end_tumble()
	NavigationGrid.invalidate_region(_world_root(), grid_aabb())
	stopped.emit()
	_take_fall(drop)


## Frees the body that carried it and puts it back on its layers.
func _end_tumble() -> void:
	if is_instance_valid(_tumble):
		_tumble.queue_free()
	_tumble = null
	_ghost_mask = -1
	collision_layer = _layer
	_moving.erase(self)
	set_physics_process(false)


## It dropped out of the level: gone, and gone from its area's save. The
## grid has not held it since it started moving.
func _fall_out() -> void:
	var area: AreaDefinition = WorldManager.area_of(self)
	if area == null:
		area = WorldManager.current_area()
	if persistent_id != &"" and area:
		AreaState.mark_removed(area.id, persistent_id)
	SystemLog.print("%s falls out of sight." % name)
	if _arcing:
		_arcing = false
		landed.emit()
	# Leaving the tree ends the move and says so (_exit_tree).
	get_parent().remove_child(self)
	queue_free()


## What landing `drop` metres lower does to one that can break (Breakable):
## a unit's fall rule (ArcFlight.fall_dice, GURPS B431) on its own HP,
## crushing, through its DR. Nothing within ArcFlight.SAFE_FALL.
func _take_fall(drop: float) -> void:
	var breakable := Breakable.of(self)
	if breakable == null or not breakable.is_alive():
		return
	var dice: int = ArcFlight.fall_dice(breakable.full_hp(), drop)
	if dice <= 0:
		return
	var raw: int = 0
	for _i in dice:
		raw += randi_range(1, 6)
	SystemLog.print("%s falls %.1f m (%dd6: %d)." % [breakable.display_name, drop, dice, raw])
	breakable.injure(raw, DamageResolver.WoundType.CRUSHING)


## Its transform, local as authored, for AreaState. Mid-flight it is where
## it will land; moved by physics, where it is now and how fast.
func save_state() -> Dictionary:
	var t: Transform3D = transform
	if _arcing:
		var parent := get_parent() as Node3D
		t = parent.global_transform.affine_inverse() * _landing if parent else _landing
	var state := {"transform": t}
	if _tumble and not _arcing:
		state["moving"] = [_tumble.linear_velocity, _tumble.angular_velocity]
	# WorldManager saves only the node's own save_state when it has one, so
	# the parts a prop is built from are saved here: what a crate holds,
	# and how damaged it is (a broken one is removed, not saved).
	var stash := StashComponent.find_on(self)
	if stash:
		state["stash"] = stash.save_state()
	var breakable := Breakable.of(self)
	if breakable:
		state["hp"] = breakable.hp
	var lock := Lock.find_on(self)
	if lock:
		state["lock"] = lock.save_state()
	var owned := Owned.find_on(self)
	if owned:
		state["owner"] = owned.save_state()
	return state


## Runs before the world enters the tree (WorldManager reconciles it
## first), so this sets the local transform the scene authored.
func load_state(state: Dictionary) -> void:
	if state.get("transform") is Transform3D:
		transform = state["transform"]
	var moving = state.get("moving")
	if moving is Array and moving.size() == 2 and moving[0] is Vector3 and moving[1] is Vector3:
		_resume = moving
		# Loaded after it was already in the world: carry on now.
		if is_node_ready() and is_inside_tree():
			let_go.call_deferred(_resume[0], _resume[1])
			_resume = []
	var stash := StashComponent.find_on(self)
	if stash and state.get("stash") is Dictionary:
		stash.load_state(state["stash"])
	var breakable := Breakable.of(self)
	if breakable and state.get("hp") is int and state["hp"] > 0:
		breakable.hp = state["hp"]
	var lock := Lock.find_on(self)
	if lock and state.get("lock") is Dictionary:
		lock.load_state(state["lock"])
	var owned := Owned.find_on(self)
	if owned and state.get("owner") is Dictionary:
		owned.load_state(state["owner"])


## Where a throw from `from` to `to` is at t (0..1 of launch_time): the
## curve gravity gives a thing let go at launch_velocity(). The throw
## itself (fly_to) and the line drawn for it (PropDrag) both come from here.
static func arc_point(from: Vector3, to: Vector3, t: float) -> Vector3:
	return launch_point(from, launch_velocity(from, to), t * launch_time(from, to))


## How far above the higher of its two ends a throw's top is.
static func arc_height(from: Vector3, to: Vector3) -> float:
	return minf(ARC_MIN_HEIGHT + ARC_HEIGHT_PER_METRE * _horizontal_distance(from, to), ARC_MAX_HEIGHT)


## The velocity that takes a thing let go at `from` to `to` under gravity
## alone (ArcFlight.GRAVITY), over a top arc_height() above the higher end.
static func launch_velocity(from: Vector3, to: Vector3) -> Vector3:
	var top: float = maxf(from.y, to.y) + arc_height(from, to)
	var across := Vector3(to.x - from.x, 0.0, to.z - from.z)
	return across / launch_time(from, to) + Vector3.UP * sqrt(2.0 * ArcFlight.GRAVITY * (top - from.y))


## Seconds that throw is in the air: up to its top, and down to `to`.
static func launch_time(from: Vector3, to: Vector3) -> float:
	var top: float = maxf(from.y, to.y) + arc_height(from, to)
	return sqrt(2.0 * (top - from.y) / ArcFlight.GRAVITY) + sqrt(2.0 * (top - to.y) / ArcFlight.GRAVITY)


## The least drop the second leg of a throw through a point is timed for,
## so one passing a body at its feet still takes a moment to come down.
const DROP_MIN: float = 0.05

## Seconds a thing at `via`, moving only sideways, takes to fall to `to`:
## the second leg of a throw that meets a body on its way (via_point).
static func drop_time(via: Vector3, to: Vector3) -> float:
	return sqrt(2.0 * maxf(via.y - to.y, DROP_MIN) / ArcFlight.GRAVITY)


## Its sideways speed on that leg, to come down on `to`.
static func drop_velocity(via: Vector3, to: Vector3) -> Vector3:
	return Vector3(to.x - via.x, 0.0, to.z - via.z) / drop_time(via, to)


## Seconds a throw let go at `from`, flying to `via` and falling from
## there to `to`, is in the air.
static func via_time(from: Vector3, via: Vector3, to: Vector3) -> float:
	return launch_time(from, via) + drop_time(via, to)


## Where that throw is at `seconds` and which way it moves there:
## {"point": Vector3, "heading": Vector3}. Up to `via` it is the arc a
## throw at via flies (launch_velocity); from there it falls to `to`.
static func via_state(from: Vector3, via: Vector3, to: Vector3, seconds: float) -> Dictionary:
	var first: float = launch_time(from, via)
	if seconds <= first:
		var up: Vector3 = launch_velocity(from, via)
		return {"point": launch_point(from, up, seconds), "heading": up + Vector3.DOWN * ArcFlight.GRAVITY * seconds}
	var left: float = seconds - first
	var across: Vector3 = drop_velocity(via, to)
	return {"point": launch_point(via, across, left), "heading": across + Vector3.DOWN * ArcFlight.GRAVITY * left}


## via_state's point at `t` (0..1) of the throw's time.
static func via_point(from: Vector3, via: Vector3, to: Vector3, t: float) -> Vector3:
	return via_state(from, via, to, t * via_time(from, via, to)).point


## Where a thing let go at `from` moving at velocity is after `seconds`.
static func launch_point(from: Vector3, velocity: Vector3, seconds: float) -> Vector3:
	return from + velocity * seconds + Vector3.DOWN * (0.5 * ArcFlight.GRAVITY * seconds * seconds)


## Physics moves a body in steps, gravity first, which leaves it half a
## step's fall behind launch_point(); this much more upward speed at the
## start puts it back on the curve.
static func step_lift() -> Vector3:
	return Vector3.UP * (0.5 * ArcFlight.GRAVITY / Engine.physics_ticks_per_second)


## The spin (radians a second, world axes) that turns `from` into `to` in
## `seconds`.
static func turn_rate(from: Basis, to: Basis, seconds: float) -> Vector3:
	var turn: Quaternion = (to.orthonormalized() * from.orthonormalized().inverse()).get_rotation_quaternion()
	var angle: float = wrapf(turn.get_angle(), -PI, PI)
	if absf(angle) < 0.001 or seconds <= 0.0:
		return Vector3.ZERO
	return turn.get_axis() * (angle / seconds)


## The collision shapes this prop occupies, each with its transform
## relative to the prop.
func shapes() -> Array[CollisionShape3D]:
	var out: Array[CollisionShape3D] = []
	for child in get_children():
		if child is CollisionShape3D and child.shape != null and not child.disabled:
			out.append(child)
	return out


## Local height of the lowest point of any collision shape.
func _local_bottom() -> float:
	var bottom: float = INF
	for cs in shapes():
		var aabb: AABB = cs.shape.get_debug_mesh().get_aabb()
		var lowest: float = (cs.transform * aabb).position.y
		bottom = minf(bottom, lowest)
	return 0.0 if bottom == INF else bottom


## How far below its origin its lowest collision point is (negative
## below) when turned to `turned`: the lowest corner of its shapes' boxes.
func _bottom_under(turned: Basis) -> float:
	var bottom: float = INF
	for cs in shapes():
		var aabb: AABB = cs.shape.get_debug_mesh().get_aabb()
		for i in 8:
			bottom = minf(bottom, (turned * (cs.transform * aabb.get_endpoint(i))).y)
	return 0.0 if bottom == INF else bottom


static func _horizontal_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x, a.z).distance_to(Vector2(b.x, b.z))
