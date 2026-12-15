extends Node3D
## The Wall of Fire visual: flame ribbons stood along the CloudGrid cubes of
## one cast (show_cubes()) in staggered depth rows, layered back to front:
## heat haze, a dark backing, body, tall tongues, a hot core
## (fire_wall_ribbon.gdshaderinc). Embers fly up out of it and lights
## flicker along it. Each ribbon stands on the column of cubes under it, its
## foot at that column's lowest cube and its height the column's, so the
## fire takes the shape the grid gave it: cut off where a wall stopped it,
## stepping up a stair, hanging in the air. It catches from its middle out;
## columns that run out (recede_cubes()) die down; dissipate() lets the rest
## die, then frees it. The burning ground under it is Fire's own visual.
## The volume wall this replaced (fire_wall.tscn) is kept: pointing
## wall_of_fire.tres's ambient_scene back at it switches over.

const RIBBON: Shader = preload("res://systems/surface_system/fire_wall_ribbon.gdshader")
const BACKING: Shader = preload("res://systems/surface_system/fire_wall_backing.gdshader")
const HAZE: Shader = preload("res://systems/surface_system/fire_wall_haze.gdshader")
const CAUSTIC: Texture2D = preload("res://assets/vfx/fire/fire_caustic.png")
const HOLLOWS: Texture2D = preload("res://assets/vfx/fire/fire_hollows.png")
const SMOKE: Texture2D = preload("res://assets/vfx/fire/fire_smoke.png")

## Each layer: rows = depth offsets (m) across the wall, per_metre = ribbons
## per metre of each row, h = height as a share of its column's, w = width
## (m), life = seconds a ribbon lives before it is born again, then shader
## values. The backing is mixed over the scene, the rest add light.
const LAYERS: Array[Dictionary] = [
	{"backing": true, "rows": [-0.3], "per_metre": 0.9, "h": [0.6, 0.7], "w": [2.4, 3.0], "life": [1.8, 2.8],
		"shader": {"backing": 0.25, "solid": 0.5, "tip_width": 0.5, "shape_erosion": 0.7, "erosion_base": 0.0, "tiling": Vector2(0.22, 0.13)}},
	{"rows": [-0.45, 0.05, 0.5], "per_metre": 1.15, "h": [0.78, 0.9], "w": [1.7, 2.4], "life": [1.4, 2.2],
		"shader": {"brightness": 0.4, "solid": 0.55, "tip_width": 0.35, "shape_erosion": 1.0, "erosion_base": 0.1, "heat_gain": 0.6, "heat_low": 0.2, "heat_falloff": 0.6}},
	{"rows": [-0.2, 0.3], "per_metre": 0.85, "h": [1.1, 1.3], "w": [1.0, 1.5], "life": [0.9, 1.6],
		"shader": {"brightness": 0.42, "solid": 0.3, "tip_width": 0.2, "shape_erosion": 1.0, "erosion_base": 0.1, "heat_gain": 0.55, "heat_low": 0.05, "heat_falloff": 0.7, "rise_speed": 2.1}},
	{"rows": [0.05], "per_metre": 1.4, "h": [0.32, 0.42], "w": [1.3, 1.9], "life": [0.6, 1.1],
		"shader": {"brightness": 0.6, "solid": 0.35, "tip_width": 0.3, "shape_erosion": 1.1, "erosion_base": 0.08, "heat_gain": 1.25, "heat_low": 0.45, "heat_falloff": 0.3, "rise_speed": 1.8, "sway": 0.15, "contrast": 2.4, "tiling": Vector2(0.45, 0.22)}},
]
## Over the burning ground's own fire and smoke (priorities 1 and 0), which
## would otherwise darken the wall's heart; the haze under everything so the
## flames stay sharp. Embers draw last (their material, in the scene).
const FIRST_RIBBON_PRIORITY := 2
const HAZE_PRIORITY := -1
## Seconds the catching takes to run from the middle to the ends, and one
## piece takes to grow from a stub to full height.
const CATCH_SPREAD := 0.4
const CATCH_SECONDS := 0.3
## Seconds a column that ran out takes to sink and burn away.
const DIE_SECONDS := 1.0
## A died-at time that never comes.
const NEVER := 1.0e6
const HAZE_SPACING := 2.5
const EMBERS_PER_METRE := 7.0
## Embers are born this high over the foot of their column.
const EMBER_HEIGHTS := Vector2(0.1, 1.7)
const LIGHT_SPACING := 8.0
const LIGHT_HEIGHT := 1.2
const LIGHT_ENERGY := 3.0
const LIGHT_RANGE := 9.0
const FLICKER := 0.25

@onready var _embers: GPUParticles3D = $Embers

