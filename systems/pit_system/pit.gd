class_name Pit
extends Node3D
## A hole opened in the ground while the game runs, that units fall into and
## get out of: the Create Pit spell (OpenPitEffect), kept up like any
## summoned object (SummonObjectEffect: caster, upkeep_status, dismiss).
## The game's own rules see an ordinary floor and walls:
##
## THE GROUND is a height map (HeightMapShape3D) in a StaticBody3D, as the
## quarry's is. open() gives each tile the pit lies on a copy with a gap (NaN:
## Jolt and the navigation grid both read that as no ground) and puts a solid
## shaft in it; close() gives the tiles their own shapes back. Ground of any
## other kind can't be opened yet: open() says so and does nothing.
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
## The gap in the ground goes this far past the mouth, and the collar that
## covers its ragged edge (the ground's points are 0.25 m apart) this far.
const GAP := 0.1
const COLLAR := 0.5
## From the wall to where a climber's origin travels: toes on the wall.
const CLIMB_LINE := 0.2
## From the climb line to where the climb ends on the ground.
const CLIMB_OFF := 1.4
## How far from the wall a body lands.
const LANDING_ROOM := 0.7
## What is cleared from the picture reaches this far over and under the ground:
## past its bumps and the stones and tufts on it.
const SLAB := 0.3

## Steeper ground than this across the mouth, in metres, can't be opened.
const MAX_SLOPE := 0.8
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
var _wide := 1.0 # how much of the mouth is open
var _skip: Array[RID] = []
var _solid: StaticBody3D
var _ladders: Array[Ladder] = []
var _late: Array[Node3D] = []
var _slab := PackedVector3Array()

const CutoutEffect := preload("cutout_effect.gd")

static var _cutout: CutoutEffect
static var _tiles_cut := {} # CollisionShape3D -> {shape: the one it had, pits: those open in it}


## Whether a pit can be opened at a point: height map ground, level enough,
## with nothing fixed standing on it and no other pit there.
static func fits(world: Node3D, point: Vector3) -> bool:
	for pit: Pit in world.get_tree().get_nodes_in_group(GROUP):
		if pit.get_world_3d() == world.get_world_3d() \
				and Vector2(pit.global_position.x - point.x, pit.global_position.z - point.z).length() < (RADIUS + COLLAR) * 2.0:
			return false
	var skip := _unit_rids(world)
	var low := INF
	var high := -INF
	for i in 9:
		var at := point + (Vector3(cos(TAU * i / 8), 0.0, sin(TAU * i / 8)) * RADIUS if i < 8 else Vector3.ZERO)
		var ground := _ground_under(world, at, skip)
		if ground.is_empty():
			return false
		low = minf(low, ground.position.y)
		high = maxf(high, ground.position.y)
	if high - low > MAX_SLOPE:
		return false
	var room := CylinderShape3D.new()
	room.radius = RADIUS
	room.height = 1.0
	return _touching(world, room, point + Vector3.UP * (0.6 + high - point.y), skip).all(func(body: Node) -> bool:
		return _is_ground(body) or body is MovableProp or body.is_in_group(MovableProp.MOVING_GROUP))


## Whoever stands where the mouth would be, and would fall. Not a flier,
## nor one hanging on a wall or a ceiling.
static func over(world: Node3D, point: Vector3) -> Array[Unit]:
	var here: Array[Unit] = []
	for unit: Unit in world.get_tree().get_nodes_in_group("units"):
		if unit.get_world_3d() != world.get_world_3d() or unit.is_flying() or unit.held_surface_normal().y < -0.1:
			continue
		var from := unit.global_position - point
		if absf(from.y) <= 1.0 and Vector2(from.x, from.z).length() < RADIUS * _wave(atan2(from.z, from.x)):
			here.append(unit)
	return here


