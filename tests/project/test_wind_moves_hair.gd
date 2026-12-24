extends AiTestCase
## Hair hangs still in still air, blows the way the wind goes whichever way
## its owner faces, and a blast pushes outward once and is over.


func run() -> void:
	var zone := WindZone.new()
	var world := WindZone.new()
	world.speed = 0.0
	add_child(world)
	var here: World3D = world.get_world_3d()
	check("no zone, still air", Wind.at(here, Vector3.ZERO).is_zero_approx())

	Wind.blast(here, Vector3.ZERO, 3.0)
	check("a blast has not arrived yet", Wind.at(here, Vector3(4, 0, 0)).is_zero_approx())
	var most := 0.0
	var inward := 0.0
	for i in 90:
		await get_tree().physics_frame
		var push := Wind.at(here, Vector3(4, 0, 0))
		most = maxf(most, push.x)
		inward = minf(inward, push.x)
	check("it pushes outward", most > 5.0 and inward >= 0.0, str(most))
	check("and is over", Wind.at(here, Vector3(4, 0, 0)).is_zero_approx())

	for turn: float in [0.0, 180.0]:
		var body: Node3D = (load("res://scenes/character_models/vitruvian_w4_model.tscn") as PackedScene).instantiate()
		body.rotation_degrees.y = turn
		add_child(body)
		var camera := Camera3D.new()
		camera.position = Vector3(0, 1.6, 2)
		add_child(camera)
		camera.make_current()
		var springs: SpringBoneSimulator3D = body.find_children("*", "SpringBoneSimulator3D", true, false)[0]
		var before := await _tips(springs)
		zone.speed = 10.0
		zone.gusts = 0.0
		zone.rotation_degrees.y = -90.0 # its -Z is the world's +X
		add_child(zone)
		var after := await _tips(springs)
		check("hair blows down the wind, facing %d" % turn, after.x - before.x > 0.03, str(after - before))
		remove_child(zone)
		var calm := await _tips(springs)
		check("and hangs again after it, facing %d" % turn, calm.distance_to(before) < 0.01, str(calm - before))
		body.queue_free()
		camera.queue_free()
	zone.free()


## Where the hair's tips are on average, once it has settled. The swung pose
## is only on the skeleton while its modifiers run.
func _tips(springs: SpringBoneSimulator3D) -> Vector3:
	for i in 150:
		await get_tree().physics_frame
	await springs.modification_processed
	var skeleton := springs.get_skeleton()
	var all := Vector3.ZERO
	for i in springs.setting_count:
		all += skeleton.global_basis * skeleton.get_bone_global_pose(springs.get_end_bone(i)).origin
	return all / springs.setting_count
