extends Node3D
## Wall of Water's look (D&D 5e, Xanathar's): a thin upright sheet of
## water along the cast line, rising out of the ground, sheeting down its
## faces with foam at the crest and the foot, and collapsing into a spill
## when it ends. One script for all three forms (mode): Water, Ice (a
## section the cold caught, freezing in place from the foot up) and
## Electrified (the same water carrying arcs). Replaces water_wall.gd's
## curling wave (kept on disk); built from the Hydrosphere's water
## shaders (hc_common) and particle helpers.
##
## SurfaceManager drives it through: set_line(from, to) (the cast line),
## show_cubes(cells), recede_cubes(cells) (cubes ran out: that stretch
## falls), hand_over_cubes(cells) (another form took them in place: they
## vanish at once, the new visual stands there), dissipate() and the
## `formed` flag (raised by a reaction: already standing, no rise).
## Everything animates in _process with delta.

const Hydro := preload("res://scenes/vfx/hydrosphere/hydrosphere.gd")
const Arcs := preload("res://scenes/vfx/lightning/lightning_arcs.gd")
const SHEET_SHADER: Shader = preload("res://systems/surface_system/water_sheet_wall.gdshader")
const GROUND_SHADER: Shader = preload("res://systems/surface_system/water_sheet_ground.gdshader")
## Metres between samples along the line.
const STEP: float = 0.125
const ROWS: int = 16
const CREST_STEPS: int = 6
const GROUND_HALF_WIDTH: float = 1.6
const GROUND_ACROSS: int = 9

enum Mode { WATER, ICE, ELECTRIFIED }

@export var mode: Mode = Mode.WATER
## Half the sheet's thickness at mid height; fuller at the foot.
@export var half_thickness: float = 0.09
@export var rise_seconds: float = 0.7
## Seconds the rise takes to run from one end to the other.
@export var rise_spread: float = 0.3
@export var collapse_seconds: float = 0.8
## How long the spill at the foot of a fallen stretch takes to drain.
@export var spill_seconds: float = 2.2
@export var freeze_seconds: float = 0.9
@export var strikes_per_second: float = 4.0
@export var light_energy: float = 2.5
@export var light_color: Color = Color(0.62, 0.48, 1.0)

## Raised in place by a reaction (the cubes were handed over): already
## standing, no rise. Set before the node enters the tree.
var formed: bool = false

var _from := Vector3.ZERO
var _to := Vector3.ZERO
var _has_line: bool = false
var _length: float = 0.0
var _count: int = 0
var _columns: Dictionary[Vector2i, Array] = {}
var _column_samples: Dictionary[Vector2i, PackedInt32Array] = {}
var _cover := PackedInt32Array()
var _target := PackedFloat32Array()
var _progress := PackedFloat32Array()
var _delay := PackedFloat32Array()
var _spill := PackedFloat32Array()
var _foot := PackedFloat32Array()
var _top := PackedFloat32Array()
var _image: Image
var _levels := ImageTexture.new()
var _sheet_mat: ShaderMaterial
var _ground_mat: ShaderMaterial
var _time: float = 0.0
var _seed: float = 0.0
var _ice: float = 0.0
var _dying: bool = false
var _fade: float = 1.0
var _cover_amount: float = 1.0
var _linger: float = 0.0
## The continuous drips and mist run once the sheet has risen.
var _flowing: bool = false

var _falling: GPUParticles3D
var _mist: GPUParticles3D
var _crest_mist: GPUParticles3D
var _splash: GPUParticles3D
var _splash_mist: GPUParticles3D

var _arcs: Arcs
var _light: OmniLight3D
var _flash_left: float = 0.0
var _restrikes: int = 0
var _glow: float = 0.0


func set_line(from: Vector3, to: Vector3) -> void:
	_from = from
	_to = to
	_has_line = Vector2(to.x - from.x, to.z - from.z).length_squared() > 0.0001