## Opens it here. False, and nothing changed, if the ground can't be opened.
## Those in `dodged` leap clear if there is anywhere to land.
func open(dodged: Array[Unit] = []) -> bool:
	_skip = _unit_rids(self)
	var tiles := _tiles()
	if tiles.is_empty():
		push_warning("Pit: the ground at %s is not a height map" % global_position)
		return false
	add_to_group(GROUP)
	global_position.y = _ground_at(global_position)
	for i in SIDES:
		_ground.append(_ground_at(global_position + _rim(TAU * i / SIDES, 0.0)) - global_position.y)
	var falling := over(self, global_position)
	_build_solid()
	_build_picture()
	for tile: CollisionShape3D in tiles:
		if not _tiles_cut.has(tile):
			_tiles_cut[tile] = {shape = tile.shape, pits = [] as Array[Pit]}
		_tiles_cut[tile].pits.append(self)
		tile.shape = _with_gap(tile)
	add_child(_solid)
	_place_ladders()
	NavigationGrid.invalidate_region(_world_root(), _box())
	_drop_units(falling, dodged)
	for thing in _things():
		var from := thing.global_position - global_position
		if absf(from.y) < 1.0 and Vector2(from.x, from.z).length() < _reach(atan2(from.z, from.x)):
			if thing is MovableProp:
				thing.let_go()
			else:
				(thing as Corpse).fall_again()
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
	for ladder in _ladders:
		ladder.remove_from_group(&"ladders")
	var rise := create_tween().set_parallel()
	for unit: Unit in _units():
		if not holds(unit.global_position) and not _ladders.has(unit.climbing_ladder()):
			continue
		unit.stop_moving()
		unit.begin_busy()
		var up := unit.carry_tween()
		up.tween_property(unit, "global_position:y", _ground_at_mouth(unit.global_position), seconds)
		up.tween_callback(unit.end_busy)
	for thing in _things():
		if holds(thing.global_position):
			if thing is MovableProp:
				thing._end_tumble()
			rise.tween_property(thing, "global_position:y", thing.global_position.y + depth, seconds)
	rise.tween_property($Shaft, "scale:y", 0.01, seconds) # hung from the mouth, so its floor comes up
	await rise.finished
	_restore_ground()
	_solid.free()
	NavigationGrid.invalidate_region(_world_root(), _box())
	var shut := create_tween()
	shut.tween_method(_widen, 1.0, 0.02, OPENS_IN)
	await shut.finished
	queue_free()


## Where a thing saved at `at` should come back: pits are not saved, so
## from inside one, on the ground over it.
static func out_of(thing: Node3D, at: Transform3D) -> Transform3D:
	if thing.is_inside_tree():
		for pit: Pit in thing.get_tree().get_nodes_in_group(GROUP):
			if pit.get_world_3d() == thing.get_world_3d() and pit.holds(thing.global_position):
				at.origin.y += pit._ground_at_mouth(thing.global_position) - thing.global_position.y
	return at


## Whether a point is down in the pit.
func holds(point: Vector3) -> bool:
	var from := point - global_position
	return Vector2(from.x, from.z).length() < _reach(atan2(from.z, from.x)) \
		and from.y > -depth - 0.5 and point.y < _ground_at_mouth(point) - 0.05


func _exit_tree() -> void:
	_restore_ground()
	_show_hole(false)
	for body: Variant in _late:
		if is_instance_valid(body):
			_draw_late(body, false)
	_late.clear()


## Fills this pit's gap, leaving those of other pits in the same tile.
func _restore_ground() -> void:
	for tile: Variant in _tiles_cut.keys():
		if not is_instance_valid(tile):
			_tiles_cut.erase(tile)
			continue
		var cut: Dictionary = _tiles_cut[tile]
		if not self in cut.pits:
			continue
		cut.pits.erase(self)
		tile.shape = cut.shape
		for pit: Pit in cut.pits:
			tile.shape = pit._with_gap(tile)
		if cut.pits.is_empty():
			_tiles_cut.erase(tile)


# --- Its shape ----------------------------------------------------------


## The mouth's radius in a direction.
func _reach(a: float) -> float:
	return RADIUS * _wave(a)


static func _wave(a: float) -> float:
	return (1.0 + 0.05 * sin(a * 3.0 + 1.0) + 0.03 * sin(a * 7.0) + 0.015 * sin(a * 13.0 + 2.0))


## A point `out` metres outside the mouth's edge, level with the pit.
func _rim(a: float, out: float) -> Vector3:
	return Vector3(cos(a), 0.0, sin(a)) * (_reach(a) + out)


func _ground_at_mouth(point: Vector3) -> float:
	var from := point - global_position
	return global_position.y + _ground[posmod(roundi(atan2(from.z, from.x) / TAU * SIDES), SIDES)]


func _box() -> AABB:
	var wide := RADIUS * 1.1 + COLLAR
	return AABB(global_position - Vector3(wide, depth + 0.5, wide), Vector3(wide * 2.0, depth + 1.5, wide * 2.0))


## Rings from the outside in, joined into a skin that faces up and inward.
## Each ring is a function: angle, side -> point.
func _skin(rings: Array[Callable]) -> PackedVector3Array:
	var faces := PackedVector3Array()
	for i in SIDES:
		var j := (i + 1) % SIDES
		var a := TAU * i / SIDES
		var b := TAU * (i + 1) / SIDES
		for k in rings.size() - 1:
			var p: Vector3 = rings[k].call(a, i)
			var q: Vector3 = rings[k].call(b, j)
			var r: Vector3 = rings[k + 1].call(a, i)
			var s: Vector3 = rings[k + 1].call(b, j)
			faces.append_array([p, q, r, q, s, r])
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


