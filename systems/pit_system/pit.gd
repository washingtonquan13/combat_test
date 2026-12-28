class_name Pit
extends Node3D
## A hole opened in the ground while the game runs, that units fall into and
## get out of: the Create Pit spell (OpenPitEffect), kept up like any
## summoned object (SummonObjectEffect: caster, upkeep_status, dismiss).
## THE GROUND is not cut. What is in the pit is in a space of its own (Space):
## on a physics layer that holds the shaft and not the ground, and in a grid
## of its own. The ordinary grid keeps walkers off the mouth.
##
## THE WAY OUT is Ladder, unseen: up to LADDERS of them up the wall, each only
## where the ground at its top can be stood on. So routes, the preview, the AI
## and the climb clips need to know nothing about pits.
##
## THE PICTURE. The ground is still drawn where the hole is. CutoutEffect
## clears it from the picture inside the mouth, and what is drawn after that
## shows: the shaft, and the bodies of units down there (_draw_late). An unseen
## shell round the shaft hides it from every side but the mouth.

const RADIUS := 1.5
const LADDERS := 8
## Pieces the outline is made of.
const SIDES := 96
## The shaft's solid part goes this far past the mouth, along the ground.
const COLLAR := 0.5
## How high over the mouth walkers are kept off it.
const PLUG := 1.0
## From the wall to where a climber's origin travels: toes on the wall.
const CLIMB_LINE := 0.2
## From the climb line to where the climb ends on the ground.
const CLIMB_OFF := 1.4
## How far from the wall a body lands.
const LANDING_ROOM := 0.7
## What is cleared from the picture reaches this far over and under the ground:
## past its bumps and the stones and tufts on it.
const SLAB := 0.3
## The shell outside the walls, which stand back up to 0.3 m from the mouth.
const SHELL := 0.36
const WALL_STEP := 0.09

## Steeper ground than this across the mouth, in metres, can't be opened.
const MAX_SLOPE := 0.8
## Lying this low on the floor, a fixed thing (a board, a slab) is floor too.
const LOW_STEP := 0.15
const OPENS_IN := 0.25
const CLOSES_IN := 1.5
const GROUP: StringName = &"pits"

@export var depth := 3.0
## Climbing out takes this share of the climber's turn.
@export var climb_share := 0.75

var caster: Unit
var upkeep_status: StatusEffect

var _ground := PackedFloat32Array() # height of the ground at the mouth, per side
var _closing := false
var _light: MouthLight
var _wide := 1.0 # how much of the mouth is open
var _skip: Array[RID] = []
var _solid: StaticBody3D
var _ladders: Array[Ladder] = []
var _late: Array[Node3D] = []
var _slab := PackedVector3Array()
var _tasks: Array[int] = [] # meshes being made

const CutoutEffect := preload("cutout_effect.gd")

var _cutout: CutoutEffect: # null headless
	get: return CutoutEffect.shared(get_world_3d()) if is_inside_tree() else null
var _wall := PackedVector3Array() # the shaft's walls as loose triangles, once made
## Its own physics layer, among the pits it overlaps (Space.LAYERS).
var layer := Space.LAYERS[0]
## The ordinary grid keeps walkers off the mouth as off a body this big
## (NavigationGrid::find_mouths): the floor under it is not cut.
var radius := RADIUS
var height := PLUG
var _due: Array[Node3D] = [] # what stood on the mouth and has yet to fall
## Its own render layer, for its walls and who is in it: lamps and decals of
## the room underneath leave it out.
var _look := 0
var _kept_out := {} # Light3D or Decal -> [the bits of _look taken from its masks]
var _to_look_for: Array[String] = ["Light3D", "Decal"] # a kind a frame: it goes over the whole world
var _looked := 0.0 # seconds since who is in it was last gone over
var _seen := true
var _behind: Array[Node3D] = [] # those in the room underneath, behind the pit as the camera sees it


## Whether a pit can be opened at a point: height map ground, level enough,
## with nothing fixed standing on it and no other pit on that floor there, nor more pits
## overlapping one `deep` than there are layers for.
static func fits(world: Node3D, point: Vector3, deep := 6.0) -> bool:
	if _free_layer(world, _box_at(point, deep)) == 0:
		return false
	for pit: Pit in world.get_tree().get_nodes_in_group(GROUP):
		if pit.get_world_3d() == world.get_world_3d() \
				and absf(pit.global_position.y - point.y) < 2.0 \
				and Vector2(pit.global_position.x - point.x, pit.global_position.z - point.z).length() < (RADIUS + COLLAR) * 2.0:
			return false
	var skip := _unit_rids(world)
	var floors: Array = []
	var tops: Array[Vector3] = []
	var low := INF
	var high := -INF
	for i in 9:
		var at := point + (Vector3(cos(TAU * i / 8), 0.0, sin(TAU * i / 8)) * RADIUS if i < 8 else Vector3.ZERO)
		var ground := _ground_under(world, at, skip)
		if ground.is_empty():
			return false
		floors.append(ground.collider)
		tops.append(ground.position)
		low = minf(low, ground.position.y)
		high = maxf(high, ground.position.y)
	if high - low > MAX_SLOPE:
		return false
	# A bench is low enough to pass for uneven floor, but it stands on the rest.
	for i in floors.size():
		if floors.count(floors[i]) == floors.size():
			break
		var under := PhysicsRayQueryParameters3D.create(tops[i], tops[i] + Vector3.DOWN * MAX_SLOPE, 1, skip + [floors[i].get_rid()])
		var hit := world.get_world_3d().direct_space_state.intersect_ray(under)
		if hit and hit.collider in floors and tops[i].y - hit.position.y > LOW_STEP:
			return false
	var room := CylinderShape3D.new()
	room.radius = RADIUS
	room.height = 1.0
	return _touching(world, room, point + Vector3.UP * (0.6 + high - point.y), skip).all(func(body: Node) -> bool:
		return body in floors or body is MovableProp or body.is_in_group(MovableProp.MOVING_GROUP))


