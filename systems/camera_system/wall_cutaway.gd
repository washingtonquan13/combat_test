class_name WallCutaway
extends Node
## Fades out the walls between the camera and the party, as BG3 does: a
## wall that hides a party member (or whatever the camera follows: an
## enemy on its turn, a free pan) dissolves while it is in the way and
## comes back once it isn't. It is worked out from where the camera is
## every physics frame, so it holds at any yaw of a rotating camera; no
## wall is built short to face one fixed view.
##
## What fades (is_cutaway): nodes in GROUP (an area's walls, and its
## ceilings: a Ceiling is an Area3D, so the box query takes areas too), and
## any static body with a picture of its own tall enough to hide a person
## (HIDES_FROM). Terrain, rock, low props and a building the party walks
## into stay solid, and still hide a unit, which the x-ray shows instead. A faded wall keeps its collision: it
## still stops units, paths and sight. It does not stop the mouse: while it
## is faded it is in SEE_THROUGH, and the click router casts past bodies in
## that group to the floor or unit behind. The camera's own sweeps ignore
## these bodies (CRPGCamera._excluded_units), so it never pulls in to stand
## inside a room because of a wall that is about to fade. A camera that is
## not current (a cutscene's is live, or its world is hidden) fades nothing.
##
## Test: a box from the camera to each party member in this camera's world,
## and to the camera's anchor, as wide as a body and as tall as one across
## the view, running up to the unit. A tagged body the box overlaps fades
## if some of it stands on the camera's side of the unit, seen from above
## (_before): tilted down, the box's top edge reaches past the unit, and
## that keeps a wall just behind it solid while a wall the unit stands
## right behind still fades. Fading is GeometryInstance3D.transparency on each of the
## body's meshes, eased at fade_speed; a faded wall draws in the
## transparent pass, so it leaves the x-ray's level depth too.
##
## Ceilings go together: while a party member or the anchor is under one,
## every Ceiling in this world fades, whether or not it hides them. Seen from
## above, the roof they are under covers the room round them, and the roof
## next door covers it too. A ShelterWall takes with it what shares its line
## (ShelterWall.goes_with): the room behind has a face of its own there.
##
## Owned by CRPGCamera, which creates one as its child (_setup_cutaway).

## Bodies and Ceiling areas that fade when they hide the party.
const GROUP: StringName = &"camera_cutaway"
## Tagged bodies faded right now: mouse picking casts past them.
const SEE_THROUGH: StringName = &"camera_cutaway_faded"
## How see-through a faded wall gets: 1 is gone entirely.
const FADED: float = 1.0
## Transparency per second, either way.
const FADE_SPEED: float = 5.0
## Size of the box across the view: a body's width, a body's height.
const BOX_ACROSS := Vector2(1.0, 1.8)
## The box stops this far short of the unit's centre.
const STOP_SHORT: float = 0.2
## A wall counts as in front once it reaches this far towards the camera
## from the unit's centre, seen from above: more than a body's half width.
const IN_FRONT: float = 0.2
## Meta on a mesh: its authored transparency, recorded the first time any
## cutaway fades it, so a second camera never takes a half-faded value as
## the wall's own.
const OWN_META: StringName = &"_cutaway_own_transparency"
## The unit point the box aims at, above its feet (above the mouth, for one
## down a pit: the walls and ceilings of a room below are not in its way).
const AIM_HEIGHT: float = 0.9

var _camera: Camera3D
## Returns the point the camera orbits (CRPGCamera._get_anchor_point);
## empty for a plain camera.
var _anchor: Callable
var _box := BoxShape3D.new()
var _query := PhysicsShapeQueryParameters3D.new()
## instance_id -> {"body": Node3D, "meshes": Array[GeometryInstance3D],
## "own": Array[float] (each mesh's authored transparency), "amount": float},
## for every wall faded or fading back.
var _fading: Dictionary = {}


func setup(camera: Camera3D, anchor: Callable = Callable()) -> void:
	_camera = camera
	_anchor = anchor
	_query.shape = _box
	# A Ceiling is an Area3D (see ceiling.gd for why).
	_query.collide_with_areas = true


## What a solid body is to the camera. TERRAIN is the ground; a FLOOR is a
## wide flat slab; BARE has no picture of its own (a rock's or a trunk's
## collider beside its mesh); THING is everything built or placed: a wall,
## a house, a crate.
enum Kind { TERRAIN, FLOOR, BARE, THING }

## A thing at least this tall can hide a person, so it may fade.
const HIDES_FROM: float = 1.5
## Meta on a body: its Kind and height, worked out once.
const KIND_META: StringName = &"_camera_kind"


## True for a body this cutaway may fade (and the camera passes through):
## tagged by its area, or built and tall enough to hide a person. Never a
## building the party walks into: that hides its own roof.
static func is_cutaway(body: Object) -> bool:
	if not body is Node:
		return false
	if (body as Node).is_in_group(GROUP):
		return true
	return body is StaticBody3D and not body is WalkInBuilding \
			and kind_of(body) == Kind.THING and _height_of(body) >= HIDES_FROM


static func kind_of(body: Object) -> Kind:
	if not body is Node3D:
		return Kind.BARE
	return _measure(body)[0]


static func _height_of(body: Node3D) -> float:
	return _measure(body)[1]


static func _measure(body: Node3D) -> Array:
	if body.has_meta(KIND_META):
		return body.get_meta(KIND_META)
	var found := [Kind.BARE, 0.0]
	if body.get_parent() and body.get_parent().is_class("Terrain3D") or body.is_class("Terrain3D"):
		found[0] = Kind.TERRAIN
	else:
		var box := AABB()
		var any := false
		for mesh in _meshes_of(body):
			var its: AABB = mesh.global_transform * mesh.get_aabb()
			box = box.merge(its) if any else its
			any = true
		if any:
			found[1] = box.size.y
			var slab: bool = box.size.y < 0.6 and minf(box.size.x, box.size.z) > 3.0
			found[0] = Kind.FLOOR if slab else Kind.THING
	body.set_meta(KIND_META, found)
	return found


