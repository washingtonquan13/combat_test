extends Node3D
## The group film: the body-lab people as real units on the shelter's first floor. They stand side by side facing the camera,
## walk together, run and turn, then each does something of their own. Everything they do goes through the game: UnitDefinition,
## routes, locomotion, gaze, FaceDriver, sneaking, activities.
##
## godot --path . --fixed-fps 30 --position 1960,40 --resolution 1920x1080 --write-movie FILE.avi res://tools/body_lab/godot/cast_film.tscn --
##   --ids=m1,m2,m3,w4,w5,w6   who is in it, from left to right; default: everyone baked. An id may be given twice.
##   --voice=LINE.tres         a VoicedLine for one of the talkers; without it they talk without sound
##   --stills=DIR [--every=1]  also saves a small picture every so many seconds
##   --look=DIR                no film: each person's face, collar, hands and whole figure in the game's light, then quits
##   --cloth=DIR               no film: the clothes lit three ways, plain, plain with Godot's rim, and as they are
##   --off=boots               with --look: these garments are taken off first
##   --portraits [--far=1]     no film: takes each person's portrait into assets/characters/vitruvian/ID/portrait.res; the harpy's, from
##                             1.18 times as far, goes to assets/portraits/harpy.res by hand
##   --hair=DIR        no film: each head from the side and front while walking, then while running
##   --feet            no film: how far each person's soles go below the floor standing, walking, running and crouching
##   --memory                 no film: graphics memory with nobody, then one more person at a time
##   --cost                    no film: frame cost and graphics memory with nobody, one and all of them on screen
## "FILM from A to B" in the output gives the frames to keep; before A the game is still loading.

const MainRootScene: PackedScene = preload("res://MainRoot.tscn")
## Shelter Floor 1 as it was until it got its rooms (2026-12-30): one open hall, in the light the portraits were taken in.
const ROOM := "res://tools/body_lab/godot/cast_room.tscn"
const UNITS := "res://data/units/npcs/vitruvian_%s.tres"
const HOME := "res://assets/characters/vitruvian/"
const ORDER := ["m1", "w4", "m2", "w5", "m3", "w6"]
## Watches the others run: her braids fly about her face at that speed.
const STAYS_OUT_OF_THE_RUN := "w4"
## The shelter floor is a box 16 m by 12 m round the origin, stairs and elevator along its north wall (-Z).
const FLOOR := 0.5
const GAP := 0.85
## Shortest real time between two frames, in thousandths of a second.
const PACE := 33
const BOXING: Array[String] = ["Unarmed/Jab_Right", "Unarmed/Hook_Left", "Punch_Jab", "Unarmed/Jab_Right", "Punch_Cross", "Unarmed/Front_Kick"]

var _opt := {}
var _units: Array[Unit] = []
var _bystanders: Array[Unit] = []
var _place: Node
var _area: AreaDefinition # kept: once nobody holds it, it is read from disk again
var _camera: Camera3D
var _aim := Callable() # moves the camera every frame of a shot
var _shot_time := 0.0
var _black: ColorRect
var _since_still := 0.0
var _stills := 0
var _voice: VoicedLine
var _wood := StandardMaterial3D.new()
var _drawn_at := 0


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var p := a.trim_prefix("--").split("=")
		_opt[p[0]] = p[1] if p.size() > 1 else "1"
	add_child(MainRootScene.instantiate())
	_run.call_deferred()
	get_tree().create_timer(150.0).timeout.connect(get_tree().quit.bind(1))


func _run() -> void:
	await _enter_shelter()
	if _opt.has("memory"):
		await _memory()
		print("DONE")
		get_tree().quit()
		return
	await _bring_in(_ids())
	if _opt.has("cost"):
		await _cost()
	elif _opt.has("hair"):
		await _hair(_opt.hair)
	elif _opt.has("feet"):
		await _feet()
	elif _opt.has("check"):
		await _check(_opt.check)
	elif _opt.has("cloth"):
		await _cloth_compared()
	elif _opt.has("portraits"):
		await _portraits()
	elif _opt.has("look"):
		await _look()
	else:
		await _film()
	print("DONE")
	get_tree().quit()