## Whoever stands where the mouth would be, and would fall. Not a flier,
## nor one hanging on a wall or a ceiling.
static func over(world: Node3D, point: Vector3) -> Array[Unit]:
	var here: Array[Unit] = []
	for unit: Unit in world.get_tree().get_nodes_in_group("units"):
		if unit.get_world_3d() != world.get_world_3d() or Space.of(unit) != Space.WORLD or unit.is_flying() or unit.held_surface_normal().y < -0.1:
			continue
		var from := unit.global_position - point
		if absf(from.y) <= 1.0 and Vector2(from.x, from.z).length() < RADIUS * _wave(atan2(from.z, from.x)):
			here.append(unit)
	return here


## Opens it here. False, and nothing changed, if the ground can't be opened.
## Those in `dodged` leap clear if there is anywhere to land.
func open(dodged: Array[Unit] = []) -> bool:
	_skip = _unit_rids(self)
	var ground := _ground_under(self, global_position, _skip)
	if ground.is_empty():
		return false
	layer = _free_layer(self, _box_at(ground.position, depth))
	if layer == 0:
		return false
	add_to_group(GROUP)
	global_position.y = ground.position.y
	for i in SIDES:
		_ground.append(_ground_at(global_position + _rim(TAU * i / SIDES, 0.0)) - global_position.y)
	var falling := over(self, global_position)
	_build_solid()
	set_meta(Space.KEY, get_instance_id())
	_look = Space.LOOKS[Space.LAYERS.find(layer)]
	_make_paint(ground.collider) # says how deep the soil is
	_build_picture()
	for body: StaticBody3D in [_solid] + _solid.find_children("*", "StaticBody3D", true, false):
		body.collision_layer = layer
		body.collision_mask = 0
	add_child(_solid)
	_place_ladders()
	SurfaceManager.pit_opened(self)
	NavigationGrid.register_space(_world_root(), get_instance_id())
	_drop_units(falling, dodged)
	_drop_things()
	if is_instance_valid(caster):
		caster.died.connect(func(_unit: Unit) -> void: dismiss(), CONNECT_ONE_SHOT)
		caster.tree_exiting.connect(dismiss, CONNECT_ONE_SHOT)
	_widen(0.05)
	create_tween().tween_method(_widen, 0.05, 1.0, OPENS_IN)
	return true


## Ends it, once (EndSummonedObjectBehavior, the caster's death).
func dismiss() -> void:
	if _closing or not is_inside_tree():
		return
	# Forgotten first: taking the status off dismisses whatever it keeps up.
	var kept := upkeep_status
	upkeep_status = null
	if kept and is_instance_valid(caster) and caster.has_status(kept):
		caster.remove_status(kept)
	close()


## Closes it: the floor comes up, bringing whoever and whatever is down there.
func close(seconds := CLOSES_IN) -> void:
	_closing = true
	SurfaceManager.pit_closing(self)
	for ladder in _ladders:
		ladder.remove_from_group(&"ladders")
	var rise := create_tween().set_parallel()
	for unit: Unit in _units():
		if Space.of(unit) == get_instance_id():
			unit.stop_moving()
			if not unit.is_carried():
				_lift(unit, seconds)
		elif unit.global_position.y > global_position.y - 1.0 and Array(unit.current_route().get("path", [])).any(holds):
			unit.stop_moving() # it was on its way in
	for thing in _things():
		if Space.of(thing) == get_instance_id():
			thing.hold_still()
			var up: float = depth + _ground_at_mouth(thing.middle()) - global_position.y
			rise.tween_property(thing, "global_position:y", thing.global_position.y + up, seconds)
	rise.tween_property($Shaft, "scale:y", 0.01, seconds) # hung from the mouth, so its floor comes up
	await get_tree().create_timer(seconds, true, true).timeout
	await _lift_the_late()
	for thing in _let_everyone_out():
		_let_fall(thing) # onto the ground it now lies over
	_solid.free()
	NavigationGrid.unregister_space(get_instance_id())
	var shut := create_tween()
	shut.tween_method(_widen, 1.0, 0.02, OPENS_IN)
	await shut.finished
	queue_free()


## Brings one up with the floor: onto the ground, or as low over it as a flier
## goes.
func _lift(unit: Unit, seconds: float) -> void:
	unit.begin_busy()
	var up := unit.carry_tween()
	var top := _ground_at_mouth(unit.global_position) + (NavigationGrid.FLIGHT_MIN_ALTITUDE + NavigationGrid.CELL_SIZE * 0.5 if unit.is_flying() else 0.0)
	up.tween_property(unit, "global_position:y", maxf(top, unit.global_position.y), seconds)
	up.tween_callback(unit.end_busy)


## Whoever was in the air when it began to close, in a jump or a fall, comes
## down first and is lifted then.
func _lift_the_late() -> void:
	while _units().any(func(unit: Unit) -> bool: return unit.is_carried() \
			and (Space.of(unit) == get_instance_id() or (Space.of(unit) == Space.WORLD and unit.global_position.y > global_position.y - 1.0 and over_mouth(unit.global_position, 6.0)))):
		await get_tree().physics_frame
	var late := _units().filter(func(unit: Unit) -> bool: return Space.of(unit) == get_instance_id() and holds(unit.global_position))
	for unit: Unit in late:
		_lift(unit, 0.4)
	if not late.is_empty():
		await get_tree().create_timer(0.45, true, true).timeout


## Where a thing saved at `at` should come back: pits are not saved, so
## from inside one, on the ground over it.
static func out_of(thing: Node3D, at: Transform3D) -> Transform3D:
	if thing.is_inside_tree():
		var pit := Space.pit(Space.of(thing))
		var where := _middle(thing)
		if pit != null and pit.holds(where):
			at.origin.y += pit._ground_at_mouth(where) - (where.y if thing is Corpse else thing.global_position.y)
	return at


## Whether a point is down in the pit, or on its wall.
func holds(point: Vector3) -> bool:
	var from := point - global_position
	return Vector2(from.x, from.z).length() < _reach(atan2(from.z, from.x)) + 0.05 \
		and from.y > -depth - 0.5 and point.y < _ground_at_mouth(point) - 0.05


## A point down in the pit, brought in from its wall to where one can stand,
## or to where a body with that much room round it fits.
func keep_in(point: Vector3, room := LANDING_ROOM) -> Vector3:
	var from := point - global_position
	var level := Vector2(from.x, from.z).limit_length(maxf(_reach(atan2(from.z, from.x)) - room, 0.0))
	return Vector3(global_position.x + level.x, point.y, global_position.z + level.y)