## Seconds since the wall was placed, from the frame delta, so catching and
## dying keep to the game's pause and time scale.
var _clock: float = 0.0
## Each column's cubes still burning.
var _columns: Dictionary[Vector2i, Array] = {}
## Each column's foot and top heights, in the world.
var _spans: Dictionary[Vector2i, Vector2] = {}
var _lit_at: Dictionary[Vector2i, float] = {}
var _died_at: Dictionary[Vector2i, float] = {}
## Each column's ribbons and haze sheets: [MultiMesh, instance] pairs.
var _pieces: Dictionary[Vector2i, Array] = {}
var _materials: Array[ShaderMaterial] = []
var _lights: Array[OmniLight3D] = []
## The columns each light stands over: it burns as brightly as they do.
var _light_columns: Array[Array] = []


func _ready() -> void:
	# Each wall's embers rise from its own columns.
	_embers.process_material = _embers.process_material.duplicate()


## Stands the fire on cells (CloudCells). Called once, right after the wall
## is placed.
func show_cubes(cells: Array) -> void:
	for cell in cells:
		var key: Vector3i = cell.key
		var column := Vector2i(key.x, key.z)
		if not _columns.has(column):
			_columns[column] = []
			_spans[column] = Vector2(INF, -INF)
		_columns[column].append(key)
		_spans[column] = Vector2(minf(_spans[column].x, key.y * CloudGrid.CELL), maxf(_spans[column].y, (key.y + 1) * CloudGrid.CELL))
	if _columns.is_empty():
		return
	# The wall's line runs through the columns' middle along their longest
	# spread; the cast's ends aren't passed in, and the cubes are what burns.
	var middle := Vector2.ZERO
	for column: Vector2i in _columns:
		middle += _centre(column)
	middle /= _columns.size()
	var spread := Vector3.ZERO
	for column: Vector2i in _columns:
		var d := _centre(column) - middle
		spread += Vector3(d.x * d.x, d.y * d.y, d.x * d.y)
	var angle := 0.5 * atan2(2.0 * spread.z, spread.x - spread.y)
	var axis := Vector2(cos(angle), sin(angle))
	var line := {"middle": middle, "axis": axis, "across": Vector2(-axis.y, axis.x), "bins": {}}
	# Columns sorted into bins a cube long down the line.
	var bins: Dictionary = line.bins
	for column: Vector2i in _columns:
		var bin := floori(axis.dot(_centre(column) - middle) / CloudGrid.CELL)
		if not bins.has(bin):
			bins[bin] = []
		bins[bin].append(column)
	var order: Array = bins.keys()
	order.sort()
	# Stretches of wall: an empty bin (where a wall or a hole stopped the
	# fill) ends one. The wall is cubes thick, so slanting lines leave none.
	var runs: Array[Vector2] = []
	var first: int = order[0]
	for i in range(1, order.size() + 1):
		if i == order.size() or order[i] - order[i - 1] > 1:
			runs.append(Vector2(first, order[i - 1] + 1) * CloudGrid.CELL)
			if i < order.size():
				first = order[i]
	var half_length := maxf((runs[-1].y - runs[0].x) * 0.5, CloudGrid.CELL)
	var mid_along := (runs[-1].y + runs[0].x) * 0.5
	for column: Vector2i in _columns:
		var along := axis.dot(_centre(column) - middle)
		_lit_at[column] = CATCH_SPREAD * clampf(absf(along - mid_along) / half_length, 0.0, 1.0)
		_pieces[column] = []
	var bounds := _bounds()
	for i in LAYERS.size():
		_add_layer(LAYERS[i], i, line, runs, bounds)
	_add_haze(line, runs, bounds)
	_add_lights(line, runs)
	var length := 0.0
	for run in runs:
		length += run.y - run.x
	_embers.amount = maxi(4, roundi(length * EMBERS_PER_METRE))
	_embers.visibility_aabb = bounds.grow(2.0)
	_emit_from_columns()
	_embers.emitting = true


## Lets the columns whose last cube went in cells die down.
func recede_cubes(cells: Array) -> void:
	for cell in cells:
		var column := Vector2i(cell.key.x, cell.key.z)
		if _columns.has(column):
			_columns[column].erase(cell.key)
			if _columns[column].is_empty():
				_die(column)
	_emit_from_columns()


## Lets everything still burning die down, then frees the wall once its
## last embers have gone out.
func dissipate() -> void:
	for column: Vector2i in _columns:
		_die(column)
	_embers.emitting = false
	var tween := create_tween()
	tween.tween_interval(maxf(DIE_SECONDS, _embers.lifetime))
	tween.tween_callback(queue_free)


