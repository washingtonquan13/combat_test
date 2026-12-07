extends AiTestCase
## The party's routes go round a trap it knows about, and only then: an
## unfound plate is scenery, a goblin walks wherever, a disarmed plate is
## just floor, and a plate you send someone onto is still where they go.

const PLATE: PackedScene = preload("res://systems/interaction_system/props/pressure_plate.tscn")


func run() -> void:
	var ada: Unit = spawn_unit(&"player", 10, 10, 30, [melee()], Vector3(-4, 0, 0))
	var gob: Unit = spawn_unit(&"enemy", 10, 10, 30, [melee()], Vector3(-4, 0, 3))
	var plate: Node3D = PLATE.instantiate()
	_root.add_child(plate)
	plate.global_position = Vector3.ZERO
	var trap: Trap = Trap.find_on(plate)
	var hidden: Hidden = Hidden.find_on(plate)
	await get_tree().physics_frame

	check("unfound, the route crosses it", _closest(ada.preview_route(Vector3(4, 0, 0)).path) < 0.5)

	hidden.reveal()
	var zone: float = (trap.avoid_zones(ada)[0] as Vector4).w
	check("found, the route goes round", _closest(ada.preview_route(Vector3(4, 0, 0)).path) >= zone - 0.2)
	check("and the walked route too", _closest(ada.plan_route(Vector3(4, 0, 0)).path) >= zone - 0.2)
	ada.global_position = Vector3(-4, 0, 3)
	gob.global_position = Vector3(-4, 0, 0)
	await get_tree().physics_frame
	check("a goblin doesn't go round", _closest(gob.preview_route(Vector3(4, 0, 0)).path) < 0.5)
	gob.global_position = Vector3(-4, 0, 3)
	ada.global_position = Vector3(-4, 0, 0)
	await get_tree().physics_frame

	var onto: PackedVector3Array = ada.plan_route(Vector3.ZERO).path
	check("sent onto it, it still goes there", onto.size() > 0 and Vector2(onto[-1].x, onto[-1].z).length() < 0.3)

	trap.disarm()
	check("disarmed, it's floor again", _closest(ada.preview_route(Vector3(4, 0, 0)).path) < 0.5)


## How near the route passes the plate, on the ground, segment by segment.
func _closest(path: PackedVector3Array) -> float:
	var best: float = INF
	for i in range(1, path.size()):
		var a := Vector2(path[i - 1].x, path[i - 1].z)
		var b := Vector2(path[i].x, path[i].z)
		var p: Vector2 = Geometry2D.get_closest_point_to_segment(Vector2.ZERO, a, b)
		best = minf(best, p.length())
	return best
