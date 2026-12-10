extends AiTestCase
## Items leave the bag and come back: Drop puts one at the member's feet
## as a GroundItem, picking it up returns the same instance, an area's
## dropped items survive as records, and a drag onto the PlaceBox hides
## the sheet and puts the item where the mouse lets go of it (in reach),
## or nowhere (out of reach, or cancelled).

const SHEET: PackedScene = preload("res://ui/party_overview.tscn")
const SWORD: ItemDefinition = preload("res://data/items/iron_sword.tres")

var _sheet: PartyOverview
var _camera: Camera3D
var _ada: Unit
var _mouse: Vector2


func run() -> void:
	var saved_groups: Array[PartyGroup] = PartyManager.groups.duplicate()
	var saved_active: PartyGroup = PartyManager.active_group
	var saved_leader: Unit = PartyManager.leader
	PartyManager.groups = [] as Array[PartyGroup]
	PartyManager.active_group = null
	PartyManager.leader = null
	_ada = spawn_unit(&"player", 10, 10, 20, [melee()], Vector3.ZERO)
	PartyManager.add_member(_ada)
	var bag: ItemContainer = PartyManager.inventory
	var sword := ItemInstance.new(SWORD)

	# Drop at the feet, and pick up.
	var ground: GroundItem = GroundItem.drop_at_feet(sword, _ada)
	var world: Node = ground.get_parent()
	var gap: Vector3 = ground.global_position - _ada.global_position
	check("a dropped item lies by the feet", Vector2(gap.x, gap.z).length() < 1.0 and absf(gap.y) < 0.1, str(gap))
	check("it can be picked up from there", InteractionOption.on_click_of(ground, _ada) is PickUpInteraction)
	check("and is named for the highlight", ground.get_display_name() == sword.display_name(), ground.get_display_name())
	ground.global_position = Vector3(8, 0, 0)
	GroundItem.PICK_UP.execute(_ada, ground)
	check("not from across the room", ground.instance == sword and not bag.items().has(sword))
	ground.global_position = Vector3(0.6, 0, 0)
	GroundItem.PICK_UP.execute(_ada, ground)
	check("picked up, it is in the bag", bag.items().has(sword))
	check("and off the ground", ground.is_queued_for_deletion())
	await get_tree().process_frame

	# An area remembers what lies in it.
	bag.remove(sword)
	GroundItem.spawn(sword, world, Vector3(1, 0, 2), 0.5)
	var saved: Array = JSON.parse_string(JSON.stringify(GroundItem.records(world)))
	_clear_ground(world)
	await get_tree().process_frame
	GroundItem.restore(world, saved)
	var back: Array[GroundItem] = _on_ground(world)
	check("a dropped item comes back with its area", back.size() == 1
			and back[0].instance.definition == SWORD and back[0].position.is_equal_approx(Vector3(1, 0, 2)))
	_clear_ground(world)
	await get_tree().process_frame

	# Lying there, it is dragged to a new spot and turned (PropDrag).
	var lying: GroundItem = GroundItem.spawn(sword, world, Vector3(1, 0, 0))
	var drag := PropDrag.new(lying, _ada)
	_root.add_child(drag)
	check("a placed item can be dragged", PropDrag.can_drag(lying) and lying.refusal_for(_ada) == "")
	drag.follow(Vector3(6, 0, 0))
	check("not to a spot out of reach", not drag.valid and not drag.drop())
	drag.follow(Vector3(-1, 0, 1))
	drag.turn(2.0)
	check("in reach it may go", drag.valid and drag.drop())
	check("where it will lie is what is saved mid-flight", lying.in_flight
			and Vector3(GroundItem.records(world)[0].at[0], 0, GroundItem.records(world)[0].at[2]).is_equal_approx(Vector3(-1, 0, 1)))
	await get_tree().create_timer(1.0).timeout
	check("it lands there, turned by the wheel", lying.global_position.is_equal_approx(Vector3(-1, 0, 1))
			and is_equal_approx(lying.rotation.y, 2.0 * PropDrag.TURN_STEP), "%s %s" % [lying.global_position, lying.rotation.y])
	check("and can still be picked up", InteractionOption.on_click_of(lying, _ada) is PickUpInteraction)
	drag.free()
	_clear_ground(world)
	await get_tree().process_frame

	# Drag onto the box: the sheet hides and the item goes where it is let go.
	_camera = Camera3D.new()
	_root.add_child(_camera)
	_camera.look_at_from_position(Vector3(0, 8, 8), Vector3.ZERO)
	_camera.make_current()
	# The headless window is 64 px square, too small to lay the sheet out.
	var window_size: Vector2i = get_window().size
	get_window().size = Vector2i(1920, 1080)
	var layer := CanvasLayer.new()
	add_child(layer)
	_sheet = SHEET.instantiate()
	layer.add_child(_sheet)
	bag.add(sword)
	_sheet.open_for_character(_ada.character)
	await get_tree().process_frame
	await get_tree().process_frame

	var near: Vector3 = Vector3(1.5, 0, 0.5)
	await _drag_to_box(sword)
	check("the sheet hides while the item is held over the box", not _sheet.visible and UIStack.is_open(_sheet))
	check("and the item is still held", get_viewport().gui_is_dragging() and is_instance_valid(_sheet._placer))
	if not is_instance_valid(_sheet._placer):
		_finish(layer, world, bag, sword, saved_groups, saved_active, saved_leader, window_size)
		return
	_move(_camera.unproject_position(near))
	check("the ghost follows the mouse over the ground", _sheet._placer._ghost.visible
			and _sheet._placer._ghost.global_position.distance_to(near) < 0.05, str(_sheet._placer._ghost.global_position))
	_button(_camera.unproject_position(near), false)
	await get_tree().process_frame
	var placed: Array[GroundItem] = _on_ground(world)
	check("letting go in reach puts it there", placed.size() == 1 and placed[0].instance == sword
			and placed[0].global_position.distance_to(near) < 0.05)
	check("and out of the bag", not bag.items().has(sword))
	check("the sheet comes back", _sheet.visible and _sheet._placer == null)
	check("no ghost is left behind", world.find_children("PlaceGhost*", "", true, false).is_empty())
	_clear_ground(world)
	await get_tree().process_frame

	bag.add(sword)
	await get_tree().process_frame
	await _drag_to_box(sword)
	var far: Vector2 = _camera.unproject_position(Vector3(6, 0, 0))
	_move(far)
	check("out of reach the spot is refused", is_instance_valid(_sheet._placer) and not _sheet._placer._valid)
	_button(far, false)
	await get_tree().process_frame
	check("letting go out of reach puts nothing down", _on_ground(world).is_empty() and bag.items().has(sword))
	check("and the sheet comes back", _sheet.visible and _sheet._placer == null)

	await _drag_to_box(sword)
	_move(_camera.unproject_position(near))
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.physical_keycode = KEY_ESCAPE
	escape.pressed = true
	get_viewport().push_input(escape)
	await get_tree().process_frame
	check("Escape puts nothing down", _on_ground(world).is_empty() and bag.items().has(sword))
	check("and returns to the sheet, still open", _sheet.visible and UIStack.is_open(_sheet) and _sheet._placer == null)
	_button(_camera.unproject_position(near), false)

	await _drag_to_box(sword)
	_move(_camera.unproject_position(near))
	var right := InputEventMouseButton.new()
	right.button_index = MOUSE_BUTTON_RIGHT
	right.pressed = true
	right.position = _camera.unproject_position(near)
	right.global_position = right.position
	get_viewport().push_input(right)
	await get_tree().process_frame
	check("a right click puts nothing down either", _on_ground(world).is_empty() and bag.items().has(sword)
			and _sheet.visible and _sheet._placer == null)
	_button(_camera.unproject_position(near), false)

	_finish(layer, world, bag, sword, saved_groups, saved_active, saved_leader, window_size)