func _ids() -> PackedStringArray:
	if _opt.has("ids"):
		return String(_opt.ids).split(",")
	var here := PackedStringArray()
	for id: String in ORDER:
		if ResourceLoader.exists(UNITS % id):
			here.append(id)
	return here


# --- setting up


## A new game started from the main menu, as a player would.
func _enter_shelter() -> void:
	await _seconds(1.0)
	get_tree().get_first_node_in_group("main_menu")._on_start_pressed()
	await _seconds(1.0)
	var creation: Node = get_tree().get_first_node_in_group("character_creation")
	creation._on_auto_fill_pressed()
	await _seconds(0.5)
	_area = AreaDatabase.find(&"shelter")
	_area.scene_path = ROOM
	creation.start_area = &"shelter"
	creation._on_confirm_pressed()
	await WorldManager.world_focused
	await _seconds(2.0)
	_place = WorldManager.spawn_parent()
	for unit: Node in _place.find_children("*", "CharacterBody3D", true, false):
		if unit is Unit:
			unit.visible = false
			_bystanders.append(unit)
			unit.global_position = Vector3(7.4 - 0.7 * _bystanders.size(), FLOOR, 5.5)
	var view: Viewport = _place.get_viewport()
	var game: Camera3D = view.get_camera_3d()
	for ui in get_tree().root.find_children("*", "CanvasLayer", true, false):
		ui.visible = false
	view.msaa_3d = Viewport.MSAA_4X
	_camera = Camera3D.new()
	_camera.environment = (game.environment if game.environment else game.get_world_3d().environment).duplicate()
	_camera.environment.tonemap_mode = Environment.TONE_MAPPER_AGX
	_camera.attributes = game.attributes
	_camera.near = 0.05
	_place.add_child(_camera)
	_lamp(Vector3(-3.0, 3.2, 3.4), Vector3(0.0, 1.2, -0.6), Color(1.0, 0.86, 0.7), 5.0)
	_lamp(Vector3(5.0, 3.2, 3.0), Vector3(1.0, 1.2, -0.6), Color(1.0, 0.9, 0.78), 2.5)
	_lamp(Vector3(0.0, 3.3, -4.6), Vector3(0.0, 1.4, 0.5), Color(1.0, 0.8, 0.6), 2.5)
	var over := CanvasLayer.new()
	over.layer = 100
	_black = ColorRect.new()
	_black.color = Color.BLACK
	_black.set_anchors_preset(Control.PRESET_FULL_RECT)
	_black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	over.add_child(_black)
	add_child(over)
	_black.modulate.a = 0.0


## Warm lamps, because the shelter's two bare bulbs leave faces dark.
func _lamp(at: Vector3, to: Vector3, colour: Color, energy: float) -> void:
	var lamp := SpotLight3D.new()
	_place.add_child(lamp)
	lamp.look_at_from_position(at, to)
	lamp.light_color = colour
	lamp.light_energy = energy
	lamp.shadow_blur = 1.5 # not light_size: shadows that soften with distance hang the RX 5700 XT
	lamp.spot_range = 13.0
	lamp.spot_angle = 60.0
	lamp.spot_attenuation = 0.8
	lamp.shadow_enabled = true


func _bring_in(ids: PackedStringArray) -> void:
	for id in ids:
		var file := ""
		for home: String in [UNITS, "res://data/units/npcs/%s.tres", "res://data/units/demons/%s.tres"]:
			if not file and ResourceLoader.exists(home % id):
				file = home % id
		var who: UnitDefinition = load(file)
		var unit: Unit = who.unit_scene.instantiate()
		unit.definition = who
		_place.add_child(unit)
		unit.faction = (load(UNITS % "m1") as UnitDefinition).faction # a demon would fight the others
		unit.strolling = true
		unit.global_position = _row(_units.size(), ids.size())
		unit.snap_face_direction(Vector3.BACK)
		_units.append(unit)
	await _seconds(1.0)


func _row(i: int, count: int) -> Vector3:
	return Vector3((i - (count - 1) / 2.0) * GAP, FLOOR, -1.0)


# --- the film