func lean_away_from(_point: Vector3) -> void:
	pass  # a straight sheet has no front


## Raises the sheet over cells (CloudCells). Called once, right after the
## wall is placed.
func show_cubes(cells: Array) -> void:
	_seed = randf_range(0.0, 100.0)
	var spans: Dictionary[Vector2i, Vector2] = {}
	for cell in cells:
		var column := Vector2i(cell.key.x, cell.key.z)
		if not _columns.has(column):
			_columns[column] = []
			spans[column] = Vector2(INF, -INF)
		_columns[column].append(cell.key)
		spans[column] = Vector2(minf(spans[column].x, cell.key.y * CloudGrid.CELL),
				maxf(spans[column].y, (cell.key.y + 1) * CloudGrid.CELL))
	if _columns.is_empty():
		return
	if not _has_line:
		_find_line()
	var dir := Vector3(_to.x - _from.x, 0.0, _to.z - _from.z).normalized()
	var s_min: float = INF
	var s_max: float = -INF
	var along: Dictionary[Vector2i, float] = {}
	var lowest: float = INF
	for column: Vector2i in _columns:
		var c := Vector3((column.x + 0.5) * CloudGrid.CELL, 0.0, (column.y + 0.5) * CloudGrid.CELL)
		var s: float = (c - Vector3(_from.x, 0.0, _from.z)).dot(dir)
		along[column] = s
		s_min = minf(s_min, s - CloudGrid.CELL * 0.5)
		s_max = maxf(s_max, s + CloudGrid.CELL * 0.5)
		lowest = minf(lowest, spans[column].x)
	_length = maxf(s_max - s_min, STEP)
	_count = ceili(_length / STEP) + 1
	var origin := Vector3(_from.x, lowest, _from.z) + dir * s_min
	global_transform = Transform3D(Basis(dir, Vector3.UP, dir.cross(Vector3.UP)), origin)
	_cover.resize(_count)
	_cover.fill(0)
	_foot.resize(_count)
	_foot.fill(INF)
	_top.resize(_count)
	_top.fill(-INF)
	for column: Vector2i in _columns:
		var samples := PackedInt32Array()
		var s: float = along[column] - s_min
		var reach: float = CloudGrid.CELL * 0.5 + 0.01
		for i in range(maxi(floori((s - reach) / STEP), 0), mini(ceili((s + reach) / STEP), _count - 1) + 1):
			if absf(i * STEP - s) <= reach:
				samples.append(i)
				_cover[i] += 1
				_foot[i] = minf(_foot[i], spans[column].x - lowest)
				_top[i] = maxf(_top[i], spans[column].y - lowest)
		_column_samples[column] = samples
	_fill_gaps()
	_settle_feet()
	_target.resize(_count)
	_progress.resize(_count)
	_delay.resize(_count)
	_spill.resize(_count)
	for i in _count:
		_target[i] = 1.0 if _cover[i] > 0 else 0.0
		_progress[i] = _target[i] if formed else 0.0
		_delay[i] = 0.0 if formed else rise_spread * float(i) / maxf(_count - 1, 1) + 0.04 * (1.0 + sin(float(i) * 0.37 + _seed * 6.0))
		_spill[i] = 0.0
	_image = Image.create(_count, 1, false, Image.FORMAT_RGBAF)
	_levels.set_image(_image)
	_write_levels()
	_build()
	if mode == Mode.ICE:
		_burst(Hydro._cold_puff_mesh, _standing(), 0.3, 0.9)
	elif not formed:
		_burst(null, _standing(), 0.0, 0.0)


## Cubes that ran out: their stretch of the sheet falls and spills.
func recede_cubes(cells: Array) -> void:
	var gone := _remove(cells)
	if gone.is_empty():
		return
	for i in gone:
		_target[i] = 0.0
		_spill[i] = 1.0 if mode != Mode.ICE else 0.0
	if mode != Mode.ICE:
		_burst(null, gone, 0.0, 0.0)
	_refresh_emitters()