func _process(delta: float) -> void:
	_clock += delta
	for material in _materials:
		material.set_shader_parameter("clock", _clock)
	var total := 0.0
	for column: Vector2i in _columns:
		total += _burn(column)
	_embers.amount_ratio = total / maxf(_columns.size(), 1.0)
	for i in _lights.size():
		var burn := 0.0
		for column: Vector2i in _light_columns[i]:
			burn += _burn(column)
		burn /= maxf(_light_columns[i].size(), 1.0)
		var p := _clock + i * 1.7
		var swing: float = sin(p * 11.0) * 0.5 + sin(p * 17.3 + 1.3) * 0.3 + sin(p * 29.1 + 2.1) * 0.2
		_lights[i].light_energy = LIGHT_ENERGY * burn * (1.0 + swing * FLICKER)


## One layer's ribbons down every stretch of wall, each on the column under
## its foot.
func _add_layer(layer: Dictionary, index: int, line: Dictionary, runs: Array[Vector2], bounds: AABB) -> void:
	var rows: Array = layer.rows
	var h: Array = layer.h
	var w: Array = layer.w
	var life: Array = layer.life
	var placed: Array[Array] = []
	for run in runs:
		var length := run.y - run.x
		var per_row := maxi(1, roundi(length * float(layer.per_metre)))
		var inset := minf(float(w[0]) * 0.3, length * 0.5)
		for r in rows.size():
			var stagger := randf() * 0.5 + r * 0.37
			for k in per_row:
				var along := lerpf(run.x + inset, run.y - inset, fposmod((k + stagger) / per_row, 1.0))
				# Near an end a ribbon may wander less and is narrower, so
				# the fire stops about where its cubes do.
				var to_end := minf(along - run.x, run.y - along)
				var wander := minf(length / per_row * 0.9, to_end)
				var width := clampf(randf_range(w[0], w[1]), 0.3, (to_end - wander * 0.5 + 0.25) / 0.3)
				var spot := _spot(line, along, float(rows[r]))
				var span: Vector2 = _spans[spot.column]
				var tall := (span.y - span.x) * randf_range(h[0], h[1])
				var basis := Basis(_flat(line.axis) * wander, Vector3.UP * tall, _flat(line.across) * 0.35)
				var custom := Color(randf(), randf_range(life[0], life[1]), randf(), width)
				placed.append([spot.column, Transform3D(basis, Vector3(spot.point.x, span.x, spot.point.y)), custom])
	var material := ShaderMaterial.new()
	material.shader = BACKING if layer.get("backing", false) else RIBBON
	material.render_priority = FIRST_RIBBON_PRIORITY + index
	material.set_shader_parameter("caustic_noise", CAUSTIC)
	material.set_shader_parameter("hollow_noise", HOLLOWS)
	material.set_shader_parameter("smoke_noise", SMOKE)
	var params: Dictionary = layer.shader
	for key: String in params:
		material.set_shader_parameter(key, params[key])
	_add_instances(placed, material, bounds)


## Haze sheets down every stretch of wall, one each HAZE_SPACING.
func _add_haze(line: Dictionary, runs: Array[Vector2], bounds: AABB) -> void:
	var placed: Array[Array] = []
	for run in runs:
		var count := maxi(1, roundi((run.y - run.x) / HAZE_SPACING))
		for i in count:
			var spot := _spot(line, lerpf(run.x, run.y, (i + 0.5) / count), 0.0)
			var span: Vector2 = _spans[spot.column]
			var basis := Basis(Vector3.RIGHT * 4.0, Vector3.UP * (span.y - span.x) * 1.7, Vector3.BACK)
			placed.append([spot.column, Transform3D(basis, Vector3(spot.point.x, span.x + 0.3, spot.point.y)), Color()])
	var material := ShaderMaterial.new()
	material.shader = HAZE
	material.render_priority = HAZE_PRIORITY
	material.set_shader_parameter("smoke_noise", SMOKE)
	_add_instances(placed, material, bounds.grow(2.0))


## placed: [column, world transform, custom data] per piece.
func _add_instances(placed: Array[Array], material: ShaderMaterial, bounds: AABB) -> void:
	var strip := PlaneMesh.new()
	strip.orientation = PlaneMesh.FACE_Z
	strip.size = Vector2(1, 1)
	strip.center_offset = Vector3(0, 0.5, 0)
	strip.subdivide_depth = 12
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.use_custom_data = true
	multimesh.instance_count = placed.size()
	multimesh.mesh = strip
	var into := global_transform.affine_inverse()
	for i in placed.size():
		var column: Vector2i = placed[i][0]
		multimesh.set_instance_transform(i, into * placed[i][1])
		multimesh.set_instance_custom_data(i, placed[i][2])
		multimesh.set_instance_color(i, Color(_lit_at[column], NEVER, 0.0, 0.0))
		_pieces[column].append([multimesh, i])
	material.set_shader_parameter("catch_seconds", CATCH_SECONDS)
	material.set_shader_parameter("die_seconds", DIE_SECONDS)
	_materials.append(material)
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = multimesh
	instance.material_override = material
	instance.custom_aabb = bounds
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(instance)