## Whether it is on its way shut.
func is_closing() -> bool:
	return _closing


## Whether a point is over the mouth or down the shaft, up to `up` metres
## above the ground.
func over_mouth(point: Vector3, up: float) -> bool:
	var from := point - global_position
	return Vector2(from.x, from.z).length() < _reach(atan2(from.z, from.x)) \
		and from.y > -depth - 0.5 and point.y < _ground_at_mouth(point) + up


## Where a straight line goes through the open mouth, or null.
func crossing(from: Vector3, to: Vector3) -> Variant:
	var high := global_position.y
	var at := Vector3.ZERO
	for i in 2: # the ground's height there, then the line met at that height
		if (from.y - high) * (to.y - high) >= 0.0:
			return null
		at = from.lerp(to, (from.y - high) / (from.y - to.y))
		high = _ground_at_mouth(at)
	at.y = high
	return at if Vector2(at.x - global_position.x, at.z - global_position.z).length() < _reach(atan2(at.z - global_position.z, at.x - global_position.x)) else null


## The first layer no pit overlapping a box is on, 0 when all are taken: two
## overlapping pits on one layer would share what is in them.
static func _free_layer(world: Node3D, box: AABB) -> int:
	var taken := 0
	for pit: Pit in world.get_tree().get_nodes_in_group(GROUP):
		if pit != world and pit.get_world_3d() == world.get_world_3d() and _box_at(pit.global_position, pit.depth).intersects(box):
			taken |= pit.layer
	for free in Space.LAYERS:
		if not taken & free:
			return free
	return 0


## Everything still in it is in the ordinary world again, on the ground over
## it and never under. The things among them, which physics may have to lay.
func _let_everyone_out() -> Array[Node3D]:
	var things: Array[Node3D] = []
	for body: Node3D in _bodies():
		if Space.of(body) != get_instance_id():
			continue
		var at := _middle(body)
		if not body is Unit:
			body.hold_still()
			things.append(body)
		if at.y < _ground_at_mouth(at):
			body.global_position.y += _ground_at_mouth(at) - (at.y if body is Corpse else body.global_position.y)
		Space.enter(body, Space.WORLD)
	return things


## Things let go of over the mouth fall in, and so does whatever rests on them.
func _drop_things() -> void:
	var loose := _things().filter(func(thing: Node3D) -> bool: return Space.of(thing) == Space.WORLD)
	loose.sort_custom(func(a: Node3D, b: Node3D) -> bool: return a.global_position.y < b.global_position.y)
	var gone: Array[AABB] = []
	for thing: Node3D in loose:
		var at := _middle(thing)
		var box: AABB = thing.grid_aabb() if thing is MovableProp else AABB(at, Vector3.ZERO)
		var foot := AABB(box.position + Vector3.DOWN * 0.1, Vector3(box.size.x, 0.2, box.size.z)).grow(0.01)
		var over_it := absf(box.position.y - global_position.y) < 1.0 and over_mouth(at, INF)
		if not over_it and not gone.any(func(under: AABB) -> bool: return under.intersects(foot)):
			continue
		gone.append(box)
		_due.append(thing)


func _let_fall(thing: Node3D) -> void:
	if thing is MovableProp:
		thing.let_go()
	elif thing is GroundItem:
		var low := global_position.y - depth if Space.of(thing) == get_instance_id() else _ground_at_mouth(thing.global_position)
		thing.fly_to(Vector3(thing.global_position.x, low, thing.global_position.z))
	else:
		(thing as Corpse).drop(global_position.y - depth if Space.of(thing) == get_instance_id() else _ground_at_mouth(thing.global_position))


## Where a body is, for which space that makes it.
static func _middle(body: Node3D) -> Vector3:
	return body.middle() if body.has_method(&"middle") else body.global_position


func _bodies() -> Array[Node3D]:
	var all: Array[Node3D] = _things()
	all.append_array(_units())
	return all


## Who crosses the mouth changes space: climbers on its ladders, what is
## thrown or falls in, whoever flies or crawls in or out, whoever has
## climbed out. A flier is in once its feet are nearly down to the floor, before
## the floor would stop it.
func _physics_process(_delta: float) -> void:
	if not is_in_group(GROUP) or _closing:
		return
	var me := get_instance_id()
	# One a frame: the grid lays its ground anew under each that goes.
	var falls: Variant = _due.pop_front()
	if is_instance_valid(falls) and falls.is_inside_tree() and Space.of(falls) == Space.WORLD:
		if over_mouth(_middle(falls), INF):
			Space.enter(falls, me)
		_let_fall(falls)
	for body in _bodies():
		var at := _middle(body)
		if Space.of(body) == me:
			# A thing leaves by the mouth alone, however hard it leans on the wall.
			if not over_mouth(at, 1.2) and (body is Unit or at.y > _ground_at_mouth(at) - 0.3) and not (body is Unit and _ladders.has(body.climbing_ladder())):
				Space.enter(body, Space.WORLD)
		elif Space.of(body) == Space.WORLD and at.y > global_position.y - 0.6:
			var comes: bool = _ladders.has(body.climbing_ladder()) or ((body.is_flying() or body.can_crawl()) and over_mouth(at, 0.5)) if body is Unit \
				else over_mouth(at, 1.1) and (body is Corpse or body is MovableProp and body.is_moving()) and not (body is Corpse and body.in_flight)
			if comes:
				Space.enter(body, me)
				if body is Corpse:
					_let_fall(body)
	_take_limbs()


## Each limp piece of a body by itself, the dead and the thrown alike: over
## the mouth the pit holds it, beside it the ground does.
func _take_limbs() -> void:
	for limb: RigidBody3D in get_tree().get_nodes_in_group(RagdollParts.GROUP):
		if limb.get_world_3d() != get_world_3d() or not limb.collision_mask & (layer | 1):
			continue
		var at := limb.global_position
		var over := over_mouth(at, 1.2)
		var within := limb.collision_mask & layer != 0
		if within and not over and at.y > _ground_at_mouth(at) - 0.3:
			limb.collision_mask = Space.swapped(limb.collision_mask, layer, 1)
		elif over and not within and at.y > global_position.y - 0.6:
			limb.collision_mask = Space.swapped(limb.collision_mask, 1, layer)
			limb.sleeping = false


