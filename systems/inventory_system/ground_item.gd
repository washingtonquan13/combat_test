class_name GroundItem
extends Node3D
## One item lying in the world: what Drop (the item menu) and the place
## box (PlaceBox, ItemPlacer) leave, and what "Pick up" takes back into
## the party bag. Holds one ItemInstance, a whole stack included.
##
## Clicked the way a corpse is (a pick area on Corpse.PICK_LAYER, found by
## GroundClickTarget._corpse_under_mouse); a left click picks it up
## (pick_up.tres is marked on_click, IdleIntent), and it is lit and named under
## highlight_interactables. Not solid: nothing walks into it and the grid
## never sees it.
##
## Pressed and dragged, it is moved the way a MovableProp is (PropDrag,
## which this answers the same calls as): a ghost follows the cursor, the
## wheel turns it, the release puts it there. Only within PLACE_REACH of
## the member moving it, both where it lies and where it goes.
##
## Saved with its area, though it is spawned: WorldManager keeps every
## area's ground items as one list (records / restore) under STATE_ID.

const PICK_UP_PATH: String = "res://data/interactions/pick_up.tres"
## Loaded, not preloaded: PickUpInteraction names MovableProp and Corpse,
## which name this class, so a preload here closes a cycle.
static var PICK_UP: InteractionOption:
	get: return load(PICK_UP_PATH)
## A book or note on the ground can be read where it lies (ReadInteraction).
const READ_PATH: String = "res://data/interactions/read.tres"
## The AreaState entity id an area's ground items are stored under.
## load(), not preload: ThrowInteraction names GroundItem back.
const THROW_PATH: String = "res://data/interactions/throw.tres"
const STATE_ID: StringName = &"ground_items"
## The name of the list in that entry (WorldManager.SPAWNED_KINDS).
const STATE_KEY: String = "items"
const PICK_SIZE: Vector3 = Vector3(0.5, 0.3, 0.5)
## How far from a member's body an item can be placed, metres.
const PLACE_REACH: float = 3.0
## Items dropped at the same feet land around them, not in one heap.
const FEET_RING: float = 0.45
## How far above or below a member's feet a spot it is put on may be.
const MAX_STEP: float = 2.5
const SACK_COLOR: Color = Color(0.55, 0.43, 0.28)
## The last share of a spinning flight in which it settles into the way
## it will lie.
const SETTLE: float = 0.15

## It has come to rest after fly_to.
signal landed

var instance: ItemInstance
var interactions: Array[InteractionOption] = [load(PICK_UP_PATH)]

## Being moved to a new spot now (fly_to); saved as already there.
var in_flight: bool = false
## Thrown and about to break where it lands (hold_for_throw): gone on
## landing, and never saved.
var shatters: bool = false
## How the next flight turns it (thrown_from); a drag has none.
var _spin: ThrowSpin = null
var _landing: Transform3D
## Where a throw held by hold_for_throw meets what it was thrown at on
## its way down to _landing (fly_to's via), or null.
var _via = null
## What it looks like (make_visual), as laid in it.
var _visual: Node3D
var _trail: ThrowTrail
var _flight: Tween


func _init() -> void:
	add_to_group(InteractableHighlight.GROUP)


## Puts `item` on the ground of `world` at `at` (world space), in the space
## (Space) of what it comes from.
static func spawn(item: ItemInstance, world: Node, at: Vector3, yaw: float = 0.0, out_of: Node3D = null) -> GroundItem:
	var ground := GroundItem.new()
	ground.name = "GroundItem"
	ground.instance = item
	ground.position = at
	ground.rotation.y = yaw
	ground._visual = make_visual(item)
	ground.add_child(ground._visual)
	ground._add_pick_area()
	world.add_child(ground, true)
	Space.enter(ground, Space.of(out_of))
	return ground


