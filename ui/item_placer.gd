class_name ItemPlacer
extends Control
## The second half of a drag onto the PlaceBox: fills the screen while the
## bag is hidden and is what the held item is dropped on. The item's ghost
## follows the mouse over the ground, white where it can be put down and
## red where it can't (out of the member's reach, or not on a floor).
##
## Releasing in reach puts it there (GroundItem); releasing anywhere else,
## a right click or Escape puts nothing down and the item never leaves the
## bag. Either way the drag ending (NOTIFICATION_DRAG_END) emits finished,
## and the bag comes back.

signal finished

const RAY_LENGTH: float = 500.0
const OK_COLOR: Color = Color(1, 1, 1, 0.55)
const BLOCKED_COLOR: Color = Color(0.9, 0.2, 0.2, 0.55)

var item: Item
var actor: Unit

var _ghost: Node3D
var _tint: StandardMaterial3D
var _point: Vector3
## The space (Space) that spot is in.
var _space: int = Space.WORLD
var _mouse: Vector2
var _valid: bool = false
var _done: bool = false


func _init(held: Item = null, by: Unit = null) -> void:
	item = held
	actor = by
	name = "ItemPlacer"
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _ready() -> void:
	_tint = StandardMaterial3D.new()
	_tint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_tint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_tint.albedo_color = BLOCKED_COLOR
	_ghost = GroundItem.make_visual(item.instance)
	var holder := Node3D.new()
	holder.name = "PlaceGhost"
	holder.add_child(_ghost)
	holder.visible = false
	WorldManager.world_of(actor).add_child(holder)
	# Tinted once it is in the world: a body is only dressed there.
	for mesh in _ghost.find_children("*", "MeshInstance3D", true, false) + [_ghost]:
		if mesh is MeshInstance3D:
			mesh.material_override = _tint
	_ghost = holder
	_mouse = get_viewport().get_mouse_position()


## Where the item would land with the mouse at `at`, and whether it may.
func aim(at: Vector2) -> bool:
	_valid = false
	var camera: Camera3D = actor.get_viewport().get_camera_3d() if is_instance_valid(actor) else null
	if camera == null:
		return false
	var from: Vector3 = camera.project_ray_origin(at)
	var hit: Dictionary = GroundItem.pick_past_units(actor.get_world_3d(), from, from + camera.project_ray_normal(at) * RAY_LENGTH, Space.WORLD)
	_ghost.visible = not hit.is_empty()
	if hit.is_empty():
		return false
	_point = hit.position
	_space = hit.space
	_ghost.global_position = _point
	_valid = hit.normal.y > 0.5 and in_reach(_point)
	_tint.albedo_color = OK_COLOR if _valid else BLOCKED_COLOR
	return _valid


func in_reach(point: Vector3) -> bool:
	return GroundItem.in_reach(actor, point, _space)


## Re-aimed every frame, so the camera or the member moving under a
## still mouse can't leave a stale answer.
func _process(_delta: float) -> void:
	aim(_mouse)


## The spot comes from the mouse this node follows itself (_input), not
## from the position handed in: this covers the whole screen, so the two
## agree, and the answer is the one the ghost is showing.
func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
	return is_same(data, item) and _valid


func _drop_data(_at_position: Vector2, data: Variant) -> void:
	if not is_same(data, item) or not aim(_mouse):
		return
	var instance: ItemInstance = item.instance
	item.detach_from_current_location()
	if instance.carried:
		instance.carried.put_down(WorldManager.world_of(actor), _point, _space)
	else:
		Space.enter(GroundItem.spawn(instance, WorldManager.world_of(actor), _point), _space)


## A right click or Escape lets go of it without putting it down. Taken
## here, ahead of the UI, so Escape does not also close the bag.
func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_mouse = event.position
		aim(_mouse)
		return
	var cancel: bool = event.is_action_pressed("ui_cancel") \
			or (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT)
	if not cancel:
		return
	get_viewport().set_input_as_handled()
	if get_viewport().gui_is_dragging():
		get_viewport().gui_cancel_drag()
	else:
		_finish()


func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAG_END:
		_finish()
	elif what == NOTIFICATION_PREDELETE and is_instance_valid(_ghost):
		_ghost.queue_free()


func _finish() -> void:
	if _done:
		return
	_done = true
	if is_instance_valid(_ghost):
		_ghost.queue_free()
	finished.emit()
	queue_free()
