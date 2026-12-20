extends Control
## Body lab, version 1: one dressed body-lab body with its face on sliders. Not part of the game; it changes no file of the body.
##   godot --path . res://tools/body_lab/lab/body_lab.tscn                                  the lab
##   ... -- --stills=DIR [--only=male] [--faces=zero,Jaw width=1,random] [--seed=1]          pictures for checking, then quits
##   ... -- --check                                                    sliders at zero leave the body as it was; save and load agree
## The slider shapes come from export_shapes.py (one file per body beside this script). They are added to the body as extra
## blend shapes, so the base mesh is untouched and every slider at zero is the plain body.

const Look := preload("res://tools/body_lab/godot/body_look.gd")
const Helpers := preload("res://tools/body_lab/godot/body_helpers.gd")
const DATA := "res://reports/body_lab/godot/"
const SHAPES := "res://tools/body_lab/lab/%s_shapes.bin"
const SAVES := "res://reports/body_lab/lab/characters/"
const TONES := ["light"]                         ## only tones painted on all four sheets
const EYES := ["brown", "hazel", "blue", "green"]
const HAIR_COLOUR := {male = Color(0.17, 0.10, 0.062), female = Color(0.15, 0.085, 0.055)}
const SKIN_PARTS := ["head", "torso", "arms", "legs", "mouth"]
const HAIR_PARTS := ["Brows", "BrowShade", "Lashes"]
const SPREAD := 0.35                             ## "Randomise": most faces within this, none past twice it
const FOV := 22.0

var settings := {body = "male", tone = "light", eye = "hazel", face = {}}
var _names: Array = []                           # slider names, in file order
var _first := {}                                 # mesh -> index of its first slider shape
var _carriers: Array[MeshInstance3D] = []        # the body and its brows, brow shade and lashes
var _root: Node3D
var _skeleton: Skeleton3D
var _mesh: MeshInstance3D
var _view: SubViewport
var _camera: Camera3D
var _panel: VBoxContainer
var _sliders := {}                               # name -> HSlider
var _pickers := {}                               # "body", "tone", "eye" -> OptionButton
var _note: Label
var _files: FileDialog
var _quiet := false                              # set while code moves the controls
var _yaw := 0.35
var _pitch := 0.05
var _distance := 5.0
var _target := Vector3(0, 0.9, 0)
var _face_aim := Vector3(0, 1.6, 0)
var _face_dir := Vector3(0, 0, 1)
var _top := 1.8


func _ready() -> void:
	var opt := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		opt[kv[0]] = kv[1] if kv.size() > 1 else "1"
	_build_ui()
	if opt.has("stills"):
		await _stills(opt)
		get_tree().quit()
	elif opt.has("check"):
		await _check()
		get_tree().quit()
	else:
		await _load_body("male")
		_frame_body()


# ---------------------------------------------------------------------------------------------------- the body

## Load one body as the body stage does, put the skin, eyes, brows and lashes on, and add the slider shapes.
func _load_body(body: String) -> void:
	if _root:
		_root.free()
	_carriers.clear()
	_first.clear()
	settings.body = body
	if not settings.eye in EYES or settings.get("_auto_eye", true):
		settings.eye = "hazel" if body == "male" else "brown"
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	const MAKE_TANGENTS := 8
	if doc.append_from_file(ProjectSettings.globalize_path(DATA + body + ".glb"), state, MAKE_TANGENTS) != OK:
		_say("Could not read %s.glb" % body)
		return
	_root = doc.generate_scene(state)
	_view.add_child(_root)
	_skeleton = _root.find_children("*", "Skeleton3D", true, false)[0]
	_mesh = _root.find_children("*", "MeshInstance3D", true, false)[0]
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DATA + body + ".json"))
	_skeleton.motion_scale = data.hips
	Look.dress(_mesh, body, settings.tone, settings.eye)
	Look.add_hair(_skeleton, body, HAIR_COLOUR[body])
	var shapes := _read_shapes(body)
	var problem := _matches(shapes) if not shapes.is_empty() else "No slider file for %s: run tools/body_lab/lab/export_shapes.py" % body
	if problem.is_empty():
		_names = shapes.head.sliders.map(func(s: Array) -> String: return s[1])
		_carry(_mesh, shapes, func(i: int) -> String: return _mesh.mesh.surface_get_material(i).resource_name)
		for part: MeshInstance3D in _skeleton.get_node("FaceHair").get_children():
			if part.name in HAIR_PARTS:
				_carry(part, shapes, func(_i: int) -> String: return str(part.name))
	else:
		_names = []
		_say(problem)
	var helpers := Helpers.new()                 # after the new mesh is in, so it finds the correction shapes on it
	_skeleton.add_child(helpers)
	helpers.setup(data, _mesh)
	_pose()
	await get_tree().process_frame
	_find_views()
	_fill_sliders(shapes.head.sliders if problem.is_empty() else [])
	_apply()