func _exit_tree() -> void:
	for task in _tasks:
		WorkerThreadPool.wait_for_task_completion(task)
	_tasks.clear()
	_let_everyone_out()
	NavigationGrid.unregister_space(get_instance_id())
	_show_hole(false)
	for body: Variant in _late:
		if is_instance_valid(body):
			_draw_late(body, false)
	_late.clear()
	for body: Variant in _behind.duplicate():
		if is_instance_valid(body):
			_leave_out(body, false)
	for lamp: Variant in _kept_out:
		if is_instance_valid(lamp):
			_let_in(lamp, _kept_out[lamp])
	_kept_out.clear()


# --- Its shape ----------------------------------------------------------


## The mouth's radius in a direction.
func _reach(a: float) -> float:
	return RADIUS * _wave(a)


static func _wave(a: float) -> float:
	return (1.0 + 0.05 * sin(a * 3.0 + 1.0) + 0.03 * sin(a * 7.0) + 0.015 * sin(a * 13.0 + 2.0))


## A point `out` metres outside the mouth's edge, level with the pit.
func _rim(a: float, out: float) -> Vector3:
	return Vector3(cos(a), 0.0, sin(a)) * (_reach(a) + out)


## The ground `out` metres past the mouth's edge.
func rim_ground(a: float, out: float) -> Vector3:
	var at := global_position + _rim(a, out)
	at.y = _ground_at(at)
	return at


func _ground_at_mouth(point: Vector3) -> float:
	var from := point - global_position
	var a := atan2(from.z, from.x)
	return global_position.y + _ground[posmod(roundi(a / TAU * SIDES), SIDES)] * minf(Vector2(from.x, from.z).length() / _reach(a), 1.0)


## What a pit takes up.
static func _box_at(point: Vector3, deep: float) -> AABB:
	var wide := RADIUS * 1.1 + COLLAR
	return AABB(point - Vector3(wide, deep + 0.5, wide), Vector3(wide * 2.0, deep + 1.5, wide * 2.0))


## The points of rings from the outside in, SIDES to a ring.
## Each ring is a function: angle, side -> point.
func _points(rings: Array[Callable]) -> PackedVector3Array:
	var points := PackedVector3Array()
	for ring in rings:
		for i in SIDES:
			points.append(ring.call(TAU * i / SIDES, i))
	return points


static var _weaving := Mutex.new() # the meshes are made on other threads
static var _woven := {} # number of rings -> which of their points each triangle has


## Joins that many rings into a skin that faces up and inward.
static func _weave(rings: int) -> PackedInt32Array:
	_weaving.lock()
	var order: PackedInt32Array = _woven.get(rings, PackedInt32Array())
	_weaving.unlock()
	if not order.is_empty():
		return order
	for i in SIDES:
		var j := (i + 1) % SIDES
		for k in rings - 1:
			var here := k * SIDES
			var next := here + SIDES
			order.append_array([here + i, here + j, next + i, here + j, next + j, next + i])
	_weaving.lock()
	_woven[rings] = order
	_weaving.unlock()
	return order


## The skin as loose triangles.
func _skin(rings: Array[Callable]) -> PackedVector3Array:
	var points := _points(rings)
	var faces := PackedVector3Array()
	for at in _weave(rings.size()):
		faces.append(points[at])
	return faces


# --- The solid part -----------------------------------------------------


func _world_root() -> Node:
	var ctx: WorldContext = WorldManager.context_for(self)
	if ctx and ctx.world_root and ctx.contains(self):
		return ctx.world_root
	var node: Node = self
	while node.get_parent() != null and not node.get_parent() is Viewport:
		node = node.get_parent()
	return node


func _ground_at(point: Vector3) -> float:
	var hit := _ground_under(self, point, _skip)
	return point.y if hit.is_empty() else hit.position.y


static func _is_ground(body: Node) -> bool:
	return body is StaticBody3D and not body is MovableProp


static func _unit_rids(world: Node3D) -> Array[RID]:
	var rids: Array[RID] = []
	for unit: Node in world.get_tree().get_nodes_in_group("units"):
		if unit is CollisionObject3D:
			rids.append(unit.get_rid())
	return rids


## The ray hit on the ground at a point, or {}. What stands on the ground (a
## crate) is not the ground; it is passed over and added to `skip`.
static func _ground_under(world: Node3D, point: Vector3, skip: Array[RID]) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(point + Vector3.UP * 2.0, point + Vector3.DOWN * 4.0, 1, skip)
	for i in 8:
		var hit := world.get_world_3d().direct_space_state.intersect_ray(query)
		if hit.is_empty() or _is_ground(hit.collider):
			return hit
		skip.append(hit.rid)
		query.exclude = skip
	return {}


static func _touching(world: Node3D, shape: Shape3D, at: Vector3, skip: Array[RID]) -> Array:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.transform.origin = at
	query.collision_mask = 1
	query.exclude = skip.slice(0)
	return world.get_world_3d().direct_space_state.intersect_shape(query).map(func(hit: Dictionary) -> Node: return hit.collider)


func _build_solid() -> void:
	var outer := {}
	for out: float in [COLLAR, COLLAR * 0.5]:
		outer[out] = PackedFloat32Array()
		for i in SIDES:
			outer[out].append(_ground_at(global_position + _rim(TAU * i / SIDES, out)) - global_position.y)
	var faces := _skin([
		func(a: float, i: int) -> Vector3: return _rim(a, COLLAR) + Vector3.UP * outer[COLLAR][i],
		func(a: float, i: int) -> Vector3: return _rim(a, COLLAR * 0.5) + Vector3.UP * outer[COLLAR * 0.5][i],
		func(a: float, i: int) -> Vector3: return _rim(a, 0.0) + Vector3.UP * _ground[i],
		func(a: float, _i: int) -> Vector3: return _rim(a, 0.0) + Vector3.DOWN * depth,
		func(_a: float, _i: int) -> Vector3: return Vector3.DOWN * depth])
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	var piece := CollisionShape3D.new()
	piece.shape = shape
	_solid = StaticBody3D.new()
	_solid.name = "Solid"
	_solid.add_child(piece)
	# The skin has no thickness, and a limb under a crate is pressed through it.
	# An AnimatableBody3D, which the navigation grid leaves out: to the grid it
	# would make the floor thicker, and shut the ladders of a 6 m pit.
	var bed := CollisionShape3D.new()
	bed.shape = CylinderShape3D.new()
	bed.shape.radius = RADIUS
	bed.shape.height = 0.5
	bed.position.y = -depth - 0.25
	var under := AnimatableBody3D.new()
	under.sync_to_physics = false
	under.add_child(bed)
	_solid.add_child(under)


