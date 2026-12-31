class_name SlidingDoor
extends Node3D
## A powered door that slides up into the housing over its opening, worked
## from a panel on each side of the wall (PanelFront, PanelBack: an
## InteractableProp offering open_door.tres / close_door.tres, see
## DoorPanelInteraction). Two leaves telescope: the lower one rises the
## whole opening, the upper one half of it, so both fit a housing half the
## opening tall over a wall with no ceiling above it.
##
## Shut, the leaves stand in the opening and the nav grid paths round them;
## open, they sit in the housing above head height, the way a lintel does.
## The leaves are StaticBody3D moved by code, as a MovableProp is: the grid
## bakes static bodies where they stand (it skips AnimatableBody3D as never
## still), so it is told to re-bake the opening each time the leaves stop
## (_rebake). While a close runs it checks the doorway every physics frame
## and goes back up if anyone steps in; there is no crush. A moving door
## takes no orders from its panels until it stops.
##
## A door may slide another way: lower_travel and upper_travel say how far
## each leaf goes to open, and a door of one leaf has no UpperLeaf (the
## shelter kit's doors go sideways into their wall, world/shelter/kit/).
##
## Two doors of a lock name each other as lock_partner, and only one of them
## stands open at a time: opening one shuts the other first, and opens once
## that has stopped. If the other can't shut, or goes back up for someone in
## it, this one stays shut.
##
## Placed with its origin on the floor at the middle of the opening, -Z/+Z
## the two sides of the wall. persistent_id saves it open or shut.

signal opened
signal closed

## Stable id for area persistence (AreaState). Empty: not saved.
@export var persistent_id: StringName = &""
## Open as authored. At runtime, whether it is open or opening.
@export var is_open: bool = false
## How long a full open or close takes.
@export var seconds: float = 1.2

## The opening the leaves fill (width, height), as the scene is built.
@export var opening := Vector2(1.4, 2.2)
## Where each leaf goes from shut to open.
@export var lower_travel := Vector3(0, 2.2, 0)
@export var upper_travel := Vector3(0, 1.1, 0)
## The other door of a lock.
@export var lock_partner: SlidingDoor
## What stands behind the door and can be used only while it is open (the
## stairs behind the outer door).
@export var shuts_off: CollisionObject3D
const LIT_OPEN := Color(0.25, 1.0, 0.45)
const LIT_SHUT := Color(1.0, 0.3, 0.2)

@onready var _lower: StaticBody3D = $LowerLeaf
@onready var _upper: StaticBody3D = get_node_or_null("UpperLeaf")
var _lower_shut: Vector3
var _upper_shut: Vector3
var _lights: Array[StandardMaterial3D] = []
var _tween: Tween
## Waiting for lock_partner to shut before opening.
var _waiting := false
var _shut_off_layer := 0


func _ready() -> void:
	set_physics_process(false)
	_lower_shut = _lower.position
	if _upper:
		_upper_shut = _upper.position
	for panel in [$PanelFront, $PanelBack]:
		var light: MeshInstance3D = panel.get_node("Light")
		var material := StandardMaterial3D.new()
		material.emission_enabled = true
		material.emission_energy_multiplier = 2.0
		light.material_override = material
		_lights.append(material)
	if shuts_off:
		_shut_off_layer = shuts_off.collision_layer
	if lock_partner:
		lock_partner.closed.connect(_partner_shut)
		lock_partner.opened.connect(func() -> void: _waiting = false)
	_snap()


func is_moving() -> bool:
	return _tween != null and _tween.is_running()


## Starts the leaves towards open (true) or shut. False when it is already
## that way, still moving, or, shutting, someone stands in the doorway.
func set_open(value: bool) -> bool:
	if value == is_open or is_moving():
		return false
	if not value and _someone_in_the_way():
		SystemLog.print("Something is in the doorway.")
		return false
	if value and lock_partner and (lock_partner.is_open or lock_partner.is_moving()):
		_waiting = lock_partner.set_open(false) or (lock_partner.is_moving() and not lock_partner.is_open)
		return _waiting
	_waiting = false
	is_open = value
	_show_lights()
	_tween = create_tween().set_parallel().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	# Full travel takes `seconds`; a reversed close only goes back the way it came.
	var time: float = maxf(seconds * _lower_goal().distance_to(_lower.position) / lower_travel.length(), 0.05)
	_tween.tween_property(_lower, "position", _lower_goal(), time)
	if _upper:
		_tween.tween_property(_upper, "position", _upper_goal(), time)
	_tween.chain().tween_callback(_stopped)
	# Closing, watch the doorway every frame and go back up if someone steps in.
	set_physics_process(not value)
	return true


func _partner_shut() -> void:
	if _waiting:
		set_open(true)


func _physics_process(_delta: float) -> void:
	if is_open or not is_moving():
		set_physics_process(false)
		return
	if _someone_in_the_way():
		_tween.kill()
		_tween = null
		set_physics_process(false)
		set_open(true)


func _stopped() -> void:
	# This runs inside the tween: let go of it, so whoever hears `closed` finds the door still.
	_tween = null
	set_physics_process(false)
	_rebake()
	if is_open:
		opened.emit()
	else:
		closed.emit()


func save_state() -> Dictionary:
	return {"open": is_open}


## Saved state is applied before the area enters the tree (WorldManager
## _reconcile_area_state): then only is_open is set, and _ready snaps the
## leaves to it.
func load_state(state: Dictionary) -> void:
	is_open = bool(state.get("open", is_open))
	if not is_inside_tree():
		return
	if _tween:
		_tween.kill()
	set_physics_process(false)
	_snap()
	_rebake()


func _snap() -> void:
	_lower.position = _lower_goal()
	if _upper:
		_upper.position = _upper_goal()
	_show_lights()


func _lower_goal() -> Vector3:
	return _lower_shut + (lower_travel if is_open else Vector3.ZERO)


func _upper_goal() -> Vector3:
	return _upper_shut + (upper_travel if is_open else Vector3.ZERO)


func _show_lights() -> void:
	for material in _lights:
		var colour := LIT_OPEN if is_open else LIT_SHUT
		material.albedo_color = colour
		material.emission = colour
	if shuts_off:
		shuts_off.collision_layer = _shut_off_layer if is_open else 0


## A unit or a movable prop standing where the leaves come down.
func _someone_in_the_way() -> bool:
	var box := BoxShape3D.new()
	box.size = Vector3(opening.x - 0.1, opening.y, 0.6)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = box
	query.transform = global_transform.translated_local(Vector3(0, opening.y * 0.5, 0))
	query.exclude = [_lower.get_rid(), _upper.get_rid()] if _upper else [_lower.get_rid()]
	# Not who is in a pit that reaches down to here.
	query.collision_mask &= ~Space.PITS
	for hit in get_world_3d().direct_space_state.intersect_shape(query, 16):
		if hit.collider is Unit or hit.collider is MovableProp:
			return true
	return false


func _rebake() -> void:
	var size := Vector3(opening.x, opening.y * 2.0, 0.4)
	var box := AABB(-size * 0.5 + Vector3(0, size.y * 0.5, 0), size)
	NavigationGrid.invalidate_region(_world_root(), (global_transform * box).grow(0.5))


## The root of the world this door is in, as its WorldContext registered
## it with the grid; itself when no context claims it (a test scene).
func _world_root() -> Node:
	var ctx: WorldContext = WorldManager.context_for(self)
	if ctx and ctx.world_root and ctx.contains(self):
		return ctx.world_root
	return self