## The idle clip's first frame, held, so the stills and the lab show the same stance.
func _pose() -> void:
	var player := AnimationPlayer.new()
	_root.add_child(player)
	var source: AnimationLibrary = load("res://assets/locomotion_animations.tres")
	var anim: Animation = source.get_animation("idle").duplicate()
	for t in range(anim.get_track_count() - 1, -1, -1):
		var bone := anim.track_get_path(t).get_concatenated_subnames()
		if _skeleton.find_bone(bone) < 0 or anim.track_get_type(t) == Animation.TYPE_SCALE_3D:
			anim.remove_track(t)
		else:
			anim.track_set_path(t, NodePath(str(_root.get_path_to(_skeleton)) + ":" + bone))
	var library := AnimationLibrary.new()
	library.add_animation("idle", anim)
	player.add_animation_library("", library)
	player.play("idle")
	player.seek(0.0, true)
	player.pause()
	var hips: Vector3 = _skeleton.get_bone_pose_position(_skeleton.find_bone("Hips"))
	_root.position = Vector3(-hips.x, 0, -hips.z)


func _find_views() -> void:
	var bone := _skeleton.find_bone("Head")
	var head: Transform3D = _root.transform * _skeleton.get_bone_global_pose(bone) * _skeleton.get_bone_global_rest(bone).affine_inverse()
	var eye := Look.eye_middle(_mesh)
	_face_aim = head * (Vector3(0, eye.y, eye.z) - Vector3(0, 0.03, 0.04))
	_face_dir = head.basis * Vector3(0, 0.03, 1)
	_top = eye.y + 0.13


# ---------------------------------------------------------------------------------------------------- slider shapes

## {head, sliders: [{part: [points, moves, turns]}], uv: {part: sheet positions}}, or {} when there is no file.
func _read_shapes(body: String) -> Dictionary:
	if not FileAccess.file_exists(SHAPES % body):
		return {}
	var bytes := FileAccess.get_file_as_bytes(SHAPES % body)
	var n := bytes.decode_u32(0)
	var head: Dictionary = JSON.parse_string(bytes.slice(4, 4 + n).get_string_from_utf8())
	var at := 4 + n
	var sliders := []
	for s in head.sliders.size():
		var one := {}
		for p in head.parts.size():
			var c: int = head.counts[s][p]
			one[head.parts[p][0]] = [bytes.slice(at, at + 4 * c).to_int32_array(), bytes.slice(at + 4 * c, at + 16 * c).to_float32_array(),
					bytes.slice(at + 16 * c, at + 28 * c).to_float32_array()]
			at += 28 * c
		sliders.append(one)
	var uv := {}
	for p: Array in head.parts:
		if p[0] in SKIN_PARTS:
			uv[p[0]] = bytes.slice(at, at + 8 * int(p[1])).to_float32_array()
			at += 8 * int(p[1])
	return {head = head, sliders = sliders, uv = uv}


