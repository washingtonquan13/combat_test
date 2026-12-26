class_name PropDrag
extends Node3D
## One thing being dragged over the ground: the ghost that follows the
## cursor, and whether it may be dropped where it is.
##
## What can be dragged: a MovableProp, a GroundItem (an item lying in
## the world) or a Corpse with a body. All answer the same calls
## (can_drag: refusal_for, in_reach, resting_transform,
## shapes, fly_to); a ground item and a body have no shapes, so they fit
## anywhere in reach. A thing whose meshes can't be copied as they stand
## (a body: skinned and posed) hands over its own ghost, drag_ghost().
##
## The ghost is a see-through copy of the prop's meshes resting on the
## cursor's surface point, outlined white where the prop fits and is in
## the mover's reach (MovableProp.in_reach), red where it doesn't.
## "Fits" is a shape query of the prop's own collision shapes at the
## resting spot, lifted a hair so the floor it rests on doesn't count,
## against everything else on the ground layer (walls, other props,
## units).
##
## A line arcs from the prop to the ghost along MovableProp.arc_point(),
## the curve a drop throws it along, in the indicator colours: white where
## it may go, red where not. The line stops at the first thing in the way
## (_blocked_at), which is where the throw would hit.
##
## The wheel turns it (turn()) about one world axis at a time, and
## next_axis() steps through them (up, then the two level ones); the
## turns add up in `spin`. The ghost, the fit and the landing all use
## the turned rotation, and the prop turns to it on the way. Only a
## thing that says it tips (tips()) leaves the vertical axis.
##
## On a drop the mover raises a hand (its body's &"gesture" motion) and
## turns to face where it goes.
##
## Made and fed by ClickRouter, which owns the cursor; this never reads
## input or casts a mouse ray itself.

const OK_COLOR: Color = Color(1, 1, 1, 1)
const BLOCKED_COLOR: Color = Color(0.9, 0.12, 0.1, 1)

## How far the fit query is lifted off the resting surface.
const FIT_LIFT: float = 0.03

const ARC_SEGMENTS: int = 24

## One wheel notch turns the prop this far.
const TURN_STEP: float = deg_to_rad(15.0)

## How long the mover takes to turn toward the drop.
const FACE_TIME: float = 0.25

## A MovableProp or a GroundItem (see can_drag).
var prop: Node3D
var mover: Unit
var collision_mask: int = 1

## Where a drop would land, or null while the cursor is on nothing.
var point = null
var valid: bool = false
## The space (Space) that spot is in.
var at_space: int = Space.WORLD
var _flight_space: int = Space.WORLD

## The world axes the wheel turns it about, in the order next_axis()
## steps through them. The first is the vertical.
const AXES: Array[Vector3] = [Vector3.UP, Vector3.RIGHT, Vector3.BACK]

## Every wheel turn so far, on top of the prop's own rotation.
var spin: Basis = Basis.IDENTITY

## Which of AXES the wheel turns it about now.
var axis: int = 0

var _ghosts: Array[MeshInstance3D] = []
var _ghost_material: StandardMaterial3D
var _arc: PathTube


## Whether `node` is something this can carry.
static func can_drag(node: Object) -> bool:
	return Liftable.draggable(node)


func _init(dragged: Node3D, by: Unit, mask: int = 1) -> void:
	prop = dragged
	mover = by
	collision_mask = mask
	name = "PropDrag"
	top_level = true


func _ready() -> void:
	_ghost_material = StandardMaterial3D.new()
	_ghost_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ghost_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ghost_material.albedo_color = Color(1, 1, 1, 0.35)
	# Every mesh under it, not only its own children: an item's model is
	# a scene of its own.
	var to_local: Transform3D = prop.global_transform.affine_inverse()
	var own: Node3D = prop.drag_ghost() if prop.has_method(&"drag_ghost") else null
	if own:
		# Tinted once it is in the tree: a body is only dressed there.
		add_child(own)
		for mesh: MeshInstance3D in own.find_children("*", "MeshInstance3D", true, false):
			mesh.material_override = _ghost_material
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_ghosts.append(mesh)
	for child in ([] if own else prop.find_children("*", "MeshInstance3D", true, false)):
		var mesh_instance := child as MeshInstance3D
		if mesh_instance.mesh == null or not mesh_instance.is_visible_in_tree():
			continue
		var ghost := MeshInstance3D.new()
		ghost.mesh = mesh_instance.mesh
		ghost.transform = to_local * mesh_instance.global_transform
		ghost.material_override = _ghost_material
		ghost.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# The prop's own layers, so the sneak cones' eyes skip the preview
		# as they skip the prop (SightTags.mark_see_through).
		ghost.layers = mesh_instance.layers
		add_child(ghost)
		_ghosts.append(ghost)
	_arc = PathTube.new()
	_arc.fade_start = 0.3
	_arc.fade_end = 0.3
	add_child(_arc)
	visible = false


