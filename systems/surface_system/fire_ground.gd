extends DecalSurface
## The burning ground, the Fire surface's look: the ground itself burning,
## with separate tongues of flame licking up out of it. The film
## (fire_ground_film.gdshader) is a dark burnt crust with a broken edge and
## heat glowing in it, drawn three times with different hot beds - this
## decal's emission and the Heat decals' - and faded between, so the heat
## drifts about slowly without a looped flipbook. Over the whole patch a
## low layer (fire_ground_low.gdshader) lays flame and glow on the ground
## in world space, projected from the depth buffer so it follows the
## terrain with no per-cell pieces or seams, and keeps full coverage at
## any size. Flame ribbons (fire_wall_ribbon.gdshaderinc, the Wall of
## Fire's method) stand on the cells in three layers: a dark backing, the
## body, and thin tall tongues with a hot core; fewer and lower toward
## the patch's edge. One world-space burn field
## (fire_ground_field.gdshaderinc, ported in _field) decides hot, char
## and burnt-out for the film, the low layer and the ribbons alike, so
## the ribbons cluster where the ground burns hottest, burnt-out gaps
## stay ash under the flames; but every live cell burns, the field only
## says how strongly. The film's and low layer's outline breaks both
## ways about the cells' true edge (fg_outline), so the fire looks as big
## as it is. Past the area cap only the ribbons thin, mostly the coolest,
## so the clusters stay whole. Embers rise, a low haze shimmers, and a
## light or two flicker with how much burns. At night the flames, glow
## and light take back most of the camera's raised exposure
## (exposure_compensation), so the stack stays orange, not white.
##
## Each ribbon is placed from its cell's key, so a merge or a new cast
## never reshuffles what already burns: cells catch on their arrival
## time, a cell put out (water, grease, its rounds running out) lets its
## own flames die down. Everything runs on one accumulated clock shared
## by every burning ground, so merged fires keep their flames' phase, and
## pause and time scale hold them. The older look (fire.tscn) is kept.
##
## Burnt ground is no puddle, so it neither arrives nor leaves as one. A
## patch catches from several points (earliest_catch, sudden_catch_seconds)
## and creeps out in fingers behind a thin bright front, leaving char. A
## cell that goes out loses its flame at once (they split and die at
## staggered times) and its glow within glow_seconds; its char keeps its
## outline and fades evenly over scorch_seconds. That scorch is visual
## only: the grid has already dropped the cell, and a fire catching on it
## takes it over, while other surfaces draw over it (SCORCH_SORTING).

const RIBBON: Shader = preload("res://systems/surface_system/fire_wall_ribbon.gdshader")
const BACKING: Shader = preload("res://systems/surface_system/fire_wall_backing.gdshader")
const HAZE: Shader = preload("res://systems/surface_system/fire_wall_haze.gdshader")
const LOW: Shader = preload("res://systems/surface_system/fire_ground_low.gdshader")
const CAUSTIC: Texture2D = preload("res://assets/vfx/fire/fire_caustic.png")
const HOLLOWS: Texture2D = preload("res://assets/vfx/fire/fire_hollows.png")
const SMOKE: Texture2D = preload("res://assets/vfx/fire/fire_smoke.png")
const Ignition = preload("res://systems/surface_system/fire_ignition.gd")

## Each layer: per_m2 = ribbons per square metre deep inside the patch,
## h = strip height (m; the flame shows about 70% of it), w = width (m),
## cool = the share of that density on the coolest burning ground (the
## field's hot ground has 2.2 times it), so short flames stand all over
## and the tall tongues cluster;
## life = seconds a ribbon lives before it is born again nearby, tall =
## chance of a ribbon a third taller, then shader values. The backing is
## mixed over the scene, the rest add light.
const LAYERS: Array[Dictionary] = [
	{"backing": true, "per_m2": 0.8, "cool": 0.6, "h": [0.5, 0.95], "w": [0.75, 1.05], "life": [1.6, 2.6], "tall": 0.0,
		"shader": {"foot_rise": 0.25, "foot_pinch": 0.5, "backing": 0.3, "solid": 0.45, "tip_width": 0.5, "shape_erosion": 0.7, "erosion_base": 0.0, "tiling": Vector2(0.6, 0.35)}},
	{"per_m2": 2.4, "cool": 0.7, "h": [0.7, 1.4], "w": [0.6, 1.0], "life": [1.0, 1.8], "tall": 0.08,
		"shader": {"foot_rise": 0.15, "foot_pinch": 0.5, "brightness": 0.9, "solid": 0.4, "tip_width": 0.3, "shape_erosion": 0.75, "erosion_base": 0.0, "heat_gain": 0.65, "heat_low": 0.3, "heat_falloff": 0.6, "rise_speed": 1.8, "tiling": Vector2(0.9, 0.45)}},
	{"per_m2": 0.9, "cool": 0.04, "h": [1.0, 1.8], "w": [0.35, 0.6], "life": [0.7, 1.3], "tall": 0.15,
		"shader": {"foot_rise": 0.12, "foot_pinch": 0.55, "brightness": 1.1, "solid": 0.3, "tip_width": 0.2, "shape_erosion": 0.85, "erosion_base": 0.05, "heat_gain": 0.6, "heat_low": 0.15, "heat_falloff": 0.7, "rise_speed": 2.2, "tiling": Vector2(1.3, 0.55)}},
]
## The burn field's zones (fire_ground_field.gdshaderinc burn_hot): where
## the ribbons cluster, densest and tallest where it is hottest.
const HOT_LOW := 0.52
const HOT_HIGH := 0.68
## Low fire first, then haze, so it bends only the world behind; then
## backing, body and tongues. Under the Wall of Fire's own (2 and up).
const LOW_PRIORITY := -2
const HAZE_PRIORITY := -1
const RIBBON_PRIORITIES: Array[int] = [0, 1, 1]
## A died-at time that never comes.
const NEVER := 1.0e6
## How often the scorch is redrawn as it fades.
const SCORCH_FPS := 8.0
## Once only scorch is left, under every other surface's decal (the
## nearest decal is drawn last, on top; Godot sorts them by distance less
## sorting_offset), so water, grease or blood landing on it cover it.
## While anything burns, sorted as any surface, as before.
const SCORCH_SORTING := -100.0
## How far the char has covered a cell taken from grease when the grease
## there goes: opaque enough that the gloss never shows through it.
const HANDOVER_COVER := 0.95