## Empty when the slider file fits this body point for point; otherwise what is wrong.
func _matches(shapes: Dictionary) -> String:
	var counts := {}
	for p: Array in shapes.head.parts:
		counts[p[0]] = int(p[1])
	var seen := {}
	for i in _mesh.mesh.get_surface_count():
		var part: String = _mesh.mesh.surface_get_material(i).resource_name
		var arrays := _mesh.mesh.surface_get_arrays(i)
		seen[part] = true
		if counts.has(part) and (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() != counts[part]:
			return "The body's %s has %d points, the slider file %d: run export_shapes.py again" % [part, (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size(), counts[part]]
		if shapes.uv.has(part):
			var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
			var want: PackedFloat32Array = shapes.uv[part]
			for k in uv.size():
				if absf(uv[k].x - want[2 * k]) > 1e-5 or absf(uv[k].y - want[2 * k + 1]) > 1e-5:
					return "The body's %s points are in another order than the slider file: run export_shapes.py again" % part
	for part: String in counts:
		if not seen.has(part) and not part in HAIR_PARTS:
			return "The body has no part called " + part
	for part: MeshInstance3D in _skeleton.get_node("FaceHair").get_children():
		if counts.has(str(part.name)) and (part.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() != counts[str(part.name)]:
			return "The %s have another number of points than the slider file: run export_shapes.py again" % part.name
	return ""


## Give a mesh one extra blend shape per slider (its existing ones and its surfaces are copied as they are).
func _carry(holder: MeshInstance3D, shapes: Dictionary, part_of: Callable) -> void:
	var old: ArrayMesh = holder.mesh
	var new := ArrayMesh.new()
	new.blend_shape_mode = old.blend_shape_mode
	var relative := old.blend_shape_mode == Mesh.BLEND_SHAPE_MODE_RELATIVE
	for j in old.get_blend_shape_count():
		new.add_blend_shape(old.get_blend_shape_name(j))
	_first[holder] = old.get_blend_shape_count()
	for name: String in _names:
		new.add_blend_shape("lab " + name)
	for i in old.get_surface_count():
		var arrays := old.surface_get_arrays(i)
		var stack := old.surface_get_blend_shape_arrays(i)
		var base: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var part: String = part_of.call(i)
		for s in _names.size():
			var v := PackedVector3Array()
			var n := PackedVector3Array()
			if relative:
				v.resize(base.size())
				n.resize(base.size())
			else:
				v = base.duplicate()
				n = normals.duplicate()
			var got: Array = shapes.sliders[s].get(part, [])
			if not got.is_empty():
				var idx: PackedInt32Array = got[0]
				var move: PackedFloat32Array = got[1]
				var turn: PackedFloat32Array = got[2]
				for k in idx.size():
					v[idx[k]] += Vector3(move[3 * k], move[3 * k + 1], move[3 * k + 2])
					n[idx[k]] += Vector3(turn[3 * k], turn[3 * k + 1], turn[3 * k + 2])
			var shape := []
			shape.resize(Mesh.ARRAY_MAX)
			shape[Mesh.ARRAY_VERTEX] = v
			shape[Mesh.ARRAY_NORMAL] = n
			if arrays[Mesh.ARRAY_TANGENT] != null:
				var t: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT]
				if relative:
					t = PackedFloat32Array()
					t.resize((arrays[Mesh.ARRAY_TANGENT] as PackedFloat32Array).size())
				shape[Mesh.ARRAY_TANGENT] = t
			stack.append(shape)
		# packed (compressed) points cannot carry blend shapes: the brows and lashes come packed, so they are unpacked
		new.add_surface_from_arrays(old.surface_get_primitive_type(i), arrays, stack, {}, old.surface_get_format(i) & ~Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES)
		# rebuilding packs the surface directions again, a hair off the file's; put back the body's own packed points instead
		if new.surface_get_format(i) == old.surface_get_format(i):
			new.surface_update_vertex_region(i, 0, RenderingServer.mesh_get_surface(old.get_rid(), i).vertex_data)
		else:
			print("[lab] ", holder.name, " surface ", i, " format ", old.surface_get_format(i), " -> ", new.surface_get_format(i))
		new.surface_set_material(i, old.surface_get_material(i))
		new.surface_set_name(i, old.surface_get_name(i))
	var overrides := []
	for i in old.get_surface_count():
		overrides.append(holder.get_surface_override_material(i))
	holder.mesh = new
	for i in overrides.size():
		holder.set_surface_override_material(i, overrides[i])
	_carriers.append(holder)


## Put the settings on the body.
func _apply() -> void:
	for s in _names.size():
		var w: float = settings.face.get(_names[s], 0.0)
		for m in _carriers:
			m.set_blend_shape_value(_first[m] + s, w)


# ---------------------------------------------------------------------------------------------------- settings

func reset() -> void:
	settings.face = {}
	_show_settings()
	_apply()


func randomise(rng: RandomNumberGenerator) -> void:
	settings.face = {}
	for name: String in _names:
		settings.face[name] = snappedf(clampf(rng.randfn(0.0, SPREAD), -2 * SPREAD, 2 * SPREAD), 0.01)
	_show_settings()
	_apply()


## Only the settings, never the mesh.
func save_to(path: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify({body = settings.body, tone = settings.tone, eye = settings.eye, face = settings.face}, "\t"))
	f.close()


func load_from(path: String) -> void:
	var got: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not got is Dictionary:
		_say("Not a character file: " + path)
		return
	var face := {}
	for name: String in (got as Dictionary).get("face", {}):      # names this version lacks are kept, so saving again loses nothing
		face[name] = float(got.face[name])
	settings.tone = got.get("tone", "light") if got.get("tone", "light") in TONES else "light"
	settings.eye = got.get("eye", settings.eye)
	settings._auto_eye = false
	if got.get("body", settings.body) != settings.body or _carriers.is_empty():
		await _load_body(got.get("body", "male"))
	else:
		Look.dress(_mesh, settings.body, settings.tone, settings.eye)
	settings.face = face
	_show_settings()
	_apply()


# ---------------------------------------------------------------------------------------------------- the panel

func _build_ui() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(row)
	var side := PanelContainer.new()
	side.custom_minimum_size.x = 360
	row.add_child(side)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	side.add_child(scroll)
	_panel = VBoxContainer.new()
	_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_panel)

	_pickers.body = _picker("Body", ["male", "female"], func(v: String) -> void:
		settings._auto_eye = true
		await _load_body(v)
		_frame_face())
	_pickers.tone = _picker("Skin tone", TONES, func(v: String) -> void:
		settings.tone = v
		Look.dress(_mesh, settings.body, v, settings.eye))
	_pickers.eye = _picker("Eye colour", EYES, func(v: String) -> void:
		settings.eye = v
		settings._auto_eye = false
		Look.dress(_mesh, settings.body, settings.tone, v))
	_buttons([["Reset", reset], ["Randomise", func() -> void: randomise(RandomNumberGenerator.new())]])
	_buttons([["Save", func() -> void: _ask(FileDialog.FILE_MODE_SAVE_FILE)], ["Load", func() -> void: _ask(FileDialog.FILE_MODE_OPEN_FILE)]])
	_buttons([["Face", _frame_face], ["Whole body", _frame_body]])
	_note = Label.new()
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note.text = "Drag to turn, right-drag to move, wheel to zoom."
	_panel.add_child(_note)

	var holder := SubViewportContainer.new()
	holder.stretch = true
	holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	holder.gui_input.connect(_orbit)
	row.add_child(holder)
	_view = SubViewport.new()
	_view.own_world_3d = true
	_view.msaa_3d = Viewport.MSAA_4X
	_view.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
	holder.add_child(_view)
	_stage()

	_files = FileDialog.new()
	_files.access = FileDialog.ACCESS_FILESYSTEM
	_files.filters = PackedStringArray(["*.json ; Character settings"])
	_files.size = Vector2i(800, 520)
	_files.file_selected.connect(func(path: String) -> void:
		if _files.file_mode == FileDialog.FILE_MODE_SAVE_FILE:
			save_to(path)
			_say("Saved " + path.get_file())
		else:
			await load_from(path)
			_say("Loaded " + path.get_file()))
	add_child(_files)


func _picker(label: String, values: Array, picked: Callable) -> OptionButton:
	var line := HBoxContainer.new()
	var name := Label.new()
	name.text = label
	name.custom_minimum_size.x = 110
	line.add_child(name)
	var box := OptionButton.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for v: String in values:
		box.add_item(v)
	box.item_selected.connect(func(i: int) -> void:
		if not _quiet:
			picked.call(box.get_item_text(i)))
	line.add_child(box)
	_panel.add_child(line)
	return box


func _buttons(list: Array) -> void:
	var line := HBoxContainer.new()
	for b: Array in list:
		var button := Button.new()
		button.text = b[0]
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(b[1])
		line.add_child(button)
	_panel.add_child(line)


func _fill_sliders(list: Array) -> void:
	for n in _panel.get_children():
		if n.has_meta("slider_row"):
			n.free()
	_sliders.clear()
	var group := ""
	for s: Array in list:
		if s[0] != group:
			group = s[0]
			var title := Label.new()
			title.text = group
			title.add_theme_font_size_override("font_size", 17)
			title.set_meta("slider_row", true)
			_panel.add_child(title)
		var line := HBoxContainer.new()
		line.set_meta("slider_row", true)
		var name := Label.new()
		name.text = s[1]
		name.custom_minimum_size.x = 140
		line.add_child(name)
		var slider := HSlider.new()
		slider.min_value = -1.0
		slider.max_value = 1.0
		slider.step = 0.01
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var shown := Label.new()
		shown.custom_minimum_size.x = 44
		shown.text = "0"
		slider.value_changed.connect(func(v: float) -> void:
			shown.text = "%.2f" % v
			if not _quiet:
				if is_zero_approx(v):
					settings.face.erase(s[1])
				else:
					settings.face[s[1]] = v
				_apply())
		line.add_child(slider)
		line.add_child(shown)
		_panel.add_child(line)
		_sliders[s[1]] = slider
	_show_settings()


func _show_settings() -> void:
	_quiet = true
	for name: String in _sliders:
		_sliders[name].value = settings.face.get(name, 0.0)
	for key: String in _pickers:
		var box: OptionButton = _pickers[key]
		for i in box.item_count:
			if box.get_item_text(i) == settings[key]:
				box.select(i)
	_quiet = false


func _ask(mode: FileDialog.FileMode) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SAVES))
	_files.file_mode = mode
	_files.current_dir = ProjectSettings.globalize_path(SAVES)
	if mode == FileDialog.FILE_MODE_SAVE_FILE:
		_files.current_file = settings.body + ".json"
	_files.popup_centered()


