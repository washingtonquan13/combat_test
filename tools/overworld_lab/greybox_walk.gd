extends Node3D
## Walk the greybox overworlds greybox.py builds, with the overworld's own avatar, camera, light and air.
## 1, 2, 3 swap between A, B and C on the spot; the move, turn and zoom keys are the overworld's.
## From the command line, after `--`: route=A walks the route by itself and quits; stills=A dir=OUT saves the views;
## measure=A prints how long each landmark is seen and how often the avatar is hidden.

const BUILT := "res://tools/overworld_lab/built/"
const N := 1024
const STEP := 2.0
const HALF := N * STEP / 2.0
## overworld.gd's avatar_speed_scale and avatar_icon_scale in tile_overworld.tscn.
const SPEED_SCALE := 8.0
const ICON_SCALE := 5.0

@onready var _camera := $OverworldCamera
var _avatar: OverworldAvatar
var _worlds := {}
var _style := ""
var _route: PackedVector2Array
var _places: Array
var _walking := false
var _at := 0
var _label: Label


func _ready() -> void:
	RenderingServer.global_shader_parameter_set(&"deck_cutaway_radius", 0.0)
	var told := {}
	for word in OS.get_cmdline_user_args():
		told[word.get_slice("=", 0)] = word.get_slice("=", 1)
	_label = Label.new()
	_label.position = Vector2(24, 16)
	_label.add_theme_font_size_override(&"font_size", 26)
	_label.add_theme_constant_override(&"outline_size", 8)
	var layer := CanvasLayer.new()
	layer.add_child(_label)
	add_child(layer)
	var style: String = told.get("route", told.get("stills", told.get("measure", "A")))
	_avatar = preload("res://world/overworld_avatar.tscn").instantiate()
	_avatar.move_speed *= SPEED_SCALE
	_avatar.icon_scale = ICON_SCALE
	_avatar.camera = _camera
	_show(style)
	add_child(_avatar)
	_camera.target = _avatar
	_put(0.0)
	for i in 4:
		await get_tree().physics_frame
	if told.has("route"):
		_walking = true
	elif told.has("stills"):
		await _stills(told["dir"])
		get_tree().quit()
	elif told.has("measure"):
		await _measure()
		get_tree().quit()
	else:
		_avatar.active = true


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key.pressed and key.physical_keycode in [KEY_1, KEY_2, KEY_3]:
		_show("ABC"[key.physical_keycode - KEY_1])
		_avatar.global_position.y = _ground(_avatar.global_position.x, _avatar.global_position.z) + 0.5


func _show(style: String) -> void:
	for other: String in _worlds:
		(_worlds[other] as Node).process_mode = PROCESS_MODE_DISABLED
		if (_worlds[other] as Node).get_parent() == self:
			remove_child(_worlds[other])
	if not _worlds.has(style):
		_worlds[style] = _build(style)
	add_child(_worlds[style])
	(_worlds[style] as Node).process_mode = PROCESS_MODE_INHERIT
	_style = style
	_label.text = style


func _build(style: String) -> Node3D:
	var from := BUILT + style + "/"
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(from + "route.json"))
	_route.clear()
	for p: Array in data.route:
		_route.append(Vector2(p[0], p[1]))
	_places = data.places
	var world := Node3D.new()
	var land := Terrain3D.new()
	land.name = "Land"
	land.vertex_spacing = STEP
	land.material = Terrain3DMaterial.new()
	land.assets = Terrain3DAssets.new()
	land.collision_mode = Terrain3DCollision.FULL_GAME
	land.set_camera(_camera)
	world.add_child(land)
	var high := Image.create_from_data(N, N, false, Image.FORMAT_RF, FileAccess.get_file_as_bytes(from + "height.bin"))
	var colour := Image.create_from_data(N, N, false, Image.FORMAT_RGBA8, FileAccess.get_file_as_bytes(from + "color.bin"))
	land.ready.connect(func() -> void:
		if land.data.get_region_count() > 0:
			return
		land.data.import_images([high, null, colour], Vector3(-HALF, 0.0, -HALF), 0.0, 1.0)
		land.material.world_background = Terrain3DMaterial.NONE
		land.material.show_colormap = true
		land.collision.build())
	world.set_meta(&"high", high)
	world.add_child(_shapes(from + "solid.bin", true))
	world.add_child(_shapes(from + "soft.bin", false))
	return world


func _shapes(path: String, solid: bool) -> MeshInstance3D:
	var f := FileAccess.open(path, FileAccess.READ)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = f.get_var()
	arrays[Mesh.ARRAY_NORMAL] = f.get_var()
	arrays[Mesh.ARRAY_COLOR] = f.get_var()
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var clay := StandardMaterial3D.new()
	clay.vertex_color_use_as_albedo = true
	clay.vertex_color_is_srgb = true
	clay.roughness = 1.0
	mesh.surface_set_material(0, clay)
	var node := MeshInstance3D.new()
	node.mesh = mesh
	if solid:
		node.create_trimesh_collision()
	return node


func _ground(x: float, z: float) -> float:
	var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(
			Vector3(x, 300, z), Vector3(x, -40, z), 0xFFFFFFFF, [_avatar.get_rid()]))
	if hit:
		return hit.position.y
	var high: Image = _worlds[_style].get_meta(&"high")
	return high.get_pixel(clampi(int((x + HALF) / STEP), 0, N - 1), clampi(int((z + HALF) / STEP), 0, N - 1)).r