func _physics_process(delta: float) -> void:
	if _camera == null or not _camera.is_inside_tree():
		return
	var hiding := _walls_hiding_view() if _camera.current else {}
	for id in hiding:
		if not _fading.has(id):
			var body: Node3D = instance_from_id(id)
			var meshes := _meshes_of(body)
			var own: Array[float] = []
			for mesh in meshes:
				if not mesh.has_meta(OWN_META):
					mesh.set_meta(OWN_META, mesh.transparency)
				own.append(mesh.get_meta(OWN_META))
			_fading[id] = {"body": body, "meshes": meshes, "own": own, "amount": 0.0}
	var step := FADE_SPEED * delta
	for id in _fading.keys():
		var entry: Dictionary = _fading[id]
		var body: Variant = entry.body # may be freed by now
		if not is_instance_valid(body):
			_fading.erase(id)
			continue
		var in_way := hiding.has(id)
		if in_way != body.is_in_group(SEE_THROUGH):
			if in_way:
				body.add_to_group(SEE_THROUGH)
			else:
				body.remove_from_group(SEE_THROUGH)
		entry.amount = move_toward(entry.amount, FADED if in_way else 0.0, step)
		for i in entry.meshes.size():
			var mesh: GeometryInstance3D = entry.meshes[i]
			if is_instance_valid(mesh):
				mesh.transparency = lerpf(entry.own[i], FADED, entry.amount)
		if entry.amount == 0.0:
			_fading.erase(id)


## Leaving the tree (the camera freed, rebuilt on load, its world gone),
## every wall this cutaway touched goes back to solid and clickable at
## once: nothing else would ever put it back.
func _exit_tree() -> void:
	for entry: Dictionary in _fading.values():
		var body: Variant = entry.body # may be freed by now
		if not is_instance_valid(body):
			continue
		body.remove_from_group(SEE_THROUGH)
		for i in entry.meshes.size():
			var mesh: GeometryInstance3D = entry.meshes[i]
			if is_instance_valid(mesh):
				mesh.transparency = entry.own[i]
	_fading.clear()


## How faded a body is now: 0 solid, FADED gone. For tests and probes.
func amount_for(body: Node) -> float:
	var entry: Dictionary = _fading.get(body.get_instance_id(), {})
	return entry.get("amount", 0.0)


## instance_id -> true for each tagged body between the camera and some
## party member here, or the point the camera orbits.
func _walls_hiding_view() -> Dictionary:
	var world := _camera.get_world_3d()
	var aims: Array[Vector3] = []
	for unit: Unit in PartyManager.members:
		if unit.is_inside_tree() and unit.get_world_3d() == world:
			aims.append(CRPGCamera.place_of(unit) + Vector3.UP * AIM_HEIGHT)
	if _anchor.is_valid():
		aims.append(_anchor.call())
	var found := {}
	for aim in aims:
		_add_walls_before(aim, world.direct_space_state, found)
	for id: int in found.keys():
		var wall := (instance_from_id(id) as Node).get_parent() as ShelterWall
		if wall:
			for body in wall.goes_with():
				found[body.get_instance_id()] = true
	var roofs: Array[Ceiling] = []
	var indoors := false
	for node in get_tree().get_nodes_in_group(GROUP):
		var roof := node as Ceiling
		if roof and roof.get_world_3d() == world:
			roofs.append(roof)
			indoors = indoors or aims.any(roof.is_over)
	if indoors:
		for roof in roofs:
			found[roof.get_instance_id()] = true
	return found


## Adds to found every tagged body in the box from the camera to aim.
func _add_walls_before(aim: Vector3, space: PhysicsDirectSpaceState3D, found: Dictionary) -> void:
	var eye := _camera.global_position
	var forward := eye.direction_to(aim)
	var length := eye.distance_to(aim) - STOP_SHORT
	if length <= 0.0:
		return
	var across := forward.cross(Vector3.UP)
	if across.length_squared() < 0.0001:
		across = Vector3.RIGHT
	across = across.normalized()
	var up := across.cross(forward).normalized()
	_box.size = Vector3(BOX_ACROSS.x, BOX_ACROSS.y, length)
	_query.transform = Transform3D(Basis(across, up, -forward), eye + forward * length * 0.5)
	for hit in space.intersect_shape(_query, 64):
		var body: Object = hit.collider
		if is_cutaway(body) and not found.has(body.get_instance_id()) 				and _before(body as Node3D, eye, aim):
			found[body.get_instance_id()] = true


## Whether some of body's drawn bounds reach IN_FRONT towards the camera
## from aim, measured flat: a wall behind the unit never does, however far
## the tilted box's top edge pokes into it.
func _before(body: Node3D, eye: Vector3, aim: Vector3) -> bool:
	var toward := Vector3(eye.x - aim.x, 0.0, eye.z - aim.z)
	if toward.length_squared() < 0.0001:
		return true
	toward = toward.normalized()
	for mesh in _meshes_of(body):
		var box: AABB = mesh.global_transform * mesh.get_aabb()
		for i in 8:
			if (box.get_endpoint(i) - aim).dot(toward) > IN_FRONT:
				return true
	return false


static func _meshes_of(body: Node) -> Array[GeometryInstance3D]:
	var meshes: Array[GeometryInstance3D] = []
	for node in body.find_children("*", "GeometryInstance3D", true, false):
		meshes.append(node)
	return meshes
