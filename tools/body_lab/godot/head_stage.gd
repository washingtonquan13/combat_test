extends Node
## Films one talking head: loads a head .glb and its skin sheets from a folder, gives it the game's own FaceDriver, and
## writes stills or the frames of a spoken line. Runs at a fixed 30 frames a second.
## godot --fixed-fps 30 --position 1960,40 res://tools/body_lab/godot/head_stage.tscn -- --head=DIR --out=DIR [--stills] [--film] [--look]
## --look: neutral views. --hold=a,b+c: a still of each named shape (or sum), --close=mouth|eye|eye_r|eye_side frames it (a,b: one still per view). --key=-5,72 moves the main light.
## A hair.glb in the folder is worn as hair cards (surface NAME with NAME_colour.png and NAME_normal.png;
## "sheets..." = loose layered hair, "scalp" = the painted layer under it, any other name = braids); --look then adds views all round.
## --makeup=LOOK.json and --tattoos=DIR lay makeup and ink on the skin (see skin_layers/skin_layers.gd); without them nothing changes.
## The skin is HumanShaders. The eye is brobpy's (paid, so ignored by git); without it our own eye.gdshader stands in.

const SkinLayers := preload("res://tools/body_lab/godot/skin_layers/skin_layers.gd")
const EYE := preload("res://tools/body_lab/godot/eye.gdshader")
const MOUTH := preload("res://tools/body_lab/godot/mouth.gdshader")
const LID_RIM := preload("res://tools/body_lab/godot/lid_rim.gdshader")
const HAIR := preload("res://tools/body_lab/godot/hair.gdshader")
const HAIR_SHADE := preload("res://tools/body_lab/godot/hair_shade.gdshader")
const HAIR_CARDS := preload("res://tools/body_lab/godot/hair_cards.gdshader")
const HAIR_CAP := preload("res://tools/body_lab/godot/hair_cap.gdshader")
const HAIR_SHEETS := preload("res://tools/body_lab/godot/hair_sheets.gdshader")
const HAIR_SHEETS_EDGE := preload("res://tools/body_lab/godot/hair_sheets_edge.gdshader")
## Pore repeats per picture. The pictures cover different areas of skin, so equal repeats would make pores jump in size at the neck.
const PORES := {"0": 25.0, "1": 54.0, "2": 42.0}
const BRAID_RADIUS := 0.0059
const HAIR_COLOUR := Color(0.055, 0.036, 0.028)
const SKIN := preload("res://addons/human_shaders/skin_shader.gdshader")
const MICRO := preload("res://addons/human_shaders/Resources/MicroDetail/skin_micro_nrm_ao.png")
const ROUND_EYE := "res://addons/brobpy/combined/eye_human.tres"
const PICTURES := "res://reports/body_lab/skin/"
const LINE := "You came a long way to find me. Sit down, and tell me what you want."

var _view: SubViewport
var _camera: Camera3D
var _head: Node3D
var _face: FaceDriver
var _dir: String
var _out: String
var _opt := {}
var _eyes := {}


func _ready() -> void:
	var opt := {}
	for a in OS.get_cmdline_user_args():
		var p := a.trim_prefix("--").split("=")
		opt[p[0]] = p[1] if p.size() > 1 else "1"
	_opt = opt
	_dir = opt["head"]
	_out = opt["out"]
	_build_stage()
	if not _load_head():
		get_tree().quit(1)
		return
	_face = FaceDriver.new()
	_face.blinks = false
	_head.add_child(_face)
	await _wait(8)
	if opt.has("look"):
		await _look()
	if opt.has("stills"):
		await _stills()
	if opt.has("voice"):
		await _voice_film()
	if opt.has("hold"):
		await _holds(opt["hold"].split(","))
	if opt.has("swing"):
		await _swing_film()
	if opt.has("film"):
		await _film()
	get_tree().quit()


