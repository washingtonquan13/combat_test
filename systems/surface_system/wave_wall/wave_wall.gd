extends Node3D
## Wall of Water's look (D&D 5e, Xanathar's): a breaking wave standing
## along the cast line. A wide churning foot (about a third of its height
## across) throwing whitewater sheets out both ways, a body tapering up
## through big rolling folds to a hooked curl that hangs over away from
## the caster, its lip tearing into whitewater and spray. Deep teal where
## it is thick, bright cyan where it thins, partly see-through.
##
## Built like a 9-slice: one tileable wave module (wave_wall_shape.
## gdshaderinc) repeats along the line in equal tiles anchored at the cast
## line's start, each tile varied by its hash (only inside, never at the
## seams), with END CAPS where a run of standing water ends: a long
## taper at the line's true ends, a short closed cut where a section
## froze, broke out or changed form. The tiles are anchored on the line
## and every form takes the seed and clock of the one it replaced, so a
## frozen section is the same stretch of the same wave, standing still.
##
## Replaces water_sheet_wall.gd (kept on disk). No ground of its own: the
## wet ground is the Water surface's (SurfaceManager).
##
## One script for all three forms (mode): Water, Ice (the pose the water
## had, frozen from the foot up), Electrified (the same water carrying
## arcs). SurfaceManager drives it through: set_line(from, to),
## lean_away_from(caster), show_cubes(cells), recede_cubes(cells) (that
## stretch topples and splashes down), hand_over_cubes(cells) (another
## form took them in place: gone at once), dissipate() and `formed`
## (raised by a reaction: already standing, no rise). Everything animates
## in _process with delta.

const Hydro := preload("res://scenes/vfx/hydrosphere/hydrosphere.gd")
const Arcs := preload("res://scenes/vfx/lightning/lightning_arcs.gd")
const BODY_SHADER: Shader = preload("res://systems/surface_system/wave_wall/wave_wall_body.gdshader")
const SKIRT_SHADER: Shader = preload("res://systems/surface_system/wave_wall/wave_wall_skirt.gdshader")
const SPRAY_SHADER: Shader = preload("res://systems/surface_system/wave_wall/wave_wall_spray.gdshader")
## Metres between level samples along the line.
const STEP: float = 0.125
## Mesh columns per level sample.
const SUB: int = 2
## Rings up each face of the profile, foot to lip tip.
const ROWS: int = 48
const SKIRT_ROWS: int = 8
## The module's length is the nearest whole division of the line to this.
const TILE: float = 2.0

enum Mode { WATER, ICE, ELECTRIFIED }

@export var mode: Mode = Mode.WATER
## The profile (metres, radians); the shader include reads the same
## numbers, _wave_point below mirrors it.
@export var curl_radius: float = 0.62
@export var curl_angle: float = 2.6
@export var flare_front: float = 0.55
@export var flare_back: float = 0.42
@export var body_half: float = 0.26
@export var crest_half: float = 0.1
@export var fold_amp: float = 0.16
@export var body_lean: float = 0.16
## The taper at the line's true ends, and the closed cut where a section
## of another form (or a gap) meets this one.
@export var end_cap: float = 1.9
@export var cut_cap: float = 0.14
@export var rise_seconds: float = 0.8
## Seconds the rise takes to run from one end to the other.
@export var rise_spread: float = 0.35
@export var collapse_seconds: float = 0.9
@export var freeze_seconds: float = 0.9
@export var strikes_per_second: float = 4.0
@export var light_energy: float = 2.5
@export var light_color: Color = Color(0.62, 0.48, 1.0)

## Raised in place by a reaction (the cubes were handed over): already
## standing, no rise. Set before the node enters the tree.
var formed: bool = false

## Per column (Vector2i): [owner instance id, line from, line to, world
## front (the way the curl faces)]: what a form raised over the same
## cubes later takes up.
static var _fronts: Dictionary = {}