## Cubes another form of the wall took in place (a section freezing, the
## wall electrifying, ice melting): gone at once, no fall, no spill — the
## new visual stands right there.
func hand_over_cubes(cells: Array) -> void:
	var gone := _remove(cells)
	for i in gone:
		_target[i] = 0.0
		_progress[i] = 0.0
		_delay[i] = 0.0
	if not gone.is_empty():
		_write_levels()
		_refresh_emitters()


func dissipate() -> void:
	if _dying:
		return
	_dying = true
	for e: GPUParticles3D in [_falling, _mist, _crest_mist]:
		if e:
			e.emitting = false
	if _count == 0:
		queue_free()
		return
	var standing := _standing()
	for i in _count:
		if _target[i] > 0.0:
			_target[i] = 0.0
			_spill[i] = 1.0 if mode != Mode.ICE else 0.0
	if mode == Mode.ICE:
		_burst(Hydro._glitter_mesh, standing, 0.5, 1.4)
	else:
		_burst(null, standing, 0.0, 0.0)
	if _arcs:
		_arcs.show_arcs([] as Array[Arcs.Arc])


func _process(delta: float) -> void:
	if _count == 0:
		return
	_time += delta
	var rise: float = maxf(rise_seconds, 0.01)
	var fall: float = maxf(collapse_seconds if mode != Mode.ICE else 0.3, 0.01)
	var still: bool = true
	var dry: bool = true
	for i in _count:
		if _delay[i] > 0.0:
			_delay[i] -= delta
			still = false
			continue
		if _progress[i] < _target[i]:
			_progress[i] = minf(_target[i], _progress[i] + delta / rise)
		elif _progress[i] > _target[i]:
			_progress[i] = maxf(_target[i], _progress[i] - delta / fall)
		if _progress[i] > 0.0:
			still = false
		if _spill[i] > 0.0:
			# the spill holds while the sheet falls, then drains
			if _progress[i] <= 0.0:
				_spill[i] = maxf(_spill[i] - delta / spill_seconds, 0.0)
			dry = false
	_write_levels()
	if not _flowing and not _dying and _risen():
		_flowing = true
		_refresh_emitters()
	if mode == Mode.ICE and _ice < 1.0:
		_ice = minf(_ice + delta / freeze_seconds, 1.0)
	if mode == Mode.ELECTRIFIED and not _dying:
		_electrify(delta)
	if _dying:
		if mode == Mode.ICE:
			_fade = maxf(_fade - delta / 0.45, 0.0)
		if still and dry:
			_cover_amount = maxf(_cover_amount - delta / 0.6, 0.0)
			_linger += delta
			if _cover_amount <= 0.0 and _linger > 1.4:
				queue_free()
				return
	_sheet_mat.set_shader_parameter("time", _time)
	_sheet_mat.set_shader_parameter("ice", _ice)
	_sheet_mat.set_shader_parameter("fade", _fade)
	_ground_mat.set_shader_parameter("time", _time)
	_ground_mat.set_shader_parameter("cover", _cover_amount * _fade)


# ------------------------------------------------------------------ layout

## The line the cubes run along when nobody gave one: through their
## columns' middle, along the way they spread most.
func _find_line() -> void:
	var points: Array[Vector2] = []
	var sum := Vector2.ZERO
	for column: Vector2i in _columns:
		var p := (Vector2(column) + Vector2.ONE * 0.5) * CloudGrid.CELL
		points.append(p)
		sum += p
	var centre: Vector2 = sum / points.size()
	var xx: float = 0.0
	var zz: float = 0.0
	var xz: float = 0.0
	for p in points:
		var d: Vector2 = p - centre
		xx += d.x * d.x
		zz += d.y * d.y
		xz += d.x * d.y
	var angle: float = 0.5 * atan2(2.0 * xz, xx - zz)
	var axis := Vector2(cos(angle), sin(angle))
	_from = Vector3(centre.x - axis.x, 0.0, centre.y - axis.y)
	_to = Vector3(centre.x + axis.x, 0.0, centre.y + axis.y)