func _load_head() -> bool:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(_dir + "/head4.glb", state, 8) != OK:
		push_error("No head in " + _dir)
		return false
	_head = doc.generate_scene(state)
	_view.add_child(_head)
	_load_hair()
	var round_eyes := ResourceLoader.exists(ROUND_EYE)
	for mesh: MeshInstance3D in _head.find_children("*", "MeshInstance3D", true, false):
		if mesh.has_meta("hair"):
			continue
		print("shapes ", mesh.mesh.get_blend_shape_count(), " surfaces ", mesh.mesh.get_surface_count())
		for i in mesh.mesh.get_surface_count():
			var part := mesh.mesh.surface_get_material(i).resource_name
			mesh.set_surface_override_material(i, _material(part, round_eyes))
			if round_eyes and part.begins_with("eye_L"):
				_round_eye(mesh.mesh.surface_get_arrays(i), 0.0, "Left")
			elif round_eyes and part.begins_with("eye_R"):
				_round_eye(mesh.mesh.surface_get_arrays(i), 0.37, "Right")
	return true


func _load_hair() -> void:
	if not FileAccess.file_exists(_dir + "/hair.glb"):
		return
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(_dir + "/hair.glb", state, 8) != OK:
		push_error("Unreadable hair in " + _dir)
		return
	var hair := doc.generate_scene(state)
	_head.add_child(hair)
	for bones: Skeleton3D in hair.find_children("*", "Skeleton3D", true, false):
		_swing(bones)
	for mesh: MeshInstance3D in hair.find_children("*", "MeshInstance3D", true, false):
		mesh.set_meta("hair", true)
		for i in mesh.mesh.get_surface_count():
			var part := mesh.mesh.surface_get_material(i).resource_name
			var m := ShaderMaterial.new()
			m.shader = HAIR_CAP if part == "scalp" else HAIR_SHEETS if part.begins_with("sheets") else HAIR_CARDS
			m.set_shader_parameter("colour_picture", _sheet(_dir + "/%s_colour.png" % part))
			if part != "scalp":
				m.set_shader_parameter("normal_picture", _sheet(_dir + "/%s_normal.png" % part))
			if m.shader == HAIR_SHEETS:
				var edge: ShaderMaterial = m.duplicate()
				edge.shader = HAIR_SHEETS_EDGE
				m.next_pass = edge
			mesh.set_surface_override_material(i, m)


## Every braid, or part of loose hair, is a chain of bones hanging from its first joint, which stays with the head.
## hair_swing.json beside the hair may set stiffness, drag, tip_softness and a radius for each chain; without it, the braids' own.
## Worked out on the physics tick, so the swing is the same at any frame rate.
func _swing(bones: Skeleton3D) -> void:
	bones.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_PHYSICS
	var springs := SpringBoneSimulator3D.new()
	springs.name = "HairSwing"
	bones.add_child(springs)
	var own := {}
	if FileAccess.file_exists(_dir + "/hair_swing.json"):
		own = JSON.parse_string(FileAccess.get_file_as_string(_dir + "/hair_swing.json"))
	var softer := Curve.new() # holds its shape near the scalp, loose at the tip
	softer.add_point(Vector2(0.0, 1.0))
	softer.add_point(Vector2(1.0, own.get("tip_softness", 0.8)))
	var chains := []
	for bone in bones.get_bone_count():
		if bones.get_bone_name(bone).ends_with("_0"):
			chains.append(bone)
	springs.setting_count = chains.size()
	for i in chains.size():
		var tip: int = chains[i]
		while not bones.get_bone_children(tip).is_empty():
			tip = bones.get_bone_children(tip)[0]
		springs.set_root_bone(i, chains[i])
		springs.set_end_bone(i, tip)
		springs.set_radius(i, own["radius"][i] if own.has("radius") else BRAID_RADIUS)
		springs.set_stiffness(i, own.get("stiffness", 0.7))
		springs.set_stiffness_damping_curve(i, softer)
		springs.set_drag(i, own.get("drag", 0.38))
		springs.set_gravity(i, 9.8 / Engine.physics_ticks_per_second)
	if FileAccess.file_exists(_dir + "/hair_balls.json"):
		for ball: Array in JSON.parse_string(FileAccess.get_file_as_string(_dir + "/hair_balls.json")):
			var solid := SpringBoneCollisionSphere3D.new()
			solid.position = Vector3(ball[0], ball[1], ball[2])
			solid.radius = ball[3]
			springs.add_child(solid)
	print("hair chains ", chains.size(), " solids ", springs.get_child_count())