var _from := Vector3.ZERO
var _to := Vector3.ZERO
var _has_line: bool = false
var _length: float = 0.0
var _count: int = 0
## Along-line metres of the cast line's ends, from local x 0.
var _line_s0: float = 0.0
var _line_s1: float = 0.0
var _columns: Dictionary[Vector2i, Array] = {}
var _column_samples: Dictionary[Vector2i, PackedInt32Array] = {}
var _cover := PackedInt32Array()
var _target := PackedFloat32Array()
var _progress := PackedFloat32Array()
var _delay := PackedFloat32Array()
var _fall := PackedFloat32Array()
var _foot := PackedFloat32Array()
var _top := PackedFloat32Array()
var _cap_h := PackedFloat32Array()
var _cap_w := PackedFloat32Array()
## +1: the curl faces local +Z; -1: local -Z.
var _lean: float = 1.0
var _along0: float = 0.0
var _tile0: float = 0.0
var _tile_len: float = TILE
var _body: MeshInstance3D
var _skirt: MeshInstance3D
var _image: Image
var _levels := ImageTexture.new()
var _body_mat: ShaderMaterial
var _skirt_mat: ShaderMaterial
var _time: float = 0.0
var _frozen_at: float = 0.0
var _seed: float = 0.0
var _ice: float = 0.0
var _surge: float = 0.0
var _dying: bool = false
var _fade: float = 1.0
var _linger: float = 0.0
## The continuous spray runs once the wave has risen.
var _flowing: bool = false

var _crest_spray: GPUParticles3D
var _crest_mist: GPUParticles3D
var _foot_spray: GPUParticles3D
var _foot_mist: GPUParticles3D
var _burst_spray: GPUParticles3D
var _burst_mist: GPUParticles3D
var _clump_mesh: QuadMesh
var _mist_mesh: QuadMesh
var _second_burst: float = -1.0
var _second_samples := PackedInt32Array()

var _arcs: Arcs
var _light: OmniLight3D
var _flash_left: float = 0.0
var _restrikes: int = 0
var _glow: float = 0.0


func set_line(from: Vector3, to: Vector3) -> void:
	_from = from
	_to = to
	_has_line = Vector2(to.x - from.x, to.z - from.z).length_squared() > 0.0001


## Faces the curl away from point (the caster).
func lean_away_from(point: Vector3) -> void:
	if _count == 0:
		return
	var side: float = (point - global_position).dot(global_basis.z)
	_lean = -signf(side) if absf(side) > 0.001 else 1.0
	_record_front()
	_apply_lean()


## Raises the wave over cells (CloudCells). Called once, right after the
## wall is placed.
func show_cubes(cells: Array) -> void:
	_seed = randf_range(0.0, 100.0)
	_time = randf_range(0.0, 50.0)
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
	var before: Array = _front_before()
	if not before.is_empty():
		_inherit(before[0])
		if not _has_line:
			set_line(before[1], before[2])
	_frozen_at = _time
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
	var dir2 := Vector2(dir.x, dir.z)
	_along0 = Vector2(origin.x, origin.z).dot(dir2)
	# the modules: anchored at the cast line's start, a whole number of them
	# along it, so every form over the same line shares the same tiles
	var line_len: float = Vector2(_to.x - _from.x, _to.z - _from.z).length()
	_tile0 = Vector2(_from.x, _from.z).dot(dir2)
	_tile_len = line_len / maxf(roundf(line_len / TILE), 1.0) if line_len > 0.5 else TILE
	_line_s0 = -s_min
	_line_s1 = line_len - s_min
	if not before.is_empty():
		var front: Vector3 = before[3]
		_lean = -1.0 if front.dot(global_basis.z) < 0.0 else 1.0
	_record_front()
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
	_fall.resize(_count)
	_cap_h.resize(_count)
	_cap_w.resize(_count)
	for i in _count:
		_target[i] = 1.0 if _cover[i] > 0 else 0.0
		_progress[i] = _target[i] if formed else 0.0
		_delay[i] = 0.0 if formed else rise_spread * float(i) / maxf(_count - 1, 1) + 0.04 * (1.0 + sin(float(i) * 0.37 + _seed * 6.0))
		_fall[i] = 0.0
	_image = Image.create(_count, 2, false, Image.FORMAT_RGBAF)
	_write_levels()
	_levels.set_image(_image)
	_build()
	if mode == Mode.ICE:
		_burst(Hydro._cold_puff_mesh, _standing(), 0.3, 0.9)
	elif not formed:
		_surge = 1.0
		_burst(null, _standing(), 0.0, 0.0)


## Cubes that ran out: their stretch of the wave topples and splashes down.
func recede_cubes(cells: Array) -> void:
	var gone := _remove(cells)
	if gone.is_empty():
		return
	for i in gone:
		_target[i] = 0.0
		_fall[i] = 1.0 if mode != Mode.ICE else 0.0
	if mode != Mode.ICE:
		_collapse_splash(gone)
	_refresh_emitters()