func _say(text: String) -> void:
	print("[lab] ", text)
	if _note:
		_note.text = text


# ---------------------------------------------------------------------------------------------------- stage and camera

func _stage() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.62, 0.65, 0.69)
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.ssao_enabled = true
	var paint := ProceduralSkyMaterial.new()           # the body stage's soft light, as its stills use it
	paint.sky_top_color = Color(0.60, 0.63, 0.68)
	paint.sky_horizon_color = Color(0.76, 0.765, 0.77)
	paint.ground_bottom_color = Color(0.16, 0.15, 0.14)
	paint.ground_horizon_color = paint.sky_horizon_color
	paint.sky_curve = 0.6
	paint.ground_curve = 0.6
	paint.energy_multiplier = 0.5
	env.sky = Sky.new()
	env.sky.sky_material = paint
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.ambient_light_energy = 0.5
	env.tonemap_exposure = 0.85
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.12
	env.adjustment_saturation = 1.15
	RenderingServer.sub_surface_scattering_set_quality(RenderingServer.SUB_SURFACE_SCATTERING_QUALITY_HIGH)
	RenderingServer.directional_shadow_atlas_set_size(8192, false)
	RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_ULTRA)
	var we := WorldEnvironment.new()
	we.environment = env
	_view.add_child(we)
	for l: Array in [[Vector3(-42, 66, 0), 1.5, true], [Vector3(-20, -140, 0), 0.6, false]]:
		var sun := DirectionalLight3D.new()
		sun.rotation_degrees = l[0]
		sun.light_energy = l[1]
		sun.shadow_enabled = l[2]
		sun.directional_shadow_max_distance = 6.0
		if l[2]:
			sun.light_color = Color(1.0, 0.95, 0.88)
			sun.shadow_blur = 3.0
			sun.shadow_bias = 0.04
			sun.shadow_normal_bias = 1.2
		else:
			sun.light_specular = 0.15
		_view.add_child(sun)
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(30, 30)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.42, 0.44, 0.47)
	plane.material = mat
	floor_mesh.mesh = plane
	_view.add_child(floor_mesh)
	_camera = Camera3D.new()
	_camera.fov = FOV
	_camera.near = 0.02
	_view.add_child(_camera)