## Lights one each LIGHT_SPACING down every stretch, at the height of the
## column under them. Shadowed: people beside the wall throw their shadow
## away from it, and the light stays off the far side of anything that cut
## the wall short. Every 8 m looks the same as the lab's every 4 m, and each
## shadowed light costs about 0.15 ms on the dev PC.
func _add_lights(line: Dictionary, runs: Array[Vector2]) -> void:
	for run in runs:
		var count := maxi(1, roundi((run.y - run.x) / LIGHT_SPACING))
		var share := (run.y - run.x) / count
		for i in count:
			var spot := _spot(line, run.x + (i + 0.5) * share, 0.0)
			var light := OmniLight3D.new()
			light.light_color = Color(1.0, 0.45, 0.14)
			light.omni_range = LIGHT_RANGE
			light.light_energy = 0.0
			light.shadow_enabled = true
			add_child(light)
			light.global_position = Vector3(spot.point.x, _spans[spot.column].x + LIGHT_HEIGHT, spot.point.y)
			_lights.append(light)
			var columns: Array = []
			for column: Vector2i in _columns:
				var along: float = line.axis.dot(_centre(column) - line.middle)
				if along >= run.x + i * share and along < run.x + (i + 1) * share:
					columns.append(column)
			_light_columns.append(columns)


## Where on the ground (x, z) a piece stands, given how far along the line
## and how far across from the wall's middle there; and the column it
## stands on, the nearest in the nearest bin that has any.
func _spot(line: Dictionary, along: float, across: float) -> Dictionary:
	var bins: Dictionary = line.bins
	var bin := floori(along / CloudGrid.CELL)
	for step in [0, -1, 1, -2, 2, -3, 3]:
		if bins.has(bin + step):
			bin += step
			break
	var columns: Array = bins[bin]
	# Across from the bin's own middle, which can sit off the line where
	# the fill was cut on one side.
	var centre := 0.0
	for column: Vector2i in columns:
		centre += line.across.dot(_centre(column) - line.middle)
	centre /= columns.size()
	var point: Vector2 = line.middle + line.axis * along + line.across * (centre + across)
	var nearest: Vector2i = columns[0]
	for column: Vector2i in columns:
		if _centre(column).distance_squared_to(point) < _centre(nearest).distance_squared_to(point):
			nearest = column
	return {"point": point, "column": nearest}


func _die(column: Vector2i) -> void:
	if _died_at.has(column):
		return
	_died_at[column] = _clock
	for piece: Array in _pieces[column]:
		piece[0].set_instance_color(piece[1], Color(_lit_at[column], _clock, 0.0, 0.0))


## How alight a column is, 0..1, as fire_wall_presence.gdshaderinc has it.
func _burn(column: Vector2i) -> float:
	var caught := clampf((_clock - _lit_at[column]) / CATCH_SECONDS, 0.0, 1.0)
	var died := clampf((_clock - _died_at.get(column, NEVER)) / DIE_SECONDS, 0.0, 1.0)
	return caught * (1.0 - died)


## Embers rise from the columns still burning, low over each one's foot.
func _emit_from_columns() -> void:
	var points := PackedVector3Array()
	var into := global_transform.affine_inverse()
	for column: Vector2i in _columns:
		if _died_at.has(column):
			continue
		var span: Vector2 = _spans[column]
		for i in 2:
			var at := _centre(column) + Vector2(randf() - 0.5, randf() - 0.5) * CloudGrid.CELL
			var y := minf(span.x + randf_range(EMBER_HEIGHTS.x, EMBER_HEIGHTS.y), span.y)
			points.append(into * Vector3(at.x, y, at.y))
	if points.is_empty():
		_embers.emitting = false
		return
	var process := _embers.process_material as ParticleProcessMaterial
	process.emission_point_texture = ImageTexture.create_from_image(Image.create_from_data(points.size(), 1, false, Image.FORMAT_RGBF, points.to_byte_array()))
	process.emission_point_count = points.size()


## The columns' box, in this node's space.
func _bounds() -> AABB:
	var low := Vector3(INF, INF, INF)
	var high := -low
	for column: Vector2i in _columns:
		var centre := _centre(column)
		low = low.min(Vector3(centre.x, _spans[column].x, centre.y))
		high = high.max(Vector3(centre.x, _spans[column].y, centre.y))
	var into := global_transform.affine_inverse()
	# Room for ribbon widths and for tongues taller than their column.
	return AABB(into * low, Vector3.ZERO).expand(into * high + Vector3.UP * 3.0).grow(2.0)


func _centre(column: Vector2i) -> Vector2:
	return (Vector2(column) + Vector2.ONE * 0.5) * CloudGrid.CELL


func _flat(v: Vector2) -> Vector3:
	return Vector3(v.x, 0.0, v.y)