## Cubes another form of the wall took in place (a section freezing, the
## wall electrifying, ice melting): gone at once, no fall, no splash; the
## new visual stands right there.
func hand_over_cubes(cells: Array) -> void:
	var gone := _remove(cells)
	for i in gone:
		_target[i] = 0.0
		_progress[i] = 0.0
		_delay[i] = 0.0
		_fall[i] = 0.0
	if not gone.is_empty():
		_write_levels()
		_refresh_emitters()


func dissipate() -> void:
	if _dying:
		return
	_dying = true
	for e: GPUParticles3D in [_crest_spray, _crest_mist, _foot_spray, _foot_mist]:
		if e:
			e.emitting = false
	if _count == 0:
		queue_free()
		return
	var standing := _standing()
	for i in _count:
		if _target[i] > 0.0:
			_target[i] = 0.0
			_fall[i] = 1.0 if mode != Mode.ICE else 0.0
	if mode == Mode.ICE:
		_burst(Hydro._glitter_mesh, standing, 0.5, 1.4)
	else:
		_collapse_splash(standing)
	if _arcs:
		_arcs.show_arcs([] as Array[Arcs.Arc])


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		var me: int = get_instance_id()
		for column in _fronts.keys():
			if _fronts[column][0] == me:
				_fronts.erase(column)


func _process(delta: float) -> void:
	if _count == 0:
		return
	_time += delta
	var rise: float = maxf(rise_seconds, 0.01)
	var fall: float = maxf(collapse_seconds if mode != Mode.ICE else 0.3, 0.01)
	var still: bool = true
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
	_write_levels()
	if not _flowing and not _dying and _risen():
		_flowing = true
		_refresh_emitters()
	_surge = maxf(_surge - delta / 1.6, 0.0)
	if _second_burst >= 0.0:
		_second_burst -= delta
		if _second_burst < 0.0:
			_burst(null, _second_samples, 0.0, 0.0)
	if mode == Mode.ICE and _ice < 1.0:
		_ice = minf(_ice + delta / freeze_seconds, 1.0)
	if mode == Mode.ELECTRIFIED and not _dying:
		_electrify(delta)
	if _dying:
		if mode == Mode.ICE:
			_fade = maxf(_fade - delta / 0.45, 0.0)
		if still:
			_linger += delta
			if _linger > 1.6:
				queue_free()
				return
	for m: ShaderMaterial in [_body_mat, _skirt_mat]:
		m.set_shader_parameter("time", _time)
		m.set_shader_parameter("ice", _ice)
		m.set_shader_parameter("fade", _fade)
	_skirt_mat.set_shader_parameter("surge", _surge)


# ------------------------------------------------------------------ layout

## A new form over cubes another held takes its seed and clock: the same
## stretch of the same wave (ice keeps the pose the water had).
func _inherit(owner_id: int) -> void:
	var prev: Object = instance_from_id(owner_id)
	if prev == null or not is_instance_valid(prev) or not ("_seed" in prev):
		return
	_seed = prev._seed
	_time = prev._time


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


## Samples no column covers borrow the nearest covered one's foot and top.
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
		_foot[i] = _ground_y(Vector3(i * STEP, _foot[i], 0.0), _foot[i])


func _ground_y(local: Vector3, fallback: float) -> float:
	var space := get_world_3d().direct_space_state
	var from: Vector3 = to_global(local + Vector3.UP * 0.5)
	var query := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 1.0, 1)
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		return fallback
	return to_local(hit.position).y


static func _ease_out_back(p: float) -> float:
	var c: float = 1.5
	var q: float = p - 1.0
	return 1.0 + (c + 1.0) * q * q * q + c * q * q


func _write_levels() -> void:
	_find_caps()
	for i in _count:
		var p: float = clampf(_progress[i], 0.0, 1.0)
		# rising overshoots a little and settles; falling eases down
		var level: float = _ease_out_back(p) if _target[i] > 0.0 else p * p * (3.0 - 2.0 * p)
		_image.set_pixel(i, 0, Color(level, _foot[i], _top[i], _fall[i]))
		_image.set_pixel(i, 1, Color(_cap_h[i], _cap_w[i], 0.0, 0.0))
	if _levels.get_width() > 0:
		_levels.update(_image)