## How much area burns at full density; a bigger patch keeps only as many
## ribbons as this would have, mostly its hottest, so its clusters stay
## whole and the cooler ground between keeps a few short ones. The low
## fire and the glow cover it all.
@export var cap_square_metres: float = 45.0
## Within this far of the patch's edge the flames are lower and sparser.
@export var edge_metres: float = 0.8
## How far a ribbon may wander from its spot each life, in metres.
@export var wander: float = 0.18
## Short ribbons lean toward a pitched camera so they still read as
## flames from above (fire_wall_ribbon.gdshaderinc).
@export var lean_to_camera: float = 0.2
@export var soft_distance: float = 0.35
## Seconds a cell's flames take to catch, and to die once it is put out;
## each flame dies up to die_stagger later than its cell, so a dying fire
## splits into small fires going out one by one.
@export var catch_seconds: float = 0.35
@export var die_seconds: float = 0.7
@export var die_stagger: float = 0.4
## Seconds a cell that has gone out keeps any glow: its embers go out in
## place, one by one, and then it reads as safe.
@export var glow_seconds: float = 1.0
## Seconds the scorch a cell leaves takes to fade evenly into the ground.
## Visual only: the cell has left the grid, so nothing burns, saves or
## blocks there.
@export var scorch_seconds: float = 8.0
## Seconds a cell's catching stays fresh after it has caught: its burning
## front, and the fingers that creep ahead of it.
@export var fresh_seconds: float = 0.35
## The soonest share of its spread delay a cell may catch at, by a
## coarse noise over the patch: the fire starts at several points and
## creeps between them, never later than the round front would have.
@export_range(0.0, 1.0) var earliest_catch: float = 0.3
## Seconds over which ground that all catches at once (grease set alight,
## a front of no length) still catches from several points, by the same
## noise: one moment of glow over the whole patch read as molten.
@export var sudden_catch_seconds: float = 0.4
@export var embers_per_square_metre: float = 2.0
@export var max_embers: int = 70
@export var light_energy: float = 2.4
## Lights at most, one for every light_square_metres burning.
@export var max_lights: int = 2
@export var light_square_metres: float = 30.0
@export var light_shadows: bool = false
## How far the light's energy swings either side of it, and flares as
## cells catch (Ignition).
@export var flicker: float = 0.25
@export var light_flare: float = 1.0
@export var ignite_seconds: float = 1.1
## Haze sheets at most, one for every haze_square_metres.
@export var max_haze: int = 5
@export var haze_square_metres: float = 6.0
## Seconds for the heat to drift through its three pictures.
@export var heat_cycle_seconds: float = 7.0
## How far the heat's brightness swings as it drifts.
@export var heat_swing: float = 0.6
## How much of the camera's exposure above 1 the fire's own light takes
## back (1 = all of it). The night profile raises exposure to about 2.6
## to show a dark world, which would push the stacked additive flames,
## glow and light 2.6 times brighter, to white; fire gives its own light,
## so it should stay nearly as bright as by day. Day (exposure about 1)
## is untouched: it only ever dims.
@export_range(0.0, 1.0) var exposure_compensation: float = 0.8

## One cell's fire: its floor, when it catches and dies on the clock, and
## how far in from the burning edge it was last (m).
class Burn:
	var y: float
	var lit: float
	var died: float = NEVER
	var depth: float = 0.0

## The clock every burning ground shares, in seconds, from frame deltas.
static var _clock: float = 0.0
static var _clock_frame: int = -1
## Every burning ground in the tree, so one lit over another's scorch
## takes that scorch over.
static var _grounds: Array[Node] = []

@onready var _heat_decals: Array[Decal] = [$HeatB, $HeatC]
@onready var _embers: GPUParticles3D = $Embers

var _burns: Dictionary[Vector2i, Burn] = {}
## When each ribbon that came in after its cell had caught (the cap or the
## edge let it in later) caught, by Vector3i(key.x, key.y, layer).
var _late_lit: Dictionary[Vector3i, float] = {}
var _built: Dictionary[Vector3i, bool] = {}
var _ribbons: Array[MultiMeshInstance3D] = []
var _ribbon_materials: Array[ShaderMaterial] = []
var _haze: MultiMeshInstance3D
var _low: MeshInstance3D
var _low_material: ShaderMaterial
var _state: ImageTexture
var _lights: Array[OmniLight3D] = []
var _light_cells: Array[Array] = []
var _light_energy_base: float = 1.0
var _flash: float = 0.0
var _emission_base: float
## The char again, on the plants only (grass blades, ferns, nettles,
## bushes: XRaySilhouettes.SEE_THROUGH_LAYER), at any slope.
var _plant_decal: Decal
## Each additive material's own brightness, before exposure compensation.
var _brightness_base: Dictionary[ShaderMaterial, float] = {}
## What the fire's light is multiplied by for the camera's exposure.
var _exposure_scale: float = 1.0
## Scorched cells set alight again, by key: how faded their scorch was,
## so it darkens back as they catch rather than vanish and redraw.
var _rekindled: Dictionary[Vector2i, float] = {}
## Cells this fire took from another surface's film (grease set
## alight) -> that film. Each cell is handed over as the char covers it
## (HANDOVER_COVER): the grease goes, char and ash are there, and the
## grease ahead of the front still looks like grease. Left to the manager,
## the whole grease film stayed until this one had spread and then went
## at once, a glossy pool lit orange under the flames.
var _handover: Dictionary[Vector2i, DecalSurface] = {}
## When the fading scorch was last redrawn: a few times a second is
## smooth enough, not every frame.
var _faded_at: float = -INF


