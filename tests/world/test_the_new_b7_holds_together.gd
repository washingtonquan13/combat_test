extends AiTestCase
## The B7 built from the shelter kit (b7_new.tscn): shut, every door closes
## its room off; open, the player's room reaches every room, the stairs and
## the elevator; the bed stands as high as the wake-up scene needs; and
## taking the stairs or the elevator has somewhere to land.

const LEVEL := "res://world/shelter/b7_new.tscn"
const START := Vector3(16.0, 0.0, 26.0)
const ROOMS := {
	"main hall": Vector3(20, 0, 10.5), "west hall": Vector3(6, 0, 10), "east hall": Vector3(34, 0, 21),
	"arrival": Vector3(20, 0, 5), "B7-05": Vector3(24, 0, 26),
	"north-west living room": Vector3(2, 0, 6), "north-west parents": Vector3(7, 0, 1.5), "north-west children": Vector3(7, 0, 7.3),
	"south-west living room": Vector3(8, 0, 21.8), "south-west parents": Vector3(3, 0, 26.5), "south-west children": Vector3(3, 0, 20.8),
	"north-east living room": Vector3(38, 0, 10), "north-east parents": Vector3(33, 0, 5.5), "north-east children": Vector3(33, 0, 11.2),
	"south-east living room": Vector3(32, 0, 26), "south-east parents": Vector3(37, 0, 30.5), "south-east children": Vector3(37, 0, 24.8),
}


func run() -> void:
	var scene: Node = (load(LEVEL) as PackedScene).instantiate()
	var ids: Array[StringName] = []
	for door: SlidingDoor in scene.find_children("*", "SlidingDoor", true, false):
		ids.append(door.persistent_id)
	var once := {}
	for id in ids:
		once[id] = true
	check("each of the 17 doors is saved under its own name", ids.size() == 17 and once.size() == 17 and not once.has(&""), str(ids))
	check("the floors above and below land at the stairs that lead there",
		String(WorldManager._resolve_entry_spawn_point(scene, &"", &"shelter_b6")) == "StairsUp/ArrivalPoint"
		and String(WorldManager._resolve_entry_spawn_point(scene, &"", &"shelter_b8")) == "StairsDown/ArrivalPoint")
	check("the elevator has a landing", (scene as GameArea).get_spawn_point(ElevatorInteraction.ARRIVAL) != null)
	var ends := ROOMS.duplicate()
	for spot in ["StairsUp/ArrivalPoint", "StairsDown/ArrivalPoint", "Elevator/ElevatorArrival"]:
		var at: Node3D = scene.get_node(spot)
		ends[spot] = (at.get_parent() as Node3D).position + at.position
	for unit: Node3D in scene.get_node("Residents").get_children():
		ends[unit.name] = unit.position
	var bed: CollisionShape3D = scene.get_node("PlayerRoom/Bed/Shape")
	check("the bed's top is 0.34 m up", is_equal_approx(bed.position.y + (bed.shape as BoxShape3D).size.y / 2.0, 0.34))
	for node_name in ["Residents", "Routines", "SightMask", "CRPGCamera", "WorldEnvironment"]:
		scene.get_node(node_name).free()
	scene.get_node("PlayerRoom/WakeUpMark").free()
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
	NavigationGrid.invalidate()
	for i in 10:
		await get_tree().physics_frame
	var leaks: Array[String] = []
	for end: String in ends:
		if _reaches(walker, ends[end]):
			leaks.append(end)
	check("shut, the player's room is closed off", leaks.is_empty(), str(leaks))
	for door: SlidingDoor in _root.find_children("*", "SlidingDoor", true, false):
		door.load_state({"open": true})
	NavigationGrid.invalidate()
	for i in 10:
		await get_tree().physics_frame
	var lost: Array[String] = []
	for end: String in ends:
		if not _reaches(walker, ends[end]):
			lost.append(end)
	check("open, every room, landing and resident is reached", lost.is_empty(), str(lost))


func _reaches(walker: Unit, to: Vector3) -> bool:
	var path := NavigationGrid.find_path(get_tree(), START, to, walker, false)
	return path.size() >= 2 and path[path.size() - 1].distance_to(to) < 0.8