## Shows everybody near and far, and everything they will do, behind black, so that nothing is read from disk and no
## shader is built once the film runs.
func _warm_up() -> void:
	_mark("warm up")
	_black.modulate.a = 1.0
	_voice = load(_opt.voice) if _opt.has("voice") else null
	_wood.albedo_color = Color(0.23, 0.15, 0.09)
	_wood.roughness = 0.7
	var chair := _chair()
	for unit in _units:
		unit.gaze_at(_camera)
		_face(unit).express(&"smile", 0.6, 0.1)
		_shot(24.0, func(_t: float) -> void: _see(_eyes(unit) + Vector3(0.3, 0.0, 1.6), _eyes(unit)))
		await _seconds(0.4)
		_face(unit).express(&"neutral", 0.0, 0.1)
		unit.stop_gazing(0.0)
	for from: Vector3 in [Vector3(0, 2.2, 5.6), Vector3(7.5, 1.7, 1.6), Vector3(-6.5, 1.9, 2.2)]:
		_shot(46.0, func(_t: float) -> void: _see(from, Vector3(0, 1.4, -0.8)))
		await _seconds(0.5)
	chair.queue_free()
	_black.modulate.a = 0.0


## Shaders built so far, by any route.
func _built() -> int:
	var sum := 0
	for what in [RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_CANVAS, RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_MESH,
			RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SURFACE, RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_DRAW,
			RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SPECIALIZATION]:
		sum += RenderingServer.get_rendering_info(what)
	return sum


func _film() -> void:
	await _warm_up()
	var built := _built()
	var from := Engine.get_process_frames()
	await _line_up()
	await _walk_together()
	await _run_and_turn()
	await _own_things()
	print("FILM from %d to %d" % [from, Engine.get_process_frames()])
	print("%d shaders were built during the film, %d before it" % [_built() - built, built])


func _line_up() -> void:
	_mark("line up")
	var wide := (_units.size() - 1) * GAP
	for unit in _units:
		unit.gaze_at(_camera)
	_shot(40.0, func(t: float) -> void:
		_see(Vector3(0.0, FLOOR + 1.45, 3.9 - t * 0.12), Vector3(0.0, FLOOR + 0.95, -1.0)))
	await _seconds(3.5)
	# Along the faces, near enough to see eyes, each smiling as the camera comes past.
	var each := 1.45
	var length := each * _units.size()
	_shot(24.0, func(t: float) -> void:
		var x := lerpf(-wide / 2.0 - 0.2, wide / 2.0 + 0.2, clampf(t / length, 0.0, 1.0))
		_see(Vector3(x, FLOOR + 1.6, 0.75), Vector3(x, FLOOR + 1.52, -1.0)))
	for unit in _units:
		await _seconds(each * 0.35)
		_face(unit).express(&"smile", 0.6, 0.4)
		await _seconds(each * 0.65)
	for unit in _units:
		_face(unit).express(&"neutral", 0.0, 0.5)
		unit.stop_gazing(0.5)


## Two rows of three towards a camera that backs away from them.
func _walk_together() -> void:
	await _cut(func() -> void:
		for i in _units.size():
			_stand(_units[i], Vector3(-5.6 - 1.25 * (i / 3), FLOOR, -0.3 + (i % 3) * 1.05 + 0.3 * (i / 3)), Vector3.RIGHT))
	_mark("walk")
	for unit in _units:
		_send(unit, unit.global_position + Vector3.RIGHT * 9.6)
	_shot(34.0, func(_t: float) -> void:
		var ahead := -20.0
		for unit in _units:
			ahead = maxf(ahead, unit.global_position.x)
		_see(Vector3(minf(ahead + 3.0, 7.7), FLOOR + 1.45, 2.2), Vector3(ahead - 0.7, FLOOR + 1.05, 0.9)))
	await _all_still(9.0)