func _place_ladders() -> void:
	for i in LADDERS:
		var a := TAU * (i + 0.5) / LADDERS
		var out := Vector3(cos(a), 0.0, sin(a))
		var base := global_position + out * (_reach(a) - CLIMB_LINE) + Vector3.DOWN * depth
		var top := base + out * CLIMB_OFF
		top.y = _ground_at(Vector3(top.x, global_position.y, top.z))
		if absf(top.y - global_position.y) > 0.6:
			continue
		var ladder: Ladder = preload("res://world/ladder.tscn").instantiate()
		ladder.shown = false
		ladder.turn_share = climb_share
		ladder.base_space = get_instance_id()
		add_child(ladder)
		ladder.global_transform = Transform3D(Basis(Vector3.UP, atan2(out.x, out.z)), base)
		(ladder.get_node(ladder.top_marker) as Node3D).global_position = top
		_ladders.append(ladder)


# --- Units --------------------------------------------------------------


func _units() -> Array[Unit]:
	var here: Array[Unit] = []
	for unit: Unit in get_tree().get_nodes_in_group("units") + get_tree().get_nodes_in_group("blocking_corpses"):
		if unit.get_world_3d() == get_world_3d():
			here.append(unit)
	return here


## The props, the dead and the things lying about that could be in it.
func _things() -> Array[Node3D]:
	var here: Array[Node3D] = []
	for prop: MovableProp in get_tree().get_nodes_in_group(MovableProp.GROUP):
		if prop.get_world_3d() == get_world_3d():
			here.append(prop)
	for node: Node in get_tree().get_nodes_in_group(InteractableHighlight.GROUP):
		if (node is Corpse or node is GroundItem) and node.get_world_3d() == get_world_3d():
			here.append(node)
	return here


## Those who stood on the mouth fall, landing off the wall and off each
## other. One who dodged leaps to the nearest ground beside it instead.
func _drop_units(falling: Array[Unit], dodged: Array[Unit]) -> void:
	var taken: Array[Vector3] = []
	var landed: Array[Vector3] = []
	for unit in falling:
		unit.stop_moving()
		if unit in dodged:
			var beside: Variant = _beside(unit, landed)
			if beside != null:
				landed.append(beside)
				ArcFlight.fly(unit, beside, 0.4)
				continue
			SystemLog.print("%s has nowhere to leap to." % LogFormat.unit_name(unit))
		var from := unit.global_position - global_position
		var a := atan2(from.z, from.x)
		var level := Vector3(from.x, 0.0, from.z).limit_length(_reach(a) - LANDING_ROOM)
		for turn in 12:
			if taken.all(func(at: Vector3) -> bool: return at.distance_to(level) > 0.65):
				break
			level = Vector3(cos(a + turn * 0.6), 0.0, sin(a + turn * 0.6)) * (_reach(a) - LANDING_ROOM)
		taken.append(level)
		SystemLog.print("%s falls into the pit." % LogFormat.unit_name(unit))
		Space.enter(unit, get_instance_id())
		ArcFlight.fly(unit, global_position + level + Vector3.DOWN * depth, 0.0)


## The nearest free ground outside the mouth for unit to leap to, or null.
func _beside(unit: Unit, landed: Array[Vector3]) -> Variant:
	var from := unit.global_position - global_position
	var facing := atan2(from.z, from.x)
	var clearance := unit.radius + unit.avoidance_margin
	for step in 12:
		var a := facing + TAU / 12 * ceili(step * 0.5) * (1 if step % 2 else -1)
		var at := global_position + _rim(a, COLLAR + clearance)
		at.y = _ground_at(at)
		var snap: Dictionary = NavigationGrid.nearest_valid_point(get_tree(), at, clearance, false, unit, 2)
		if not snap.found or snap.point.distance_to(at) > 0.6 or holds(snap.point):
			continue
		if landed.any(func(other: Vector3) -> bool: return other.distance_to(snap.point) < clearance * 2.0):
			continue
		if ArcFlight.clear_fraction(unit, unit.global_position, snap.point, 0.4) >= 1.0:
			return snap.point
	return null


# --- The picture --------------------------------------------------------


func _build_picture() -> void:
	var shaft := Node3D.new()
	shaft.name = "Shaft"
	add_child(shaft)
	var rough := func(a: float, y: float) -> float:
		return 0.03 + 0.03 * sin(a * 11.0 + y * 9.0) + 0.02 * sin(a * 23.0 - y * 14.0)
	var wall: Array[Callable] = [func(a: float, i: int) -> Vector3: return _rim(a, 0.03) + Vector3.UP * (_ground[i] + 0.05)]
	var steps := ceili(depth / WALL_STEP)
	for k in range(1, steps + 1):
		var y := -depth * k / steps
		wall.append(func(a: float, i: int) -> Vector3:
			return _rim(a, _set_back(a, -y)) + Vector3.UP * (y + _ground[i] * (1.0 - float(k) / steps)))
	for ring: Array in [[0.97, 0.16], [0.9, 0.09], [0.8, 0.03], [0.5, 0.0], [0.0, 0.0]]: # rubble lies along the wall
		wall.append(func(a: float, _i: int) -> Vector3:
			var at: Vector3 = _rim(a, 0.0) * ring[0]
			return at + Vector3.DOWN * (depth - ring[1] * (1.0 + _lumps.get_noise_3dv((_here + at) * 2.0))))
	# Before the bodies in it: what is drawn late goes by distance, and the
	# shaft's is measured to its mouth.
	var rock := _add_mesh(shaft, wall, "pit_wall")
	rock.material_override.render_priority = -9
	rock.transparency = 0.002
	var lip: Array[Callable] = []
	for ring: Array in [[0.3, -0.05], [0.18, 0.03], [0.08, 0.08], [0.0, 0.07], [0.0, -0.1]]:
		lip.append(func(a: float, i: int) -> Vector3:
			return _rim(a, ring[0] * (1.0 + 4.0 * rough.call(a, 1.0))) + Vector3.UP * (_ground[i] + ring[1] * (0.6 + 9.0 * rough.call(a, 2.0))))
	_add_mesh(self, lip, "pit_lip").name = "Lip"
	var shell := _add_mesh(shaft, [
		func(_a: float, _i: int) -> Vector3: return Vector3.DOWN * (depth + 0.15),
		func(a: float, _i: int) -> Vector3: return _rim(a, SHELL) + Vector3.DOWN * (depth + 0.15),
		func(a: float, i: int) -> Vector3: return _rim(a, SHELL) + Vector3.UP * (_ground[i] - 0.1)], "pit_shell")
	shell.material_override.render_priority = -10
	var slab: Array[Callable] = []
	for ring: Array in [[0.0, SLAB], [1.01, SLAB], [1.01, -SLAB], [0.0, -SLAB]]:
		slab.append(func(a: float, i: int) -> Vector3:
			return _rim(a, 0.0) * ring[0] + Vector3.UP * (ring[1] + (_ground[i] if ring[0] > 0.0 else 0.0)))
	_slab = _skin(slab)
	for part: GeometryInstance3D in shaft.get_children():
		part.layers = _look
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF # or it falls in the room underneath
	_light = MouthLight.new()
	_light.look = _look
	for i in SIDES:
		_light.outline.append(_rim(TAU * i / SIDES, 0.0) + Vector3.UP * _ground[i])
	add_child(_light)
	get_tree().node_added.connect(_keep_out_later)
	_show_hole(true)