func _enter_tree() -> void:
	_grounds.append(self)


func _exit_tree() -> void:
	_grounds.erase(self)
	super()


func _ready() -> void:
	# A dying cell stays in the film for as long as its scorch shows.
	recede_seconds = scorch_seconds
	super()
	_emission_base = emission_energy
	# Two more pictures of the heat, for the Heat decals.
	for variant in [1, 2]:
		var viewport := SubViewport.new()
		viewport.size = Vector2i(4, 4)
		viewport.disable_3d = true
		viewport.transparent_bg = true
		viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		var canvas := ColorRect.new()
		var material := film.duplicate() as ShaderMaterial
		material.set_shader_parameter("film_pass", 2)
		material.set_shader_parameter("heat_variant", float(variant))
		canvas.material = material
		viewport.add_child(canvas)
		add_child(viewport)
		_viewports.append(viewport)
		_canvases.append(canvas)
		_materials.append(material)
		_textures.append(ImageTexture.create_from_image(Image.create(4, 4, false, Image.FORMAT_RGBA8)))
	for decal in _heat_decals:
		decal.cull_mask = cull_mask
		decal.normal_fade = normal_fade
	# The ground decals fade on faces turned from straight up (normal_fade,
	# to keep the char off walls and rocks), and a grass blade's or frond's
	# normal mostly is: so the plants standing in the fire kept their
	# green. This one paints only the plants, whatever way they face, with
	# the same film, so they char as their cells catch and come back as
	# the film recedes. Albedo only: the glow already reaches them. It
	# exists only while the fire does, so unburnt plants are untouched.
	_plant_decal = Decal.new()
	_plant_decal.name = "Plants"
	_plant_decal.cull_mask = 1 << (XRaySilhouettes.SEE_THROUGH_LAYER - 1)
	_plant_decal.normal_fade = 0.0
	_plant_decal.upper_fade = upper_fade
	_plant_decal.lower_fade = lower_fade
	_plant_decal.distance_fade_enabled = distance_fade_enabled
	_plant_decal.distance_fade_begin = distance_fade_begin
	_plant_decal.distance_fade_length = distance_fade_length
	add_child(_plant_decal)
	_embers.process_material = _embers.process_material.duplicate()
	# What stands in the fire wears the units' layer, which the ground
	# decals' cull_mask leaves out: a decal paints everything in its box,
	# so it would smear the char down every ribbon (as fire_wall.gd's volume).
	var unpainted: int = 1 << (Unit.RENDER_LAYER - 1)
	_embers.layers = unpainted
	for i in LAYERS.size():
		var instance := MultiMeshInstance3D.new()
		instance.layers = unpainted
		instance.top_level = true
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		instance.material_override = _layer_material(LAYERS[i], i)
		add_child(instance)
		instance.global_transform = Transform3D.IDENTITY
		_ribbons.append(instance)
	_low_material = ShaderMaterial.new()
	_low_material.shader = LOW
	_low_material.render_priority = LOW_PRIORITY
	_low_material.set_shader_parameter("caustic_noise", CAUSTIC)
	_low_material.set_shader_parameter("smoke_noise", SMOKE)
	_low_material.set_shader_parameter("cell_metres", SurfaceGrid.CELL)
	_low_material.set_shader_parameter("catch_seconds", catch_seconds)
	_low_material.set_shader_parameter("die_seconds", die_seconds)
	_low = MeshInstance3D.new()
	_low.layers = unpainted
	_low.top_level = true
	_low.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_low.material_override = _low_material
	add_child(_low)
	_ribbon_materials.append(_low_material)
	_brightness_base[_low_material] = 0.9
	_haze = MultiMeshInstance3D.new()
	_haze.layers = unpainted
	_haze.top_level = true
	_haze.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var haze := ShaderMaterial.new()
	haze.shader = HAZE
	haze.render_priority = HAZE_PRIORITY
	haze.set_shader_parameter("smoke_noise", SMOKE)
	haze.set_shader_parameter("strength", 0.005)
	haze.set_shader_parameter("use_clock", true)
	haze.set_shader_parameter("catch_seconds", catch_seconds)
	haze.set_shader_parameter("die_seconds", die_seconds)
	_haze.material_override = haze
	add_child(_haze)
	_haze.global_transform = Transform3D.IDENTITY
	_ribbon_materials.append(haze)


func _layer_material(layer: Dictionary, index: int) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = BACKING if layer.get("backing", false) else RIBBON
	material.render_priority = RIBBON_PRIORITIES[index]
	material.set_shader_parameter("caustic_noise", CAUSTIC)
	material.set_shader_parameter("hollow_noise", HOLLOWS)
	material.set_shader_parameter("smoke_noise", SMOKE)
	material.set_shader_parameter("use_clock", true)
	material.set_shader_parameter("lean_to_camera", lean_to_camera)
	material.set_shader_parameter("soft_distance", soft_distance)
	material.set_shader_parameter("catch_seconds", catch_seconds)
	material.set_shader_parameter("die_seconds", die_seconds)
	material.set_shader_parameter("sway", 0.2)
	material.set_shader_parameter("shrink_narrows", 1.0)
	var params: Dictionary = layer.shader
	for key: String in params:
		material.set_shader_parameter(key, params[key])
	if params.has("brightness"):
		_brightness_base[material] = params.brightness
	_ribbon_materials.append(material)
	return material


## The shared clock: every burning ground counts one frame's delta once.
func _now() -> float:
	return _clock