## Samples no column covers borrow the nearest covered one's foot and top,
## so the sheet's edge falls away instead of dropping to the origin.
func _fill_gaps() -> void:
	var last: int = -1
	for i in _count:
		if _cover[i] > 0:
			last = i
		elif last >= 0:
			_foot[i] = _foot[last]
			_top[i] = _top[last]
	last = -1
	for i in range(_count - 1, -1, -1):
		if _cover[i] > 0:
			last = i
		elif last >= 0 and _foot[i] == INF:
			_foot[i] = _foot[last]
			_top[i] = _top[last]
	for i in _count:
		if _foot[i] == INF:
			_foot[i] = 0.0
			_top[i] = 1.0


## The cubes' floors sit up to a cube off the ground: the foot goes down
## (or up) to the ground under each sample where there is one.
func _settle_feet() -> void:
	if not is_inside_tree():
		return
	for i in _count:
		var y: float = _ground_y(Vector3(i * STEP, _foot[i], 0.0), _foot[i])
		_foot[i] = y


func _ground_y(local: Vector3, fallback: float) -> float:
	var space := get_world_3d().direct_space_state
	var from: Vector3 = to_global(local + Vector3.UP * 0.5)
	var query := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 1.0, Space.solid(Space.of(get_parent())))
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		return fallback
	return to_local(hit.position).y


func _write_levels() -> void:
	for i in _count:
		var p: float = clampf(_progress[i], 0.0, 1.0)
		var level: float = p * p * (3.0 - 2.0 * p)
		_image.set_pixel(i, 0, Color(level, _foot[i], _top[i], _spill[i]))
	_levels.update(_image)


func _remove(cells: Array) -> PackedInt32Array:
	var gone := PackedInt32Array()
	for cell in cells:
		var column := Vector2i(cell.key.x, cell.key.z)
		if not _columns.has(column):
			continue
		_columns[column].erase(cell.key)
		if not _columns[column].is_empty():
			continue
		_columns.erase(column)
		for i in _column_samples[column]:
			_cover[i] -= 1
			if _cover[i] == 0:
				gone.append(i)
		_column_samples.erase(column)
	return gone


func _risen() -> bool:
	for i in _count:
		if _target[i] > 0.0 and _progress[i] < 1.0:
			return false
	return true


func _standing() -> PackedInt32Array:
	var out := PackedInt32Array()
	for i in _count:
		if _target[i] > 0.0:
			out.append(i)
	return out


# ------------------------------------------------------------------ build

func _build() -> void:
	_sheet_mat = ShaderMaterial.new()
	_sheet_mat.shader = SHEET_SHADER
	_ground_mat = ShaderMaterial.new()
	_ground_mat.shader = GROUND_SHADER
	for m: ShaderMaterial in [_sheet_mat, _ground_mat]:
		m.set_shader_parameter("levels", _levels)
		m.set_shader_parameter("mode", int(mode))
		m.set_shader_parameter("length_m", _length)
		m.set_shader_parameter("half_thick", half_thickness)
		m.set_shader_parameter("seed", _seed)
	# the water and the ice share a time base: the ice keeps the pose it
	# caught the water in
	_sheet_mat.set_shader_parameter("frozen_at", randf_range(0.0, 50.0))
	var tallest: float = 0.0
	for i in _count:
		tallest = maxf(tallest, _top[i])
	var sheet := MeshInstance3D.new()
	sheet.mesh = _sheet_mesh()
	sheet.material_override = _sheet_mat
	sheet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sheet.custom_aabb = AABB(Vector3(-0.5, -1.0, -1.0), Vector3(_length + 1.0, tallest + 2.0, 2.0))
	add_child(sheet)
	var ground := MeshInstance3D.new()
	ground.mesh = _ground_mesh()
	ground.material_override = _ground_mat
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ground.sorting_offset = -1.0
	add_child(ground)
	Hydro._ensure_shared()
	if mode != Mode.ICE:
		_make_water_emitters()
	_make_bursts()
	if mode == Mode.ELECTRIFIED:
		_arcs = Arcs.new()
		_arcs.top_level = true
		add_child(_arcs)
		_arcs.global_transform = Transform3D.IDENTITY
		_arcs.set_reveal(2.0, 0.0)
		_light = OmniLight3D.new()
		_light.light_color = light_color
		_light.light_energy = 0.0
		_light.omni_range = 4.5
		_light.shadow_enabled = false
		_light.top_level = true
		add_child(_light)


