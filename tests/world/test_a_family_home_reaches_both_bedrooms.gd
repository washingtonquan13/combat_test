extends AiTestCase
## A ShelterFamilyUnit on B7 can be walked: in at its front door, across
## the living room, and through each bedroom's doorless doorway to the
## foot of its bed.
##
## Only LevelGeometry and one home (its door loaded open) are lifted out of
## the scene, so no area script or party bootstrap runs, and the harness
## floor is removed first.

const SHELTER := "res://world/shelter/b7.tscn"
const HOME := "HomeSouthWest"
## HomeSouthWest's front is at x -16.4, z 1.85, and it runs toward +z.
const HALL := Vector3(-16.4, 0.5, -1.2)
const PARENTS := Vector3(-16.4 - 6.15, 0.5, 1.85 + 4.0)
const CHILDREN := Vector3(-16.4 + 6.15, 0.5, 1.85 + 4.0)


func run() -> void:
	var scene: Node = (load(SHELTER) as PackedScene).instantiate()
	var geometry: Node3D = scene.get_node("LevelGeometry")
	var home: ShelterFamilyUnit = scene.get_node(HOME)
	scene.remove_child(geometry)
	scene.remove_child(home)
	scene.free()
	(home.get_node("Door") as SlidingDoor).load_state({"open": true})
	for child in _root.get_children():
		if child is StaticBody3D:
			child.free()
	_root.add_child(geometry)
	_root.add_child(home)
	var walker: Unit = spawn_brute(HALL.x, HALL.z)
	walker.global_position = HALL

	NavigationGrid.invalidate()
	for i in 10:
		await get_tree().physics_frame

	for end in [PARENTS, CHILDREN]:
		var path := NavigationGrid.find_path(get_tree(), HALL, end, walker, false)
		check("the hall routes into the bedroom at %s" % end,
			path.size() >= 2 and path[path.size() - 1].distance_to(end) < 0.8,
			"path %s" % path)

	walker.move_to(CHILDREN)
	for i in 1500:
		await get_tree().physics_frame
		if not walker.is_moving():
			break
	check("a unit walks from the hall into the children's room",
		walker.global_position.distance_to(CHILDREN) < 1.0, "ended %s" % walker.global_position)