## A run across the room seen from the side, a turn at the far end and a run back towards the camera.
func _run_and_turn() -> void:
	var runners := _units.filter(func(u: Unit) -> bool: return _name_of(u) != STAYS_OUT_OF_THE_RUN)
	await _cut(func() -> void:
		for i in runners.size():
			_stand(runners[i], Vector3(5.6 - 1.1 * (i / 3), FLOOR, -1.6 + (i % 3) * 1.1 + 0.4 * (i / 3)), Vector3.LEFT)
		for unit in _units:
			if unit not in runners:
				_stand(unit, Vector3(-0.8, FLOOR, -3.4), Vector3(0.3, 0, 1))
				unit.gaze_at(runners[0]))
	_mark("run")
	for unit: Unit in runners:
		unit.strolling = false
		_send(unit, unit.global_position + Vector3.LEFT * 10.0)
	_shot(44.0, func(_t: float) -> void:
		var middle := _middle(runners)
		_see(Vector3(middle.x * 0.6, FLOOR + 1.3, 5.2), Vector3(middle.x, FLOOR + 0.95, -0.4)))
	await _all_still(6.0)
	_mark("turn and run back")
	for unit: Unit in runners:
		_send(unit, unit.global_position + Vector3.RIGHT * 9.0)
	await _seconds(0.7)
	_shot(38.0, func(_t: float) -> void: _see(Vector3(7.5, FLOOR + 1.2, 1.6), _middle(runners) + Vector3.UP * 1.0))
	await _all_still(6.0)
	for unit in _units:
		unit.stop_gazing(0.0)


## Everyone in the room at their own thing, then near to each of them.
func _own_things() -> void:
	var marks: Array[Vector3] = [Vector3(-3.6, 0, -1.6), Vector3(-0.45, 0, -0.9), Vector3(0.65, 0, -0.9), Vector3(3.2, 0, -2.0),
			Vector3(-4.5, 0, 1.2), Vector3(4.9, 0, -0.6)]
	var towards: Array[Vector3] = [Vector3(0.7, 0, 1), Vector3.RIGHT, Vector3.LEFT, Vector3(-0.35, 0, 1), Vector3.RIGHT, Vector3(-0.6, 0, 1)]
	await _cut(func() -> void:
		for i in _units.size():
			_units[i].strolling = true
			_stand(_units[i], marks[i % 6] + Vector3.UP * FLOOR, towards[i % 6])
		if _units.size() > 3:
			_seat(_units[3]))
	_mark("own things")
	var who := func(i: int) -> Unit: return _units[i] if i < _units.size() else null
	if who.call(0):
		_box(_units[0])
	if who.call(4):
		_send(_units[4], _units[4].global_position + Vector3.RIGHT * 6.5)
	if who.call(5):
		_units[5].animator().play_activity("Dance")
	_shot(46.0, func(t: float) -> void: _see(Vector3(lerpf(-1.6, 0.6, t / 5.0), FLOOR + 1.75, 5.6), Vector3(0.0, FLOOR + 0.9, -0.8)))
	await _seconds(2.5)
	if who.call(2):
		_talk(_units[1], _units[2])
	await _seconds(1.5)
	if who.call(2):
		_over_shoulder(_units[2], _units[1])
		await _quiet(_units[1])
		_over_shoulder(_units[1], _units[2])
		await _seconds(0.5)
		await _quiet(_units[2])
	for i in [0, 4, 3, 5]:
		if not who.call(i):
			continue
		_mark("near %d" % i)
		var unit: Unit = _units[i]
		var low := 0.95 if i == 3 else 1.2
		if i == 4: # back the way he came, towards the camera
			_send(unit, unit.global_position + Vector3.LEFT * 6.5)
			await _seconds(1.0)
		var turn: float = {0: 0.5, 4: 0.45, 3: 0.35, 5: 0.0}[i]
		_shot(32.0, func(_t: float) -> void:
			var at := unit.global_position + Vector3.UP * low
			_see(at + unit.visual_forward().rotated(Vector3.UP, turn) * 2.3 + Vector3.UP * 0.25, at))
		if i in [3, 5]:
			unit.gaze_at(_camera)
			_face(unit).express(&"smile", 0.6, 0.6)
		await _seconds(2.6)


func _chair() -> MeshInstance3D:
	var chair := MeshInstance3D.new()
	chair.mesh = BoxMesh.new()
	chair.mesh.size = Vector3(0.46, 0.45, 0.46)
	chair.material_override = _wood
	_place.add_child(chair)
	return chair


func _seat(unit: Unit) -> void:
	var chair := _chair()
	chair.global_position = unit.global_position - unit.visual_forward() * 0.32 + Vector3.UP * 0.225
	chair.rotation.y = atan2(unit.visual_forward().x, unit.visual_forward().z)
	unit.animator().play_activity("Sitting_Idle")