func show_cells(cells: Array[SurfaceCell], fresh: Array[SurfaceCell], from: Vector3, reach: float, front_seconds: float = 0.0, front_delay: float = 0.0) -> void:
	var now: float = _now()
	var is_fresh: Dictionary[Vector2i, bool] = {}
	var taken: Dictionary[Node, Array] = {}
	for cell in fresh:
		is_fresh[cell.key] = true
		# Lit over scorch, this fire's own or another's: the scorch stays
		# and darkens back as it catches.
		if _dying.has(cell.key):
			_rekindled[cell.key] = _scorch_fade(cell.key, now)
		else:
			_take_scorch(cell.key, now, taken)
			_take_film(cell.key)
	for other: Node in taken:
		drawn.connect(other._drop_scorch.bind(taken[other]), CONNECT_ONE_SHOT)
	var was_live: Dictionary[Vector2i, bool] = {}
	for key in _live:
		was_live[key] = true
	super(cells, fresh, from, reach, front_seconds, front_delay)
	for cell in fresh:
		# Several starts: some ground catches well ahead of the round front.
		var start: float = smoothstep(0.25, 0.75, _field_noise(Vector2(cell.key) * SurfaceGrid.CELL / 0.8 + Vector2(51.3, 7.7)))
		if _arrive[cell.key] > now:
			_arrive[cell.key] = now + (_arrive[cell.key] - now) * lerpf(earliest_catch, 1.0, start)
		else:
			_arrive[cell.key] = now + start * sudden_catch_seconds
	_front_across_film(fresh, from, now)
	var merged: Array[Node] = []
	for cell in cells:
		var burn: Burn = _burns.get(cell.key)
		var burning: bool = burn != null and burn.died >= NEVER
		if burn == null:
			burn = Burn.new()
			_burns[cell.key] = burn
		burn.y = cell.y
		if is_fresh.has(cell.key):
			# Catches as the film reaches it, unless it burns already.
			if not burning:
				burn.lit = _arrive[cell.key] + spread_seconds * 0.15
		elif not was_live.has(cell.key):
			# Taken over from a fire merged into this one: burning already,
			# and that fire's scorch comes along before it is freed.
			burn.lit = -NEVER
			var other: Node = _holder_of(cell.key)
			if other and not merged.has(other):
				merged.append(other)
		burn.died = NEVER
	for other in merged:
		_adopt_scorch(other)
	_changed()


## How far the scorch of a gone-out cell has faded, 0..1: held a while,
## then evenly away, over scorch_seconds.
func _scorch_fade(key: Vector2i, now: float) -> float:
	if not _dying.has(key):
		return 0.0
	return smoothstep(0.2, 1.0, (now - _dying[key]) / maxf(scorch_seconds, 0.001))


## Another burning ground in this world whose scorch covers key gives it
## to this one: its own picture drops it once this one's shows it.
func _take_scorch(key: Vector2i, now: float, taken: Dictionary[Node, Array]) -> void:
	for other: Node in _grounds:
		if other == self or not is_instance_valid(other) or other.get_world_3d() != get_world_3d():
			continue
		if other._dying.has(key):
			_rekindled[key] = other._scorch_fade(key, now)
			if not taken.has(other):
				taken[other] = []
			taken[other].append(key)
			return


## Another surface's film (not burning ground) drawing key: this fire
## takes the cell over from it as the char reaches it (_hand_over).
func _take_film(key: Vector2i) -> void:
	for other: Node in get_parent().get_children():
		if other is DecalSurface and other.get_script() != get_script() and not other.is_queued_for_deletion() and other._live.has(key):
			_handover[key] = other
			return


## Grease set alight: the fire runs across it from where it was lit,
## reaching the far side in sudden_catch_seconds, a ragged front. The
## manager makes every cell of it fire at once; caught at random spots
## all over, the grease looked lit everywhere before it had burnt. The
## last cell's char has covered it before the manager drops what is left
## of the grease film (spread_seconds after it was lit).
func _front_across_film(fresh: Array[SurfaceCell], from: Vector3, now: float) -> void:
	var far: float = 0.0
	for cell in fresh:
		if _handover.has(cell.key):
			far = maxf(far, Vector2(cell.centre().x - from.x, cell.centre().z - from.z).length())
	if far <= 0.0:
		return
	var ramp: float = maxf(spread_seconds * 0.4, 0.001)
	var seconds: float = minf(sudden_catch_seconds, spread_seconds - ramp * HANDOVER_COVER - 0.05)
	for cell in fresh:
		if not _handover.has(cell.key):
			continue
		var u: float = Vector2(cell.centre().x - from.x, cell.centre().z - from.z).length() / far
		var rag: float = _field_noise(Vector2(cell.key) * SurfaceGrid.CELL / 0.5 + Vector2(13.1, 77.9))
		_arrive[cell.key] = now + seconds * clampf(u * 0.85 + rag * 0.15, 0.0, 1.0)


## Drops from their old film the taken cells the char now covers.
func _hand_over(now: float) -> void:
	if _handover.is_empty():
		return
	var ramp: float = maxf(spread_seconds * 0.4, 0.001)
	var due: Dictionary[DecalSurface, Array] = {}
	for key: Vector2i in _handover.keys():
		var film: DecalSurface = _handover[key]
		var cover: float = (now - _arrive.get(key, INF)) / ramp
		if not is_instance_valid(film) or not _live.has(key) or _dying.has(key):
			_handover.erase(key)
		elif cover >= HANDOVER_COVER:
			_handover.erase(key)
			if not due.has(film):
				due[film] = [] as Array[Vector2i]
			due[film].append(key)
	for film: DecalSurface in due:
		film.drop_cells(due[film])


func _drop_scorch(keys: Array) -> void:
	for key: Vector2i in keys:
		if _dying.has(key):
			_dying.erase(key)
			_live.erase(key)
			_arrive.erase(key)
			_burns.erase(key)
			_rekindled.erase(key)
	_changed()