func _material(part: String, round_eyes: bool) -> Material:
	if part.begins_with("skin_"):
		return _layered(_skin(part.get_slice("_", 1)), part.get_slice("_", 1))
	if part.begins_with("eye_"):
		var e := ShaderMaterial.new()
		if round_eyes:
			e.shader = Shader.new()
			e.shader.code = "shader_type spatial; void fragment() { discard; }"
			return e
		e.shader = EYE
		e.set_shader_parameter("white_picture", _sheet(ProjectSettings.globalize_path(PICTURES + "eye_white.png")))
		e.set_shader_parameter("iris_picture", _sheet(ProjectSettings.globalize_path(PICTURES + "eye_iris_brown.png")))
		e.set_shader_parameter("ball", float(part.get_slice("_", 2)))
		e.set_shader_parameter("caustics", 1.0)
		return e
	var m := ShaderMaterial.new()
	if part == "hair_cap":
		m.shader = HAIR_CAP
		m.set_shader_parameter("colour_picture", _sheet(_dir + "/hair_cap.png"))
		return m
	m.shader = LID_RIM
	if part == "mouth":
		m.shader = MOUTH
		m.set_shader_parameter("color_picture", _sheet(ProjectSettings.globalize_path(PICTURES + "mouth_color.png")))
		m.set_shader_parameter("roughness_picture", _sheet(ProjectSettings.globalize_path(PICTURES + "mouth_rough.png")))
		m.set_shader_parameter("height_picture", _sheet(ProjectSettings.globalize_path(PICTURES + "mouth_height.exr")))
	if part in ["brows", "lashes", "brow_shade", "baby_hair"]:
		m.render_priority = 1 # over the scalp-hair layer, which is see-through too
		var lash := part == "lashes"
		m.shader = HAIR_SHADE if part == "brow_shade" else HAIR
		m.set_shader_parameter("colour", HAIR_COLOUR.darkened(0.8) if lash else HAIR_COLOUR)
		m.set_shader_parameter("light_colour", HAIR_COLOUR.lightened(0.05 if lash else 0.12))
		if part == "brows":
			m.set_shader_parameter("fade", 0.6)
			m.set_shader_parameter("cover", 0.92)
	return m


func _layered(skin: ShaderMaterial, n: String) -> ShaderMaterial:
	SkinLayers.add(skin, n, _opt.get("makeup", ""), _opt.get("tattoos", ""))
	return skin