## Drops `item` by `unit`'s feet. Each one lands a step further round
## them than the last.
static func drop_at_feet(item: ItemInstance, unit: Unit) -> GroundItem:
	if item.carried:
		# A crate or a body goes back as itself, not as an item lying there.
		item.carried.put_down_by(unit)
		return null
	var world: Node = WorldManager.world_of(unit)
	var already: int = 0
	for child in world.get_children():
		if child is GroundItem and child.global_position.distance_to(unit.global_position) < FEET_RING * 2.0:
			already += 1
	var angle: float = already * 2.4
	var out: float = unit.radius + FEET_RING
	var at: Vector3 = unit.global_position + Vector3(cos(angle), 0.0, sin(angle)) * out
	var hole := Space.pit(Space.of(unit))
	if hole and not hole.holds(at + Vector3.UP * 0.1):
		at = unit.global_position # not into the pit's wall
	var space: int = space_under(unit, at)
	at.y = floor_under(unit, at)
	var ground := spawn(item, world, at, angle)
	Space.enter(ground, space)
	return ground


## The floor's height under `point`, near `unit`'s own level; the unit's
## own height when nothing is found there. Over a pit's mouth, the pit's.
static func floor_under(unit: Unit, point: Vector3) -> float:
	var world: World3D = unit.get_world_3d()
	var from: Vector3 = point + Vector3.UP
	var space: int = Space.of_point(point, unit)
	var into: bool = space_under(unit, point) != space
	var hit: Dictionary = pick_past_units(world, from, point + Vector3.DOWN * (50.0 if into else 2.0), space)
	return hit.position.y if not hit.is_empty() else unit.global_position.y


## The space that floor is in.
static func space_under(unit: Unit, point: Vector3) -> int:
	return Space.through(unit.get_world_3d(), point + Vector3.UP, point + Vector3.DOWN * 2.0, Space.of_point(point, unit))[-1][2]


## The first solid thing from one point to another that is not a unit, across a
## pit's mouth too (Space.pick): units share the ground's physics layer.
static func pick_past_units(world: World3D, from: Vector3, to: Vector3, space: int) -> Dictionary:
	var exclude: Array[RID] = []
	for i in 8:
		var hit: Dictionary = Space.pick(world, from, to, 1, exclude, false, space)
		if hit.is_empty() or not hit.collider is Unit:
			return hit
		exclude.append(hit.rid)
	return {}


## The same for a ray that stays in one space.
static func ray_past_units(space: PhysicsDirectSpaceState3D, query: PhysicsRayQueryParameters3D) -> Dictionary:
	var exclude: Array[RID] = []
	for i in 8:
		query.exclude = exclude
		var hit: Dictionary = space.intersect_ray(query)
		if hit.is_empty() or not hit.collider is Unit:
			return hit
		exclude.append(hit.rid)
	return {}


## What `item` looks like lying down: a weapon's own model on its side,
## a sack for anything else.
static func make_visual(item: ItemInstance) -> Node3D:
	if item.carried:
		return item.carried.make_visual()
	var gear: GearItem = item.gear_data
	if gear and gear.weapon_data and gear.weapon_data.model_scene:
		var model: Node3D = gear.weapon_data.model_scene.instantiate()
		model.rotation.z = PI * 0.5
		model.position.y = 0.04
		return model
	var sack := MeshInstance3D.new()
	sack.name = "Sack"
	var ball := SphereMesh.new()
	ball.radius = 0.14
	ball.height = 0.2
	var cloth := StandardMaterial3D.new()
	cloth.albedo_color = SACK_COLOR
	cloth.roughness = 1.0
	ball.material = cloth
	sack.mesh = ball
	sack.position.y = 0.1
	return sack


func get_display_name() -> String:
	if instance == null:
		return "Item"
	var label: String = instance.display_name()
	return "%s x%d" % [label, instance.count] if instance.count > 1 else label


## Same shape as InteractableProp.get_interactions.
func get_interactions(actor: Unit) -> Array[InteractionOption]:
	return InteractionOption.available(interactions + Liftable.verbs(), actor, self)


## What hands can do with it (Liftable).
func can_be_thrown(_by: Unit) -> bool:
	return instance != null and not in_flight


func can_be_dragged() -> bool:
	return true


func can_be_bagged() -> bool:
	return instance != null


