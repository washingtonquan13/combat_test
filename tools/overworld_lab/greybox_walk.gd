extends Node3D
## Walk the greybox overworlds greybox.py builds, with the overworld's own avatar, camera, light and air.
## 1, 2, 3, 4 swap between A, B, C and D on the spot, 5 between the trial camera and air and the game's own,
## 6 the size of the icons; 7 sends an enemy. The move, turn and zoom keys are the overworld's.
## From the command line, after `--`: route=A walks the route by itself and quits; stills=A dir=OUT saves the views;
## climb=D walks up one ramp, along the interstate and down the other, line=cross instead on and off the roads from the grass. clean=1 leaves the lettering off them. measure=A prints what is hidden from the camera; sizes=A and enemies=A save the pictures that compare those; cost=A times
## a frame at every place (window of 1920x1080, nothing else running); view=game uses the game's camera and air.

const BUILT := "res://tools/overworld_lab/built/"
const N := 1024
const STEP := 2.0
const HALF := N * STEP / 2.0
## overworld.gd's avatar_speed_scale and avatar_icon_scale in tile_overworld.tscn.
const SPEED_SCALE := 8.0
const ICON_SCALE := 5.0
const ICON_SIZES := [5.0, 6.5, 8.0]
## Degrees down, where the haze begins and ends, how thick it gets, how far shadows are drawn. `game` is tile_overworld.tscn's.
const VIEWS := {
	&"game": [60.0, 120.0, 520.0, 0.85, 300.0],
	&"trial": [45.0, 250.0, 1600.0, 0.8, 900.0],
}
## An enemy's own distances, in metres, whatever the haze: how far off it appears, to where it is drawn clear of the haze,
## and where it is gone. The game takes the first from where the haze begins (overworld_encounters.gd spawn_metres()).
const ENEMY_APPEARS := 102.0
const ENEMY_CLEAR_TO := 300.0
const ENEMY_GONE_AT := 450.0
const ENEMY_SPEED := 0.85
const ENEMY_GIVES_UP := 20.0
## What only the measuring rays touch: the trees.
const TREES := 1 << 20
## The water's edge, which walkers meet and measuring rays do not.
const SHORE := 1 << 21
const SEEN := 0xFFFFFFFF ^ SHORE

@onready var _camera := $OverworldCamera
var _avatar: OverworldAvatar
var _worlds := {}
var _style := ""
var _route: PackedVector2Array
var _places: Array
var _walking := false
var _seen_last := Vector2.INF
var _at := 0
var _label: Label
var _enemy: OverworldAvatar
var _enemy_for := 0.0
var _view := &"trial"
## What is shown when nothing else is asked for.
var _first := "D"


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
	var style: String = told.get("route", told.get("stills", told.get("measure", told.get("sizes", told.get("enemies", told.get("cost", told.get("climb", _first)))))))
	_avatar = preload("res://world/overworld_avatar.tscn").instantiate()
	_avatar.move_speed *= SPEED_SCALE
	_avatar.icon_scale = ICON_SCALE
	_avatar.camera = _camera
	_show(style)
	add_child(_avatar)
	_camera.target = _avatar
	_look(StringName(told.get("view", "trial")))
	_put(0.0)
	for i in 4:
		await get_tree().physics_frame
	_label.visible = not told.has("clean")
	if told.has("route"):
		_put(0.0)
		_walking = true
	elif told.has("climb"):
		_route.clear()
		for p: Array in JSON.parse_string(FileAccess.get_file_as_string(BUILT + _style + "/route.json"))[told.get("line", "climb")]:
			_route.append(Vector2(p[0], p[1]))
		_put(0.0)
		_walking = true
	elif told.has("stills"):
		await _stills(told["dir"])
		get_tree().quit()
	elif told.has("measure"):
		await _measure()
		get_tree().quit()
	elif told.has("sizes"):
		await _sizes(told["dir"])
		get_tree().quit()
	elif told.has("enemies"):
		await _enemies(told["dir"])
		get_tree().quit()
	elif told.has("cost"):
		await _cost()
		get_tree().quit()
	else:
		_avatar.active = true


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key.pressed and key.physical_keycode == KEY_5:
		_look(&"game" if _view == &"trial" else &"trial")
	elif key.pressed and key.physical_keycode == KEY_6:
		_avatar.icon_scale = ICON_SIZES[(ICON_SIZES.find(_avatar.icon_scale) + 1) % ICON_SIZES.size()]
		_avatar.set_view_scale(1.0)
	elif key.pressed and key.physical_keycode == KEY_7:
		_send_enemy()
	elif key.pressed and key.physical_keycode in [KEY_1, KEY_2, KEY_3, KEY_4]:
		_show("ABCD"[key.physical_keycode - KEY_1])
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
	_label.text = style + ("" if _view == &"trial" else "   the game's camera")