## A tube cross-section (front face up, over the rolled crest, back face
## down) swept along the line; the shader raises it per sample.
func _sheet_mesh() -> ArrayMesh:
	var profile: Array[Vector3] = []  # (v, across, crest)
	for r in ROWS + 1:
		profile.append(Vector3(float(r) / ROWS, 1.0, 0.0))
	for k in range(1, CREST_STEPS):
		var a: float = PI * k / CREST_STEPS
		profile.append(Vector3(1.0, cos(a), sin(a)))
	for r in range(ROWS, -1, -1):
		profile.append(Vector3(float(r) / ROWS, -1.0, 0.0))
	var p_count: int = profile.size()
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	for i in _count:
		var u: float = float(i) / maxf(_count - 1, 1)
		for p in profile:
			verts.append(Vector3(u * _length, p.x, p.y * half_thickness))
			normals.append(Vector3(0.0, p.z, p.y).normalized())
			uvs.append(Vector2(u, p.x))
			uv2s.append(Vector2(p.y, p.z))
	var indices := PackedInt32Array()
	for i in _count - 1:
		for p in p_count - 1:
			var a: int = i * p_count + p
			var b: int = a + p_count
			indices.append_array([a, a + 1, b + 1, a, b + 1, b])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## The wet strip at the foot, laid on the ground under it.
func _ground_mesh() -> ArrayMesh:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	for i in _count:
		var u: float = float(i) / maxf(_count - 1, 1)
		for k in GROUND_ACROSS:
			var z: float = lerpf(-GROUND_HALF_WIDTH, GROUND_HALF_WIDTH, float(k) / (GROUND_ACROSS - 1))
			var y: float = _ground_y(Vector3(i * STEP, _foot[i], z), _foot[i]) if is_inside_tree() else _foot[i]
			verts.append(Vector3(u * _length, y, z))
			normals.append(Vector3.UP)
			uvs.append(Vector2(u, float(k) / (GROUND_ACROSS - 1)))
	var indices := PackedInt32Array()
	for i in _count - 1:
		for k in GROUND_ACROSS - 1:
			var a: int = i * GROUND_ACROSS + k
			var b: int = a + GROUND_ACROSS
			indices.append_array([a, a + 1, b + 1, a, b + 1, b])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


# ------------------------------------------------------------------ particles