func _box(unit: Unit) -> void:
	for i in 40:
		if not is_instance_valid(unit):
			return
		var clip: String = BOXING[i % BOXING.size()]
		unit.animator().play_cutscene_clip(clip, 0.15)
		await _seconds(unit.animator().animation_player.get_animation(clip).length - 0.1)


func _talk(a: Unit, b: Unit) -> void:
	a.gaze_at(b.get_node("CharacterModel").gaze_point())
	b.gaze_at(a.get_node("CharacterModel").gaze_point())
	a.animator().play_activity("Idle_Talking")
	_face(a).talk("So this is the shelter. It is bigger than I thought it would be.", _voice)
	while _face(a).is_talking():
		await get_tree().process_frame
	a.animator().end_activity()
	b.animator().play_activity("Idle_Talking")
	_face(b).talk("Bigger, and warmer. You should have seen it before they fixed the lights.")
	_face(a).express(&"smile", 0.6, 0.5)
	while _face(b).is_talking():
		await get_tree().process_frame
	b.animator().end_activity()


func _quiet(unit: Unit) -> void:
	var spent := 0.0
	while _face(unit).is_talking() and spent < 5.0:
		await get_tree().process_frame
		spent += get_process_delta_time()


func _over_shoulder(from: Unit, to: Unit) -> void:
	_mark("over the shoulder")
	var way := (to.global_position - from.global_position).normalized()
	var side := Vector3(0, 0, 1)
	var eye := _eyes(to)
	_shot(24.0, func(_t: float) -> void: _see(eye - way * 1.75 + side * 0.62 + Vector3.UP * 0.05, eye))


# --- the other jobs


func _look() -> void:
	var into: String = _opt.look
	DirAccess.make_dir_recursive_absolute(into)
	for slot: String in String(_opt.get("off", "")).split(",", false): # garments taken off first
		for unit in _units:
			for body in unit.find_children("VitruvianBody", "", true, false):
				body.wear(slot, false)
	for i in _units.size():
		var unit := _units[i]
		var at := unit.global_position
		for view: Array in [["whole", Vector3(0.5, 1.2, 3.3), Vector3(0, 0.9, 0), 34.0], ["face", Vector3(0.25, 1.58, 1.15), Vector3(0, 1.53, 0), 20.0],
				["collar", Vector3(0.12, 1.75, 0.75), Vector3(0, 1.38, 0), 26.0], ["side", Vector3(0.8, 1.6, 0.55), Vector3(0, 1.45, 0), 26.0],
				["back", Vector3(-0.4, 1.7, -1.3), Vector3(0, 1.35, 0), 30.0], ["hand", Vector3(0.75, 1.1, 0.75), Vector3(0.24, 0.85, 0.03), 22.0]]:
			for other in _units:
				other.visible = other == unit
			_shot(view[3], func(_t: float) -> void: _see(at + view[1], at + view[2]))
			await _seconds(0.2)
			await _keep("%s/%s_%s.jpg" % [into, _name_of(unit), view[0]])


