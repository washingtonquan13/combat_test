extends AiTestCase
## B5 (school and clinic) and B6 (dining hall and stores), built from the
## shelter kit: shut, every door closes its room off; open, the arrival room
## reaches every room, both stairs and the elevator.

const START := Vector3(22.0, 0.0, 5.0)
## Each floor's doors, and a spot in each of its rooms.
const FLOORS := {
	"b5": [7, {
		"hall": Vector3(22, 0, 16), "north classroom": Vector3(14.6, 0, 13), "its teacher's desk": Vector3(5, 0, 13.4),
		"south classroom": Vector3(14.6, 0, 20), "its teacher's desk, south": Vector3(5, 0, 21.4), "ward": Vector3(35, 0, 12), "examination room": Vector3(31, 0, 20.5),
		"medicines": Vector3(35.2, 0, 19), "library": Vector3(22, 0, 28), "library's shelves": Vector3(22, 0, 30.4),
	}],
	"b6": [7, {
		"dining hall": Vector3(22, 0, 14), "behind the serving counter": Vector3(22, 0, 23),
		"common room": Vector3(6, 0, 14), "stores": Vector3(34, 0, 14), "behind the stores' counter": Vector3(37.6, 0, 14),
		"kitchen": Vector3(22, 0, 26), "kitchen's back": Vector3(22, 0, 30), "pantry": Vector3(13, 0, 28), "wash-up": Vector3(31, 0, 28),
	}],
}


func run() -> void:
	for level: String in FLOORS:
		await _check_floor(level, FLOORS[level][0], FLOORS[level][1])


func _check_floor(level: String, door_count: int, rooms: Dictionary) -> void:
	var scene: Node = (load("res://world/shelter/%s.tscn" % level) as PackedScene).instantiate()
	var once := {}
	var doors := scene.find_children("*", "SlidingDoor", true, false)
	for door: SlidingDoor in doors:
		once[door.persistent_id] = true
	check(level + ": each door is saved under its own name", doors.size() == door_count and once.size() == door_count and not once.has(&""), str(once.keys()))
	var landings := {}
	for spot in ["StairsUp/ArrivalPoint", "StairsDown/ArrivalPoint", "Elevator/ElevatorArrival"]:
		var at: Node3D = scene.get_node(spot)
		landings[spot] = (at.get_parent() as Node3D).position + at.position
	for node_name in ["SightMask", "CRPGCamera", "WorldEnvironment"]:
		scene.get_node(node_name).free()
	# Only its parts: the area's own script would start a party.
	for child in _root.get_children():
		if child is StaticBody3D:
			child.free()
	var parts: Array[Node] = []
	for part in scene.get_children():
		scene.remove_child(part)
		part.owner = null
		_root.add_child(part)
		parts.append(part)
	scene.free()
	var walker: Unit = spawn_brute(START.x, START.z)
	walker.global_position = START
	await _settle()
	check(level + ": shut, every landing is in the arrival room", _reached(walker, landings).size() == landings.size(), str(_reached(walker, landings)))
	check(level + ": shut, the arrival room is closed off", _reached(walker, rooms).is_empty(), str(_reached(walker, rooms)))
	for door: SlidingDoor in _root.find_children("*", "SlidingDoor", true, false):
		door.load_state({"open": true})
	await _settle()
	var reached := _reached(walker, rooms)
	check(level + ": open, every room is reached", reached.size() == rooms.size(), "only " + str(reached))
	remove_spawned(walker)
	for part in parts:
		part.free()


func _settle() -> void:
	NavigationGrid.invalidate()
	for i in 10:
		await get_tree().physics_frame


func _reached(walker: Unit, ends: Dictionary) -> Array[String]:
	var found: Array[String] = []
	for end: String in ends:
		var path := NavigationGrid.find_path(get_tree(), START, ends[end], walker, false)
		if path.size() >= 2 and path[path.size() - 1].distance_to(ends[end]) < 0.8:
			found.append(end)
	return found