## The other burning ground in this world that burns key.
func _holder_of(key: Vector2i) -> Node:
	for other: Node in _grounds:
		if other != self and is_instance_valid(other) and other.get_world_3d() == get_world_3d() and other._live.has(key) and not other._dying.has(key):
			return other
	return null


## A fire merged into this one is freed once this one shows its cells:
## its scorch moves here first, with its times (one clock), so it goes on
## fading where it was.
func _adopt_scorch(other: Node) -> void:
	for key: Vector2i in other._dying:
		if _live.has(key):
			continue
		_live[key] = other._live[key]
		_dying[key] = other._dying[key]
		_arrive[key] = other._arrive.get(key, -INF)
		if other._burns.has(key):
			_burns[key] = other._burns[key]
		if other._rekindled.has(key):
			_rekindled[key] = other._rekindled[key]


func recede_cells(cells: Array[SurfaceCell]) -> void:
	super(cells)
	for cell in cells:
		if _burns.has(cell.key) and _burns[cell.key].died >= NEVER:
			_burns[cell.key].died = _dying.get(cell.key, _now())


func set_cells(cells: Array[SurfaceCell]) -> void:
	var keep: Dictionary[Vector2i, bool] = {}
	for cell in cells:
		keep[cell.key] = true
		if not _burns.has(cell.key):
			var burn := Burn.new()
			burn.y = cell.y
			burn.lit = -NEVER
			_burns[cell.key] = burn
	# Burning cells another surface was cast over go at once, under its
	# film, their flames dying away; the scorch of cells already out is no
	# cell of the grid's, so it stays and fades.
	var shown: Array[SurfaceCell] = cells.duplicate()
	var now: float = _now()
	for key: Vector2i in _live:
		if keep.has(key):
			continue
		if _dying.has(key):
			shown.append(_live[key])
		elif _burns.has(key) and _burns[key].died >= NEVER:
			_burns[key].died = now
	super(shown)


func dissipate() -> void:
	super()
	for key: Vector2i in _burns:
		if _burns[key].died >= NEVER:
			_burns[key].died = _now()
	_embers.emitting = false


func _process(delta: float) -> void:
	var frame: int = Engine.get_process_frames()
	if frame != _clock_frame:
		_clock_frame = frame
		_clock += delta
	super(delta)
	if not is_inside_tree() or is_queued_for_deletion():
		return
	var now: float = _now()
	for material in _ribbon_materials:
		material.set_shader_parameter("clock", now)
	_compensate_exposure()
	_sort_under_when_out()
	# Flames whose cell went out and have died away leave.
	var gone: bool = false
	for key: Vector2i in _burns.keys():
		var burn: Burn = _burns[key]
		if burn.died < NEVER and now - burn.died > die_seconds + die_stagger:
			_burns.erase(key)
			gone = true
	if gone:
		_rebuild()
	for key: Vector2i in _rekindled.keys():
		if not _live.has(key) or (now - _arrive.get(key, -INF) > spread_seconds and not _dying.has(key)):
			_rekindled.erase(key)
	_hand_over(now)
	# The heat drifts between its three pictures, never all dim at once;
	# the three always sum to emission_energy (the weights sum to 1.5).
	var turn: float = now / maxf(heat_cycle_seconds, 0.1) * TAU
	var decals: Array[Decal] = [self, _heat_decals[0], _heat_decals[1]]
	for i in 3:
		var weight: float = 0.5 + 0.5 * cos(turn - i * TAU / 3.0)
		decals[i].emission_energy = _emission_base * _exposure_scale * (1.0 - heat_swing + heat_swing * 2.0 * weight) / 3.0
	_light_flicker(now)


## The flames, glow and light take back exposure_compensation of the
## camera's exposure above 1, as CharacterLightRig's lights do.
func _compensate_exposure() -> void:
	var camera: Camera3D = get_viewport().get_camera_3d()
	var exposure: float = CharacterLightRig._exposure(camera) if camera else 1.0
	_exposure_scale = minf(1.0, pow(exposure, -exposure_compensation))
	for material: ShaderMaterial in _brightness_base:
		material.set_shader_parameter("brightness", _brightness_base[material] * _exposure_scale)


## Each light burns as brightly as its cells do, flaring as they catch.
func _light_flicker(now: float) -> void:
	var total: float = 0.0
	var count: int = 0
	_flash = 0.0
	# Lights beyond the groups are hidden (_place_lights keeps them).
	for i in mini(_lights.size(), _light_cells.size()):
		var burn: float = 0.0
		for key: Vector2i in _light_cells[i]:
			if _burns.has(key):
				var presence: float = _presence(_burns[key], now)
				# Dark until the grease under it is char: lit, it shone orange.
				if _handover.has(key):
					presence = 0.0
				burn += presence
				var caught: float = (now - _burns[key].lit) / maxf(ignite_seconds, 0.001)
				_flash = maxf(_flash, Ignition.flash(caught) * presence)
		total += burn
		count += _light_cells[i].size()
		burn /= maxf(_light_cells[i].size(), 1.0)
		var p: float = now + i * 1.7
		var swing: float = sin(p * 11.0) * 0.5 + sin(p * 17.3 + 1.3) * 0.3 + sin(p * 29.1 + 2.1) * 0.2
		_lights[i].light_energy = _light_energy_base * _exposure_scale * burn * (1.0 + swing * flicker + light_flare * _flash)
	_embers.amount_ratio = total / maxf(count, 1.0)


## How alight a cell's flames are, 0..1, as fire_wall_presence.gdshaderinc
## has it.
func _presence(burn: Burn, now: float) -> float:
	var caught: float = clampf((now - burn.lit) / catch_seconds, 0.0, 1.0)
	var died: float = clampf((now - burn.died) / die_seconds, 0.0, 1.0)
	return caught * (1.0 - died)


## The film was redrawn with new cells: stand the flames on them. Here
## rather than as the cells come, so flames taken over from a fire merged
## into this one appear on the frame that fire is freed.
func _cells_shown(_cells: Array[SurfaceCell]) -> void:
	_rebuild()


