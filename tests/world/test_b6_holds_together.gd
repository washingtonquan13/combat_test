extends AiTestCase
## B6, the shared floor, built from the shelter kit: shut, every door closes
## its room off; open, the arrival room reaches every room, the stairs and
## the elevator, and both sides of the serving counter.

const START := Vector3(22.0, 0.0, 5.0)
const ROOMS := {
	"dining hall": Vector3(22, 0, 14), "behind the serving counter": Vector3(22, 0, 23),
	"common room": Vector3(6, 0, 14), "stores": Vector3(34, 0, 14), "behind the stores' counter": Vector3(37.6, 0, 14),
	"kitchen": Vector3(22, 0, 26), "kitchen's back": Vector3(22, 0, 30), "pantry": Vector3(13, 0, 28), "wash-up": Vector3(31, 0, 28),
}


func run() -> void:
	var scene: Node = (load("res://world/shelter/b6.tscn") as PackedScene).instantiate()
	var once := {}
	var doors := scene.find_children("*", "SlidingDoor", true, false)
	for door: SlidingDoor in doors:
		once[door.persistent_id] = true
	check("each of the 7 doors is saved under its own name", doors.size() == 7 and once.size() == 7 and not once.has(&""), str(once.keys()))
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
	for part in scene.get_children():
		scene.remove_child(part)
		part.owner = null
		_root.add_child(part)
	scene.free()
	var walker: Unit = spawn_brute(START.x, START.z)
	walker.global_position = START
	await _settle()
	check("shut, every landing is in the arrival room", _reached(walker, landings).size() == landings.size(), str(_reached(walker, landings)))
	check("shut, the arrival room is closed off", _reached(walker, ROOMS).is_empty(), str(_reached(walker, ROOMS)))
	for door: SlidingDoor in _root.find_children("*", "SlidingDoor", true, false):
		door.load_state({"open": true})
	await _settle()
	var reached := _reached(walker, ROOMS)
	check("open, every room is reached", reached.size() == ROOMS.size(), "only " + str(reached))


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
