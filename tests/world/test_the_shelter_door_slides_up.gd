extends AiTestCase
## The shelter's room door: shut, the hall is out of reach; Open picked
## from mid-room walks to the panel and opens it
## and the path runs through; it will not come down on someone standing in
## it, or keep coming down on someone who steps in; each panel works from
## its own side only; and a saved door loads as it was saved.

const SHELTER := "res://world/shelter/b7.tscn"
const ROOM := Vector3(14.0, 0.0, 26.0)
const HALL := Vector3(20.5, 0.0, 21.0)
const DOORWAY := Vector3(14.0, 0.0, 24.0)
const BEYOND := Vector3(14.0, 0.0, 20.0)
const OPENING_TOP := 2.0


func run() -> void:
	var scene: Node = (load(SHELTER) as PackedScene).instantiate()
	var geometry: Node3D = scene.get_node("LevelGeometry")
	var room: Node3D = scene.get_node("PlayerRoom")
	var door: SlidingDoor = room.get_node("Door")
	for node in [geometry, room]:
		scene.remove_child(node)
	scene.free()
	for child in _root.get_children():
		if child is StaticBody3D:
			child.free()
	_root.add_child(geometry)
	_root.add_child(room)
	var walker: Unit = spawn_brute(ROOM.x, ROOM.z)
	walker.global_position = ROOM
	NavigationGrid.invalidate()
	for i in 10:
		await get_tree().physics_frame

	check("shut, no path leaves the room", not _reaches_hall(walker))

	var panel: Node = door.get_node("PanelFront") # the room's side
	var open_option: DoorPanelInteraction = panel.interactions[0]
	var close_option: DoorPanelInteraction = panel.interactions[1]
	check("a shut door's panel offers Open, not Close",
		open_option.is_available(walker, panel) and not close_option.is_available(walker, panel))
	walker.global_position = BEYOND
	check("from the hall side the room's panel offers nothing, the hall's panel does",
		not open_option.is_available(walker, panel)
		and open_option.is_available(walker, door.get_node("PanelBack")))
	walker.global_position = ROOM
	InteractionApproach.run(open_option, walker, panel)
	for i in 300:
		await get_tree().physics_frame
		if door.is_moving():
			break
	check("Open picked from mid-room walks to the panel (1.3 m up) and starts the door",
		door.is_moving(), "open %s, stopped at %s" % [door.is_open, walker.global_position])
	for i in 300:
		await get_tree().physics_frame
		if not door.is_moving():
			break
	check("opened from the panel, the path runs through the doorway", _reaches_hall(walker))

	walker.global_position = DOORWAY
	for i in 3:
		await get_tree().physics_frame
	check("it will not shut on a unit standing in the doorway",
		not door.set_open(false) and door.is_open)

	walker.global_position = ROOM
	for i in 3:
		await get_tree().physics_frame
	check("shutting starts with the doorway clear", door.set_open(false))
	for i in 10:
		await get_tree().physics_frame
	walker.global_position = DOORWAY
	for i in 300:
		await get_tree().physics_frame
		if not door.is_moving():
			break
	check("someone stepping in while it shuts sends it back up", door.is_open)
	walker.global_position = ROOM
	for i in 3:
		await get_tree().physics_frame

	var saved := {"open": false}
	door.load_state(saved)
	for i in 3:
		await get_tree().physics_frame
	check("a door saved shut loads shut, and the hall is out of reach again",
		not door.is_open and not _reaches_hall(walker))


	var fresh: SlidingDoor = (load("res://systems/interaction_system/sliding_door.tscn") as PackedScene).instantiate()
	fresh.load_state({"open": true})
	_root.add_child(fresh)
	fresh.position = Vector3(20, 0, 20)
	check("a door saved open, loaded before it is in the world, comes in open",
		fresh.is_open and fresh.get_node("LowerLeaf").position.y > OPENING_TOP)
	fresh.queue_free()


func _reaches_hall(walker: Unit) -> bool:
	var path := NavigationGrid.find_path(get_tree(), ROOM, HALL, walker, false)
	return path.size() >= 2 and path[path.size() - 1].distance_to(HALL) < 0.8