func _orbit(e: InputEvent) -> void:
	if e is InputEventMouseMotion:
		var m := e as InputEventMouseMotion
		if m.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_yaw -= m.relative.x * 0.008
			_pitch = clampf(_pitch + m.relative.y * 0.006, -1.2, 1.2)
		elif m.button_mask & (MOUSE_BUTTON_MASK_RIGHT | MOUSE_BUTTON_MASK_MIDDLE):
			var b := _camera.global_basis
			_target += (-b.x * m.relative.x + b.y * m.relative.y) * _distance * 0.0012
		else:
			return
		_place_camera()
	elif e is InputEventMouseButton and e.pressed:
		var k := (e as InputEventMouseButton).button_index
		if k == MOUSE_BUTTON_WHEEL_UP or k == MOUSE_BUTTON_WHEEL_DOWN:
			_distance = clampf(_distance * (0.9 if k == MOUSE_BUTTON_WHEEL_UP else 1.1), 0.15, 8.0)
			_place_camera()


func _place_camera() -> void:
	_camera.position = _target + Basis.from_euler(Vector3(-_pitch, _yaw, 0)) * Vector3(0, 0, _distance)
	_camera.look_at(_target)


func _frame_face() -> void:
	_frame(_face_aim, _face_dir, 0.32)


