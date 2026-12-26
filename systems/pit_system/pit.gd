class_name Pit
extends Node3D
## A hole opened in the ground while the game runs, that units fall into and
## get out of. The game's own rules see an ordinary floor and walls:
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
const LADDERS := 4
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

@export var depth := 3.0
## Move spent on climbing out.
@export var climb_cost := 0.0

var _ground := PackedFloat32Array() # height of the ground at the mouth, per side
var _carved := {} # CollisionShape3D -> the shape it had
var _solid: StaticBody3D
var _ladders: Array[Ladder] = []
var _late: Array[Unit] = []
var _slab := PackedVector3Array()

const CutoutEffect := preload("cutout_effect.gd")

static var _cutout: CutoutEffect


## Opens it here. False, and nothing changed, if the ground can't be opened.
func open() -> bool:
	var tiles := _tiles()
	if tiles.is_empty():
		push_warning("Pit: the ground at %s is not a height map" % global_position)
		return false
	global_position.y = _ground_at(global_position)
	for i in SIDES:
		_ground.append(_ground_at(global_position + _rim(TAU * i / SIDES, 0.0)) - global_position.y)
	_build_solid()
	_build_picture()
	for tile: CollisionShape3D in tiles:
		_carved[tile] = tile.shape
		tile.shape = _with_gap(tile)
	add_child(_solid)
	_place_ladders()
	NavigationGrid.invalidate_region(_world_root(), _box())
	_drop_units()
	return true


## Closes it: the floor comes up, bringing whoever is down there.
func close(seconds := 1.5) -> void:
	for ladder in _ladders:
		ladder.remove_from_group(&"ladders")
	var rise := create_tween().set_parallel()
	for unit: Unit in _units_inside():
		unit.stop_moving()
		unit.begin_busy()
		var up := unit.carry_tween()
		up.tween_property(unit, "global_position:y", _ground_at_mouth(unit.global_position), seconds)
		up.tween_callback(unit.end_busy)
	rise.tween_property($Shaft, "scale:y", 0.01, seconds) # hung from the mouth, so its floor comes up
	await rise.finished
	for tile: CollisionShape3D in _carved:
		if is_instance_valid(tile):
			tile.shape = _carved[tile]
	_carved.clear()
	_solid.free()
	NavigationGrid.invalidate_region(_world_root(), _box())
	queue_free()


## Whether a point is down in the pit.
func holds(point: Vector3) -> bool:
	var from := point - global_position
	return Vector2(from.x, from.z).length() < _reach(atan2(from.z, from.x)) \
		and from.y > -depth - 0.5 and point.y < _ground_at_mouth(point) - 0.05


func _exit_tree() -> void:
	for tile: CollisionShape3D in _carved:
		if is_instance_valid(tile):
			tile.shape = _carved[tile]
	_show_hole(false)
	for unit in _late:
		if is_instance_valid(unit):
			_draw_late(unit, false)
	_late.clear()


# --- Its shape ----------------------------------------------------------


## The mouth's radius in a direction.
func _reach(a: float) -> float:
	return RADIUS * (1.0 + 0.05 * sin(a * 3.0 + 1.0) + 0.03 * sin(a * 7.0) + 0.015 * sin(a * 13.0 + 2.0))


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
	for tile: CollisionShape3D in _world_root().find_children("*", "CollisionShape3D", true, false):
		var map := tile.shape as HeightMapShape3D
		if map == null or tile.disabled or not tile.get_parent() is StaticBody3D or tile.get_parent().collision_layer == 0:
			continue
		var at := tile.global_transform.affine_inverse() * global_position
		var wide := (RADIUS * 1.1 + COLLAR) / tile.global_basis.x.length()
		if absf(at.x) < map.map_width * 0.5 + wide and absf(at.z) < map.map_depth * 0.5 + wide:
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
	var query := PhysicsRayQueryParameters3D.create(point + Vector3.UP * 2.0, point + Vector3.DOWN * 4.0, 1)
	for unit: Node in get_tree().get_nodes_in_group("units"):
		if unit is CollisionObject3D:
			query.exclude += [unit.get_rid()]
	# What stands on the ground (a crate) is not the ground.
	for i in 8:
		var hit := get_world_3d().direct_space_state.intersect_ray(query)
		if hit.is_empty():
			break
		if hit.collider.get_children().any(func(piece: Node) -> bool:
				return piece is CollisionShape3D and piece.shape is HeightMapShape3D):
			return hit.position.y
		query.exclude += [hit.rid]
	return point.y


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
		ladder.required_move = climb_cost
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


func _units_inside() -> Array[Unit]:
	return _units().filter(func(unit: Unit) -> bool: return holds(unit.global_position))


## Whoever stands on the mouth falls, landing off the wall and off each other.
func _drop_units() -> void:
	var taken: Array[Vector3] = []
	for unit in _units():
		var from := unit.global_position - global_position
		var a := atan2(from.z, from.x)
		if unit.is_flying() or absf(from.y) > 1.0 or Vector2(from.x, from.z).length() > _reach(a):
			continue
		var level := Vector3(from.x, 0.0, from.z).limit_length(_reach(a) - LANDING_ROOM)
		for turn in 12:
			if taken.all(func(at: Vector3) -> bool: return at.distance_to(level) > 0.65):
				break
			level = Vector3(cos(a + turn * 0.6), 0.0, sin(a + turn * 0.6)) * (_reach(a) - LANDING_ROOM)
		taken.append(level)
		unit.stop_moving()
		ArcFlight.fly(unit, global_position + level + Vector3.DOWN * depth, 0.0)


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
	_add_mesh(self, _skin(lip), "pit_lip")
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
		holes.append({points = _slab, at = global_transform, pit = get_instance_id()})
	_cutout.holes = holes


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if _cutout != null and camera != null:
		if camera.compositor == null:
			camera.compositor = Compositor.new()
		if not _cutout in camera.compositor.compositor_effects:
			camera.compositor.compositor_effects += [_cutout]
	for unit in _units():
		var below := holds(unit.global_position) or _ladders.has(unit.climbing_ladder())
		if below != _late.has(unit):
			if below:
				_late.append(unit)
			else:
				_late.erase(unit)
			_draw_late(unit, below)


## A body down there has to be drawn after the hole is opened: a transparency
## too small to see puts it in the late pass, and its materials are made to
## hide what is behind them there too (which changes nothing in the early one).
static func _draw_late(unit: Unit, on: bool) -> void:
	for part: GeometryInstance3D in unit.find_children("*", "GeometryInstance3D", true, false):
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