## The spot this many metres along the route.
func _spot(along: float) -> Vector2:
	for i in _route.size() - 1:
		var d := _route[i].distance_to(_route[i + 1])
		if along <= d:
			return _route[i].lerp(_route[i + 1], along / d)
		along -= d
	return _route[-1]


func _put(along: float) -> void:
	var p := _spot(along)
	# From the road itself, never from a deck or a roof overhead.
	var high: Image = _worlds[_style].get_meta(&"high")
	var y := high.get_pixel(int((p.x + HALF) / STEP), int((p.y + HALF) / STEP)).r
	if y < 1.0:
		y = _ground(p.x, p.y)
	_avatar.velocity = Vector3.ZERO
	_avatar.global_position = Vector3(p.x, y + 0.6, p.y)
	_camera.frame()


func _physics_process(delta: float) -> void:
	if not _walking:
		return
	var here := Vector2(_avatar.global_position.x, _avatar.global_position.z)
	while _at < _route.size() - 1 and here.distance_to(_route[_at]) < 7.0:
		_at += 1
	if _at == _route.size() - 1 and here.distance_to(_route[_at]) < 7.0:
		print("WALKED ", _style, " in ", Engine.get_physics_frames() / 60.0, " s")
		get_tree().quit()
	var way := (_route[_at] - here).normalized()
	_avatar.walk(Vector3(way.x, 0, way.y), delta)


func _shoot(path: String) -> void:
	for i in 12:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_jpg(path, 0.93)


func _stills(dir: String) -> void:
	for i in _places.size():
		_put(float(_places[i][1]))
		await _shoot("%s/%s_%d.jpg" % [dir, _style, i])
	for zoom: Array in [["near", 40.0], ["far", 130.0]]:
		_camera.zoom_to(zoom[1])
		for i: int in [2, 5]:
			_put(float(_places[i][1]))
			await _shoot("%s/%s_%d_%s.jpg" % [dir, _style, i, zoom[0]])
	# Not a view the game has: the same camera tilted up, and the whole map.
	_camera.zoom_to(80.0)
	_camera.set_physics_process(false)
	for i: int in [1, 2, 6]:
		_put(float(_places[i][1]))
		_camera.pitch_degrees = 32.0
		_camera.rotation.x = -deg_to_rad(32.0)
		_camera.global_position = _avatar.global_position + _camera.global_basis.z * 160.0
		await _shoot("%s/%s_%d_tilt.jpg" % [dir, _style, i])
	var env: Environment = $WorldEnvironment.environment
	env.fog_enabled = false
	$DirectionalLight3D.directional_shadow_max_distance = 4000.0
	_camera.far = 6000.0
	_camera.global_position = Vector3(-60, 1500, 900)
	_camera.look_at(Vector3(-60, 0, -40))
	await _shoot("%s/%s_map.jpg" % [dir, _style])


## Walks the route in 24 m steps (half a second each) and asks what the camera sees: how often something stands before
## the avatar, and for how many seconds each landmark is in the picture, at the game's tilt and at a lower one.
func _measure() -> void:
	var marks: Array = JSON.parse_string(FileAccess.get_file_as_string(BUILT + _style + "/route.json")).marks
	var high: Image = _worlds[_style].get_meta(&"high")
	var length := 0.0
	for i in _route.size() - 1:
		length += _route[i].distance_to(_route[i + 1])
	_camera.set_physics_process(false)
	# Tilt, and how far one still makes things out: today's air has taken two thirds of a colour by 420 m.
	for view: Vector2 in [Vector2(60, 420), Vector2(60, 1000), Vector2(45, 420), Vector2(45, 1000)]:
		var tilt := view.x
		var seen := {}
		var hidden := 0
		var steps := 0
		var none := 0
		for along in range(0, int(length), 24):
			_put(along)
			await get_tree().physics_frame
			_camera.rotation.x = -deg_to_rad(tilt)
			_camera.global_position = _avatar.global_position + _camera.global_basis.z * 160.0
			var eye: Vector3 = _camera.global_position
			hidden += int(not get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(
					eye, _avatar.global_position + Vector3(0, 6, 0), 0xFFFFFFFF, [_avatar.get_rid()])).is_empty())
			steps += 1
			var any := false
			for mark: Array in marks:
				var x: float = mark[1]
				var z: float = mark[2]
				var foot := maxf(high.get_pixel(int((x + HALF) / STEP), int((z + HALF) / STEP)).r, 0.0)
				for y: float in [0.1, 0.5, 0.9]:
					for side: float in [-0.4, 0.0, 0.4]:
						var at := Vector3(x + side * float(mark[3]), foot + y * float(mark[4]), z)
						if _camera.is_position_in_frustum(at) and at.distance_to(eye) < view.y:
							seen[mark[0]] = {along = true} if not seen.has(mark[0]) else seen[mark[0]]
							seen[mark[0]][along] = true
							any = true
			none += int(not any)
		var line := ""
		for mark: Array in marks:
			line += "%s %.1f s, " % [mark[0], (seen[mark[0]].size() - 1 if seen.has(mark[0]) else 0) * 0.5]
		print("MEASURE %s tilt %d, air clear to %d m: avatar behind something %d%%, no landmark in sight %d%%; in sight: %s" % [_style, tilt, view.y, 100 * hidden / steps, 100 * none / steps, line])