## This frame's surface point under the cursor (Cursor.ground) and the space
## it is in (Cursor.space).
func follow(ground, in_space: int = Space.WORLD) -> void:
	point = ground
	at_space = in_space
	if point == null or not is_instance_valid(prop):
		visible = false
		valid = false
		return
	global_transform = prop.resting_transform(point, turned_basis())
	valid = mover != null and prop.in_reach(mover, point) and fits(point) and _gets_there()
	# Outlined on the screen (UnitOutline, ScreenOutlines) with the solid
	# pass: the see-through ghost writes no depth for the body pass to match.
	for ghost in _ghosts:
		UnitOutline.mark(ghost, OK_COLOR if valid else BLOCKED_COLOR, true)
	_ghost_material.albedo_color = Color(OK_COLOR if valid else BLOCKED_COLOR, 0.35)
	_draw_arc()
	visible = true


## Into or out of a pit only by the mouth: the flight has to pass it.
func _gets_there() -> bool:
	if Space.of(prop) == at_space:
		return true
	var middle: Vector3 = prop.global_basis * _local_middle()
	var at: Vector3 = prop.global_position + middle
	_flight_space = Space.of(prop)
	for i in ARC_SEGMENTS:
		var next: Vector3 = MovableProp.arc_point(prop.global_position, global_position, float(i + 1) / ARC_SEGMENTS) + middle
		if _blocked_at(at, next) != null:
			return false
		at = next
	return _flight_space == at_space


## The flight path, through the prop's middle rather than its origin.
func _draw_arc() -> void:
	var from: Vector3 = prop.global_position
	var to: Vector3 = global_position
	var middle: Vector3 = prop.global_basis * _local_middle()
	var points := PackedVector3Array()
	_flight_space = Space.of(prop)
	for i in range(ARC_SEGMENTS + 1):
		var next: Vector3 = MovableProp.arc_point(from, to, float(i) / ARC_SEGMENTS) + middle
		if i > 0:
			var hit = _blocked_at(points[points.size() - 1], next)
			if hit is Vector3:
				points.append(hit)
				break
		points.append(next)
	_arc.show_line(points, IndicatorPalette.OK if valid else IndicatorPalette.BLOCKED)


## Where the straight piece a..b of the flight first meets something
## solid other than the prop and its mover, or null when it is clear. The
## space the flight is in by then is kept for the next piece.
func _blocked_at(a: Vector3, b: Vector3):
	var exclude: Array[RID] = []
	if prop is CollisionObject3D:
		exclude.append((prop as CollisionObject3D).get_rid())
	if is_instance_valid(mover):
		exclude.append(mover.get_rid())
	var world: World3D = prop.get_world_3d()
	var hit: Dictionary = Space.pick(world, a, b, collision_mask, exclude, false, _flight_space)
	_flight_space = Space.through(world, a, b, _flight_space)[-1][2]
	return hit.position if not hit.is_empty() else null


func _local_middle() -> Vector3:
	var shapes: Array[CollisionShape3D] = prop.shapes()
	if shapes.is_empty():
		return Vector3.ZERO
	return (shapes[0].transform * shapes[0].shape.get_debug_mesh().get_aabb()).get_center()


## Whether the prop's shapes, resting on at, overlap nothing but itself.
func fits(at: Vector3) -> bool:
	var space: PhysicsDirectSpaceState3D = prop.get_world_3d().direct_space_state
	var resting: Transform3D = prop.resting_transform(at, turned_basis())
	resting.origin.y += FIT_LIFT
	for cs in prop.shapes():
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = cs.shape
		query.transform = resting * cs.transform
		query.collision_mask = Space.mask_in(at_space, collision_mask)
		query.exclude = [(prop as CollisionObject3D).get_rid()] if prop is CollisionObject3D else []
		if not space.intersect_shape(query, 1).is_empty():
			return false
	return true


## One wheel notch: +1 turns it counter-clockwise seen from above.
## Re-checks the fit at once, since a long prop may not fit turned.
func turn(steps: float) -> void:
	spin = (Basis(AXES[axis], steps * TURN_STEP) * spin).orthonormalized()
	follow(point)


## The wheel's axis moves on to the next of AXES, and back to the
## vertical after the last. Only for a thing that tips; false otherwise.
func next_axis() -> bool:
	if not (prop.has_method(&"tips") and prop.tips()):
		return false
	axis = (axis + 1) % AXES.size()
	return true


## The prop's rotation with every wheel turn so far on top.
func turned_basis() -> Basis:
	return spin * prop.global_basis


## Flies the prop to where the ghost is, turned as the ghost is
## (MovableProp.fly_to), with the mover's gesture. False, and nothing
## moved, when it may not go there.
func drop() -> bool:
	if not valid or point == null or not is_instance_valid(prop):
		return false
	var at: Vector3 = point
	CrimeManager.laid_hands(CrimeManager.MOVE, mover, prop)
	prop.fly_to(at, turned_basis(), mover)
	_gesture_toward(at)
	return true


func _gesture_toward(at: Vector3) -> void:
	if mover == null or not is_instance_valid(mover):
		return
	var animator: UnitAnimator = mover.animator()
	if animator:
		animator.play_motion(&"gesture")
	var who: Unit = mover
	mover.create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS).tween_method(
		func(_t: float) -> void: who.face_point(at, who.get_physics_process_delta_time()),
		0.0, 1.0, FACE_TIME)