func _look(view: StringName) -> void:
	_view = view
	var v: Array = VIEWS[view]
	_camera.tilt_to(v[0])
	var air: Environment = $WorldEnvironment.environment
	air.fog_depth_begin = v[1]
	air.fog_depth_end = v[2]
	air.fog_density = v[3]
	$DirectionalLight3D.directional_shadow_max_distance = v[4]
	_camera.far = 4000.0
	_show(_style)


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
	world.add_child(_shapes(from + "solid.bin", 1))
	world.add_child(_shapes(from + "soft.bin", TREES))
	world.add_child(_shapes(from + "paint.bin", 0))
	return world


## A saved mesh; what stands in the way of a walker or a measuring ray by its collision layer, 0 for nothing.
func _shapes(path: String, layer: int) -> MeshInstance3D:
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
	if layer:
		node.create_trimesh_collision()
		(node.get_child(0) as StaticBody3D).collision_layer = layer
	return node


func _ground(x: float, z: float) -> float:
	var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(
			Vector3(x, 300, z), Vector3(x, -40, z), SEEN, [_avatar.get_rid()]))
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
	else:      # a road stands a little over the land
		var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(
				Vector3(p.x, y + 6.0, p.y), Vector3(p.x, y - 2.0, p.y), 1, [_avatar.get_rid()]))
		if hit:
			y = hit.position.y
	_avatar.velocity = Vector3.ZERO
	_avatar.global_position = Vector3(p.x, y + 0.6, p.y)
	_camera.frame()


## An enemy where the player can see it come: in the picture, on dry open land, with nothing before it.
func _enemy_spot(away: float) -> Vector3:
	var high: Image = _worlds[_style].get_meta(&"high")
	var turns := range(16)
	turns.shuffle()
	for k: int in turns:
		var at := _avatar.global_position + Vector3.RIGHT.rotated(Vector3.UP, k * TAU / 16.0) * away
		var land := high.get_pixel(clampi(int((at.x + HALF) / STEP), 0, N - 1), clampi(int((at.z + HALF) / STEP), 0, N - 1)).r
		if land > 0.0 and absf(_ground(at.x, at.z) - land) < 1.5 and _shows(Vector3(at.x, land + 6.0, at.z)):
			return Vector3(at.x, land + 0.6, at.z)
	return Vector3.INF


func _make_enemy(at: Vector3, clear := true) -> OverworldAvatar:
	var enemy: OverworldAvatar = preload("res://world/overworld_avatar.tscn").instantiate()
	enemy.hostile = true
	enemy.move_speed *= SPEED_SCALE * ENEMY_SPEED
	enemy.icon_scale = _avatar.icon_scale
	add_child(enemy)
	enemy.global_position = at
	var body: GeometryInstance3D = enemy.get_node(^"SpinPivot/person_icon_v4/geometry_0")
	if clear:
		# The icon's own shader, with the haze put on by its own distances instead of the air's.
		var shader := Shader.new()
		shader.code = (body.material_override as ShaderMaterial).shader.code.replace("shader_type spatial;",
				"shader_type spatial;\nrender_mode fog_disabled;\nuniform float clear_to;\nuniform float gone_at;")
		shader.code = shader.code.trim_suffix("}\n") + "\tALPHA = 1.0 - smoothstep(clear_to, gone_at, length(VERTEX));\n\tALPHA_HASH_SCALE = 1.0;\n}\n"
		var look: ShaderMaterial = body.material_override.duplicate()
		look.shader = shader
		look.set_shader_parameter(&"clear_to", ENEMY_CLEAR_TO)
		look.set_shader_parameter(&"gone_at", ENEMY_GONE_AT)
		body.material_override = look
	return enemy


func _send_enemy() -> void:
	if is_instance_valid(_enemy):
		_enemy.queue_free()
	var at := _enemy_spot(ENEMY_APPEARS)
	if at == Vector3.INF:
		return
	_enemy = _make_enemy(at)
	_enemy_for = 0.0


