extends AiTestCase
## A thrown prop passes through what it would brush on the way and turns
## solid near where it was aimed (MovableProp.SOLID_NEAR), so it lands
## where the aim arc showed: here a post standing in the curve.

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
	var touched: Array[Vector3] = []
	crate.landed.connect(func() -> void: touched.append(crate.global_position), CONNECT_ONE_SHOT)
	await ada.get_tree().physics_frame
	crate.fly_to(aim, null, ada)
	for _frame in 600:
		if not touched.is_empty():
			break
		await ada.get_tree().physics_frame
	check("a crate thrown through a post lands where it was aimed", not touched.is_empty()
			and Vector2(touched[0].x - aim.x, touched[0].z - aim.z).length() < 0.75, str(touched))
	for _frame in 600:
		if not is_instance_valid(crate) or not crate.in_flight:
			break
		await ada.get_tree().physics_frame
	check("and lies still there", is_instance_valid(crate) and not crate.in_flight)
	crate.queue_free()
	post.queue_free()