func _frame_body() -> void:
	_frame(Vector3(0, _top * 0.5, 0), Vector3(0.35, 0.05, 1), _top * 1.1)


## Look at a point from a side, close enough that a picture is the given number of metres tall.
func _frame(aim: Vector3, from: Vector3, tall: float) -> void:
	from = from.normalized()
	_target = aim
	_yaw = atan2(from.x, from.z)
	_pitch = asin(clampf(from.y, -1, 1))
	_distance = tall * 0.5 / tan(deg_to_rad(FOV * 0.5))
	_place_camera()


# ---------------------------------------------------------------------------------------------------- checks

## Pictures: for each body, a face picture (front and three-quarter) per face asked for, and one whole body.
##   --faces=zero,Jaw width=1,Jaw width=-1,random,random,random
func _stills(opt: Dictionary) -> void:
	var holder: SubViewportContainer = _view.get_parent()
	holder.stretch = false
	_view.size = Vector2i(560, 560)
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	DirAccess.make_dir_recursive_absolute(opt.stills)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(opt.get("seed", "1"))
	for body: String in opt.get("only", "male,female").split(","):
		await _load_body(body)
		var faces: PackedStringArray = opt.get("faces", "zero,random,random,random").split(",")
		for f in faces.size():
			var spec := faces[f]
			if spec == "random":
				randomise(rng)
			else:
				reset()
				if "=" in spec:
					settings.face[spec.get_slice("=", 0)] = float(spec.get_slice("=", 1))
					_apply()
			var tag := "%s_%02d_%s" % [body, f, spec.replace(" ", "_").replace("=", "")]
			for v: Array in [["front", Vector3(0, 0.03, 1)], ["side", Vector3(0.75, 0.05, 1)]]:
				_frame(_face_aim, Basis.from_euler(Vector3(0, atan2(_face_dir.x, _face_dir.z), 0)) * (v[1] as Vector3), 0.30)
				await _shoot("%s/%s_%s.png" % [opt.stills, tag, v[0]])
			if spec == "random":
				save_to("%s/%s.json" % [opt.stills, tag])
		reset()
		_frame_body()
		await _shoot("%s/%s_body.png" % [opt.stills, body])
		print("[stills] ", body)


func _shoot(path: String) -> void:
	for i in 6:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_view.get_texture().get_image().save_png(path)