## The same clothes, pictures and lamps, with only the way they answer light changed.
func _cloth_compared() -> void:
	var into: String = _opt.cloth
	DirAccess.make_dir_recursive_absolute(into)
	const PLAIN := """shader_type spatial;
render_mode cull_disabled;
uniform sampler2D colour : source_color, filter_linear_mipmap_anisotropic;
uniform float rim = 0.0;
void fragment() { ALBEDO = texture(colour, UV).rgb * (FRONT_FACING ? 1.0 : 0.5); ROUGHNESS = 0.9; SPECULAR = 0.25; RIM = rim; RIM_TINT = 0.5; }"""
	var plain := Shader.new()
	plain.code = PLAIN
	for unit in _units:
		var at := unit.global_position
		for other in _units:
			other.visible = other == unit
		var clothes := unit.find_children("*", "MeshInstance3D", true, false).filter(func(m: Node) -> bool: return m.has_meta(&"slot"))
		for way: String in ["plain", "rim", "cloth"]:
			for mesh: MeshInstance3D in clothes:
				mesh.material_override = null
				if way != "cloth":
					var m := ShaderMaterial.new()
					m.shader = plain
					m.set_shader_parameter("colour", (mesh.mesh.surface_get_material(0) as ShaderMaterial).get_shader_parameter("colour"))
					m.set_shader_parameter("rim", 0.2 if way == "rim" else 0.0)
					mesh.material_override = m
			for view: Array in [["talk", Vector3(1.0, 1.45, 1.2), Vector3(0, 1.22, 0), 32.0], ["shade", Vector3(1.5, 1.3, -0.5), Vector3(0, 1.15, 0), 32.0],
					["legs", Vector3(0.8, 0.8, 1.3), Vector3(0, 0.6, 0), 40.0], ["game", Vector3(1.0, 2.9, 5.4), Vector3(0, 0.9, 0), 45.0]]:
				_shot(view[3], func(_t: float) -> void: _see(at + view[1], at + view[2]))
				await _seconds(0.25)
				await _keep("%s/%s_%s_%s.jpg" % [into, _name_of(unit), view[0], way])


func _hair(into: String) -> void:
	DirAccess.make_dir_recursive_absolute(into)
	for unit in _units:
		for other in _units:
			other.visible = other == unit
		for how: String in ["walking", "running"]:
			unit.strolling = how == "walking"
			_stand(unit, Vector3(-6.0, FLOOR, 0.5), Vector3.RIGHT)
			_send(unit, Vector3(6.0, FLOOR, 0.5))
			_shot(30.0, func(_t: float) -> void:
				var head := unit.global_position + Vector3.UP * 1.5
				_see(head + Vector3(0.9, 0.05, 1.2), head))
			await _seconds(1.0)
			for i in 4:
				await _keep("%s/%s_%s_%d.jpg" % [into, _name_of(unit), how, i])
				await _seconds(0.2)
			await _all_still(6.0)
		_stand(unit, _row(_units.find(unit), _units.size()), Vector3.BACK)


## The soles are skinned here by hand, because only the graphics card knows where a skinned point ends up.
func _feet() -> void:
	for i in _units.size():
		var unit := _units[i]
		var bones: Skeleton3D = unit.get_node("CharacterModel").find_children("*", "Skeleton3D", true, false)[0]
		var boots: MeshInstance3D = bones.find_child("Boots", true, false)
		var arrays := boots.mesh.surface_get_arrays(0)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var each: int = arrays[Mesh.ARRAY_BONES].size() / points.size()
		var soles := PackedInt32Array()
		for p in points.size():
			if points[p].y < 0.03 and p % 3 == 0:
				soles.append(p)
		var said := PackedStringArray()
		for how: String in ["standing", "walking", "running", "crouching", "crouch walking"]:
			unit.strolling = how != "running"
			unit.sneaking = how.begins_with("crouch")
			if how.ends_with("ing") and how not in ["standing", "crouching"]:
				_stand(unit, Vector3(-5.5, FLOOR, 0.0), Vector3.RIGHT)
				_send(unit, Vector3(5.5, FLOOR, 0.0))
			await _seconds(0.8)
			var lows: Array[float] = []
			for frame in 24:
				await get_tree().process_frame
				await get_tree().process_frame
				var low := 1.0
				var poses: Array[Transform3D] = []
				for b in boots.skin.get_bind_count():
					var bone := bones.find_bone(boots.skin.get_bind_name(b)) if boots.skin.get_bind_name(b) else boots.skin.get_bind_bone(b)
					poses.append(bones.global_transform * bones.get_bone_global_pose(bone) * boots.skin.get_bind_pose(b))
				for p in soles:
					var y := 0.0
					for k in each:
						y += arrays[Mesh.ARRAY_WEIGHTS][p * each + k] * (poses[arrays[Mesh.ARRAY_BONES][p * each + k]] * points[p]).y
					low = minf(low, y - FLOOR)
				lows.append(low)
			lows.sort()
			said.append("%s %.1f to %.1f cm" % [how, lows[0] * 100.0, lows[-1] * 100.0])
			_stand(unit, _row(i, _units.size()), Vector3.BACK)
		unit.sneaking = false
		print("SOLES %s, lowest point against the floor: %s" % [_name_of(unit), ", ".join(said)])


