extends AiTestCase
## BuriedEdge: the outer walls are thick, at their own height, and it
## fades with them, none of it over a room; and panning, free or in a
## fight, keeps what the camera looks at inside the rooms.


func run() -> void:
	var saved_camera: Camera3D = CameraDirector._tactical_camera
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	viewport.size = Vector2i(64, 64)
	add_child(viewport)
	# A 6 m high hall, 8 x 8 m, and a 3 m high room, 4 x 4 m, east of it.
	var level := Node3D.new()
	viewport.add_child(level)
	_room(level, "hall", 2, Vector3(0, 0, 0), 8.0, 6.0)
	_room(level, "home", 2, Vector3(8, 0, 0), 4.0, 3.0)
	# A shaft behind the hall's north wall.
	var shaft := MeshInstance3D.new()
	shaft.mesh = BoxMesh.new()
	shaft.mesh.size = Vector3(3, 5, 6)
	level.add_child(shaft)
	shaft.position = Vector3(4, 2.5, -3)
	var edge := BuriedEdge.new()
	edge.shafts = [NodePath("../" + shaft.name)]
	level.add_child(edge)

	var pieces := 0
	var over_a_room := 0
	var over_the_shaft := 0.0
	var highest_by_the_home := 0.0
	for wall: ShelterWall in level.find_children("*", "ShelterWall", true, false):
		var mesh := wall._body.get_node_or_null("Buried") as MeshInstance3D
		if mesh == null:
			continue
		pieces += 1
		check("the thickness of %s goes with it when it fades" % wall.name, WallCutaway._meshes_of(wall._body).has(mesh))
		var faces := mesh.mesh.get_faces()
		for i in range(0, faces.size(), 3):
			var middle := (faces[i] + faces[i + 1] + faces[i + 2]) / 3.0
			if edge.nearest_inside(middle).is_equal_approx(middle):
				over_a_room += 1
			if middle.x > 2.5 and middle.x < 5.5 and middle.z > -6.0 and middle.z < 0.0:
				over_the_shaft += (faces[i + 1] - faces[i]).cross(faces[i + 2] - faces[i]).length() * 0.5
			if middle.x > 12.0:
				highest_by_the_home = maxf(highest_by_the_home, middle.y)
	check("the outer walls are thick", pieces >= 6, "%d pieces" % pieces)
	check("none of it lies over a room", over_a_room == 0, "%d faces" % over_a_room)
	check("beside the low room it is as low", highest_by_the_home > 2.0 and highest_by_the_home < 4.0,
		"%.1f m" % highest_by_the_home)

	check("the wall runs on over the shaft, with no hole", absf(over_the_shaft - 18.0) < 0.1, "%.1f of 18 m2" % over_the_shaft)
	var north: ShelterWall = level.get_node("hall0")
	check("the shaft fades with the wall it is behind", WallCutaway._meshes_of(north._body).has(shaft))

	var camera := CRPGCamera.new()
	camera.keep_to = edge
	viewport.add_child(camera)
	camera.current_anchor_offset = Vector3(4, 1, 4)
	camera.target_anchor_offset = Vector3(4, 1, 4)
	for turn in 4:
		camera.current_yaw = turn * 90.0 + 30.0
		_pan(camera, 60)
		var at := camera.target_anchor_offset
		check("panned far, it still looks into a room (%d)" % turn, edge.nearest_inside(at).distance_to(at) < 0.01, str(at))

	var unit := Node3D.new()
	level.add_child(unit)
	unit.position = Vector3(6, 0, 6)
	camera.focus_target = unit
	camera.max_pan_radius = 30.0
	camera.target_anchor_offset = Vector3(50, 0, 0)
	camera._limit_pan()
	var before := CRPGCamera.place_of(unit) + camera._pivot_offset(unit)
	check("following a unit, the limit is still the rooms' and not the unit's",
		absf((before + camera.target_anchor_offset).x - 12.0) < 0.01)

	viewport.free()
	CameraDirector._tactical_camera = saved_camera


func _pan(camera: CRPGCamera, times: int) -> void:
	Input.action_press("camera_pan_forward")
	for i in times:
		camera._handle_anchor_movement_input(0.05)
	Input.action_release("camera_pan_forward")


## A square room with its corner at `at`, walled all round.
func _room(level: Node3D, style: String, bays: int, at: Vector3, side: float, high: float) -> void:
	var roof: Ceiling = load("res://world/ceiling.tscn").instantiate()
	roof.size = Vector3(side, 0.2, side)
	level.add_child(roof)
	roof.position = at + Vector3(side * 0.5, high + 0.1, side * 0.5)
	var corners := [Vector3.ZERO, Vector3(side, 0, 0), Vector3(side, 0, side), Vector3(0, 0, side)]
	for i in 4:
		var wall := ShelterWall.new()
		wall.name = "%s%d" % [style, i]
		wall.style = style
		wall.bays = bays
		level.add_child(wall)
		wall.position = at + corners[i]
		wall.rotation_degrees.y = -90.0 * i