const EmberWorld := preload("res://systems/light_system/ember_world.gd")
const PAINTS := {
	pit_wall = preload("pit_wall.gdshader"),
	pit_lip = preload("pit_lip.gdshader"),
	pit_shell = preload("pit_shell.gdshader"),
}


## The node at once, its mesh from another thread a frame or two later: the
## mouth is still opening then, and the wall alone is most of a frame's work.
func _add_mesh(to: Node3D, rings: Array[Callable], shader: String) -> MeshInstance3D:
	var made := MeshInstance3D.new()
	made.material_override = ShaderMaterial.new() if shader == "pit_shell" else _paint.duplicate()
	made.material_override.shader = PAINTS[shader]
	to.add_child(made)
	_tasks.append(WorkerThreadPool.add_task(func() -> void:
		var order := _weave(rings.size())
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = _points(rings)
		arrays[Mesh.ARRAY_INDEX] = order
		var deep := PackedVector2Array() # below the ground outside, for the paint
		for i in arrays[Mesh.ARRAY_VERTEX].size():
			var at: Vector3 = arrays[Mesh.ARRAY_VERTEX][i]
			var down := _ground[i % SIDES] - at.y
			deep.append(Vector2(_into_rock(at, down), down))
		arrays[Mesh.ARRAY_TEX_UV] = deep
		var tool := SurfaceTool.new()
		tool.create_from_arrays(arrays)
		tool.generate_normals()
		made.set_mesh.call_deferred(tool.commit())
		if shader == "pit_wall":
			var faces := PackedVector3Array()
			for at in order:
				faces.append(arrays[Mesh.ARRAY_VERTEX][at])
			_wall_made.call_deferred(faces)))
	return made


const GROUND := "res://systems/pit_system/pit_ground.tres"
static var _cut: ShaderMaterial # GROUND, loaded once
var _paint: ShaderMaterial


## The paint of the walls and the lip: GROUND's soil and rock, under the
## ground this pit is opened in where that is Terrain3D's. Any other floor
## breaks off as a grey slab.
func _make_paint(ground: Node) -> void:
	if _cut == null:
		# Asked for in prepare(), when there was a spell to wait for.
		var asked := ResourceLoader.load_threaded_get_status(GROUND) != ResourceLoader.THREAD_LOAD_INVALID_RESOURCE
		_cut = ResourceLoader.load_threaded_get(GROUND) if asked else load(GROUND)
	_paint = _cut.duplicate()
	_here = global_position
	_take_the_ground(ground)


## Metres of soil on the rock.
const SOIL := 1.0
var _soil := SOIL
var _here: Vector3 # where it is, for the threads the meshes are made on
static var _lumps := _noise(FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 0.7)
static var _blocks := _noise(FastNoiseLite.TYPE_CELLULAR, 1.3)


static func _noise(kind: FastNoiseLite.NoiseType, often: float) -> FastNoiseLite:
	var noise := FastNoiseLite.new()
	noise.noise_type = kind
	noise.frequency = often
	noise.fractal_type = FastNoiseLite.FRACTAL_NONE
	noise.cellular_return_type = FastNoiseLite.RETURN_CELL_VALUE
	return noise


## How far under the top of the rock a point `down` metres below the ground
## is, less than 0 in the soil. The wall's shape and its paint both go by it.
func _into_rock(at: Vector3, down: float) -> float:
	if _soil <= 0.0:
		return down
	var flat := Vector3(at.x + _here.x, 0.0, at.z + _here.z)
	return down - _soil * (1.0 + 0.4 * _lumps.get_noise_3dv(flat) + 0.15 * _lumps.get_noise_3dv(flat * 3.0))


## How far the wall stands back from the mouth's edge: soil that has slid a
## little from under the turf, and rock broken off in blocks.
func _set_back(a: float, down: float) -> float:
	var at := _rim(a, 0.0) + Vector3.DOWN * down
	var here := _here + at
	var soft := 0.07 + 0.05 * _lumps.get_noise_3dv(here) + 0.02 * _lumps.get_noise_3dv(here * 5.0)
	var hard := 0.13 + 0.13 * _blocks.get_noise_3d(here.x, here.y * 1.7 + 0.25 * here.x, here.z) + 0.02 * _lumps.get_noise_3dv(here * 6.0)
	return lerpf(0.03, lerpf(soft, hard, smoothstep(-0.1, 0.1, _into_rock(at, down))), smoothstep(0.0, 0.25, down))


