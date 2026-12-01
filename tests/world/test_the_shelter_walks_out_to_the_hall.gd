extends AiTestCase
## B7 gives the walk it was blocked out for: from the player's room, past
## the bed, through the doorway, out to either side of the floor, all
## under its ceiling (Area3D, so the nav grid never bakes it).
##
## Only LevelGeometry and the player's room (its door loaded open) are
## lifted out of the scene, so no area script or party bootstrap runs, and
## the harness floor is removed first.

const SHELTER := "res://world/shelter/b7.tscn"
const ROOM := Vector3(-3.8, 0.5, 11.0)
const HALL_WEST := Vector3(-5.0, 0.5, -1.2)
const HALL_EAST := Vector3(5.0, 0.5, -1.2)


func run() -> void:
	var scene: Node = (load(SHELTER) as PackedScene).instantiate()
	var geometry: Node3D = scene.get_node("LevelGeometry")
	var room: ShelterRoom = scene.get_node("PlayerRoom")
	scene.remove_child(geometry)
	scene.remove_child(room)
	scene.free()
	(room.get_node("Door") as SlidingDoor).load_state({"open": true})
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

	for end in [HALL_WEST, HALL_EAST]:
		var path := NavigationGrid.find_path(get_tree(), ROOM, end, walker, false)
		check("the room routes through the doorway to the hall at %s" % end,
			path.size() >= 2 and path[path.size() - 1].distance_to(end) < 0.8
				and _crosses_doorway(path), "path %s" % path)

	walker.global_position = ROOM
	walker.velocity = Vector3.ZERO
	for i in 15:
		await get_tree().physics_frame
	walker.move_to(HALL_EAST)
	for i in 1500:
		await get_tree().physics_frame
		if not walker.is_moving():
			break
	check("a unit walks out of the room onto the floor",
		walker.global_position.distance_to(HALL_EAST) < 1.0, "ended %s" % walker.global_position)


## The doorway is the gap in the room's north wall at x ROOM.x +-0.7, z 6.85: the
## path must cross that wall line inside it.
func _crosses_doorway(path) -> bool:
	for i in path.size() - 1:
		var a: Vector3 = path[i]
		var b: Vector3 = path[i + 1]
		if (a.z - 6.85) * (b.z - 6.85) <= 0.0 and a.z != b.z:
			var x := lerpf(a.x, b.x, (6.85 - a.z) / (b.z - a.z))
			if absf(x - ROOM.x) < 0.7:
				return true
	return false