## Where it is, for the pit it may lie over (Pit).
func middle() -> Vector3:
	return global_position


## One of them, lb: a stack is thrown one at a time.
func weight() -> float:
	return instance.weight() if instance else 0.0


## Whether `point` is a spot `unit` can put an item on: within PLACE_REACH
## of its body and near its own level, by the mouth if it is in a pit. `space`:
## the one the point is in, where that is known.
static func in_reach(unit: Unit, point: Vector3, space: Variant = null) -> bool:
	if not is_instance_valid(unit) or not Space.hand(unit, point, Space.of_point(point, unit) if space == null else space, PLACE_REACH):
		return false
	var gap: Vector3 = point - unit.global_position
	return Vector2(gap.x, gap.z).length() - unit.radius <= PLACE_REACH and absf(gap.y) <= MAX_STEP


## Why `mover` can't pick this up to move it; "" when they can.
func refusal_for(mover: Unit) -> String:
	if mover == null:
		return "No one to move it"
	if in_flight:
		return "Still in the air"
	if not in_reach(mover, global_position, Space.of(self)):
		return "Too far away"
	return ""


## Lying on `point`, turned to `basis` (its own rotation if none).
func resting_transform(point: Vector3, basis = null) -> Transform3D:
	return Transform3D(basis if basis is Basis else global_basis, point)


## Nothing solid: it fits wherever it can be reached.
func shapes() -> Array[CollisionShape3D]:
	return []


## Throws it to `point`, turned to `basis`, along the curve gravity gives
## a thrown prop (MovableProp.launch_velocity). It has no body for physics
## to hold, so it is moved along that curve here, and stops at the first
## solid thing in the way that is not a unit (_stopped_by): one that
## shatters lands right there, any other on the ground under that spot.
##
## With `spin` (thrown_from) it turns in the air as that says, its model's
## long axis set by the spin, and settles into `basis` over the last
## SETTLE of the flight; without (a drag across the floor, PropDrag) it
## only turns from its own rotation to `basis`.
##
## With `via` (a throw at a body: ThrowAbility) it flies to that point
## first and falls from there to `point` (MovableProp.via_state).
func fly_to(point: Vector3, basis = null, _by: Node3D = null, via = null) -> void:
	var spin: ThrowSpin = _spin
	_spin = null
	var start: Transform3D = global_transform
	_landing = resting_transform(point, basis)
	var from_turn: Quaternion = start.basis.get_rotation_quaternion()
	var to_turn: Quaternion = _landing.basis.get_rotation_quaternion()
	var through: Vector3 = via if via is Vector3 else _landing.origin
	var seconds: float = MovableProp.via_time(start.origin, through, _landing.origin)
	in_flight = true
	if _flight:
		_flight.kill()
	# With a spin the path is the pivot's, and this node's origin follows
	# from it; `was` is where the path last reached.
	var lay: Transform3D = _visual.transform if is_instance_valid(_visual) else Transform3D.IDENTITY
	var was: Array[Vector3] = [start.origin]
	if spin:
		_trail = ThrowTrail.behind(_visual, spin) if spin.trail_width > 0.0 and is_instance_valid(_visual) else null
	var tween: Tween = create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	_flight = tween
	tween.tween_method(func(t: float) -> void:
		var state: Dictionary = MovableProp.via_state(start.origin, through, _landing.origin, t * seconds)
		var next: Vector3 = state.point
		var hit = _stopped_by(was[0], next) if t < 1.0 else null
		was[0] = next
		if hit is Vector3:
			_landing.origin = hit
			tween.kill()
			_land()
			return
		if spin == null:
			global_transform = Transform3D(Basis(from_turn.slerp(to_turn, t)), next)
			return
		var model: Basis = spin.turn(state.heading, t * seconds)
		var turned: Basis = model * lay.basis.inverse()
		var flying := Transform3D(turned, spin.origin_for(next, model) - turned * lay.origin)
		var settle: float = clampf((t - (1.0 - SETTLE)) / SETTLE, 0.0, 1.0)
		global_transform = flying.interpolate_with(_landing, settle * settle) if settle > 0.0 else flying,
		0.0, 1.0, seconds)
	tween.tween_callback(_land)


