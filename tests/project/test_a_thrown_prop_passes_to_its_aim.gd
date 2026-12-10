extends AiTestCase
## A thrown prop is solid the whole way: a post standing in its curve
## stops it short, and thrown at a unit it meets them and drops by them
## (MovableProp._meets_unit), even off-centre, where it would otherwise
## glance off their side and fly on.

const CRATE: PackedScene = preload("res://systems/interaction_system/props/crate.tscn")


func run() -> void:
	var ada: Unit = spawn_unit(&"player", 18, 10, 20, [melee()], Vector3.ZERO)
	var world: Node = ada.get_parent()
	var aim := Vector3(5, 0, 0)
	var post := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.3, 4.0, 3.0)
	shape.shape = box
	post.add_child(shape)
	world.add_child(post)
	post.global_position = Vector3(2.5, 2.0, 0)
	var crate: MovableProp = CRATE.instantiate()
	world.add_child(crate)
	crate.global_position = Vector3(0, 0.4, 0)
	await ada.get_tree().physics_frame
	crate.fly_to(aim, null, ada)
	await _rest(crate)
	check("a crate thrown at a post stops on the thrower's side of it",
			is_instance_valid(crate) and crate.global_position.x < 2.5, _where(crate))
	if is_instance_valid(crate):
		crate.queue_free()
	post.queue_free()
	await ada.get_tree().physics_frame

	var bob: Unit = spawn_unit(&"enemy", 10, 10, 20, [melee()], Vector3(4, 0, 0))
	var second: MovableProp = CRATE.instantiate()
	world.add_child(second)
	second.global_position = Vector3(0, 0.4, 0)
	await ada.get_tree().physics_frame
	var chest: Vector3 = bob.anchor(CharacterModel.Anchor.CHEST)
	var via := Vector3(chest.x, maxf(chest.y - second.grid_aabb().size.y * 0.5, 0.0), chest.z + 0.4)
	second.fly_to(Vector3(3.2, 0, 0), null, ada, via)
	var touched: Array[Vector3] = []
	second.landed.connect(func() -> void: touched.append(second.global_position), CONNECT_ONE_SHOT)
	await _rest(second)
	check("a crate thrown at a unit first touches them, in the air", not touched.is_empty()
			and touched[0].x > 2.5 and touched[0].x < 4.0 and touched[0].y > 0.5, str(touched))
	check("and drops by them, not glancing off past", is_instance_valid(second) and not touched.is_empty()
			and Vector2(second.global_position.x - touched[0].x, second.global_position.z - touched[0].z).length() < 0.75,
			_where(second))
	if is_instance_valid(second):
		second.queue_free()


func _rest(prop: MovableProp) -> void:
	for _frame in 900:
		if not is_instance_valid(prop) or not prop.in_flight:
			return
		await prop.get_tree().physics_frame


func _where(prop) -> String:
	return str(prop.global_position) if is_instance_valid(prop) else "removed (fell out of the world)"