func _rebuild() -> void:
	if _burns.is_empty():
		for instance in _ribbons:
			instance.multimesh = null
		_haze.multimesh = null
		_low.mesh = null
		return
	_measure_depths()
	var now: float = _now()
	var burning: int = 0
	for key: Vector2i in _burns:
		if _burns[key].died >= NEVER:
			burning += 1
	var area: float = maxf(burning, 1) * SurfaceGrid.CELL * SurfaceGrid.CELL
	var thin: float = minf(1.0, cap_square_metres / area)
	var bounds := _bounds()
	_place_low()
	var built: Dictionary[Vector3i, bool] = {}
	for i in LAYERS.size():
		_ribbons[i].multimesh = _layer_mesh(LAYERS[i], i, thin, now, built)
		_ribbons[i].custom_aabb = bounds
	for id: Vector3i in _late_lit.keys():
		if not built.has(id):
			_late_lit.erase(id)
	_built = built
	_place_haze(bounds)
	_place_lights()
	_place_embers(area)


func _layer_mesh(layer: Dictionary, index: int, thin: float, now: float, built: Dictionary[Vector3i, bool]) -> MultiMesh:
	var h: Array = layer.h
	var w: Array = layer.w
	var life: Array = layer.life
	var transforms: Array[Transform3D] = []
	var customs: Array[Color] = []
	var colours: Array[Color] = []
	var cell_area: float = SurfaceGrid.CELL * SurfaceGrid.CELL
	# Ribbons cluster on the burn field's hot ground, fewer and shorter on
	# the cooler ground between.
	var chosen: Array[Vector2i] = []
	var heat: Dictionary[Vector2i, float] = {}
	for key: Vector2i in _burns:
		var hot: float = smoothstep(HOT_LOW, HOT_HIGH, _field((Vector2(key) + Vector2(0.5, 0.5)) * SurfaceGrid.CELL))
		var edge: float = smoothstep(0.0, edge_metres, _burns[key].depth - SurfaceGrid.CELL * 0.5)
		var chance: float = float(layer.per_m2) * cell_area * (hot * 2.2 + float(layer.cool)) * lerpf(0.35, 1.0, edge)
		if _rand(key, index * 16) < chance:
			chosen.append(key)
			heat[key] = hot
	# Past the cap the hottest ribbons stay, so the clusters stay whole and
	# shrink toward their middles, but the backing and body keep some on
	# the cooler ground too (`cool` of a lead), so none of it goes bare.
	# The same ones however often rebuilt.
	if thin < 1.0:
		var lead: float = float(layer.cool) * 3.0
		var rank: Dictionary[Vector2i, float] = {}
		for key in chosen:
			rank[key] = heat[key] + _rand(key, 97) * lead
		chosen.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
			return rank[a] > rank[b] or (rank[a] == rank[b] and _rand(a, 98) < _rand(b, 98)))
		chosen.resize(ceili(chosen.size() * thin))
	for key: Vector2i in chosen:
		var burn: Burn = _burns[key]
		var edge: float = smoothstep(0.0, edge_metres, burn.depth - SurfaceGrid.CELL * 0.5)
		var id := Vector3i(key.x, key.y, index)
		built[id] = true
		var lit: float = burn.lit
		if not _built.has(id) and burn.lit < now - catch_seconds and burn.died >= NEVER:
			# Let in now (a merge moved the edge, the cap eased): it catches.
			if not _late_lit.has(id):
				_late_lit[id] = now
		lit = maxf(lit, _late_lit.get(id, -NEVER))
		var spot := (Vector2(key) + Vector2(_rand(key, index * 16 + 1), _rand(key, index * 16 + 2))) * SurfaceGrid.CELL
		var r: float = _rand(key, index * 16 + 3)
		var tall: float = 1.33 if _rand(key, index * 16 + 4) < float(layer.tall) else 1.0
		var height: float = lerpf(h[0], h[1], pow(r, 1.4)) * tall * lerpf(0.45, 1.0, edge) * lerpf(0.65, 1.15, heat[key])
		var angle: float = _rand(key, index * 16 + 5) * TAU
		var along := Vector3(cos(angle), 0.0, sin(angle))
		var basis := Basis(along * wander, Vector3.UP * height, along.cross(Vector3.UP) * wander)
		transforms.append(Transform3D(basis, Vector3(spot.x, burn.y - 0.02, spot.y)))
		var width: float = lerpf(w[0], w[1], _rand(key, index * 16 + 6)) * lerpf(0.7, 1.0, edge)
		customs.append(Color(_rand(key, index * 16 + 7), lerpf(life[0], life[1], _rand(key, index * 16 + 8)), _rand(key, index * 16 + 9), width))
		var died: float = burn.died + (_rand(key, index * 16 + 10) * die_stagger if burn.died < NEVER else 0.0)
		colours.append(Color(lit, died, 0.0, 0.0))
	var strip := PlaneMesh.new()
	strip.orientation = PlaneMesh.FACE_Z
	strip.size = Vector2(1, 1)
	strip.center_offset = Vector3(0, 0.5, 0)
	strip.subdivide_depth = 6
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.use_custom_data = true
	multimesh.mesh = strip
	multimesh.instance_count = transforms.size()
	for i in transforms.size():
		multimesh.set_instance_transform(i, transforms[i])
		multimesh.set_instance_custom_data(i, customs[i])
		multimesh.set_instance_color(i, colours[i])
	return multimesh