## Ends its flight, if it is in one, for something that carries it (Pit.close).
func hold_still() -> void:
	if in_flight and _flight and _flight.is_valid():
		_flight.kill()
		_land()


func _land() -> void:
	in_flight = false
	if is_instance_valid(_trail):
		_trail.finish()
	_trail = null
	global_transform = _landing
	landed.emit()
	if shatters:
		queue_free()


## Where the straight piece a..b of its flight ends against something
## solid that is not a unit, or null when it is clear: the spot itself
## for one that shatters, the ground under it (a hand's width back from
## the thing it hit) for one that doesn't. It changes space where it goes
## through a pit's mouth.
func _stopped_by(a: Vector3, b: Vector3):
	if a.is_equal_approx(b):
		return null
	var world: World3D = get_world_3d()
	var hit: Dictionary = pick_past_units(world, a, b, Space.of(self))
	if hit.is_empty():
		Space.enter(self, Space.through(world, a, b, Space.of(self))[-1][2])
		return null
	Space.enter(self, hit.space)
	if shatters:
		return hit.position
	var back: Vector3 = hit.position + hit.normal * 0.1
	var under: Dictionary = pick_past_units(world, back, back + Vector3.DOWN * 50.0, Space.of(self))
	if not under.is_empty():
		Space.enter(self, under.space)
		return under.position
	return hit.position


## Thrown but not yet out of the hand (ThrowAbility): out of sight, and
## already saved as lying on `point`, until thrown_from. `breaks`: it
## will not lie there at all (shatters).
func hold_for_throw(point: Vector3, breaks: bool = false, via = null) -> void:
	shatters = breaks
	_via = via
	in_flight = true
	_landing = resting_transform(point)
	visible = false


## Leaves `hand` (world space) for the spot hold_for_throw named.
func thrown_from(hand: Vector3) -> void:
	global_position = hand
	visible = true
	var spin: ThrowSpin = instance.definition.throw_spin if instance and instance.definition else null
	_spin = spin if spin else ThrowSpin.default_spin()
	fly_to(_landing.origin, _landing.basis, null, _via)


## Flying a throw or a move now (Liftable.is_arcing).
func is_arcing() -> bool:
	return in_flight


## Every ground item directly under `world`, as plain data.
static func records(world: Node) -> Array:
	var list: Array = []
	for child in world.get_children():
		if child is GroundItem and child.instance and not child.shatters and not child.is_queued_for_deletion():
			var lying: Transform3D = child.transform
			if child.in_flight or Space.of(child) != Space.WORLD:
				lying = child._landing if child.in_flight else child.global_transform
				var hole := Space.pit(Space.of_point(lying.origin, child))
				if hole != null: # pits are not saved: on the ground over it
					lying.origin.y = hole._ground_at_mouth(lying.origin)
				if world is Node3D:
					lying = world.global_transform.affine_inverse() * lying
			var p: Vector3 = lying.origin
			list.append({"item": child.instance.to_dict(), "at": [p.x, p.y, p.z], "yaw": lying.basis.get_euler().y})
	return list


## Puts records() back into a world just built.
static func restore(world: Node, list: Array) -> void:
	for entry in list:
		var item := ItemInstance.from_dict(entry.get("item"))
		var at: Array = entry.get("at", [])
		if item == null or at.size() != 3:
			continue
		spawn(item, world, Vector3(at[0], at[1], at[2]), float(entry.get("yaw", 0.0)))


func _add_pick_area() -> void:
	var area := Area3D.new()
	area.name = "Pick"
	area.collision_layer = Corpse.PICK_LAYER
	area.collision_mask = 0
	area.monitoring = false
	area.monitorable = false
	area.input_ray_pickable = false
	var shape := CollisionShape3D.new()
	var cube := BoxShape3D.new()
	cube.size = PICK_SIZE
	shape.shape = cube
	shape.position = Vector3(0, PICK_SIZE.y * 0.5, 0)
	area.add_child(shape)
	add_child(area)