## The height maps the pit lies on.
func _tiles() -> Array[CollisionShape3D]:
	var found: Array[CollisionShape3D] = []
	for i in 9:
		var at := global_position + (_rim(TAU * i / 8, COLLAR) if i < 8 else Vector3.ZERO)
		var hit := _ground_under(self, at, _skip)
		if hit.is_empty():
			continue
		for tile: CollisionShape3D in hit.collider.find_children("*", "CollisionShape3D", false, false):
			var map := tile.shape as HeightMapShape3D
			if map == null or tile.disabled or tile in found:
				continue
			var from := tile.global_transform.affine_inverse() * global_position
			var wide := (RADIUS * 1.1 + COLLAR) / tile.global_basis.x.length()
			if absf(from.x) < map.map_width * 0.5 + wide and absf(from.z) < map.map_depth * 0.5 + wide:
				found.append(tile)
	return found


func _with_gap(tile: CollisionShape3D) -> HeightMapShape3D:
	var old: HeightMapShape3D = tile.shape
	var data := old.map_data
	var middle := tile.global_transform.affine_inverse() * global_position
	var half := Vector2(old.map_width - 1, old.map_depth - 1) * 0.5
	var wide := ceili(RADIUS * 1.2 / tile.global_basis.x.length()) + 1
	for z in range(maxi(floori(middle.z + half.y) - wide, 0), mini(ceili(middle.z + half.y) + wide + 1, old.map_depth)):
		for x in range(maxi(floori(middle.x + half.x) - wide, 0), mini(ceili(middle.x + half.x) + wide + 1, old.map_width)):
			var from := tile.global_transform * Vector3(x - half.x, 0.0, z - half.y) - global_position
			if Vector2(from.x, from.z).length() < _reach(atan2(from.z, from.x)) + GAP:
				data[z * old.map_width + x] = NAN
	var map := HeightMapShape3D.new()
	map.map_width = old.map_width
	map.map_depth = old.map_depth
	map.map_data = data
	return map


func _ground_at(point: Vector3) -> float:
	var hit := _ground_under(self, point, _skip)
	return point.y if hit.is_empty() else hit.position.y


static func _is_ground(body: Node) -> bool:
	return body is StaticBody3D and body.get_children().any(func(piece: Node) -> bool:
		return piece is CollisionShape3D and piece.shape is HeightMapShape3D)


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
		add_child(ladder)
		ladder.global_transform = Transform3D(Basis(Vector3.UP, atan2(out.x, out.z)), base)
		(ladder.get_node(ladder.top_marker) as Node3D).global_position = top
		_ladders.append(ladder)


# --- Units --------------------------------------------------------------


func _units() -> Array[Unit]:
	var here: Array[Unit] = []
	for unit: Unit in get_tree().get_nodes_in_group("units"):
		if unit.get_world_3d() == get_world_3d():
			here.append(unit)
	return here


## The props and the dead that could be in it.
func _things() -> Array[Node3D]:
	var here: Array[Node3D] = []
	for node: Node in get_tree().get_nodes_in_group(MovableProp.GROUP) + get_tree().get_nodes_in_group(InteractableHighlight.GROUP):
		if (node is MovableProp or node is Corpse) and not node in here and node.get_world_3d() == get_world_3d():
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
	var steps := ceili(depth / 0.2)
	for k in range(1, steps + 1):
		var y := -depth * k / steps
		wall.append(func(a: float, i: int) -> Vector3:
			return _rim(a, rough.call(a, y)) + Vector3.UP * (y + _ground[i] * (1.0 - float(k) / steps)))
	for share: float in [0.8, 0.5, 0.0]:
		wall.append(func(a: float, _i: int) -> Vector3: return _rim(a, 0.0) * share + Vector3.DOWN * depth)
	# Before the bodies in it: what is drawn late goes by distance, and the
	# shaft's is measured to its mouth.
	_add_mesh(shaft, _skin(wall), "pit_wall").material_override.render_priority = -9
	var lip: Array[Callable] = []
	for ring: Array in [[0.3, -0.05], [0.18, 0.03], [0.08, 0.08], [0.0, 0.07], [0.0, -0.1]]:
		lip.append(func(a: float, i: int) -> Vector3:
			return _rim(a, ring[0] * (1.0 + 4.0 * rough.call(a, 1.0))) + Vector3.UP * (_ground[i] + ring[1] * (0.6 + 9.0 * rough.call(a, 2.0))))
	_add_mesh(self, _skin(lip), "pit_lip").name = "Lip"
	var shell := _add_mesh(shaft, _skin([
		func(_a: float, _i: int) -> Vector3: return Vector3.DOWN * (depth + 0.15),
		func(a: float, _i: int) -> Vector3: return _rim(a, 0.15) + Vector3.DOWN * (depth + 0.15),
		func(a: float, i: int) -> Vector3: return _rim(a, 0.15) + Vector3.UP * (_ground[i] - 0.1)]), "pit_shell")
	shell.material_override.render_priority = -10
	shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var slab: Array[Callable] = []
	for ring: Array in [[0.0, SLAB], [0.99, SLAB], [0.99, -SLAB], [0.0, -SLAB]]:
		slab.append(func(a: float, i: int) -> Vector3:
			return _rim(a, 0.0) * ring[0] + Vector3.UP * (ring[1] + (_ground[i] if ring[0] > 0.0 else 0.0)))
	_slab = _skin(slab)
	_show_hole(true)