func _skin(n: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SKIN
	var white := Image.create(4, 4, false, Image.FORMAT_RGB8)
	white.fill(Color.WHITE)
	var plain := ImageTexture.create_from_image(white)
	var rough: Texture2D = plain
	var own: String = _dir + "/rough%s.png" % n
	var has_sheet := n == "0" or FileAccess.file_exists(own)
	if has_sheet:
		rough = _sheet(own if FileAccess.file_exists(own) else ProjectSettings.globalize_path(PICTURES + "female_0_rough.png"))
	var set_to := {
		"texture_albedo": _sheet(_dir + "/skin%s.png" % n), "texture_normal": _sheet(_dir + "/norm%s.png" % n),
		"texture_roughness": rough, "roughness": 1.0 if has_sheet else 0.616, "specular": 0.5,
		"texture_metallic": plain, "ambient_occlusion_texture": plain, "texture_translucency": plain,
		"use_micro_detail": true, "micro_detail_scale": float(PORES[n]), "texture_micro_detail": MICRO,
		"use_noise": false, "subsurface_scattering_strength": 0.12, "tinted_shadow_penumbra": true,
	}
	for key: String in set_to:
		m.set_shader_parameter(key, set_to[key])
	return m


## A plain ball for brobpy's shader, which moulds the cornea and iris at the ball's top pole; the pole is turned to the front.
## Each head has its own eyeballs: the drawn ball takes its size and place from the shell in the head file.
func _round_eye(shell: Array, turn: float, side: String) -> void:
	var box := AABB((shell[Mesh.ARRAY_VERTEX] as PackedVector3Array)[0], Vector3.ZERO)
	for point in shell[Mesh.ARRAY_VERTEX] as PackedVector3Array:
		box = box.expand(point)
	var radius := maxf(box.size.x, box.size.y) / 2.0
	var at := Vector3(box.get_center().x, box.get_center().y, box.end.z - radius)
	print("eye ", side, " at ", at, " radius ", radius)
	var ball := SphereMesh.new()
	ball.radius = radius
	ball.height = radius * 2.0
	ball.radial_segments = 128
	ball.rings = 96
	var eye := MeshInstance3D.new()
	eye.mesh = ball
	var m: ShaderMaterial = load(ROUND_EYE).duplicate()
	m.set_shader_parameter("lid_shade", _lid_shade(shell))
	# A head may bring its own eye settings, such as a darker iris.
	var own := FileAccess.get_file_as_string(_dir + "/eye.json") if FileAccess.file_exists(_dir + "/eye.json") else "{}"
	var settings: Dictionary = JSON.parse_string(own)
	for setting: String in settings:
		if settings[setting] is not Dictionary: # those are for other materials: "lids", "free_eye"
			m.set_shader_parameter(setting, settings[setting])
	eye.material_override = m
	eye.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	eye.position = at
	eye.rotation.x = PI / 2.0
	_head.add_child(eye)
	eye.set_instance_shader_parameter("iris_angular_offset", turn)
	eye.set_instance_shader_parameter("sclera_angular_offset", turn)
	eye.set_instance_shader_parameter("whites_mirror", 1.0 if side == "Left" else -1.0)
	_eyes[side] = eye


## The lid shading baked into the old eye's vertex colours, redrawn as a picture. That eye is 65 spokes of 40 points
## reaching 0.58 of a half turn from the iris.
func _lid_shade(arrays: Array) -> Texture2D:
	var colours: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	assert(colours.size() == 65 * 40 and uvs[39].is_equal_approx(Vector2(1.08, 0.5)))
	var image := Image.create_empty(128, 128, false, Image.FORMAT_RF)
	for y in 128:
		for x in 128:
			var from := (Vector2(x, y) + Vector2(0.5, 0.5)) / 128.0 - Vector2(0.5, 0.5)
			var spoke := fposmod(atan2(-from.y, from.x), TAU) / TAU * 64.0
			var step := minf(from.length() / 0.58 * 39.0, 38.999)
			var a := int(spoke) * 40 + int(step)
			var near := lerpf(colours[a].r, colours[a + 1].r, fmod(step, 1.0))
			var far := lerpf(colours[a + 40].r, colours[a + 41].r, fmod(step, 1.0))
			image.set_pixel(x, y, Color(lerpf(near, far, fmod(spoke, 1.0)), 0, 0))
	return ImageTexture.create_from_image(image)


func _sheet(path: String) -> Texture2D:
	var image := Image.load_from_file(path)
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


func _build_stage() -> void:
	_view = SubViewport.new()
	_view.size = Vector2i(900, 1100)
	_view.msaa_3d = Viewport.MSAA_4X
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_view.own_world_3d = true
	add_child(_view)
	RenderingServer.sub_surface_scattering_set_quality(RenderingServer.SUB_SURFACE_SCATTERING_QUALITY_HIGH)
	RenderingServer.directional_shadow_atlas_set_size(8192, false)
	RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_ULTRA)
	var sky := ProceduralSkyMaterial.new()
	sky.sky_top_color = Color(0.60, 0.63, 0.68)
	sky.sky_horizon_color = Color(0.76, 0.765, 0.77)
	sky.ground_bottom_color = Color(0.16, 0.15, 0.14)
	sky.ground_horizon_color = sky.sky_horizon_color
	sky.energy_multiplier = 0.5
	var env := Environment.new()
	env.sky = Sky.new()
	env.sky.sky_material = sky
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.13, 0.135, 0.15)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.6
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.0
	env.ssao_enabled = true
	env.ssao_radius = 0.02
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.12
	env.adjustment_saturation = 1.15
	var world := WorldEnvironment.new()
	world.environment = env
	_view.add_child(world)
	var key: PackedFloat64Array = _opt.get("key", "-28,42").split_floats(",")
	_sun(Vector3(key[0], key[1], 0), Color(1.0, 0.95, 0.88), 1.9, true)
	_sun(Vector3(-20, 200, 0), Color(0.75, 0.85, 1.0), 1.1, true)
	_camera = Camera3D.new()
	_camera.fov = 22.0
	_camera.near = 0.02
	_view.add_child(_camera)
	_frame(0.0)


