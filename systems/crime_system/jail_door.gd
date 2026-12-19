class_name JailDoor
extends InteractableProp
## A jail cell's barred door (Jail): the whole body swings about Y on a
## hinge at its origin, the leaf along +X across the opening when shut
## (as authored). Locked
## shut by Jail.imprison; opens itself the moment its Lock is unlocked,
## by the sentence ending (Jail) or by the prisoner picking it
## (PickLockInteraction: the door owns nothing, so picking it is no
## crime). Like SlidingDoor it re-bakes the nav grid over its swing each
## time it moves. Saved by its Jail (Jail.save_state), which calls restore.
## docs/systems/crime.md.

## The opening the leaf fills (width, height).
const OPENING := Vector2(1.4, 2.2)
## How far it swings open: out of the cell, toward its -Z side.
const OPEN_ANGLE: float = deg_to_rad(100.0)
const SWING_SECONDS: float = 0.6

@export var is_open: bool = true

var _shut_y: float
var _tween: Tween


func _ready() -> void:
	super()
	_shut_y = rotation.y
	var lock := Lock.find_on(self)
	if lock:
		lock.locked = not is_open
		lock.unlocked.connect(open)
	rotation.y = _angle(is_open)


## A door stands in a wall: surfaces stop at it as they stop at the wall.
func blocks_surfaces() -> bool:
	return true


## Swings shut and locks.
func shut_and_lock() -> void:
	var lock := Lock.find_on(self)
	if lock:
		lock.locked = true
		lock.jammed = false
	_swing(false)


## As loaded: snapped, no swing.
func restore(opened: bool, locked: bool) -> void:
	if _tween:
		_tween.kill()
	is_open = opened
	var lock := Lock.find_on(self)
	if lock:
		lock.locked = locked
	rotation.y = _angle(opened)
	_rebake()


func open() -> void:
	var lock := Lock.find_on(self)
	if lock and lock.locked:
		lock.unlock()
		return  # unlocked fires open() again.
	_swing(true)


func _swing(to_open: bool) -> void:
	if is_open == to_open and (_tween == null or not _tween.is_running()):
		return
	is_open = to_open
	if _tween:
		_tween.kill()
	if not is_inside_tree():
		rotation.y = _angle(to_open)
		return
	_tween = create_tween()
	_tween.tween_property(self, "rotation:y", _angle(to_open), SWING_SECONDS)
	_tween.finished.connect(_rebake)


func _angle(opened: bool) -> float:
	return _shut_y + (OPEN_ANGLE if opened else 0.0)


## The swing sweeps a quarter circle of OPENING.x about the hinge.
func _rebake() -> void:
	var r: float = OPENING.x + 0.5
	var box := AABB(global_position - Vector3(r, 0.0, r), Vector3(r * 2.0, OPENING.y, r * 2.0))
	NavigationGrid.invalidate_region(_world_root(), box)


func _world_root() -> Node:
	var ctx: WorldContext = WorldManager.context_for(self)
	if ctx and ctx.world_root and ctx.contains(self):
		return ctx.world_root
	return self