## The end caps: per run of standing samples, a long elliptical taper
## where the run ends at the cast line's end, a short closed cut where it
## ends anywhere else (a section of another form, a gap).
func _find_caps() -> void:
	var i: int = 0
	while i < _count:
		if not (_target[i] > 0.0 or _progress[i] > 0.0):
			_cap_h[i] = 0.0
			_cap_w[i] = 0.0
			i += 1
			continue
		var a: int = i
		while i < _count and (_target[i] > 0.0 or _progress[i] > 0.0):
			i += 1
		var b: int = i - 1
		var sa: float = a * STEP - STEP * 0.5
		var sb: float = b * STEP + STEP * 0.5
		var cap_a: float = end_cap if (not _has_line or sa < _line_s0 + 0.5) else cut_cap
		var cap_b: float = end_cap if (not _has_line or sb > _line_s1 - 0.5) else cut_cap
		var run: float = sb - sa
		cap_a = minf(cap_a, run * 0.45)
		cap_b = minf(cap_b, run * 0.45)
		for k in range(a, b + 1):
			var s: float = k * STEP
			var da: float = s - sa
			var db: float = sb - s
			_cap_h[k] = minf(_taper(da / cap_a, cap_a), _taper(db / cap_b, cap_b))
			_cap_w[k] = minf(_ellipse(da / (cap_a * 0.6)), _ellipse(db / (cap_b * 0.6)))


## A long cap eases down (the wave lowers and rolls off); a short cut
## closes round.
func _taper(c: float, length: float) -> float:
	if length < 0.5:
		return _ellipse(c)
	var x: float = clampf(c, 0.0, 1.0)
	return 0.12 + 0.88 * (1.0 - pow(1.0 - x, 2.2))


static func _ellipse(c: float) -> float:
	var x: float = clampf(c, 0.0, 1.0)
	return sqrt(x * (2.0 - x))


## The line and front recorded for these columns by the form that held
## them before, or [].
func _front_before() -> Array:
	for column: Vector2i in _columns:
		if _fronts.has(column) and _fronts[column][0] != get_instance_id():
			return _fronts[column]
	return []


func _record_front() -> void:
	var front: Vector3 = global_basis.z * _lean
	for column: Vector2i in _columns:
		_fronts[column] = [get_instance_id(), _from, _to, front]


func _apply_lean() -> void:
	if _body_mat == null:
		return
	for m: ShaderMaterial in [_body_mat, _skirt_mat]:
		m.set_shader_parameter("lean", _lean)
	_body.mesh = _body_mesh()
	_refresh_emitters()


func _hash(k: float, salt: float) -> float:
	var v: float = sin(k * 127.1 + _seed * 31.7 + salt * 57.31) * 43758.5453
	return v - floorf(v)


