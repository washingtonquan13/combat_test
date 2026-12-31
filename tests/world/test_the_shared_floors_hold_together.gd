extends AiTestCase
## Floor 1 (the way out), B5 (school and clinic) and B6 (dining hall and
## stores), built from the shelter kit: shut, every door closes its room off; open, the arrival room
## reaches every room, both stairs and the elevator.

const START := Vector3(22.0, 0.0, 5.0)
## Each floor's doors, and a spot in each of its rooms.
const FLOORS := {
	"f1": [10, {
		"guard hall": Vector3(22, 0, 14), "behind the guards' counter": Vector3(25, 0, 15), "ready room": Vector3(12, 0, 13), "rifles": Vector3(13, 0, 18),
		"gauge": Vector3(34, 0, 9.6), "air room's desk": Vector3(37.6, 0, 13), "store": Vector3(31, 0, 18), "lock": Vector3(22, 0, 24), "wash": Vector3(13, 0, 24.5),
		"suits": Vector3(31, 0, 24), "outer room": Vector3(22, 0, 34), "outer doorway": Vector3(22, 0, 39.8),
	}],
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
		await _check_floor(level, FLOORS[level][0], FLOORS[level][1].duplicate())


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
		landings[spot] = (at.get_parent() as Node3D).transform * at.position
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
	if level == "f1": # Its stairs up lead outside, from the far end.
		rooms["landing from outside"] = landings["StairsUp/ArrivalPoint"]
		landings.erase("StairsUp/ArrivalPoint")
		await _check_lock()
	check(level + ": shut, every landing is in the arrival room", _reached(walker, landings).size() == landings.size(), str(_reached(walker, landings)))
	check(level + ": shut, the arrival room is closed off", _reached(walker, rooms).is_empty(), str(_reached(walker, rooms)))
	for door: SlidingDoor in _root.find_children("*", "SlidingDoor", true, false):
		door.lock_partner = null
		door.load_state({"open": true})
	await _settle()
	var reached := _reached(walker, rooms)
	check(level + ": open, every room is reached", reached.size() == rooms.size(), "only " + str(reached))
	remove_spawned(walker)
	for part in parts:
		part.free()


## Opening one door of the lock shuts the other first; the stairs behind the
## outer door can't be clicked until it opens.
func _check_lock() -> void:
	var inner: SlidingDoor = _root.get_node("LockInnerDoor")
	var outer: SlidingDoor = _root.get_node("LockOuterDoor")
	var both := false
	inner.set_open(true)
	await _until_still(inner)
	check("f1: a lock door opens when the other is shut", inner.is_open and not outer.is_open)
	outer.set_open(true)
	for i in 200:
		await get_tree().physics_frame
		both = both or (outer.is_open and (inner.is_open or inner.is_moving()))
		if outer.is_open and not outer.is_moving():
			break
	check("f1: opening the other shuts it first, then opens", outer.is_open and not inner.is_open and not both)
	outer.set_open(false)
	await _until_still(outer)
	var way_out: SlidingDoor = _root.get_node("OuterDoor")
	var stairs: CollisionObject3D = _root.get_node("StairsUp")
	var layer := stairs.collision_layer
	way_out.load_state({"open": true})
	check("f1: the stairs out are clickable only past the open outer door", layer == 0 and stairs.collision_layer != 0)
	way_out.load_state({"open": false})
	await _settle()


func _until_still(door: SlidingDoor) -> void:
	for i in 200:
		await get_tree().physics_frame
		if not door.is_moving():
			return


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