func _make_water_emitters() -> void:
	# beads sheeting off the crest down both faces
	var pm := Hydro.drop_pm()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_POINTS
	pm.direction = Vector3.DOWN
	pm.spread = 12.0
	pm.initial_velocity_min = 0.3
	pm.initial_velocity_max = 1.2
	pm.gravity = Vector3(0, -9.8, 0)
	pm.scale_min = 0.8
	pm.scale_max = 1.6
	Hydro.speed_stretch(pm, 0.0, 6.0, 5.0)
	pm.color_ramp = Hydro.alpha_ramp([0.0, 0.1, 0.85, 1.0], [0.0, 1.0, 1.0, 0.0])
	_falling = Hydro.emitter(self, pm, Hydro._stream_mesh, maxi(4, roundi(_length * 9.0)), 0.7, false, 0.0)
	# churned mist at the foot
	_mist = _mist_emitter(maxi(3, roundi(_length * 3.0)), 1.6, Vector3.UP, 45.0, 0.15, 0.5, 0.5, 1.0)
	# spray off the crest
	_crest_mist = _mist_emitter(maxi(2, roundi(_length * 2.0)), 1.1, Vector3.UP, 60.0, 0.2, 0.6, 0.3, 0.6)
	for e: GPUParticles3D in [_falling, _mist, _crest_mist]:
		e.visibility_aabb = AABB(Vector3(-1, -1, -2), Vector3(_length + 2.0, 6.0, 4.0))
	_flowing = formed
	_refresh_emitters()


func _mist_emitter(amount: int, life: float, dir: Vector3, spread: float, v_min: float, v_max: float,
		s_min: float, s_max: float) -> GPUParticles3D:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_POINTS
	pm.direction = dir
	pm.spread = spread
	pm.initial_velocity_min = v_min
	pm.initial_velocity_max = v_max
	pm.gravity = Vector3(0, 0.05, 0)
	pm.damping_min = 0.4
	pm.damping_max = 0.8
	pm.scale_min = s_min
	pm.scale_max = s_max
	pm.scale_curve = Hydro.curve_tex([Vector2(0, 0.6), Vector2(0.4, 1.0), Vector2(1.0, 1.3)])
	pm.color_ramp = Hydro.alpha_ramp([0.0, 0.12, 0.5, 1.0], [0.0, 0.7, 0.4, 0.0])
	pm.lifetime_randomness = 0.3
	var e := Hydro.emitter(self, pm, Hydro._puff_mesh, amount, life, false, 0.0)
	e.interpolate = false
	return e


func _make_bursts() -> void:
	var pm := Hydro.drop_pm()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_POINTS
	pm.direction = Vector3.UP
	pm.spread = 55.0
	pm.initial_velocity_min = 1.2
	pm.initial_velocity_max = 3.2
	pm.gravity = Vector3(0, -9.8, 0)
	pm.scale_min = 0.8
	pm.scale_max = 1.8
	Hydro.speed_stretch(pm, 0.0, 6.0, 4.0)
	pm.color_ramp = Hydro.alpha_ramp([0.0, 0.05, 0.8, 1.0], [0.0, 1.0, 1.0, 0.0])
	_splash = Hydro.emitter(self, pm, Hydro._drop_mesh, maxi(6, roundi(_length * 14.0)), 0.9, true, 0.85)
	_splash_mist = _mist_emitter(maxi(4, roundi(_length * 5.0)), 1.5, Vector3.UP, 70.0, 0.4, 1.2, 0.5, 1.1)
	_splash_mist.one_shot = true
	_splash_mist.explosiveness = 0.85
	for e: GPUParticles3D in [_splash, _splash_mist]:
		e.visibility_aabb = AABB(Vector3(-1, -1, -3), Vector3(_length + 2.0, 6.0, 6.0))


## One-shot splash (mesh null) or a puff of mesh along samples.
func _burst(mesh: Mesh, samples: PackedInt32Array, v_min: float, v_max: float) -> void:
	if samples.is_empty() or _splash == null:
		return
	var feet := PackedVector3Array()
	for i in samples:
		for side: float in [-1.0, 1.0]:
			feet.append(Vector3(i * STEP, _foot[i] + 0.15, side * half_thickness * 1.5))
	if mesh == null:
		_set_points(_splash, feet)
		_splash.restart()
		_splash_mist.draw_pass_1 = Hydro._puff_mesh
	else:
		_splash_mist.draw_pass_1 = mesh
		var pm: ParticleProcessMaterial = _splash_mist.process_material
		pm.initial_velocity_min = v_min
		pm.initial_velocity_max = v_max
		# up the whole face, not only the foot
		feet.clear()
		for i in samples:
			for side: float in [-1.0, 1.0]:
				feet.append(Vector3(i * STEP, lerpf(_foot[i], _top[i], randf()), side * half_thickness * 1.3))
	_set_points(_splash_mist, feet)
	_splash_mist.restart()


