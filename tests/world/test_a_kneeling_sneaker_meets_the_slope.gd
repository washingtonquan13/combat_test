extends AiTestCase
## A sneaker at rest on a slope kneels on it: the knee and both feet stand on
## the ground under each, as on the flat, whichever way it faces
## (BodyFootLock, "A KNEE ON THE GROUND").

const SLOPE := deg_to_rad(20.0)
const AT := Vector3(0.0, 6.0, 0.0)
## How far (m) off its height on the flat each may be.
const NEAR := 0.05


func run() -> void:
	var flat: Dictionary = await _kneel(0.0, 0.0)
	for way: Array in [["up", 0.0], ["down", PI], ["across", PI / 2.0]]:
		var on: Dictionary = await _kneel(SLOPE, way[1])
		var worst: float = 0.0
		for bone: String in on:
			worst = maxf(worst, absf(on[bone] - flat[bone]))
		check("facing %s the slope, knee and feet are on it" % way[0], on.size() == 3 and worst < NEAR,
				str([on, flat]))


## A sneaking unit on a ground of `slope`, turned to `yaw`: each bone's
## height off that ground once it is down.
func _kneel(slope: float, yaw: float) -> Dictionary:
	var ground := StaticBody3D.new()
	ground.collision_layer = BodyFootLock.GROUND_MASK
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	(shape.shape as BoxShape3D).size = Vector3(12.0, 1.0, 12.0)
	ground.add_child(shape)
	_spawn_parent().add_child(ground)
	ground.rotation.x = -slope
	var up: Vector3 = ground.basis.y
	ground.global_position = AT - up * 0.5
	var unit: Unit = load("res://systems/unit_system/unit.tscn").instantiate()
	unit.definition = load("res://data/units/npcs/vitruvian_m1.tres")
	_spawn_parent().add_child(unit)
	unit.set_physics_process(false)
	unit.global_position = AT
	unit.rotation.y = yaw
	await get_tree().physics_frame
	unit.sneaking = true
	var heights := {}
	var lock: BodyFootLock = unit.animator().locomotion.foot_lock
	var skeleton: Skeleton3D = lock.get_skeleton()
	skeleton.skeleton_updated.connect(func() -> void:
		for bone: String in ["LeftLowerLeg", "LeftToes", "RightToes"]:
			var at: Vector3 = skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone(bone)).origin
			heights[bone] = (at - AT).dot(up))
	for i in 150:
		await get_tree().physics_frame
	var got: Dictionary = heights.duplicate()
	unit.queue_free()
	ground.queue_free()
	await get_tree().process_frame
	return got