func _take_the_ground(ground: Node) -> void:
	var terrain: Node = ground.get_parent() if ground else null # quarry_terrain3d.gd's collider is its child
	if terrain == null or not terrain.is_class("Terrain3D"):
		return
	var counts := {} # texture -> how much of the edge shows it
	var tone := Color(0, 0, 0)
	var seen := 0
	for i in 12:
		var at := global_position + _rim(TAU * i / 12, 0.2)
		var ids: Vector3 = terrain.data.get_texture_id(at)
		if is_nan(ids.x):
			continue
		counts[int(ids.x)] = counts.get(int(ids.x), 0.0) + 1.0 - ids.z
		counts[int(ids.y)] = counts.get(int(ids.y), 0.0) + ids.z
		var here: Color = terrain.data.get_color(at)
		tone += here.srgb_to_linear()
		seen += 1
	if seen == 0:
		return
	var most: int = counts.keys().reduce(func(a: int, b: int) -> int: return a if counts[a] >= counts[b] else b)
	var top: Object = terrain.assets.get_texture_asset(most)
	if top == null or top.albedo_texture == null:
		return
	tone /= seen
	var tint: Color = top.albedo_color * tone # Terrain3D takes the first as it is
	_paint.set_shader_parameter("top_albedo", top.albedo_texture)
	_paint.set_shader_parameter("top_normal", top.normal_texture)
	_paint.set_shader_parameter("top_tile", top.uv_scale)
	_paint.set_shader_parameter("top_deep", 0.12)
	_paint.set_shader_parameter("top_tint", Vector3(tint.r, tint.g, tint.b))
	# The ground's own light and dark goes on into the soil.
	_paint.set_shader_parameter("soil_tint", _paint.get_shader_parameter("soil_tint") * Vector3(tone.r, tone.g, tone.b))
	if top.albedo_texture == _paint.get_shader_parameter("rock_albedo"):
		_soil = 0.0 # nothing on the rock


## The mouths open in a world, for shaders: centre, radius.
static func mouths_in(world: World3D, tree: SceneTree, most: int) -> PackedVector4Array:
	var mouths := PackedVector4Array()
	for pit: Pit in tree.get_nodes_in_group(GROUP):
		if pit.get_world_3d() == world and mouths.size() < most:
			var at := pit.global_position
			mouths.append(Vector4(at.x, at.y, at.z, RADIUS * pit._wide))
	return mouths


func _wall_made(faces: PackedVector3Array) -> void:
	_wall = faces
	if is_inside_tree() and _seen_open():
		_show_hole(true)


## Whether its hole is being shown now.
func _seen_open() -> bool:
	return _cutout != null and _cutout.holes.any(func(hole: Dictionary) -> bool: return hole.pit == get_instance_id())


func _show_hole(on: bool) -> void:
	if _cutout == null:
		return # headless
	var hole := {}
	if on:
		hole = {points = _slab, at = global_transform * Transform3D(Basis.from_scale(Vector3(_wide, 1.0, _wide)))}
		if not _wall.is_empty():
			hole.wall = _wall
			hole.radius = RADIUS
	_cutout.put(get_instance_id(), hole)


## Opens or shuts the mouth, for the eye only: 1 is all of it.
func _widen(share: float) -> void:
	_wide = share
	for part: Node3D in [$Shaft, $Lip]:
		part.scale.x = share
		part.scale.z = share
	_light.widen(share)
	_show_hole(true)