func _refresh_emitters() -> void:
	if _falling == null:
		return
	var crest := PackedVector3Array()
	var feet := PackedVector3Array()
	for i in _count:
		if _target[i] <= 0.0:
			continue
		for side: float in [-1.0, 1.0]:
			crest.append(Vector3(i * STEP, _top[i] - 0.05, side * (half_thickness + 0.03)))
			feet.append(Vector3(i * STEP, _foot[i] + 0.1, side * half_thickness * 2.2))
	var any: bool = not crest.is_empty()
	if any:
		_set_points(_falling, crest)
		_set_points(_crest_mist, crest)
		_set_points(_mist, feet)
	for e: GPUParticles3D in [_falling, _mist, _crest_mist]:
		e.emitting = any and not _dying and _flowing


func _set_points(e: GPUParticles3D, points: PackedVector3Array) -> void:
	var image := Image.create(points.size(), 1, false, Image.FORMAT_RGBF)
	for i in points.size():
		image.set_pixel(i, 0, Color(points[i].x, points[i].y, points[i].z))
	var pm: ParticleProcessMaterial = e.process_material
	pm.emission_point_texture = ImageTexture.create_from_image(image)
	pm.emission_point_count = points.size()


# ------------------------------------------------------------------ electrified

func _electrify(delta: float) -> void:
	_flash_left -= delta
	if _flash_left <= 0.0 and _arcs.mesh:
		if _restrikes > 0:
			_restrikes -= 1
			_strike()
		else:
			_arcs.show_arcs([] as Array[Arcs.Arc])
	elif _flash_left <= 0.0 and randf() < 1.0 - exp(-strikes_per_second * delta):
		_restrikes = 0
		while _restrikes < 3 and randf() < 0.5:
			_restrikes += 1
		_strike()
	_glow *= exp(-14.0 * delta)
	_light.light_energy = light_energy * _glow
	var hum: float = 0.25 + 0.1 * sin(_time * 37.0) * sin(_time * 11.0)
	_sheet_mat.set_shader_parameter("charge", clampf(hum + _glow, 0.0, 1.5))


## A bolt along the crest, or down a face, where the sheet stands.
func _strike() -> void:
	var standing: Array[int] = []
	for i in _count:
		if _target[i] > 0.0 and _progress[i] >= 1.0:
			standing.append(i)
	if standing.is_empty():
		_arcs.show_arcs([] as Array[Arcs.Arc])
		return
	var i: int = standing[randi() % standing.size()]
	var side: float = 1.0 if randf() < 0.5 else -1.0
	var a := Vector3(i * STEP, _top[i], side * half_thickness)
	var b: Vector3
	if randf() < 0.55:
		var j: int = clampi(i + randi_range(6, 14) * (1 if randf() < 0.5 else -1), 0, _count - 1)
		if _target[j] <= 0.0:
			j = i
		b = Vector3(j * STEP, _top[j] - randf_range(0.0, 0.4), side * half_thickness)
	else:
		a.y -= randf_range(0.0, 0.3)
		b = Vector3((i + randi_range(-3, 3)) * STEP, _foot[i] + randf_range(0.1, 0.6), side * half_thickness * 1.6)
	var arc := Arcs.Arc.new(Arcs.channel(to_global(a), to_global(b), 4, 0.35), 0.05)
	arc.reveal_to = 1.0
	_arcs.show_arcs([arc] as Array[Arcs.Arc])
	_arcs.set_brightness(1.0, 0.6)
	_flash_left = 0.09
	_glow = 1.0
	_light.global_position = to_global(a.lerp(b, 0.5))