## A picture each of: everybody with a sword at the hip and in the hand, everybody's stand-in, and everybody dead.
func _check(into: String) -> void:
	for i in _units.size():
		_stand(_units[i], _row(i, _units.size()), Vector3.BACK)
		_units[i].equip_item(EquipSlot.Slot.SET_1_MAIN_HAND, ItemInstance.new(load("res://data/items/iron_sword.tres")))
	await _picture(into, "sheathed")
	for unit in _units:
		unit.set_weapons_sheathed(false)
	await _picture(into, "drawn")
	var acting: Array[StandIn] = []
	for unit in _units:
		acting.append(StandIn.raise(unit, unit.global_position, Vector3.BACK))
	await _picture(into, "stand_in")
	for actor in acting:
		actor.free()
	for unit in _units:
		Corpse.leave(unit)
	await _seconds(3.0)
	await _picture(into, "corpse")


func _picture(into: String, called: String) -> void:
	print("CHECK ", called)
	var low := called == "corpse"
	_shot(38.0, func(_t: float) -> void: _see(Vector3(0, FLOOR + (2.6 if low else 1.5), 3.4), Vector3(0, FLOOR + (0.2 if low else 1.0), -1.0)))
	await _seconds(1.5)
	await RenderingServer.frame_post_draw
	_place.get_viewport().get_texture().get_image().save_jpg("%s/%s.jpg" % [into, called], 0.92)


func _portraits() -> void:
	var far := float(_opt.get("far", "1"))
	for unit in _units:
		for other in _units:
			other.visible = other == unit
		unit.gaze_at(_camera)
		_face(unit).blinks = false
		var at := _eyes(unit)
		_shot(17.0, func(_t: float) -> void: _see(at + Vector3(0.35, 0.03, 1.6) * far, at + Vector3(0, -0.05, 0) * far))
		await _seconds(1.5)
		await RenderingServer.frame_post_draw
		var image := _place.get_viewport().get_texture().get_image()
		var side := image.get_height()
		var across := side * 2 / 3 # as tall as the others in assets/portraits
		image = image.get_region(Rect2i((image.get_width() - across) / 2, 0, across, side))
		image.convert(Image.FORMAT_RGB8)
		image.resize(512, 768, Image.INTERPOLATE_LANCZOS)
		var into := HOME + _name_of(unit) + "/portrait"
		if _opt.has("stills"):
			image.save_jpg("%s/%s_portrait.jpg" % [_opt.stills, _name_of(unit)], 0.92)
		image.generate_mipmaps()
		image.compress(Image.COMPRESS_BPTC, Image.COMPRESS_SOURCE_SRGB)
		ResourceSaver.save(ImageTexture.create_from_image(image), into + ".res", ResourceSaver.FLAG_COMPRESS)


## One more person each time, so that the first step that upsets the driver is known. Each has to come through 2 seconds.
func _memory() -> void:
	var said := func(count: int) -> void:
		print("MEMORY %d people: %d MB in all, %d pictures, %d meshes" % [count,
				RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576,
				RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED) / 1048576,
				RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_BUFFER_MEM_USED) / 1048576])
	_shot(45.0, func(_t: float) -> void: _see(Vector3(0, FLOOR + 1.6, 4.0), Vector3(0, FLOOR + 0.9, -1)))
	await _seconds(1.0)
	said.call(0)
	for id in _ids():
		await _bring_in([id])
		_units[-1].global_position = _row(_units.size() - 1, 6)
		await _seconds(1.0)
		said.call(_units.size())