func _add_mesh(to: Node3D, faces: PackedVector3Array, shader: String) -> MeshInstance3D:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for v in faces:
		tool.add_vertex(v)
	tool.index()
	tool.generate_normals()
	var made := MeshInstance3D.new()
	made.mesh = tool.commit()
	made.material_override = ShaderMaterial.new()
	made.material_override.shader = load("res://systems/pit_system/%s.gdshader" % shader)
	to.add_child(made)
	return made


func _show_hole(on: bool) -> void:
	if _cutout == null:
		if not on or RenderingServer.get_rendering_device() == null:
			return # headless
		_cutout = CutoutEffect.new()
	var holes: Array[Dictionary] = _cutout.holes.filter(func(hole: Dictionary) -> bool: return hole.pit != get_instance_id())
	if on:
		holes.append({points = _slab, at = global_transform * Transform3D(Basis.from_scale(Vector3(_wide, 1.0, _wide))), pit = get_instance_id()})
	_cutout.holes = holes


## Opens or shuts the mouth, for the eye only: 1 is all of it.
func _widen(share: float) -> void:
	_wide = share
	for part: Node3D in [$Shaft, $Lip]:
		part.scale.x = share
		part.scale.z = share
	_show_hole(true)


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if _cutout != null and camera != null:
		if camera.compositor == null:
			camera.compositor = Compositor.new()
		if not _cutout in camera.compositor.compositor_effects:
			camera.compositor.compositor_effects += [_cutout]
	var bodies: Array[Node3D] = _things()
	bodies.append_array(_units())
	for body in bodies:
		var below := holds(body.global_position) or (body is Unit and _ladders.has(body.climbing_ladder()))
		if below != _late.has(body):
			if below:
				_late.append(body)
			else:
				_late.erase(body)
			_draw_late(body, below)


## A body down there has to be drawn after the hole is opened: a transparency
## too small to see puts it in the late pass, and its materials are made to
## hide what is behind them there too (which changes nothing in the early one).
static func _draw_late(body: Node3D, on: bool) -> void:
	for part: GeometryInstance3D in body.find_children("*", "GeometryInstance3D", true, false):
		part.transparency = 0.002 if on else 0.0
		if not on or not part is MeshInstance3D or part.mesh == null:
			continue
		for i in part.mesh.get_surface_count():
			var paint: Material = part.get_active_material(i)
			while paint != null:
				_keeps_depth(paint)
				paint = paint.next_pass


static var _deep := {} # Shader -> its copy that writes depth late, or null when it does already


static func _keeps_depth(paint: Material) -> void:
	if paint is BaseMaterial3D:
		if paint.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED:
			paint.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_ALWAYS
		return
	var shader: Shader = paint.shader if paint is ShaderMaterial else null
	if shader == null:
		return
	if not _deep.has(shader):
		_deep[shader] = null
		if not shader.code.contains("depth_draw_always") and not shader.code.contains("depth_draw_never"):
			var copy := Shader.new()
			var code := shader.code.replace("depth_draw_opaque, ", "").replace(", depth_draw_opaque", "").replace('#include "', '#include "%s/' % shader.resource_path.get_base_dir()) \
				.replace(shader.resource_path.get_base_dir() + "/res://", "res://")
			copy.code = code.replace("render_mode ", "render_mode depth_draw_always, ") if code.contains("render_mode ") \
				else code.replace("shader_type spatial;", "shader_type spatial;\nrender_mode depth_draw_always;")
			_deep[shader] = copy
	# Behind the material's back, so its values stay and nothing shared is edited.
	if _deep[shader] != null:
		RenderingServer.material_set_shader(paint.get_rid(), _deep[shader].get_rid())