## The low fire's box over the cells, and each cell's times, floor and
## depth for it to read (fire_ground_low.gdshader).
func _place_low() -> void:
	var low := Vector2i(1 << 30, 1 << 30)
	var high := -low
	var y_low: float = INF
	var y_high: float = -INF
	for key: Vector2i in _burns:
		low = low.min(key)
		high = high.max(key)
		y_low = minf(y_low, _burns[key].y)
		y_high = maxf(y_high, _burns[key].y)
	var origin: Vector2i = low - Vector2i(1, 1)
	var dims: Vector2i = high - low + Vector2i(3, 3)
	var image := Image.create(dims.x, dims.y, false, Image.FORMAT_RGBAF)
	image.fill(Color(NEVER, NEVER, 0.0, -1.0))
	for key: Vector2i in _burns:
		var burn: Burn = _burns[key]
		image.set_pixelv(key - origin, Color(burn.lit, burn.died, burn.y, burn.depth))
	if _state and Vector2i(_state.get_size()) == dims:
		_state.update(image)
	else:
		_state = ImageTexture.create_from_image(image)
	_low_material.set_shader_parameter("cell_state", _state)
	_low_material.set_shader_parameter("cell_origin", origin)
	var box := BoxMesh.new()
	var size_m := Vector2(dims) * SurfaceGrid.CELL
	box.size = Vector3(size_m.x, y_high - y_low + 2.0, size_m.y)
	_low.mesh = box
	_low.global_transform = Transform3D(Basis.IDENTITY, Vector3((origin.x + dims.x * 0.5) * SurfaceGrid.CELL, (y_low + y_high) * 0.5, (origin.y + dims.y * 0.5) * SurfaceGrid.CELL))


## Haze sheets over groups of cells, each as alight as its first cell.
func _place_haze(bounds: AABB) -> void:
	var groups: Array[Array] = _groups(clampi(roundi(_burning_keys().size() * SurfaceGrid.CELL * SurfaceGrid.CELL / haze_square_metres), 1, max_haze))
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	var quad := QuadMesh.new()
	quad.size = Vector2(1, 1)
	quad.center_offset = Vector3(0, 0.5, 0)
	multimesh.mesh = quad
	multimesh.instance_count = groups.size()
	for i in groups.size():
		var middle := _middle(groups[i])
		var reach: float = sqrt(groups[i].size()) * SurfaceGrid.CELL
		var basis := Basis(Vector3.RIGHT * (reach * 1.3 + 0.8), Vector3.UP * 1.3, Vector3.BACK)
		multimesh.set_instance_transform(i, Transform3D(basis, middle + Vector3.UP * 0.1))
		var lit: float = INF
		for key: Vector2i in groups[i]:
			lit = minf(lit, _burns[key].lit)
		multimesh.set_instance_color(i, Color(lit, NEVER, 0.0, 0.0))
	_haze.multimesh = multimesh
	_haze.custom_aabb = bounds


## One light per group of cells over their middle; as many as the area
## calls for, up to max_lights.
func _place_lights() -> void:
	var keys: Array[Vector2i] = _burning_keys()
	var count: int = 0 if keys.is_empty() else clampi(roundi(keys.size() * SurfaceGrid.CELL * SurfaceGrid.CELL / light_square_metres), 1, max_lights)
	var groups: Array[Array] = _groups(count)
	while _lights.size() < groups.size():
		var light := OmniLight3D.new()
		light.top_level = true
		light.light_color = Color(1.0, 0.5, 0.18)
		light.shadow_enabled = light_shadows
		add_child(light)
		_lights.append(light)
	_light_cells = groups
	for i in _lights.size():
		_lights[i].visible = i < groups.size()
		if i >= groups.size():
			continue
		var reach: float = sqrt(groups[i].size()) * SurfaceGrid.CELL
		_lights[i].global_position = _middle(groups[i]) + Vector3.UP * 1.1
		_lights[i].omni_range = reach * 0.9 + 3.0
	# Two lights over a big patch share what one would give.
	_light_energy_base = light_energy * (1.0 if groups.size() <= 1 else 0.75)


## Embers rise from a share of the burning cells, each at its own spot.
func _place_embers(area: float) -> void:
	var points := PackedVector3Array()
	for key: Vector2i in _burning_keys():
		if _rand(key, 101) > 0.35:
			continue
		var spot := (Vector2(key) + Vector2(_rand(key, 102), _rand(key, 103))) * SurfaceGrid.CELL
		points.append(Vector3(spot.x, _burns[key].y + 0.1 + _rand(key, 104) * 0.4, spot.y))
	if points.is_empty():
		_embers.emitting = false
		return
	var process := _embers.process_material as ParticleProcessMaterial
	process.emission_point_texture = ImageTexture.create_from_image(Image.create_from_data(points.size(), 1, false, Image.FORMAT_RGBF, points.to_byte_array()))
	process.emission_point_count = points.size()
	var amount: int = clampi(roundi(area * embers_per_square_metre), 6, max_embers)
	if _embers.amount != amount:
		_embers.amount = amount
	_embers.visibility_aabb = _bounds().grow(2.0)


## Metres in from the edge of what still burns, for every cell burning;
## a dying cell keeps what it had.
func _measure_depths() -> void:
	var frontier: Array[Vector2i] = []
	var seen: Dictionary[Vector2i, bool] = {}
	for key: Vector2i in _burns:
		if _burns[key].died < NEVER:
			continue
		for step in SurfaceGrid.NEIGHBOURS:
			var next: Vector2i = key + step
			if not _burns.has(next) or _burns[next].died < NEVER:
				_burns[key].depth = SurfaceGrid.CELL * 0.5
				frontier.append(key)
				seen[key] = true
				break
	var i: int = 0
	while i < frontier.size():
		var key: Vector2i = frontier[i]
		i += 1
		for step in SurfaceGrid.NEIGHBOURS:
			var next: Vector2i = key + step
			if _burns.has(next) and _burns[next].died >= NEVER and not seen.has(next):
				_burns[next].depth = _burns[key].depth + SurfaceGrid.CELL
				seen[next] = true
				frontier.append(next)