func _process(delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if _cutout != null:
		_cutout.on(camera)
	if not _to_look_for.is_empty():
		_keep_out(_to_look_for.pop_back())
	# From under the floor there is no pit, only a ceiling.
	var seen := camera == null or camera.global_position.y > global_position.y or Space.of(camera) == get_instance_id()
	_looked += delta
	var again := _looked > 0.25 or seen != _seen # what they have drawn or lit since
	if again:
		_looked = 0.0
		_seen = seen
		_light.seen = seen
		_dress_what_hangs_here()
		$Shaft.visible = seen
		for lamp: Variant in _kept_out.keys():
			if is_instance_valid(lamp):
				_keep_out_one(lamp)
			else:
				_kept_out.erase(lamp)
	var bodies: Array[Node3D] = _things()
	bodies.append_array(_units())
	for body in bodies:
		_leave_out(body, seen and camera != null and _is_behind(body, camera.global_position))
		var below := Space.of(body) == get_instance_id()
		if below and not _late.has(body):
			_late.append(body)
		elif not below and _late.has(body):
			_late.erase(body)
		elif not below or not again:
			continue
		_draw_late(body, below)


## A body down there has to be drawn after the hole is opened: a transparency
## too small to see puts it in the late pass, and its materials are made to
## hide what is behind them there too (which changes nothing in the early one).
## It and the lights it carries are on the pit's render layer alone.
func _draw_late(body: Node3D, on: bool) -> void:
	for light: Light3D in body.find_children("*", "Light3D", true, false):
		_wear(light, &"light_cull_mask", _look if on else 0)
		_wear(light, &"shadow_caster_mask", _look if on else 0)
		if on and light.get_meta(&"own_light_cull_mask") & 1: # not a character's own rig
			_light.add_inside(light)
	for part: GeometryInstance3D in body.find_children("*", "GeometryInstance3D", true, false):
		_wear(part, &"layers", (_look if _seen else 0) | (part.layers & UnitOutline.MASK_BIT) if on else 0, on)
		part.transparency = 0.002 if on else 0.0
		if on:
			for paint in _paints(part):
				_keeps_depth(paint)


## Surfaces, clouds and effects made in the pit hang from it: they are drawn
## late as they are, and light and paint nothing but what is in it.
func _dress_what_hangs_here() -> void:
	for child in get_children():
		if child == _light or child == _solid or child is Ladder or child.name in [&"Shaft", &"Lip"]:
			continue
		for one: Node in [child] + child.find_children("*", "VisualInstance3D", true, false):
			if one is Light3D:
				_wear(one, &"light_cull_mask", _look)
				_wear(one, &"shadow_caster_mask", _look)
				_light.add_inside(one)
			elif one is Decal:
				_wear(one, &"cull_mask", _look)
			elif one is GeometryInstance3D:
				_wear(one, &"layers", _look if _seen and not _is_haze(one) else 0, true)


## Heat haze bends the engine's copy of the screen, which is made before the
## pit is drawn: in here it would show the floor that is over the mouth.
static func _is_haze(part: GeometryInstance3D) -> bool:
	var worn := _paints(part) + [part.material_override]
	if part is GPUParticles3D and part.draw_pass_1 != null and part.draw_pass_1.get_surface_count() > 0:
		worn.append(part.draw_pass_1.surface_get_material(0))
	return worn.any(func(paint: Material) -> bool: return paint is ShaderMaterial and paint.shader != null and paint.shader.resource_path.ends_with("_haze.gdshader"))


static func _paints(part: GeometryInstance3D) -> Array[Material]:
	var all: Array[Material] = []
	if part is MeshInstance3D and part.mesh != null:
		for i in part.mesh.get_surface_count():
			var paint: Material = part.get_active_material(i)
			while paint != null:
				all.append(paint)
				paint = paint.next_pass
	return all


## Makes the shaders these will need in a pit (_deep), one a frame, while the
## spell is being cast: compiled when they fall, they would hold up that frame.
static func prepare(bodies: Array) -> void:
	if _cut == null and ResourceLoader.load_threaded_get_status(GROUND) == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		ResourceLoader.load_threaded_request(GROUND)
	var tree := Engine.get_main_loop() as SceneTree
	for body: Variant in bodies:
		if not is_instance_valid(body):
			continue
		var wanted := {}
		for part: GeometryInstance3D in body.find_children("*", "GeometryInstance3D", true, false):
			for paint in _paints(part):
				if paint is ShaderMaterial and paint.shader != null and not _deep.has(paint.shader):
					wanted[paint.shader] = true
		for shader: Shader in wanted:
			if not _deep.has(shader):
				_late_shader(shader)
				await tree.process_frame


## Whether someone in the room underneath stands where the pit is, seen
## through its mouth. The pit is drawn over what is solid of them, but not over
## what is drawn as late as itself: the edges of their hair.
func _is_behind(body: Node3D, eye: Vector3) -> bool:
	var from := body.global_position - global_position
	if Space.of(body) != Space.WORLD or from.y > -0.5 or from.y < -depth - 2.5 or Vector2(from.x, from.z).length() > RADIUS + 1.0:
		return false
	var at := eye.lerp(body.global_position + Vector3.UP * 1.5, (eye.y - global_position.y) / (eye.y - body.global_position.y - 1.5))
	return Vector2(at.x - global_position.x, at.z - global_position.z).length() < RADIUS + 0.4


func _leave_out(body: Node3D, on: bool) -> void:
	if on == _behind.has(body):
		return
	if on:
		_behind.append(body)
	else:
		_behind.erase(body)
	for part: Node in body.find_children("*", "GeometryInstance3D", true, false):
		_wear(part, &"layers", 0, on)


## Puts a mask on something in the pit, or gives it back its own.
static func _wear(thing: Node, what: StringName, mask: int, on := mask != 0) -> void:
	var own := StringName("own_" + what)
	if on:
		if not thing.has_meta(own):
			thing.set_meta(own, thing.get(what))
		thing.set(what, mask)
	elif thing.has_meta(own):
		thing.set(what, thing.get_meta(own))
		thing.remove_meta(own)


## Lamps out in the world, and decals under the mouth, don't reach into the pit:
## what light gets in is MouthLight's. No lamp but the pit's own throws the
## shadow of anyone in it, which would lie in that room.
func _keep_out(kind: String) -> void:
	for lamp: Node in _world_root().find_children("*", kind, true, false):
		_keep_out_one(lamp)


func _keep_out_later(node: Node) -> void:
	if node is Light3D or node is Decal:
		_keep_out_one.call_deferred(node)


func _keep_out_one(lamp: VisualInstance3D) -> void:
	if not is_instance_valid(lamp) or not lamp.is_inside_tree() or lamp.get_world_3d() != get_world_3d():
		return
	var holder: Node = lamp
	while holder != null:
		if Space.of(holder) != Space.WORLD:
			return
		holder = holder.get_parent()
	var sun := lamp is DirectionalLight3D
	if not sun and not (lamp.global_transform * lamp.get_aabb()).intersects(_box_at(global_position, depth)):
		return
	var under := not sun and lamp.global_position.y < global_position.y
	var bits: Array = _kept_out.get_or_add(lamp, [0, 0])
	if lamp is Light3D:
		bits[1] |= lamp.shadow_caster_mask & _look
		lamp.shadow_caster_mask &= ~_look
	if lamp is Light3D and not under:
		_light.add(lamp) # its twin does it, by the mouth
	if under or lamp is Light3D:
		var mask := &"light_cull_mask" if lamp is Light3D else &"cull_mask"
		bits[0] |= lamp.get(mask) & _look
		lamp.set(mask, lamp.get(mask) & ~_look)


static func _let_in(lamp: VisualInstance3D, bits: Array) -> void:
	if lamp is Light3D:
		lamp.shadow_caster_mask |= bits[1]
		lamp.light_cull_mask |= bits[0]
	else:
		lamp.cull_mask |= bits[0]


static var _deep := {} # Shader -> its copy that writes depth late, or null when it does already


static func _late_shader(shader: Shader) -> Shader:
	if not _deep.has(shader):
		_deep[shader] = null
		if not shader.code.contains("depth_draw_always") and not shader.code.contains("depth_draw_never"):
			var copy := Shader.new()
			var code := shader.code.replace("depth_draw_opaque, ", "").replace(", depth_draw_opaque", "").replace('#include "', '#include "%s/' % shader.resource_path.get_base_dir()) \
				.replace(shader.resource_path.get_base_dir() + "/res://", "res://")
			copy.code = code.replace("render_mode ", "render_mode depth_draw_always, ") if code.contains("render_mode ") \
				else code.replace("shader_type spatial;", "shader_type spatial;\nrender_mode depth_draw_always;")
			copy.get_rid() # compiles it now, not when first drawn
			_deep[shader] = copy
	return _deep[shader]


static func _keeps_depth(paint: Material) -> void:
	if EmberWorld.has_taken(paint):
		return # its copies of the shaders do already
	if paint is BaseMaterial3D:
		if paint.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED:
			paint.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_ALWAYS
		return
	var shader: Shader = paint.shader if paint is ShaderMaterial else null
	# Behind the material's back, so its values stay and nothing shared is edited.
	if shader != null and _late_shader(shader) != null:
		RenderingServer.material_set_shader(paint.get_rid(), _late_shader(shader).get_rid())
