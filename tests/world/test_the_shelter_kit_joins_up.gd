extends AiTestCase
## Rooms put together from the shelter kit: a shut door closes a room off, an
## open one lets a body through from the home to the hall and on to the next
## section, and a wall's collision has no gap beside its doorway.

const LEVEL := "res://world/shelter/kit/kit_test.tscn"
const HOME := Vector3(6.0, 0.0, -3.0)
const HALL := Vector3(10.0, 0.0, 3.0)
const NEXT := Vector3(18.0, 0.0, 6.0)
const LOCK := Vector3(26.0, 0.0, 6.0)


func run() -> void:
	var scene: Node = (load(LEVEL) as PackedScene).instantiate()
	var parts: Array[Node] = [scene.get_node("LevelGeometry"), scene.get_node("HomeDoor"), scene.get_node("SectionDoor"), scene.get_node("EntranceDoor")]
	for node in parts:
		scene.remove_child(node)
	scene.free()
	for child in _root.get_children():
		if child is StaticBody3D:
			child.free()
	for node in parts:
		_root.add_child(node)
	var walker: Unit = spawn_brute(HOME.x, HOME.z)
	walker.global_position = HOME
	NavigationGrid.invalidate()
	for i in 10:
		await get_tree().physics_frame
	check("shut, the home is closed off", not _reaches(walker, HALL))
	parts[1].load_state({"open": true})
	await get_tree().physics_frame
	check("the home's door open, the hall is reached", _reaches(walker, HALL))
	check("the section door still shut, the next section is not", not _reaches(walker, NEXT))
	parts[2].load_state({"open": true})
	await get_tree().physics_frame
	check("both open, the next section is reached", _reaches(walker, NEXT))
	check("the entrance door still shut, the lock behind it is not", not _reaches(walker, LOCK))
	parts[3].load_state({"open": true})
	await get_tree().physics_frame
	check("all open, the lock is reached through cast walls", _reaches(walker, LOCK))


func _reaches(walker: Unit, to: Vector3) -> bool:
	var path := NavigationGrid.find_path(get_tree(), HOME, to, walker, false)
	return path.size() >= 2 and path[path.size() - 1].distance_to(to) < 0.8