func _burning_keys() -> Array[Vector2i]:
	var keys: Array[Vector2i] = []
	for key: Vector2i in _burns:
		if _burns[key].died >= NEVER:
			keys.append(key)
	return keys


## The burning cells in count groups along the patch's longest spread.
func _groups(count: int) -> Array[Array]:
	var keys: Array[Vector2i] = _burning_keys()
	var groups: Array[Array] = []
	if keys.is_empty() or count <= 0:
		return groups
	var low := Vector2i(1 << 30, 1 << 30)
	var high := -low
	for key in keys:
		low = low.min(key)
		high = high.max(key)
	var axis: int = 0 if high.x - low.x >= high.y - low.y else 1
	keys.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a[axis] < b[axis] or (a[axis] == b[axis] and a[1 - axis] < b[1 - axis]))
	for g in count:
		groups.append(keys.slice(keys.size() * g / count, keys.size() * (g + 1) / count))
	return groups.filter(func(group: Array) -> bool: return not group.is_empty())


## The middle of some cells, on their floor.
func _middle(keys: Array) -> Vector3:
	var sum := Vector3.ZERO
	for key: Vector2i in keys:
		sum += Vector3((key.x + 0.5) * SurfaceGrid.CELL, _burns[key].y, (key.y + 0.5) * SurfaceGrid.CELL)
	return sum / maxf(keys.size(), 1.0)


## The cells' box with room for the flames, in the world.
func _bounds() -> AABB:
	var low := Vector3(INF, INF, INF)
	var high := -low
	for key: Vector2i in _burns:
		var corner := Vector3(key.x * SurfaceGrid.CELL, _burns[key].y, key.y * SurfaceGrid.CELL)
		low = low.min(corner)
		high = high.max(corner + Vector3(SurfaceGrid.CELL, 0.0, SurfaceGrid.CELL))
	return AABB(low, high - low).expand(high + Vector3.UP * 2.5).grow(1.0)


## The burn field at a world point (x, z), as fire_ground_field.gdshaderinc
## has it: the same integer hash, so the ribbons cluster where the shaders
## burn hot.
static func _field(p: Vector2) -> float:
	return _field_noise(p / 2.6) * 0.65 + _field_noise(p / 1.1 + Vector2(31.7, 12.9)) * 0.35


static func _field_noise(p: Vector2) -> float:
	var i := p.floor()
	var f := p - i
	f = f * f * (Vector2(3.0, 3.0) - 2.0 * f)
	var x: int = int(i.x)
	var y: int = int(i.y)
	return lerpf(lerpf(_field_hash(x, y), _field_hash(x + 1, y), f.x),
			lerpf(_field_hash(x, y + 1), _field_hash(x + 1, y + 1), f.x), f.y)


static func _field_hash(x: int, y: int) -> float:
	var h: int = (x * 374761393 + y * 668265263) & 0xFFFFFFFF
	h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
	h = h ^ (h >> 16)
	return float(h & 0xFFFFFF) / 16777216.0


## A repeatable number 0..1 for a cell and a salt, so a cell's flames are
## the same however often they are rebuilt.
static func _rand(key: Vector2i, salt: int) -> float:
	var h: int = key.x * 374761393 + key.y * 668265263 + salt * 1274126177
	h = (h ^ (h >> 13)) * 1103515245
	h = h ^ (h >> 16)
	return float(h & 0xFFFFFF) / 16777216.0


func _sort_under_when_out() -> void:
	var offset: float = 0.0
	if _dying.size() >= _live.size():
		offset = SCORCH_SORTING
	elif not _handover.is_empty():
		# Over the film it takes cells from, so its char hides that gloss.
		offset = -SCORCH_SORTING
	if offset == sorting_offset:
		return
	sorting_offset = offset
	for decal in _heat_decals:
		decal.sorting_offset = offset
	_plant_decal.sorting_offset = offset


## The film's mask (fire_ground_film.gdshader): r how far the cell has
## caught, g how fresh its catching is, b how much it still glows, a how
## far its scorch has faded. Coverage never recedes, so the scorch keeps
## its outline as it fades, and the glow is gone long before the char.
func _mask_texel(key: Vector2i, now: float, _depth: float) -> Color:
	var ramp: float = maxf(spread_seconds * 0.4, 0.001)
	var since: float = now - _arrive.get(key, -INF)
	var cover: float = clampf(since / ramp, 0.0, 1.0)
	var fresh: float = 1.0 - clampf((since - ramp) / maxf(fresh_seconds, 0.001), 0.0, 1.0)
	var glow: float = cover
	var fade: float = 0.0
	if _rekindled.has(key):
		fade = _rekindled[key] * (1.0 - cover)
		cover = 1.0
	if _dying.has(key):
		glow *= 1.0 - smoothstep(0.0, glow_seconds, now - _dying[key])
		fade = maxf(fade, _scorch_fade(key, now))
		fresh = 0.0
	return Color(cover, fresh, glow, fade)


## Redrawn every frame while cells catch or their glow dies; the slow
## fade of the scorch after that SCORCH_FPS times a second.
func _animating(now: float) -> bool:
	var ramp: float = maxf(spread_seconds * 0.4, 0.001)
	for key in _arrive:
		if now - _arrive[key] < ramp + fresh_seconds:
			return true
	for key in _dying:
		if now - _dying[key] < glow_seconds:
			return true
	if _dying.is_empty() or now - _faded_at < 1.0 / SCORCH_FPS:
		return false
	_faded_at = now
	return true


func _show_textures() -> void:
	super()
	# The film darkens the ground's own colour and leaves its relief: a
	# decal's normal map replaces the ground's by the albedo's alpha.
	texture_normal = null
	if _plant_decal:
		_plant_decal.texture_albedo = texture_albedo
		_plant_decal.size = _box_size
	if _textures.size() < 5:
		return
	for i in _heat_decals.size():
		_heat_decals[i].texture_emission = _textures[3 + i]
		_heat_decals[i].size = _box_size