func _cost() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var view := _place.get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(view, true)
	# The usual view of the game: 45 degrees down, 12 m away.
	for near: float in [12.0, 3.0]:
		_shot(45.0, func(_t: float) -> void: _see(Vector3(0, FLOOR + 1, -1) + Vector3(0, 0.7071, 0.7071).normalized() * near if near > 5.0 else Vector3(0, 2.0, 3.0),
				Vector3(0, FLOOR + 0.9, -1)))
		for count: int in [0, 1, _units.size()]:
			for i in _units.size():
				_units[i].visible = i < count
				_units[i].process_mode = Node.PROCESS_MODE_INHERIT if i < count else Node.PROCESS_MODE_DISABLED
			await _seconds(1.0)
			var gpu := []
			var cpu := []
			var frame := []
			var last := Time.get_ticks_usec()
			for i in 300:
				await get_tree().process_frame
				var now := Time.get_ticks_usec()
				frame.append((now - last) / 1000.0)
				last = now
				gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(view))
				cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(view))
			for list: Array in [gpu, cpu, frame]:
				list.sort()
			print("COST %4.0f m, %d people: graphics %.2f ms, draw calls' processor %.2f ms, whole frame %.2f ms (middle of 300); %d draws, %dk triangles; %d MB graphics memory" % [near, count,
					gpu[150], cpu[150], frame[150], RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
					RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME) / 1000,
					RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576])


# --- pieces


func _process(delta: float) -> void:
	if not _camera:
		return
	if not _opt.has("cost"):
		# --fixed-fps drops the engine's own limit and keeps the graphics card at full load for as long as it runs.
		var spare := PACE - (Time.get_ticks_msec() - _drawn_at)
		if spare > 0:
			OS.delay_msec(spare)
		_drawn_at = Time.get_ticks_msec()
	_camera.make_current()
	if _aim.is_valid():
		_aim.call(_shot_time)
		_shot_time += delta
	if _opt.has("stills") and not _opt.has("portraits") and _units:
		_since_still += delta
		if _since_still >= float(_opt.get("every", "1")):
			_since_still = 0.0
			_stills += 1
			_keep("%s/%03d.jpg" % [_opt.stills, _stills])


func _keep(path: String) -> void:
	await RenderingServer.frame_post_draw
	var image := _place.get_viewport().get_texture().get_image()
	image.resize(image.get_width() * 720 / image.get_height(), 720, Image.INTERPOLATE_LANCZOS)
	image.save_jpg(path, 0.9)


func _shot(fov: float, aim: Callable) -> void:
	_camera.fov = fov
	_shot_time = 0.0
	_aim = aim


func _see(from: Vector3, to: Vector3) -> void:
	_camera.look_at_from_position(from, to)


## Dips to black while `change` puts people somewhere else.
func _cut(change: Callable) -> void:
	await create_tween().tween_property(_black, "modulate:a", 1.0, 0.2).finished
	change.call()
	await _seconds(0.5)
	create_tween().tween_property(_black, "modulate:a", 0.0, 0.2)


func _stand(unit: Unit, at: Vector3, towards: Vector3) -> void:
	unit.global_position = at
	unit.snap_face_direction(towards)


func _send(unit: Unit, to: Vector3) -> void:
	var others: Array = _units + _bystanders
	if not unit.move_to(to, others):
		print("%s cannot go to %s" % [_name_of(unit), to])


## Until nobody has moved for a moment, or `most` seconds.
func _all_still(most: float) -> void:
	var still := 0.0
	var spent := 0.0
	while spent < most and still < 0.35:
		await get_tree().physics_frame
		var step := get_physics_process_delta_time()
		spent += step
		still = 0.0 if spent < 0.6 or _units.any(func(u: Unit) -> bool: return u.is_moving()) else still + step


func _middle(of: Array[Unit]) -> Vector3:
	var sum := Vector3.ZERO
	for unit in of:
		sum += unit.global_position
	return sum / of.size()


## Between the eyes. The body's own gaze point is the joint of the skull, 11 cm lower.
func _eyes(unit: Unit) -> Vector3:
	var body := unit.get_node("CharacterModel")
	var left: Node3D = body.find_child("LeftEye", true, false)
	var right: Node3D = body.find_child("RightEye", true, false)
	if not left or not right:
		return (body.gaze_point() as Node3D).global_position + Vector3.UP * 0.11
	return left.global_position.lerp(right.global_position, 0.5)


func _face(unit: Unit) -> FaceDriver:
	return FaceDriver.of(unit)


func _name_of(unit: Unit) -> String:
	return String(unit.definition.id).trim_prefix("vitruvian_")


func _mark(what: String) -> void:
	print("MARK %d %s" % [Engine.get_process_frames(), what])


func _seconds(s: float) -> void:
	await get_tree().create_timer(s).timeout