func _sun(turn: Vector3, colour: Color, energy: float, shadow: bool) -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = turn
	sun.light_color = colour
	sun.light_energy = energy
	sun.shadow_enabled = shadow
	sun.directional_shadow_max_distance = 4.0
	sun.shadow_blur = 3.0
	sun.shadow_bias = 0.015
	sun.shadow_normal_bias = 0.4
	if not shadow:
		sun.light_specular = 0.3
	_view.add_child(sun)


## Turns the camera round the head by [param degrees] to its left; [param tall] is the height in view, in metres.
func _frame(degrees: float, tall: float = 0.275, at: Vector3 = Vector3(0, 0.03, 0.0)) -> void:
	var away := tall * 0.5 / tan(deg_to_rad(11.0))
	var from := Vector3(sin(deg_to_rad(degrees)), 0.02, cos(deg_to_rad(degrees))) * away
	_camera.look_at_from_position(at + from, at)


func _wait(frames: int) -> void:
	for i in frames:
		await get_tree().process_frame


func _shot(file: String) -> void:
	await RenderingServer.frame_post_draw
	_view.get_texture().get_image().save_png(_out + "/" + file + ".png")


func _hold(shapes: Dictionary) -> void:
	for mesh: MeshInstance3D in _head.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh is not ArrayMesh:
			continue
		for i in mesh.mesh.get_blend_shape_count():
			mesh.set_blend_shape_value(i, shapes.get(String(mesh.mesh.get_blend_shape_name(i)), 0.0))


func _holds(names: PackedStringArray) -> void:
	_face.set_process(false)
	var views := {
		"mouth": [20.0, 0.11, Vector3(0, -0.035, 0.07)],
		"eye": [20.0, 0.055, Vector3(0.034, 0.044, 0.07)],
		"eye_r": [-20.0, 0.055, Vector3(-0.034, 0.044, 0.07)],
		"eye_side": [75.0, 0.055, Vector3(0.034, 0.044, 0.065)],
	}
	var closes: PackedStringArray = str(_opt.get("close", "")).split(",")
	for name in names:
		var shapes := {}
		for part in name.split("+"):
			shapes[part.get_slice(":", 0)] = float(part.get_slice(":", 1)) if ":" in part else 1.0
		_hold(shapes)
		for close in closes:
			if views.has(close):
				_frame.callv(views[close])
			await _wait(3)
			await _shot("h_" + name.replace(":", "_") + ("_" + close if closes.size() > 1 else ""))
	_face.set_process(true)


func _look() -> void:
	if FileAccess.file_exists(_dir + "/hair.glb"):
		for turn: float in [0.0, 40.0, 90.0, 180.0, -90.0]:
			_frame(turn, 0.36, Vector3(0, 0.02, -0.01))
			await _wait(4)
			await _shot("hair_%d" % turn)
	for view: Array in [["front", 0.0, 0.275, Vector3(0, 0.03, 0)], ["side", 35.0, 0.275, Vector3(0, 0.03, 0)],
			["cheek", 20.0, 0.12, Vector3(0.02, 0.02, 0.06)], ["eye", 0.0, 0.045, Vector3(0.034, 0.044, 0.07)],
			["eye_side", 35.0, 0.045, Vector3(0.034, 0.044, 0.07)]]:
		_frame(view[1], view[2], view[3])
		await _wait(4)
		await _shot("look_" + view[0])