func _finish(layer: Node, world: Node, bag: ItemContainer, sword: ItemInstance,
		groups: Array[PartyGroup], active: PartyGroup, leader: Unit,
		window_size: Vector2i) -> void:
	get_window().size = window_size
	if UIStack.is_open(_sheet):
		_sheet.close()
	layer.free()
	_clear_ground(world)
	if bag.items().has(sword):
		bag.remove(sword)
	PartyManager.groups = groups
	PartyManager.active_group = active
	PartyManager.leader = leader
	free_spawned()


## Picks the item's widget up and carries it onto the PlaceBox.
func _drag_to_box(instance: ItemInstance) -> void:
	var widget: Item = null
	for child in _sheet.get_inventory().item_layer.get_children():
		if child is Item and child.instance == instance and not child.is_queued_for_deletion():
			widget = child
	if widget == null:
		check("SETUP: the item is drawn in the bag", false)
		return
	var from: Vector2 = widget.global_position + widget.size / 2.0
	var box: Control = _sheet.get_node("%PlaceBox")
	_move(from)
	_button(from, true)
	_move(from + Vector2(20, 0))
	_move(box.global_position + box.size / 2.0)
	await get_tree().process_frame


func _move(at: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = at
	motion.global_position = at
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	# A drag begins on distance travelled, which Godot adds up from this.
	motion.relative = at - _mouse
	_mouse = at
	get_viewport().push_input(motion)


func _button(at: Vector2, down: bool) -> void:
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = down
	press.position = at
	press.global_position = at
	get_viewport().push_input(press)


func _on_ground(world: Node) -> Array[GroundItem]:
	var found: Array[GroundItem] = []
	for child in world.get_children():
		if child is GroundItem and not child.is_queued_for_deletion():
			found.append(child)
	return found


func _clear_ground(world: Node) -> void:
	for ground in _on_ground(world):
		ground.queue_free()