func _physics_process(delta: float) -> void:
	if is_instance_valid(_enemy):
		var to := _avatar.global_position - _enemy.global_position
		to.y = 0.0
		_enemy.steer = to.normalized()
		_enemy_for += delta
		if to.length() < 12.0 or _enemy_for > ENEMY_GIVES_UP:
			_enemy.queue_free()
	if not _walking:
		return
	var here := Vector2(_avatar.global_position.x, _avatar.global_position.z)
	while _at < _route.size() - 1 and here.distance_to(_route[_at]) < 7.0:
		_at += 1
	if _at == _route.size() - 1 and here.distance_to(_route[_at]) < 7.0:
		print("WALKED ", _style, " in ", Engine.get_physics_frames() / 60.0, " s")
		get_tree().quit()
	if Engine.get_physics_frames() % 180 == 0:
		if here.distance_to(_seen_last) < 4.0:
			print("WALKED ", _style, " only as far as ", _avatar.global_position, ", point ", _at, " of ", _route.size())
			for i in _avatar.get_slide_collision_count():
				var hit := _avatar.get_slide_collision(i)
				print("WALKED into ", hit.get_collider(), " at ", hit.get_position(), ", its face turned ", hit.get_normal())
			get_tree().quit(1)
		_seen_last = here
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
	for zoom: Array in [["near", 80.0], ["far", 260.0]]:
		_camera.reach_to(zoom[1])
		for i: int in [2, 5]:
			_put(float(_places[i][1]))
			await _shoot("%s/%s_%d_%s.jpg" % [dir, _style, i, zoom[0]])
	# Off the route, or turned: name, x, z, which way the camera looks in quarter turns to the left, how far off it is.
	_camera.reach_to(160.0)
	for side: Array in [["ship", -250.0, 640.0, 2.0], ["ship_near", -190.0, 760.0, 3.4], ["tunnel", -590.0, -20.0, 0.7], ["ramps", -120.0, 0.0, 0.0], ["plane", -250.0, 90.0, 0.5], ["south", -90.0, -60.0, 2.0], ["merge", -200.0, -30.0, 0.6], ["merge_city", 70.0, -130.0, 3.5], ["streets", 60.0, -330.0, 0.0], ["detour", 76.0, -440.0, 0.0, 110.0], ["trail_town", -60.0, -420.0, 0.6], ["bridge_end", -160.0, 280.0, 2.4, 90.0], ["bridge", -150.0, 200.0, 1.2, 130.0], ["bend", -470.0, 215.0, 0.9], ["levee", -330.0, 300.0, 5.2], ["breach", 0.0, 330.0, 5.6], ["marsh", 250.0, 520.0, 5.0], ["marsh_near", 300.0, 600.0, 0.6, 100.0], ["oxbow", -560.0, 400.0, 1.6], ["mouth", -150.0, 20.0, 0.3, 70.0], ["mouth_city", 48.0, -190.0, 3.6, 70.0]]:
		_camera._yaw = float(side[3]) * PI / 2.0
		_camera.reach_to(side[4] if side.size() > 4 else 160.0)
		_avatar.global_position = Vector3(side[1], _ground(side[1], side[2]) + 0.6, side[2])
		_camera.frame()
		await _shoot("%s/%s_%s.jpg" % [dir, _style, side[0]])
	_camera._yaw = 0.0
	_camera.set_physics_process(false)
	$WorldEnvironment.environment.fog_enabled = false
	$DirectionalLight3D.directional_shadow_max_distance = 3000.0
	_camera.far = 6000.0
	_camera.global_position = Vector3(-60, 1250, 900)
	_camera.look_at(Vector3(-60, 0, -100))
	await _shoot("%s/%s_map.jpg" % [dir, _style])


