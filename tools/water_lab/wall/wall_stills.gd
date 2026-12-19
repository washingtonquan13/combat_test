extends Node
## LAB ONLY: Wall of Water look (systems/surface_system/wave_wall/wave_wall.gd)
## driven straight, without SurfaceManager: rise, standing, one 1.5 m
## section freezing, that section breaking (the gap stays), the rest
## electrifying, then the collapse. Stills from the game camera
## (<ms>_game.png) and a low hero 3/4 camera like the concept art
## (<ms>_hero.png), phases.tsv for
## make_sheet.py. Use render.sh.

const Lab := preload("res://tools/water_lab/hydrosphere/construct/hydrosphere_lab.gd")
const WATER := preload("res://systems/surface_system/wave_wall/wave_wall.tscn")
const ICE := preload("res://systems/surface_system/wave_wall/frozen_wave_wall.tscn")
const SPARK := preload("res://systems/surface_system/wave_wall/electrified_wave_wall.tscn")
const FPS := 30
## A 9 m wall, the spell's length.
const FROM := Vector3(1.0, 0.0, -0.5)
const TO := Vector3(9.6, 0.0, 2.2)
## Where the caster stands: on the camera's side, so the curl faces away
## from the cameras (the usual cast). Pass --enemy-side to stand the
## caster beyond the wall instead (the curl comes toward the cameras).
const CASTER := Vector3(5.0, 0.0, 5.0)
const CASTER_FAR := Vector3(5.6, 0.0, -3.5)
const HEIGHT := 3.0
const HALF_THICK := 0.6
const SECTION := Vector2(1.5, 3.0)   # metres along the line that freeze
const PHASES := [
	["rise", [0.1, 0.25, 0.4, 0.55, 0.75, 1.0]],
	["standing", [1.5, 2.0]],
	["frozen", [2.35, 2.5, 2.7, 3.0, 3.4]],
	["broken", [3.85, 4.0, 4.3, 4.8, 5.6]],
	["electrified", [6.1, 6.3, 6.5, 6.8, 7.1, 7.4]],
	["collapse", [7.9, 8.1, 8.3, 8.6, 9.2, 10.0, 11.0]],
]


class FakeCell:
	var key: Vector3i
	func _init(k: Vector3i) -> void:
		key = k


var _stage: Node3D
var _water: Node3D
var _ice: Node3D
var _spark: Node3D
var _cells: Array = []
var _section: Array = []


func _ready() -> void:
	var out := _out_dir()
	var views := await _setup()
	var vp: SubViewport = views[0]
	var vp2: SubViewport = views[1]
	var times: Array[float] = []
	var lines := PackedStringArray()
	for ph: Array in PHASES:
		for s: float in ph[1]:
			times.append(s)
			lines.append("%04d\t%s" % [int(round(s * 1000)), ph[0]])
	var f := FileAccess.open("%s/phases.tsv" % out, FileAccess.WRITE)
	f.store_string("\n".join(lines) + "\n")
	f.close()
	var events := [[0.0, _spawn], [2.3, _freeze], [3.8, _break], [6.0, _electrify], [7.8, _collapse]]
	var last: float = times.max()
	var n := int(ceil(last * FPS)) + 1
	for fr in n:
		var t := float(fr) / FPS
		while not events.is_empty() and t >= events[0][0] - 0.001:
			(events.pop_front()[1] as Callable).call()
		await RenderingServer.frame_post_draw
		for s: float in times:
			if int(round(s * FPS)) == fr:
				var tag := "%04d" % int(round(s * 1000))
				vp.get_texture().get_image().save_png("%s/%s_game.png" % [out, tag])
				vp2.get_texture().get_image().save_png("%s/%s_hero.png" % [out, tag])
	print("WALL STILLS: done")
	get_tree().quit()


func _out_dir() -> String:
	var args := Array(OS.get_cmdline_user_args()).filter(func(x: String) -> bool: return not x.begins_with("--"))
	var out: String = args[0] if args.size() > 0 else "user://wall_stills"
	DirAccess.make_dir_recursive_absolute(out)
	return out