## The wave's surface in local space at sample i, spine share u (0 foot ..
## 1 lip tip), side (-1 back, +1 front): the shader's ww_point at full
## level with no folds or churn (the emitters' and arcs' anchor).
func _wave_point(i: int, u: float, side: float) -> Vector3:
	var t: float = _frozen_at if mode == Mode.ICE else _time
	var xw: float = _along0 + i * STEP
	var f: float = (xw - _tile0) / _tile_len
	var k: float = floorf(f)
	var s: float = f - k
	var win: float = pow(sin(PI * s), 2.0)
	var h1: float = _hash(k, 1.0)
	var h2: float = _hash(k, 2.0)
	var h3: float = _hash(k, 3.0)
	var ch: float = 1.0 + 0.05 * cos(TAU * s) \
			+ win * (0.2 * (2.0 * h1 - 1.0) + 0.04 * sin(2.0 * TAU * s + TAU * h2))
	var cap: float = maxf(_cap_h[i], 0.05)
	var hh: float = maxf(_top[i] - _foot[i], 0.05) * ch * cap
	var a: float = curl_angle * (1.0 + 0.12 * cos(TAU * s + 0.8) + win * 0.22 * (2.0 * h2 - 1.0))
	a = clampf(a * lerpf(0.2, 1.0, cap), 0.0, 3.0)
	var r: float = minf(curl_radius * (0.85 + 0.3 * h3 * win + 0.1 * ch), hh * 0.28 + 0.005)
	var a0: float = atan(2.0 * body_lean)
	var l1: float = maxf(hh - r * (sin(minf(a0 + a, PI * 0.5)) - sin(a0)), 0.0)
	var d: float = u * (l1 + r * a)
	var p: Vector2
	var tn: Vector2
	var lip: float = 0.0
	if d <= l1 or a < 0.001:
		var dd: float = minf(d, l1)
		p = Vector2(body_lean * dd * dd / maxf(l1, 0.01), dd)
		tn = Vector2(2.0 * body_lean * dd / maxf(l1, 0.01), 1.0).normalized()
	else:
		var ph: float = (d - l1) / r
		var an: float = a0 + ph
		p = Vector2(body_lean * l1, l1) + r * Vector2(cos(a0) - cos(an), sin(an) - sin(a0))
		tn = Vector2(sin(an), cos(an))
		lip = ph / a
	var n := Vector2(tn.y, -tn.x)
	var tb: float = lerpf(body_half, crest_half, smoothstep(0.0, 0.85, d / maxf(hh, 0.05)))
	tb *= 1.0 + 0.45 * sin(PI * clampf(lip * 1.4, 0.0, 1.0))
	tb *= sqrt(maxf(1.0 - smoothstep(0.84, 1.0, u), 0.0))
	var flare: float = (flare_front if side > 0.0 else flare_back) * exp(-d / 0.5)
	var th: float = (tb + flare) * _cap_w[i]
	var q: Vector2 = p + n * th * side
	return Vector3(i * STEP, _foot[i] + q.y, q.x * _lean)


## Spine share of the top of the crest at sample i.
func _crest_u(i: int) -> float:
	var best: float = 0.8
	var top: float = -INF
	for k in 11:
		var u: float = lerpf(0.55, 1.0, k / 10.0)
		var y: float = _wave_point(i, u, -1.0).y
		if y > top:
			top = y
			best = u
	return best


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
	_body_mat = ShaderMaterial.new()
	_body_mat.shader = BODY_SHADER
	_skirt_mat = ShaderMaterial.new()
	_skirt_mat.shader = SKIRT_SHADER
	_skirt_mat.render_priority = 1
	for m: ShaderMaterial in [_body_mat, _skirt_mat]:
		m.set_shader_parameter("levels", _levels)
		m.set_shader_parameter("samples", _count)
		m.set_shader_parameter("mode", int(mode))
		m.set_shader_parameter("length_m", (_count - 1) * STEP)
		m.set_shader_parameter("along0", _along0)
		m.set_shader_parameter("seed", _seed)
		m.set_shader_parameter("lean", _lean)
		m.set_shader_parameter("tile0", _tile0)
		m.set_shader_parameter("tile_len", _tile_len)
		m.set_shader_parameter("curl_r", curl_radius)
		m.set_shader_parameter("curl_a", curl_angle)
		m.set_shader_parameter("flare_front", flare_front)
		m.set_shader_parameter("flare_back", flare_back)
		m.set_shader_parameter("body_half", body_half)
		m.set_shader_parameter("crest_half", crest_half)
		m.set_shader_parameter("fold_amp", fold_amp)
		m.set_shader_parameter("body_lean", body_lean)
		m.set_shader_parameter("frozen_at", _frozen_at)
		m.set_shader_parameter("time", _time)
	var tallest: float = 0.0
	for i in _count:
		tallest = maxf(tallest, _top[i])
	var aabb := AABB(Vector3(-1.0, -1.0, -3.0), Vector3(_count * STEP + 2.0, tallest + 3.0, 6.0))
	_body = MeshInstance3D.new()
	_body.mesh = _body_mesh()
	_body.material_override = _body_mat
	_body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_body.custom_aabb = aabb
	add_child(_body)
	_skirt = MeshInstance3D.new()
	_skirt.mesh = _skirt_mesh()
	_skirt.material_override = _skirt_mat
	_skirt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_skirt.custom_aabb = aabb
	add_child(_skirt)
	Hydro._ensure_shared()
	_clump_mesh = _sprite(0, Color(0.92, 0.97, 1.0), Color(0.5, 0.86, 0.9), 0.95)
	_mist_mesh = _sprite(1, Color(0.86, 0.94, 0.98), Color(0.5, 0.85, 0.9), 0.5)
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


func _sprite(kind: int, col: Color, tint: Color, density: float) -> QuadMesh:
	var m := ShaderMaterial.new()
	m.shader = SPRAY_SHADER
	m.render_priority = 2
	m.set_shader_parameter("kind", kind)
	m.set_shader_parameter("col", col)
	m.set_shader_parameter("tint", tint)
	m.set_shader_parameter("density", density)
	var q := QuadMesh.new()
	q.material = m
	return q


## The cross-section ring (up the back face to the lip tip, down the front
## face) swept along the line; the shader shapes it. Rings bunch toward
## the curl, where the profile turns fastest. Wound so the outside faces
## out whichever way it leans.
func _body_mesh() -> ArrayMesh:
	var profile: Array[Vector2] = []  # (u, side)
	for r in ROWS + 1:
		profile.append(Vector2(_row_u(r), -1.0))
	for r in range(ROWS, -1, -1):
		profile.append(Vector2(_row_u(r), 1.0))
	var p_count: int = profile.size()
	var cols: int = (_count - 1) * SUB + 1
	var length: float = (_count - 1) * STEP
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	for i in cols:
		var u: float = float(i) / maxf(cols - 1, 1)
		for p in profile:
			verts.append(Vector3(u * length, p.x * 3.0, p.y * 0.3))
			normals.append(Vector3(0.0, 0.0, p.y))
			uvs.append(Vector2(u, p.x))
			uv2s.append(Vector2(p.y, 0.0))
	var flip: bool = _lean > 0.0
	var indices := PackedInt32Array()
	for i in cols - 1:
		for p in p_count - 1:
			var a: int = i * p_count + p
			var b: int = a + p_count
			if flip:
				indices.append_array([a, b + 1, a + 1, a, b, b + 1])
			else:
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


## Ring r's spine share: denser toward the crest and the lip.
static func _row_u(r: int) -> float:
	var x: float = float(r) / ROWS
	return 1.0 - pow(1.0 - x, 1.35)


## The base's splash sheets: per side, two layers of strips along the
## line, v from the foot out to the torn rim.
func _skirt_mesh() -> ArrayMesh:
	var cols: int = (_count - 1) * SUB + 1
	var length: float = (_count - 1) * STEP
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var indices := PackedInt32Array()
	for side: float in [-1.0, 1.0]:
		for layer in 2:
			var base: int = verts.size()
			for i in cols:
				var u: float = float(i) / maxf(cols - 1, 1)
				for r in SKIRT_ROWS + 1:
					var v: float = float(r) / SKIRT_ROWS
					verts.append(Vector3(u * length, v, side * 0.5))
					uvs.append(Vector2(u, v))
					uv2s.append(Vector2(side, float(layer)))
			for i in cols - 1:
				for r in SKIRT_ROWS:
					var a: int = base + i * (SKIRT_ROWS + 1) + r
					var b: int = a + SKIRT_ROWS + 1
					indices.append_array([a, b, b + 1, a, b + 1, a + 1])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


# ------------------------------------------------------------------ particles

func _spray_pm(dir: Vector3, spread: float, v_min: float, v_max: float, s_min: float, s_max: float,
		grav: float) -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_POINTS
	pm.direction = dir
	pm.spread = spread
	pm.initial_velocity_min = v_min
	pm.initial_velocity_max = v_max
	pm.gravity = Vector3(0, -grav, 0)
	pm.damping_min = 0.6
	pm.damping_max = 1.4
	pm.scale_min = s_min
	pm.scale_max = s_max
	pm.scale_curve = Hydro.curve_tex([Vector2(0, 0.5), Vector2(0.3, 1.0), Vector2(1.0, 1.4)])
	pm.color_ramp = Hydro.alpha_ramp([0.0, 0.1, 0.55, 1.0], [0.0, 1.0, 0.7, 0.0])
	pm.lifetime_randomness = 0.35
	pm.angle_min = 0.0
	pm.angle_max = 360.0
	return pm


func _mist_pm(dir: Vector3, spread: float, v_min: float, v_max: float, s_min: float, s_max: float) -> ParticleProcessMaterial:
	var pm := _spray_pm(dir, spread, v_min, v_max, s_min, s_max, -0.08)
	pm.damping_min = 0.5
	pm.damping_max = 1.0
	pm.scale_curve = Hydro.curve_tex([Vector2(0, 0.5), Vector2(0.4, 1.0), Vector2(1.0, 1.6)])
	pm.color_ramp = Hydro.alpha_ramp([0.0, 0.15, 0.5, 1.0], [0.0, 0.8, 0.45, 0.0])
	return pm


func _make_water_emitters() -> void:
	var n: float = _count * STEP
	# whitewater torn off the crest, thrown forward the way it breaks
	_crest_spray = Hydro.emitter(self, _spray_pm(Vector3.UP, 30.0, 0.6, 1.8, 0.08, 0.2, 5.5),
			_clump_mesh, maxi(6, roundi(n * 14.0)), 0.9, false, 0.0)
	_crest_mist = Hydro.emitter(self, _mist_pm(Vector3.UP, 40.0, 0.3, 0.9, 0.5, 1.0),
			_mist_mesh, maxi(4, roundi(n * 4.0)), 1.6, false, 0.0)
	# the churn at the foot: clumps thrown out and up, mist rolling off
	var fp := _spray_pm(Vector3(0, 0, 1), 28.0, 1.0, 2.6, 0.12, 0.3, 7.0)
	fp.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_DIRECTED_POINTS
	_foot_spray = Hydro.emitter(self, fp, _clump_mesh, maxi(6, roundi(n * 16.0)), 0.8, false, 0.0)
	var fm := _mist_pm(Vector3(0, 0, 1), 50.0, 0.3, 0.9, 0.5, 1.1)
	fm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_DIRECTED_POINTS
	_foot_mist = Hydro.emitter(self, fm, _mist_mesh, maxi(4, roundi(n * 4.0)), 1.6, false, 0.0)
	for e: GPUParticles3D in [_crest_spray, _crest_mist, _foot_spray, _foot_mist]:
		e.interpolate = false
		e.visibility_aabb = AABB(Vector3(-2, -1, -5), Vector3(n + 4.0, 8.0, 10.0))
	_flowing = formed
	_refresh_emitters()


func _make_bursts() -> void:
	var n: float = _count * STEP
	var bp := _spray_pm(Vector3(0, 0, 1), 35.0, 1.6, 4.0, 0.18, 0.42, 8.0)
	bp.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_DIRECTED_POINTS
	_burst_spray = Hydro.emitter(self, bp, _clump_mesh, maxi(10, roundi(n * 16.0)), 1.1, true, 0.8)
	var bm := _mist_pm(Vector3(0, 0, 1), 60.0, 0.5, 1.6, 0.7, 1.5)
	bm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_DIRECTED_POINTS
	_burst_mist = Hydro.emitter(self, bm, _mist_mesh, maxi(6, roundi(n * 6.0)), 1.8, true, 0.8)
	for e: GPUParticles3D in [_burst_spray, _burst_mist]:
		e.interpolate = false
		e.visibility_aabb = AABB(Vector3(-2, -1, -5), Vector3(n + 4.0, 8.0, 10.0))


## A stretch toppling: one splash as it starts to go, a bigger one as it
## lands.
func _collapse_splash(samples: PackedInt32Array) -> void:
	_surge = 1.0
	_burst(null, samples, 0.0, 0.0)
	_second_samples = samples
	_second_burst = collapse_seconds * 0.6


## One-shot splash (mesh null) bursting out of the foot both ways, or a
## puff of mesh over the wave's faces, along samples.
func _burst(mesh: Mesh, samples: PackedInt32Array, v_min: float, v_max: float) -> void:
	if samples.is_empty() or _burst_spray == null:
		return
	var pts := PackedVector3Array()
	var nrm := PackedVector3Array()
	if mesh == null:
		for i in samples:
			for side: float in [-1.0, 1.0]:
				pts.append(_wave_point(i, 0.0, side) + Vector3.UP * 0.1)
				nrm.append(Vector3(0.0, 1.0, 0.55 * side * _lean).normalized())
		_set_points(_burst_spray, pts, nrm)
		_burst_spray.restart()
		_burst_mist.draw_pass_1 = _mist_mesh
		var pm: ParticleProcessMaterial = _burst_mist.process_material
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_DIRECTED_POINTS
		pm.initial_velocity_min = 0.5
		pm.initial_velocity_max = 1.6
	else:
		_burst_mist.draw_pass_1 = mesh
		var pm: ParticleProcessMaterial = _burst_mist.process_material
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_POINTS
		pm.direction = Vector3.UP
		pm.initial_velocity_min = v_min
		pm.initial_velocity_max = v_max
		for i in samples:
			for side: float in [-1.0, 1.0]:
				pts.append(_wave_point(i, randf(), side))
				nrm.append(Vector3.UP)
	_set_points(_burst_mist, pts, nrm)
	_burst_mist.restart()


func _refresh_emitters() -> void:
	if _crest_spray == null:
		return
	var crest := PackedVector3Array()
	var crest_n := PackedVector3Array()
	var feet := PackedVector3Array()
	var feet_n := PackedVector3Array()
	for i in _count:
		if _target[i] <= 0.0 or _cap_h[i] < 0.3:
			continue
		var cu: float = _crest_u(i)
		crest.append(_wave_point(i, cu, -1.0))
		crest_n.append(Vector3.UP)
		crest.append(_wave_point(i, lerpf(cu, 1.0, 0.6), 1.0))
		crest_n.append(Vector3.UP)
		for side: float in [-1.0, 1.0]:
			feet.append(_wave_point(i, 0.0, side) + Vector3.UP * 0.08)
			feet_n.append(Vector3(0.0, 1.0, 0.7 * side * _lean).normalized())
	var any: bool = not crest.is_empty()
	if any:
		_set_points(_crest_spray, crest, crest_n)
		_set_points(_crest_mist, crest, crest_n)
		_set_points(_foot_spray, feet, feet_n)
		_set_points(_foot_mist, feet, feet_n)
	# thrown forward, the way the crest breaks
	(_crest_spray.process_material as ParticleProcessMaterial).direction = Vector3(0.0, 0.8, 0.6 * _lean).normalized()
	(_crest_mist.process_material as ParticleProcessMaterial).direction = Vector3(0.0, 0.5, 0.85 * _lean).normalized()
	for e: GPUParticles3D in [_crest_spray, _crest_mist, _foot_spray, _foot_mist]:
		e.emitting = any and not _dying and _flowing


func _set_points(e: GPUParticles3D, points: PackedVector3Array, normals: PackedVector3Array) -> void:
	var image := Image.create(points.size(), 1, false, Image.FORMAT_RGBF)
	var nimage := Image.create(points.size(), 1, false, Image.FORMAT_RGBF)
	for i in points.size():
		image.set_pixel(i, 0, Color(points[i].x, points[i].y, points[i].z))
		var nn: Vector3 = normals[i]
		nimage.set_pixel(i, 0, Color(nn.x, nn.y, nn.z))
	var pm: ParticleProcessMaterial = e.process_material
	pm.emission_point_texture = ImageTexture.create_from_image(image)
	pm.emission_normal_texture = ImageTexture.create_from_image(nimage)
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
	var c: float = clampf(hum + _glow, 0.0, 1.5)
	_body_mat.set_shader_parameter("charge", c)
	_skirt_mat.set_shader_parameter("charge", c)


## A bolt along the crest, or down a face, where the wave stands.
func _strike() -> void:
	var standing: Array[int] = []
	for i in _count:
		if _target[i] > 0.0 and _progress[i] >= 1.0 and _cap_h[i] > 0.5:
			standing.append(i)
	if standing.is_empty():
		_arcs.show_arcs([] as Array[Arcs.Arc])
		return
	var i: int = standing[randi() % standing.size()]
	var side: float = 1.0 if randf() < 0.5 else -1.0
	var a := _wave_point(i, _crest_u(i), -1.0)
	var b: Vector3
	if randf() < 0.55:
		var j: int = clampi(i + randi_range(6, 14) * (1 if randf() < 0.5 else -1), 0, _count - 1)
		if _target[j] <= 0.0:
			j = i
		b = _wave_point(j, _crest_u(j) - randf_range(0.0, 0.15), -1.0)
	else:
		var k: int = clampi(i + randi_range(-3, 3), 0, _count - 1)
		b = _wave_point(k, randf_range(0.02, 0.2), side)
	var arc := Arcs.Arc.new(Arcs.channel(to_global(a), to_global(b), 4, 0.35), 0.05)
	arc.reveal_to = 1.0
	_arcs.show_arcs([arc] as Array[Arcs.Arc])
	_arcs.set_brightness(1.0, 0.6)
	_flash_left = 0.09
	_glow = 1.0
	_light.global_position = to_global(a.lerp(b, 0.5))