## Whether `at` shows from the camera: in the picture, with nothing before it. What is hit within `own` metres of it, seen
## from above, is the thing itself.
func _shows(at: Vector3, own := 0.0) -> bool:
	if not _camera.is_position_in_frustum(at):
		return false
	var ray := PhysicsRayQueryParameters3D.create(_camera.global_position, at, SEEN, [_avatar.get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	return hit.is_empty() or Vector2(hit.position.x - at.x, hit.position.z - at.z).length() < own


## Walks the route in 24 m steps (half a second each) and asks what the camera sees, looking north as the film does and then
## turned each way the player may turn it: whether the avatar shows, whether a chaser would (eight ways round, as far off as
## it appears today and half that; not where it would stand in a building), and which landmarks do.
func _measure() -> void:
	var marks: Array = JSON.parse_string(FileAccess.get_file_as_string(BUILT + _style + "/route.json")).marks
	var high: Image = _worlds[_style].get_meta(&"high")
	var length := 0.0
	for i in _route.size() - 1:
		length += _route[i].distance_to(_route[i + 1])
	_camera.set_physics_process(false)
	var clear: float = 420.0 if _view == &"game" else 1000.0
	var line := ""
	for turn in 4:
		_camera._yaw = turn * PI / 2.0
		var steps := 0
		var hidden := 0
		var chasers := {51.0: [0, 0, 0], 102.0: [0, 0, 0]}
		var none := 0
		var seen := {}
		var before := {}
		for along in range(0, int(length), 24):
			_put(along)
			await get_tree().physics_frame
			steps += 1
			var here := _avatar.global_position
			hidden += int(not _shows(here + Vector3(0, 6, 0)))
			for away: float in chasers:
				for k in 8:
					var at := here + Vector3.RIGHT.rotated(Vector3.UP, k * PI / 4.0) * away
					var land := high.get_pixel(clampi(int((at.x + HALF) / STEP), 0, N - 1), clampi(int((at.z + HALF) / STEP), 0, N - 1)).r
					if land < -0.5 or absf(_ground(at.x, at.z) - land) > 1.5:
						continue
					at.y = land + 6.0
					chasers[away][0] += 1
					if not _camera.is_position_in_frustum(at):
						chasers[away][1] += 1
					elif not _shows(at):
						chasers[away][2] += 1
			var any := false
			for mark: Array in marks:
				var foot := maxf(high.get_pixel(int((float(mark[1]) + HALF) / STEP), int((float(mark[2]) + HALF) / STEP)).r, 0.0)
				var framed := false
				var shown := 0
				for y: float in [0.15, 0.5, 0.9]:
					for side: float in [-0.3, 0.0, 0.3]:
						var at := Vector3(float(mark[1]) + side * float(mark[3]), foot + y * float(mark[4]), mark[2])
						if at.distance_to(_camera.global_position) < clear and _camera.is_position_in_frustum(at):
							framed = true
							shown += int(_shows(at, float(mark[3]) * 0.8 + 4.0))
				if framed:
					before[mark[0]] = before.get(mark[0], 0) + 1
				# Two of nine points make a landmark one can tell.
				if shown >= 2:
					seen[mark[0]] = seen.get(mark[0], 0) + 1
					any = true
			none += int(not any)
		line = "MEASURE %s %s turned %d: avatar hidden %d%%; " % [_style, _view, turn * 90, 100 * hidden / steps]
		for away: float in chasers:
			var c: Array = chasers[away]
			line += "chaser at %d m off screen %d%% hidden %d%% (of %d); " % [away, 100 * c[1] / c[0], 100 * c[2] / c[0], c[0]]
		line += "no landmark %d%%;" % [100 * none / steps]
		for mark: Array in marks:
			line += " %s %.1f of %.1f s," % [mark[0], seen.get(mark[0], 0) * 0.5, before.get(mark[0], 0) * 0.5]
		print(line)


func _sizes(dir: String) -> void:
	for size: float in ICON_SIZES:
		_avatar.icon_scale = size
		_avatar.set_view_scale(1.0)
		for i: int in [0, 2, 4, 6]:
			_put(float(_places[i][1]))
			await _shoot("%s/%s_%d_size%d.jpg" % [dir, _style, i, int(size * 10)])


## Three enemies at three distances in thick haze and in thin, drawn by the air's distances and by their own; and how often
## the route has a place to send one from where the player sees it come.
func _enemies(dir: String) -> void:
	var found := {51.0: 0, 102.0: 0, 160.0: 0}
	var steps := 0
	for along in range(0, 2350, 24):
		_put(along)
		await get_tree().physics_frame
		steps += 1
		for away: float in found:
			found[away] += int(_enemy_spot(away) != Vector3.INF)
	print("MEASURE ", _style, " ", _view, " of ", steps, " places on the route, an enemy could appear in plain sight at: ", found)
	_put(330.0)
	var air: Environment = $WorldEnvironment.environment
	for thick: bool in [true, false]:
		air.fog_depth_begin = 120.0 if thick else 250.0
		air.fog_depth_end = 420.0 if thick else 1600.0
		for own: bool in [false, true]:
			var them: Array[Node] = []
			for spot: Vector2 in [Vector2(-240, 520), Vector2(-330, 400), Vector2(-240, 330)]:
				them.append(_make_enemy(Vector3(spot.x, _ground(spot.x, spot.y) + 0.6, spot.y), own))
			await _shoot("%s/enemies_%s_%s.jpg" % [dir, "thick" if thick else "thin", "own" if own else "air"])
			for enemy in them:
				enemy.queue_free()


## Milliseconds of graphics work a frame, the middle of 60, at every place on the route with each camera.
func _cost() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var screen := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(screen, true)
	for view: StringName in VIEWS:
		_look(view)
		var each: Array[float] = []
		for place: Array in _places:
			_put(float(place[1]))
			for i in 20:
				await get_tree().process_frame
			var spent: Array[float] = []
			for i in 60:
				await get_tree().process_frame
				spent.append(RenderingServer.viewport_get_measured_render_time_gpu(screen))
			spent.sort()
			each.append(snappedf(spent[30], 0.01))
		print("MEASURE cost ", _style, " ", view, " ms at each place: ", each, " drawn things ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