func _setup() -> Array:
	seed(7)
	var vp := _viewport()
	vp.own_world_3d = true
	add_child(vp)
	preload("res://tools/render_preview.gd").attach(vp)
	_stage = Node3D.new()
	vp.add_child(_stage)
	Lab.build_world(_stage)
	_add_props()
	var game := Camera3D.new()
	game.fov = 40.0
	_stage.add_child(game)
	# the game's high 3/4 CRPG view
	game.look_at_from_position(Vector3(4.3, 10.5, 11.6), Vector3(5.3, 1.0, 0.85))
	game.current = true
	var vp2 := _viewport()
	add_child(vp2)
	vp2.world_3d = vp.find_world_3d()
	var hero := Camera3D.new()
	hero.fov = 48.0
	vp2.add_child(hero)
	# the concept art's low hero 3/4: near the ground off the wall's start,
	# looking along it at mid height
	hero.look_at_from_position(Vector3(-1.2, 1.1, 7.4), Vector3(5.2, 1.6, 0.8))
	if OS.get_cmdline_user_args().has("--profile"):
		# end-on down the line from beyond its far end, side lit: the cross-section
		hero.fov = 30.0
		hero.look_at_from_position(TO + (TO - FROM).normalized() * 9.0 + Vector3(0, 1.6, 0), (FROM + TO) * 0.5 + Vector3(0, 1.4, 0))
	hero.current = true
	_make_cells()
	for i in 6:
		await get_tree().process_frame
	return [vp, vp2]


func _make_cells() -> void:
	var c := CloudGrid.CELL
	var span := TO - FROM
	var len2 := Vector2(span.x, span.z).length_squared()
	var length := sqrt(len2)
	var lo := Vector3i(floori(minf(FROM.x, TO.x) / c) - 2, 0, floori(minf(FROM.z, TO.z) / c) - 2)
	var hi := Vector3i(ceili(maxf(FROM.x, TO.x) / c) + 2, ceili(HEIGHT / c) - 1, ceili(maxf(FROM.z, TO.z) / c) + 2)
	for x in range(lo.x, hi.x + 1):
		for z in range(lo.z, hi.z + 1):
			var p := CloudGrid.centre_of(Vector3i(x, 0, z))
			var t := clampf((Vector2(p.x - FROM.x, p.z - FROM.z)).dot(Vector2(span.x, span.z)) / len2, 0.0, 1.0)
			var near := Vector2(FROM.x, FROM.z).lerp(Vector2(TO.x, TO.z), t)
			if near.distance_to(Vector2(p.x, p.z)) > HALF_THICK:
				continue
			for y in range(0, hi.y + 1):
				var cell := FakeCell.new(Vector3i(x, y, z))
				_cells.append(cell)
				if t * length >= SECTION.x and t * length < SECTION.y:
					_section.append(cell)


func _visual(scene: PackedScene, cells: Array, formed: bool) -> Node3D:
	var v: Node3D = scene.instantiate()
	v.formed = formed
	_stage.add_child(v)
	v.set_line(FROM, TO)
	v.show_cubes(cells)
	return v


func _spawn() -> void:
	_water = _visual(WATER, _cells, false)
	var far: bool = OS.get_cmdline_user_args().has("--enemy-side")
	_water.lean_away_from(CASTER_FAR if far else CASTER)


func _freeze() -> void:
	_water.hand_over_cubes(_section)
	_ice = _visual(ICE, _section, true)


func _break() -> void:
	_ice.dissipate()


func _electrify() -> void:
	var rest: Array = _cells.filter(func(cell: FakeCell) -> bool: return not _section.has(cell))
	_water.hand_over_cubes(rest)
	_water.queue_free()
	_spark = SPARK.instantiate()
	_spark.formed = true
	_spark.strikes_per_second = 12.0
	_stage.add_child(_spark)
	_spark.set_line(FROM, TO)
	_spark.show_cubes(rest)


func _collapse() -> void:
	_spark.dissipate()


func _add_props() -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(40, 1, 40)
	shape.shape = box
	shape.position = Vector3(0, -0.5, 0)
	body.add_child(shape)
	_stage.add_child(body)
	# something behind the wall to see through it
	for spec: Array in [[Vector3(4.6, 0.6, -1.6), Vector3(1.2, 1.2, 1.2), Color(0.7, 0.3, 0.2)],
			[Vector3(6.6, 0.9, -0.6), Vector3(0.5, 1.8, 0.5), Color(0.25, 0.5, 0.3)]]:
		var m := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = spec[1]
		m.mesh = bm
		var mat := StandardMaterial3D.new()
		mat.albedo_color = spec[2]
		m.material_override = mat
		m.position = spec[0]
		_stage.add_child(m)


func _viewport() -> SubViewport:
	var vp := SubViewport.new()
	vp.size = Vector2i(1280, 720)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.msaa_3d = Viewport.MSAA_2X
	return vp