## Numbers, no pictures: the body with every slider at zero is the plain body, each slider shape is what the file says,
## and a saved character loads back to the same settings.
func _check() -> void:
	var bad := 0
	for body: String in ["male", "female"]:
		await _load_body(body)
		reset()
		if _carriers.is_empty():
			print("[check] FAIL ", body, ": no slider shapes")
			bad += 1
			continue
		# the plain body, read again from the same file
		var doc := GLTFDocument.new()
		var state := GLTFState.new()
		doc.append_from_file(ProjectSettings.globalize_path(DATA + body + ".glb"), state, 8)
		var plain_root := doc.generate_scene(state)
		var plain: ArrayMesh = (plain_root.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).mesh
		var lab: ArrayMesh = _mesh.mesh
		var differ := 0
		var shape_turn := 0.0                       # the correction shapes' directions are packed again: how far off
		for i in plain.get_surface_count():
			var a := plain.surface_get_arrays(i)
			var b := lab.surface_get_arrays(i)
			for k in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TANGENT, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS, Mesh.ARRAY_INDEX, Mesh.ARRAY_COLOR]:
				if a[k] != b[k]:
					var gap := 0.0
					if a[k] is PackedVector3Array:
						for q in (a[k] as PackedVector3Array).size():
							gap = maxf(gap, (a[k][q] - b[k][q]).length())
					elif a[k] is PackedFloat32Array:
						for q in (a[k] as PackedFloat32Array).size():
							gap = maxf(gap, absf(a[k][q] - b[k][q]))
					differ += 1
					if i < 2:
						print("[check] ", body, " surface ", i, " array ", k, " differs by up to ", gap, " format ", plain.surface_get_format(i), " ", lab.surface_get_format(i))
			var ra := RenderingServer.mesh_get_surface(plain.get_rid(), i)
			var rb := RenderingServer.mesh_get_surface(lab.get_rid(), i)
			for key: String in ["vertex_data", "attribute_data", "skin_data", "index_data"]:
				if ra.get(key) != rb.get(key):
					differ += 1
					print("[check] ", body, " surface ", i, " ", key, " differs")
			var pa := plain.surface_get_blend_shape_arrays(i)
			var pb := lab.surface_get_blend_shape_arrays(i)
			for j in pa.size():
				if pa[j][Mesh.ARRAY_VERTEX] != pb[j][Mesh.ARRAY_VERTEX]:
					differ += 1
				var na: PackedVector3Array = pa[j][Mesh.ARRAY_NORMAL]
				var nb: PackedVector3Array = pb[j][Mesh.ARRAY_NORMAL]
				for q in na.size():
					shape_turn = maxf(shape_turn, (na[q] - nb[q]).length())
		plain_root.free()
		# a lab shape on the body against the file, and nothing switched on at zero
		var weights := 0.0
		for m in _carriers:
			for s in _names.size():
				weights += absf(m.get_blend_shape_value(_first[m] + s))
		var shapes := _read_shapes(body)
		var furthest := 0.0
		for i in lab.get_surface_count():
			var part: String = lab.surface_get_material(i).resource_name
			var base: PackedVector3Array = lab.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]
			for s in _names.size():
				var got: Array = shapes.sliders[s].get(part, [])
				if got.is_empty():
					continue
				var v: PackedVector3Array = lab.surface_get_blend_shape_arrays(i)[_first[_mesh] + s][Mesh.ARRAY_VERTEX]
				for k in (got[0] as PackedInt32Array).size():
					var want := Vector3(got[1][3 * k], got[1][3 * k + 1], got[1][3 * k + 2])
					furthest = maxf(furthest, (v[got[0][k]] - base[got[0][k]] - want).length())
		var same := differ == 0 and weights == 0.0
		print("[check] %s %s: plain surfaces byte for byte and correction shapes unchanged (%d differences, their directions within %.5f), slider weights at zero sum %.1f; slider shapes within %.4f mm of the file" % [
				"PASS" if same and furthest < 1e-5 else "FAIL", body, differ, shape_turn, weights, furthest * 1000])
		bad += 0 if same and furthest < 1e-5 else 1
		# save and load
		var rng := RandomNumberGenerator.new()
		rng.seed = 7
		randomise(rng)
		var before: Dictionary = settings.face.duplicate()
		var weights_before := []
		for m in _carriers:
			for s in _names.size():
				weights_before.append(m.get_blend_shape_value(_first[m] + s))
		var path := OS.get_user_data_dir() + "/body_lab_check.json"
		save_to(path)
		reset()
		await load_from(path)
		var weights_after := []
		for m in _carriers:
			for s in _names.size():
				weights_after.append(m.get_blend_shape_value(_first[m] + s))
		var round_trip: bool = settings.body == body and before.size() == settings.face.size() and weights_before.size() == weights_after.size()
		for name: String in before:
			round_trip = round_trip and absf(before[name] - settings.face.get(name, 99.0)) < 1e-6
		for q in weights_before.size():
			round_trip = round_trip and absf(weights_before[q] - weights_after[q]) < 1e-6
		print("[check] %s %s: saved and loaded %d slider settings, the same face" % ["PASS" if round_trip else "FAIL", body, before.size()])
		bad += 0 if round_trip else 1
		DirAccess.remove_absolute(path)
	print("[check] ", "ALL PASS" if bad == 0 else "%d FAILED" % bad)