func _stills() -> void:
	for x: StringName in [&"neutral", &"smile", &"frown", &"angry", &"surprised", &"wary"]:
		_face.express(x, 1.0, 0.0)
		await _wait(20)
		await _shot("x_" + x)
	_face.express(&"neutral", 1.0, 0.0)
	await _wait(20)
	for d: float in [35.0, 90.0]:
		_frame(d)
		await _wait(3)
		await _shot("turn_%d" % d)
	_frame(0.0, 0.10, Vector3(0.033, 0.042, 0.06))
	await _wait(3)
	await _shot("eye")
	_frame(0.0)
	_face.set_process(false)
	for v: String in ["viseme_aa", "viseme_E", "viseme_O", "viseme_U", "viseme_PP", "viseme_FF", "viseme_SS", "viseme_CH", "jawOpen"]:
		_hold({v: 1.0})
		await _wait(3)
		await _shot("v_" + v.trim_prefix("viseme_"))
	_hold({"eyeBlinkLeft": 1.0, "eyeBlinkRight": 1.0})
	await _wait(3)
	await _shot("v_blink")
	_hold({})
	_face.set_process(true)


## Says a recorded line (--voice=LINE.tres, baked without its sound: the film
## runs on frames, not on the speakers), with the face changing as it goes.
func _voice_film() -> void:
	seed(4)
	var line: VoicedLine = load(_opt["voice"])
	_face.blinks = true
	_face.blink_every_min = 1.6
	_face.blink_every_max = 3.0
	_face.express(&"surprised", 1.0, 0.0)
	var last := int(line.length() * 30.0) + 45
	for i in last:
		var t := i / 30.0
		match i:
			15: _face.talk("", line)
			30: _face.express(&"smile", 0.8, 0.5)
			125: _face.express(&"wary", 0.9, 0.5)
			_ when i == last - 45: _face.express(&"smile", 1.0, 0.5)
		_head.rotation_degrees = Vector3(1.2 * sin(t * 1.7), 5.0 * sin(t * 0.6), 1.0 * sin(t * 1.1))
		_frame(14.0)
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		_view.get_texture().get_image().save_jpg("%s/f_%03d.jpg" % [_out, i], 0.97)


func _film() -> void:
	seed(4)
	_face.blinks = true
	_face.blink_every_min = 1.6
	_face.blink_every_max = 3.0
	for i in 330:
		var t := i / 30.0
		match i:
			12: _face.talk(LINE)
			20: _face.express(&"wary", 0.6, 0.4)
			95: _face.express(&"smile", 0.6, 0.5)
			165: _face.express(&"neutral", 1.0, 0.4)
			180: _face.express(&"smile", 1.0, 0.4)
			215: _face.express(&"angry", 1.0, 0.4)
			250: _face.express(&"surprised", 1.0, 0.3)
			285: _face.express(&"neutral", 1.0, 0.5)
		_head.rotation_degrees = Vector3(1.2 * sin(t * 1.7), 5.0 * sin(t * 0.6), 1.0 * sin(t * 1.1))
		_frame(14.0)
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		_view.get_texture().get_image().save_jpg("%s/f_%03d.jpg" % [_out, i], 0.97)


## Quick turns, a nod and a tilt, to judge the hair by.
func _swing_film() -> void:
	seed(4)
	_face.blinks = true
	var tick := [0]
	var pose := func() -> void:
		var t: float = tick[0] / float(Engine.physics_ticks_per_second)
		tick[0] += 1
		var turn := 0.0
		for step: Array in [[0.8, 0.45, 38.0], [2.2, 0.55, -76.0], [3.8, 0.45, 38.0]]:
			turn += step[2] * smoothstep(0.0, 1.0, (t - step[0]) / step[1])
		var nod := 14.0 * sin(TAU * 1.1 * (t - 5.2)) * smoothstep(5.2, 5.5, t) * (1.0 - smoothstep(6.6, 7.0, t))
		var tilt := 16.0 * (smoothstep(7.4, 8.0, t) - smoothstep(9.2, 9.8, t))
		_head.rotation_degrees = Vector3(nod, turn, tilt)
	get_tree().physics_frame.connect(pose)
	for i in 330:
		_frame(float(_opt.get("angle", "14")), 0.42)
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		_view.get_texture().get_image().save_jpg("%s/f_%03d.jpg" % [_out, i], 0.95)
	get_tree().physics_frame.disconnect(pose)
