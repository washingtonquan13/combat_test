extends AiTestCase
## The camera never dips into the ground: on a slope steeper than its own
## pitch, turned all the way round, it stays above the ground under it.
## Under open sky the slope raises it, never pulls it in, and a wall or a
## pillar does not move it at all; rising ground under a roof still pulls
## it in. A new focus over a ridge never takes it into the ridge, and one
## indoors does not stop on the roof.
##
## In its own World3D, so nothing else in the run touches its physics.


func run() -> void:
	var saved_camera: Camera3D = CameraDirector._tactical_camera
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	viewport.size = Vector2i(64, 64)
	add_child(viewport)

	# A 40 degree slope rising behind the camera at yaw 0 (the camera sits
	# on +Z of its anchor): steeper than the 30 degree pitch at min zoom.
	var slope := _box(viewport, Vector3(60, 1, 60), Vector3.ZERO)
	slope.rotation_degrees.x = -40.0
	var target := Node3D.new()
	viewport.add_child(target)
	target.position = Vector3(0, 0.4, 0)

	var camera := CRPGCamera.new()
	viewport.add_child(camera)
	camera.focus_target = target
	# The setter keeps the free-roam anchor _ready picked; centre on the target.
	camera.current_anchor_offset = Vector3.ZERO
	camera.target_anchor_offset = Vector3.ZERO
	camera.target_distance = camera.min_distance
	camera.current_distance = camera.min_distance
	await _frames(60)

	var space := camera.get_world_3d().direct_space_state
	var lowest := INF
	for step in 120:
		camera.target_yaw = 180.0 + 180.0 * cos(step * 0.15)
		await get_tree().physics_frame
		lowest = minf(lowest, camera.global_position.y - _ground_under(space, camera.global_position))
	check("turned round on a slope, the camera never goes under the ground",
		lowest >= camera.collision_shape_radius - 0.01, "lowest %.2f m above it" % lowest)
	camera.target_yaw = 0.0
	await _frames(90)
	var clearance := camera.global_position.y - _ground_under(space, camera.global_position)
	check("settled uphill, it keeps ground_clearance over the ground under it",
		absf(clearance - camera.ground_clearance) < 0.3, "%.2f m" % clearance)
	var away := camera.global_position.distance_to(camera._eased_anchor)
	check("open ground rising behind it raises it and never draws it in",
		away > camera.current_distance - 0.4, "%.2f m away of %.2f" % [away, camera.current_distance])

	# The same slope under a roof over the anchor: no sky to lift into.
	var roof := _box(viewport, Vector3(60, 1, 60), Vector3(0, 5.0, 0))
	await _frames(90)
	check("under a roof the camera stays below it",
		camera.global_position.y < 4.5 - camera.collision_shape_radius + 0.01,
		"camera y %.2f, roof underside 4.5" % camera.global_position.y)
	roof.queue_free()

	slope.queue_free()
	_box(viewport, Vector3(60, 1, 60), Vector3(0, -0.5, 0))
	_box(viewport, Vector3(60, 20, 1), Vector3(0, 10, 3))
	camera.target_distance = 15.0
	await _frames(90)
	check("a wall behind it does not move it", camera.global_position.distance_to(camera._eased_anchor) > 14.6,
		"%.2f m away of 15" % camera.global_position.distance_to(camera._eased_anchor))

	# Turned past a pillar it never jumps.
	var pillar := _box(viewport, Vector3(0.6, 8, 0.6), Vector3(4, 4, 0))
	var biggest := 0.0
	for step in 240:
		camera.target_yaw += 1.5
		var was := camera.global_position
		await get_tree().physics_frame
		biggest = maxf(biggest, was.distance_to(camera.global_position))
	check("turned past a pillar and a wall, it moves smoothly", biggest < 0.6, "biggest step %.2f m" % biggest)
	pillar.queue_free()

	# A ridge between two units: the new focus glides over it.
	var ridge := _box(viewport, Vector3(6, 6, 60), Vector3(-10, 3, 0))
	var far := Node3D.new()
	viewport.add_child(far)
	far.position = Vector3(-20, 0, 0)
	camera.focus_target = far
	var lowest_over := INF
	for i in 90:
		await get_tree().physics_frame
		lowest_over = minf(lowest_over, camera.global_position.y - _ground_under(space, camera.global_position))
	check("a new focus over a ridge never takes the camera into it",
		lowest_over >= camera.collision_shape_radius - 0.05, "lowest %.2f m over the ground" % lowest_over)
	ridge.queue_free()

	# A hut round a unit indoors: the glide meets its wall and must not
	# land on the roof.
	var hut_at := Vector3(-34, 0, 0)
	_box(viewport, Vector3(8, 0.5, 8), hut_at + Vector3(0, 4.25, 0))
	_box(viewport, Vector3(0.5, 4, 8), hut_at + Vector3(4, 2, 0))
	_box(viewport, Vector3(0.5, 4, 8), hut_at + Vector3(-4, 2, 0))
	_box(viewport, Vector3(8, 4, 0.5), hut_at + Vector3(0, 2, 4))
	_box(viewport, Vector3(8, 4, 0.5), hut_at + Vector3(0, 2, -4))
	var indoors := Node3D.new()
	viewport.add_child(indoors)
	indoors.position = hut_at
	camera.focus_target = indoors
	await _frames(120)
	check("a glide to a unit indoors ends inside, not on the roof",
		camera._eased_anchor.y < 4.0, "anchor y %.2f, roof underside 4.0" % camera._eased_anchor.y)

	viewport.queue_free()
	CameraDirector._tactical_camera = saved_camera


func _box(parent: Node, size: Vector3, at: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = size
	body.add_child(shape)
	parent.add_child(body)
	body.position = at
	return body


func _ground_under(space: PhysicsDirectSpaceState3D, at: Vector3) -> float:
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(at + Vector3.UP * 50, at + Vector3.DOWN * 50))
	return hit.position.y if not hit.is_empty() else -INF


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame
