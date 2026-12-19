class_name DecalSurface
extends Decal
## A surface drawn on the ground: Grease, Water, Ice, Blood... the film
## over one SurfacePatch's cells. A Decal, so it drapes over steps and
## slopes. A Decal can't run a shader, so `film` (a canvas_item shader
## built on film_passes.gdshaderinc) draws its albedo, normal map and,
## when it `glows`, emission in small SubViewports, redrawn only while
## the cells change. A glow and ripples can also move: once settled,
## `loop_frames` pictures of them are drawn and then played on a loop, so
## they animate without redrawing. A Decal doesn't show a ViewportTexture, so each
## redraw is copied into an ImageTexture.
##
## SurfaceManager hands it cells: show_cells() spreads new ones out from
## where they were cast, recede_cells() thins some away, set_cells() swaps
## the set at once, dissipate() recedes the lot. The shader reads the
## cells as a mask texture, one texel per cell, so a merged patch draws as
## one pool. The mask is flat: a cell paints every floor inside the
## decal's box above and below it. Units wear Unit.RENDER_LAYER, which
## cull_mask leaves out, so the film paints the floor and not their feet.

## After each new picture of the film is in the decal's textures: what
## a film merged into this one waits for before it frees itself.
signal drawn

## Cells of padding round the mask, room for the outline to wander out.
const PAD: int = 2
## How far a decal reaches above and below its cells' floors.
const REACH_Y: float = 1.2

## The look, edited in the inspector; each pass draws a copy of it.
@export var film: ShaderMaterial
## Also draw the film's emission pass, into texture_emission.
@export var glows: bool = false
## Also draw the film's ORM pass (film_pass 3: r occlusion, g roughness,
## b metallic) into texture_orm, so gloss can vary over the film (Water:
## mirror-smooth water, a duller wet band round it). Off, the whole film
## is one `roughness`.
@export var orm_pass: bool = false
## Pixels drawn per meter of film, and the most along either side.
@export var pixels_per_meter: float = 64.0
@export var max_resolution: int = 1024
@export var spread_seconds: float = 0.6
@export var recede_seconds: float = 1.5
## How many pictures of what moves - the glow when it glows, the normal
## map when `ripples_move` - to draw once it has settled, looped at
## loop_fps (the shader loops on loop_phase). 0 holds it still.
@export var loop_frames: int = 0
@export var loop_fps: float = 10.0
@export var ripples_move: bool = false
## Low: the film is glossy, so it catches the scene's lights.
@export var roughness: float = 0.12
## Off: the normal pictures aren't put on the floor (the floor keeps its
## own normals, so a film on a slope isn't lit as if flat); they still
## loop, for `sheen` to ripple with.
@export var normal_on_floor: bool = true
## A sheet draped over the cells with this material (Water:
## water_sheen.gdshader, the sky mirrored on the water). It is handed the
## decal's box, ORM picture (needs `orm_pass`) and current normal
## picture, and rebuilt whenever the cells change. Null: none.
@export var sheen: ShaderMaterial
## How far above the cells' floors the sheet lies.
@export var sheen_lift: float = 0.02
## Also hand the film `edge_sdf`, a texel per mask cell holding meters
## from the cells' outline (Euclidean, + inside, - outside), and
## `patch_radius_m`, the most meters in. With it a film draws an outline
## that is round at any size (water_film: the outline is that distance
## pushed by noise scaled to the patch) instead of the cells' staircase
## or a 4-neighbour depth's straight 45-degree runs.
@export var distance_field: bool = false

var _sheen: MeshInstance3D
## The normal picture showing now, for the sheen.
var _normal_now: Texture2D
## The film_pass each viewport/canvas/material/texture draws, in order.
var _passes: Array[int] = []
var _materials: Array[ShaderMaterial] = []
var _viewports: Array[SubViewport] = []
var _canvases: Array[ColorRect] = []
var _textures: Array[ImageTexture] = []
var _mask: ImageTexture
## distance_field's texture, redrawn when the cells change.
var _sdf: ImageTexture
var _sdf_stale: bool = true
## Where _sdf lies: its corner and size in meters on the XZ plane.
var _sdf_origin_m: Vector2
var _sdf_size_m: Vector2
var _copy_pending: bool = false
## Per loop picture, its texture for each pass that moves, by pass.
var _loop: Array[Dictionary] = []
## Which loop picture is being drawn; -1 while none is.
var _loop_drawing: int = -1
## Cells shown, by key; dying ones stay until they've receded.
var _live: Dictionary[Vector2i, SurfaceCell] = {}
## When each cell starts arriving / receding, in seconds.
var _arrive: Dictionary[Vector2i, float] = {}
var _dying: Dictionary[Vector2i, float] = {}
## Redraw next frame even though nothing animates.
var _dirty: bool = false
var _shown: bool = false
## The box of the mask last drawn, applied with its picture, and its
## cells for _cells_shown() when they changed.
var _box_centre: Vector3
var _box_size: Vector3
var _box_cells: Array[SurfaceCell] = []
var _box_pending: bool = false
## The cell set changed since _cells_shown() last saw it.
var _cells_dirty: bool = false
## The films' shared clock (_now): one frame's delta counted once,
## whichever film processes first.
static var _film_clock: float = 0.0
static var _film_clock_frame: int = -1


func _ready() -> void:
	_passes.assign([0, 1])
	if glows:
		_passes.append(2)
	if orm_pass:
		_passes.append(3)
	for film_pass in _passes:
		var viewport := SubViewport.new()
		viewport.size = Vector2i(4, 4)
		viewport.disable_3d = true
		viewport.transparent_bg = true
		viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		var canvas := ColorRect.new()
		var material := film.duplicate() as ShaderMaterial
		material.set_shader_parameter("film_pass", film_pass)
		canvas.material = material
		viewport.add_child(canvas)
		add_child(viewport)
		_viewports.append(viewport)
		_canvases.append(canvas)
		_materials.append(material)
	for _viewport in _viewports:
		var blank := Image.create(4, 4, false, Image.FORMAT_RGBA8)
		_textures.append(ImageTexture.create_from_image(blank))
	_show_textures()
	RenderingServer.frame_post_draw.connect(_copy_drawn)
	var orm := Image.create(4, 4, false, Image.FORMAT_RGB8)
	orm.fill(Color(1.0, roughness, 0.0))
	texture_orm = ImageTexture.create_from_image(orm)
	if sheen:
		_sheen = MeshInstance3D.new()
		# Placed in world space: the decal's box moves as the cells change.
		_sheen.top_level = true
		# On the units' layer, which decals leave out: this film and any
		# other would otherwise paint over the sheet.
		_sheen.layers = 1 << (Unit.RENDER_LAYER - 1)
		_sheen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_sheen.material_override = sheen.duplicate()
		add_child(_sheen)


## The patch is now `cells`. Those in `fresh` spread out from `from`,
## the furthest (`reach` away) arriving last; others already shown stay
## as they are, and any not shown yet appear at once. With front_seconds,
## they arrive instead with a front shot out from `from` (in 3D) that
## reaches `reach` in front_seconds, fast then slowing - Fire Breath's
## gust, so its ground catches as the fire washes over it - setting off
## front_delay seconds from now (the Hydrosphere's pulse, which bursts a
## moment after the hit that casts it).
func show_cells(cells: Array[SurfaceCell], fresh: Array[SurfaceCell], from: Vector3, reach: float, front_seconds: float = 0.0, front_delay: float = 0.0) -> void:
	var now: float = _now()
	for cell in fresh:
		if front_seconds > 0.0:
			var u: float = clampf(cell.centre().distance_to(from) / maxf(reach, SurfaceGrid.CELL), 0.0, 1.0)
			_arrive[cell.key] = now + front_delay + front_seconds * (1.0 - sqrt(1.0 - u))
			_dying.erase(cell.key)
			continue
		var d: float = Vector2(cell.centre().x - from.x, cell.centre().z - from.z).length()
		_arrive[cell.key] = now + spread_seconds * 0.6 * clampf(d / maxf(reach, SurfaceGrid.CELL), 0.0, 1.0)
		_dying.erase(cell.key)
	for cell in cells:
		if not _live.has(cell.key) and not _arrive.has(cell.key):
			_arrive[cell.key] = -INF
		_live[cell.key] = cell
	_changed()


## The film's outline for VFX that lie on it (GroundOutline): the
## distance field the film's own edge is drawn from, with where it lies,
## as {sdf, origin_m, size_m}, or empty before the first draw or without
## distance_field.
func outline() -> Dictionary:
	if not _sdf:
		return {}
	return {"sdf": _sdf, "origin_m": _sdf_origin_m, "size_m": _sdf_size_m}


## Thins `cells` away, then drops them.
func recede_cells(cells: Array[SurfaceCell]) -> void:
	var now: float = _now()
	for cell in cells:
		if _live.has(cell.key) and not _dying.has(cell.key):
			_dying[cell.key] = now
	_changed()


## The patch is now just `cells`, at once: what's left of a film another
## surface was cast over, once that one has spread over the rest.
func set_cells(cells: Array[SurfaceCell]) -> void:
	var keep: Dictionary[Vector2i, SurfaceCell] = {}
	for cell in cells:
		keep[cell.key] = cell
		if not _live.has(cell.key):
			_arrive[cell.key] = -INF
	for key in _live.keys():
		if not keep.has(key):
			_arrive.erase(key)
			_dying.erase(key)
	_live = keep
	_changed()


## Drops `keys` at once, without the recede: for cells another film
## takes over one by one as its own covers them (burning ground over
## grease). Nothing else calls it.
func drop_cells(keys: Array[Vector2i]) -> void:
	for key in keys:
		_live.erase(key)
		_arrive.erase(key)
		_dying.erase(key)
	_changed()


## Recedes every cell, then frees itself.
func dissipate() -> void:
	var now: float = _now()
	for key in _live:
		if not _dying.has(key):
			_dying[key] = now
	_changed()


## Called with the cells each time the decal's box moves to fit a new
## picture: for what stands on the cells (Fire's flames).
func _cells_shown(_cells: Array[SurfaceCell]) -> void:
	pass


func _changed() -> void:
	_shown = true
	_dirty = true
	_cells_dirty = true
	_sdf_stale = true
	# The loop pictured the old cells.
	_loop.clear()
	_loop_drawing = -1


## Game time, not the wall clock: films spread and recede in step with
## the spells' VFX (which run on _process delta) through slow frames,
## time scale and pause.
func _now() -> float:
	return _film_clock


func _process(delta: float) -> void:
	var tick: int = Engine.get_process_frames()
	if tick != _film_clock_frame:
		_film_clock_frame = tick
		_film_clock += delta
	if not _shown:
		return
	var now: float = _now()
	for key in _dying.keys():
		if now - _dying[key] >= recede_seconds:
			_dying.erase(key)
			_live.erase(key)
			_arrive.erase(key)
			_changed()
	if _live.is_empty():
		queue_free()
		return
	if _animating(now) or _dirty:
		_dirty = false
		_draw_mask(now)
	elif not _moving_passes().is_empty() and loop_frames > 0 and _loop.is_empty() and _loop_drawing < 0 and not _copy_pending:
		_draw_loop(0)
	if loop_frames > 0 and _loop.size() == loop_frames:
		var frame: Dictionary = _loop[int(now * loop_fps) % loop_frames]
		if frame.has(1):
			_normal_now = frame[1]
			if normal_on_floor:
				texture_normal = frame[1]
			if _sheen:
				_sheen.material_override.set_shader_parameter("ripple_map", frame[1])
		if frame.has(2):
			texture_emission = frame[2]


## Paints the cells into the mask and redraws the passes from it.
func _draw_mask(now: float) -> void:
	var low := Vector2i(1 << 30, 1 << 30)
	var high := -low
	var y_low: float = INF
	var y_high: float = -INF
	for key in _live:
		low = low.min(key)
		high = high.max(key)
		y_low = minf(y_low, _live[key].y)
		y_high = maxf(y_high, _live[key].y)
	var origin: Vector2i = low - Vector2i(PAD, PAD)
	var dims: Vector2i = high - low + Vector2i(1, 1) + Vector2i(PAD, PAD) * 2
	var image := Image.create(dims.x, dims.y, false, Image.FORMAT_RGBA8)
	var depth: Dictionary[Vector2i, float] = _depths()
	for key in _live:
		image.set_pixelv(key - origin, _mask_texel(key, now, depth[key]))
	if _mask and _mask.get_size() == Vector2(dims):
		_mask.update(image)
	else:
		_mask = ImageTexture.create_from_image(image)
	var size_m := Vector2(dims) * SurfaceGrid.CELL
	var pixels := Vector2i((size_m * pixels_per_meter).round()).clamp(Vector2i(4, 4), Vector2i(max_resolution, max_resolution))
	for i in _viewports.size():
		_viewports[i].size = pixels
		_canvases[i].size = Vector2(pixels)
		_viewports[i].render_target_update_mode = SubViewport.UPDATE_ONCE
	if distance_field and (_sdf_stale or not _sdf or _sdf.get_size() != Vector2(dims)):
		_sdf_stale = false
		_draw_distances(origin, dims)
	for material in _materials:
		material.set_shader_parameter("cell_mask", _mask)
		material.set_shader_parameter("mask_cells", Vector2(dims))
		material.set_shader_parameter("origin_m", Vector2(origin) * SurfaceGrid.CELL)
		material.set_shader_parameter("size_m", size_m)
	var corner := Vector3(origin.x * SurfaceGrid.CELL, 0.0, origin.y * SurfaceGrid.CELL)
	_box_size = Vector3(size_m.x, y_high - y_low + REACH_Y * 2.0, size_m.y)
	_box_centre = corner + Vector3(size_m.x * 0.5, (y_low + y_high) * 0.5, size_m.y * 0.5)
	if _cells_dirty:
		_cells_dirty = false
		_box_cells.assign(_live.values())
		_box_pending = true
	_copy_pending = true


## Whether the film is still changing and must be redrawn this frame:
## while cells spread in or recede.
func _animating(now: float) -> bool:
	for key in _arrive:
		if now - _arrive[key] < spread_seconds * 0.4:
			return true
	return not _dying.is_empty()


## One cell's texel in the mask (film_common.gdshaderinc): r coverage, g
## meters in from the edge / 4, a how far its recede has run. A film
## that reads its mask its own way (fire_ground.gd) writes its own.
func _mask_texel(key: Vector2i, now: float, depth: float) -> Color:
	var ramp: float = maxf(spread_seconds * 0.4, 0.001)
	var arrival: float = clampf((now - _arrive.get(key, -INF)) / ramp, 0.0, 1.0)
	arrival = arrival * arrival * (3.0 - 2.0 * arrival)
	var recede: float = clampf((now - _dying[key]) / recede_seconds, 0.0, 1.0) if _dying.has(key) else 0.0
	return Color(arrival * (1.0 - recede), clampf(depth / 4.0, 0.0, 1.0), 0.0, recede)


## Meters in from the patch's edge for each cell: the edge cells half a
## cell, each step further in one cell more.
func _depths() -> Dictionary[Vector2i, float]:
	var depth: Dictionary[Vector2i, float] = {}
	var frontier: Array[Vector2i] = []
	for key in _live:
		for step in SurfaceGrid.NEIGHBOURS:
			if not _live.has(key + step):
				depth[key] = SurfaceGrid.CELL * 0.5
				frontier.append(key)
				break
	var i: int = 0
	while i < frontier.size():
		var key: Vector2i = frontier[i]
		i += 1
		for step in SurfaceGrid.NEIGHBOURS:
			var next: Vector2i = key + step
			if _live.has(next) and not depth.has(next):
				depth[next] = depth[key] + SurfaceGrid.CELL
				frontier.append(next)
	return depth


## distance_field: meters from the live cells' outline at each mask
## texel's centre, + inside and - outside, into `edge_sdf`, and the most
## meters in into `patch_radius_m`. Two Euclidean distance transforms
## (to the nearest outside cell, to the nearest inside one), each half a
## cell short of the centre-to-centre distance, since the outline runs
## along the cells' sides.
func _draw_distances(origin: Vector2i, dims: Vector2i) -> void:
	var inside := PackedByteArray()
	inside.resize(dims.x * dims.y)
	for key in _live:
		var at: Vector2i = key - origin
		inside[at.y * dims.x + at.x] = 1
	var to_out: PackedFloat32Array = _nearest(inside, dims, 0)
	var to_in: PackedFloat32Array = _nearest(inside, dims, 1)
	var image := Image.create(dims.x, dims.y, false, Image.FORMAT_RF)
	var most: float = 0.0
	for y in dims.y:
		for x in dims.x:
			var i: int = y * dims.x + x
			var d: float
			if inside[i] == 1:
				d = (to_out[i] - 0.5) * SurfaceGrid.CELL
				most = maxf(most, d)
			else:
				d = -(to_in[i] - 0.5) * SurfaceGrid.CELL
			image.set_pixel(x, y, Color(d, 0.0, 0.0))
	if _sdf and _sdf.get_size() == Vector2(dims):
		_sdf.update(image)
	else:
		_sdf = ImageTexture.create_from_image(image)
	_sdf_origin_m = Vector2(origin) * SurfaceGrid.CELL
	_sdf_size_m = Vector2(dims) * SurfaceGrid.CELL
	for material in _materials:
		material.set_shader_parameter("edge_sdf", _sdf)
		material.set_shader_parameter("patch_radius_m", most)


## Per texel, the distance in cells to the nearest texel whose `inside`
## is `site` (an 8SSEDT sweep: each texel takes the best offset of the
## neighbours already swept, forward then back). With no such texel the
## edge of the mask counts as one, a pad away.
func _nearest(inside: PackedByteArray, dims: Vector2i, site: int) -> PackedFloat32Array:
	var far := Vector2i(1 << 12, 1 << 12)
	var near: Array[Vector2i] = []
	near.resize(dims.x * dims.y)
	for i in near.size():
		near[i] = Vector2i.ZERO if inside[i] == site else far
	var forward: Array[Vector2i] = [Vector2i(-1, 0), Vector2i(0, -1), Vector2i(-1, -1), Vector2i(1, -1)]
	var back: Array[Vector2i] = [Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(-1, 1)]
	for y in dims.y:
		for x in dims.x:
			_relax(near, dims, x, y, forward)
		for x in range(dims.x - 1, -1, -1):
			_relax(near, dims, x, y, [Vector2i(1, 0)])
	for y in range(dims.y - 1, -1, -1):
		for x in range(dims.x - 1, -1, -1):
			_relax(near, dims, x, y, back)
		for x in dims.x:
			_relax(near, dims, x, y, [Vector2i(-1, 0)])
	var out := PackedFloat32Array()
	out.resize(near.size())
	for i in near.size():
		var o: Vector2i = near[i]
		if o == far:
			var y: int = i / dims.x
			var x: int = i % dims.x
			out[i] = float(mini(mini(x, dims.x - 1 - x), mini(y, dims.y - 1 - y)) + 1)
		else:
			out[i] = Vector2(o).length()
	return out


func _relax(near: Array[Vector2i], dims: Vector2i, x: int, y: int, steps: Array[Vector2i]) -> void:
	var i: int = y * dims.x + x
	var best: Vector2i = near[i]
	var best_d: int = best.length_squared()
	for step in steps:
		var nx: int = x + step.x
		var ny: int = y + step.y
		if nx < 0 or ny < 0 or nx >= dims.x or ny >= dims.y:
			continue
		var o: Vector2i = near[ny * dims.x + nx]
		if o.x >= 1 << 12:
			continue
		var c: Vector2i = o + step
		var d: int = c.length_squared()
		if d < best_d:
			best = c
			best_d = d
	near[i] = best


func _exit_tree() -> void:
	RenderingServer.frame_post_draw.disconnect(_copy_drawn)


## The passes the loop pictures: 1 normal, 2 emission.
func _moving_passes() -> Array[int]:
	var passes: Array[int] = []
	if ripples_move:
		passes.append(1)
	if glows:
		passes.append(2)
	return passes


func _draw_loop(frame: int) -> void:
	_loop_drawing = frame
	for film_pass in _moving_passes():
		_materials[_passes.find(film_pass)].set_shader_parameter("loop_phase", float(frame) / loop_frames)
		_viewports[_passes.find(film_pass)].render_target_update_mode = SubViewport.UPDATE_ONCE


## After the frame that redrew the viewports, their pictures into the
## decal's textures, and the decal's box onto the cells they picture.
func _copy_drawn() -> void:
	if _loop_drawing >= 0 and not _copy_pending:
		var frame: Dictionary = {}
		for film_pass in _moving_passes():
			var image: Image = _viewports[_passes.find(film_pass)].get_texture().get_image()
			image.convert(Image.FORMAT_RGBA8)
			frame[film_pass] = ImageTexture.create_from_image(image)
		_loop.append(frame)
		if _loop.size() < loop_frames:
			_draw_loop(_loop.size())
		else:
			_loop_drawing = -1
		return
	if not _copy_pending:
		return
	_copy_pending = false
	for i in _viewports.size():
		var image: Image = _viewports[i].get_texture().get_image()
		# A film shader's first draws come out empty while its pipeline is
		# still compiling: draw again until there is something to show.
		if i == 0 and image.is_invisible() and _dying.is_empty():
			_dirty = true
		image.convert(Image.FORMAT_RGBA8)
		_textures[i] = ImageTexture.create_from_image(image)
	_show_textures()
	global_position = _box_centre
	size = _box_size
	if _box_pending:
		_box_pending = false
		if _sheen:
			_drape_sheen(_box_cells)
		_cells_shown(_box_cells)
	_feed_sheen()
	drawn.emit()


func _show_textures() -> void:
	texture_albedo = _textures[0]
	_normal_now = _textures[1]
	texture_normal = _textures[1] if normal_on_floor else null
	if glows:
		texture_emission = _textures[_passes.find(2)]
	if orm_pass:
		texture_orm = _textures[_passes.find(3)]


## Hands the sheen the decal's box and pictures.
func _feed_sheen() -> void:
	if not _sheen:
		return
	var material := _sheen.material_override as ShaderMaterial
	material.set_shader_parameter("box_corner", Vector2(_box_centre.x - _box_size.x * 0.5, _box_centre.z - _box_size.z * 0.5))
	material.set_shader_parameter("box_size", Vector2(_box_size.x, _box_size.z))
	material.set_shader_parameter("orm_map", texture_orm)
	material.set_shader_parameter("ripple_map", _normal_now)
	material.set_shader_parameter("wet_roughness", film.get_shader_parameter("wet_roughness"))
	material.set_shader_parameter("water_roughness", film.get_shader_parameter("water_roughness"))


## The sheen's mesh: a vertex at each cell's centre, on its floor, and
## out over a PAD-cell ring (for the outline to wander into) at the
## average floor of the cells near it; quads between them. No physics:
## the cells already know their floors, and between centres the sheet
## runs straight, which a puddle's few meters of ground allow.
func _drape_sheen(cells: Array[SurfaceCell]) -> void:
	var floor_of: Dictionary[Vector2i, float] = {}
	for cell in cells:
		floor_of[cell.key] = cell.y
	var heights: Dictionary[Vector2i, float] = {}
	for cell in cells:
		for dx in range(-PAD, PAD + 1):
			for dz in range(-PAD, PAD + 1):
				var key: Vector2i = cell.key + Vector2i(dx, dz)
				if heights.has(key):
					continue
				if floor_of.has(key):
					heights[key] = floor_of[key]
					continue
				var total: float = 0.0
				var count: int = 0
				for ax in range(-PAD, PAD + 1):
					for az in range(-PAD, PAD + 1):
						var near: Vector2i = key + Vector2i(ax, az)
						if floor_of.has(near):
							total += floor_of[near]
							count += 1
				heights[key] = total / count
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var corners: Array[Vector2i] = [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 0), Vector2i(1, 1), Vector2i(0, 1)]
	for key in heights:
		if not (heights.has(key + Vector2i(1, 0)) and heights.has(key + Vector2i(0, 1)) and heights.has(key + Vector2i(1, 1))):
			continue
		for step in corners:
			var at: Vector2i = key + step
			var point: Vector3 = SurfaceGrid.centre_of(at, heights[at] + sheen_lift)
			var hx: float = heights.get(at + Vector2i(1, 0), heights[at]) - heights.get(at - Vector2i(1, 0), heights[at])
			var hz: float = heights.get(at + Vector2i(0, 1), heights[at]) - heights.get(at - Vector2i(0, 1), heights[at])
			st.set_normal(Vector3(-hx, SurfaceGrid.CELL * 2.0, -hz).normalized())
			st.set_uv(Vector2(point.x, point.z))
			st.add_vertex(point)
	st.index()
	st.generate_tangents()
	_sheen.mesh = st.commit()
