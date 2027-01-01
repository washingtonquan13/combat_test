extends Node
## Emberlight (addons/emberlight) in the game: bounced light and reflections
## for the area on screen, in place of its flat ambient light and of Godot's
## own bounced light (SDFGI), which waits while this runs. Every area, indoors
## and out. GameSettings.global_illumination switches it; GameSettings makes
## this node when it goes on and frees it when it goes off, so off costs
## nothing.
##
## NOTHING IN THE SCENE IS TOUCHED. Materials keep their nodes, resources and
## values: only the shader behind a material's RID is swapped, for the same
## code plus one call that takes Emberlight's light, and swapped back when
## this lets go. So values the game changes while it is on still arrive.
## The passes hang on the camera on screen through RenderingServer, not on a
## node. Scripts are loaded by path, never by class name, so a missing add-on
## or library leaves the game as it is with one warning.
##
## See docs/systems/emberlight.md.

const EFFECT := "res://addons/emberlight/emberlight_effect.gd"
const INCLUDE := "res://addons/emberlight/emberlight.gdshaderinc"
const LIBRARY := "res://addons/emberlight_map/emberlight_map.gdextension"
## A camera whose cull_mask has this layer brings its own light: materials it
## shares with the area on screen leave Emberlight out in its picture. The
## shader otherwise tells another view only by its size.
const OWN_LIGHT_LAYER := 1 << 30
const VIEW_SIZE := "VIEWPORT_SIZE * float((CAMERA_VISIBLE_LAYERS & (1u << 30u)) == 0u)"
const CALL := "ember_light_and_mirror(SCREEN_UV, PROJECTION_MATRIX, " + VIEW_SIZE + ", IRRADIANCE, RADIANCE); RADIANCE.a *= ember_rough_only(ROUGHNESS);"
## Water and glass, which the light passes never see: they mirror the sky only
## as far as the place behind them is open to it.
const CALL_CLEAR := "ember_clear(SCREEN_UV, PROJECTION_MATRIX, " + VIEW_SIZE + ", ROUGHNESS, IRRADIANCE, RADIANCE);"
const REFLECTIONS := "res://addons/emberlight/reflections/reflections.gd"
const MAX_LAMPS := 16
## Video memory that has to be free, MB. It takes about 600 with reflections.
const ROOM_NEEDED := 768
const ROOM_ON_SCREEN := 512
const MAX_MOVING := 160
const MAX_PEOPLE := 10
## Seconds a thing must stand still to be part of the room again.
const SETTLE := 0.5
## Metres over the party's feet: the middle of the room, where the map lies.
const EYE := 1.4
## Placed things looked at a frame for having moved; the moving ones always are.
const LOOKED_AT := 300
## Smallest scattered thing (a MultiMesh's rock or trunk) the map knows, metres.
const SCATTER_SIZE := 0.8
## Things made of strands thinner than this share of the map's smallest cell
## (grass with a blade for every blade) are not in the map: it would hold a
## tuft as one solid block, and all that shows between the blades would lie
## buried in it.
const STRAND := 0.25
## Side of the squares scattered things are taken up and dropped in as the map
## goes along with the camera, and the time a frame may spend on it, in ms.
const PATCH := 16.0
const TAKEN_UP := 1.5
## Side of a piece of ground with one colour, metres.
const GROUND_TILE := 12.0
## Milliseconds of a frame that getting ready may take: in play, and while the
## screen is black anyway.
const BUDGET := 10.0
const BUDGET_UNSEEN := 60.0
## Shaders changed a frame meanwhile, about.
const PUT_IN := 3
## Frames the map gets to draw and paint itself before the change.
const WARM_FRAMES := 60

## Set before it enters the tree: with or without reflections.
var reflections: bool = true
## Likewise: bounced light from the picture alone, without a map of the area.
## What is not on the picture counts as sky, or where the area has none as its
## flat ambient light.
var on_screen: bool = false
## How much of the area's flat ambient light stays where no other light
## comes: 1 leaves an unlit room as dark as without Emberlight, 0 black.
var ambient_floor: float = 1.0
## Given to the map's setup().
const VOXEL := 0.2
## Trees and bushes in the map: how much leaf there is in each cell, which thins
## the light out on its way through (docs/systems/emberlight.md, "Leaves").
## Read when an area's light is made ready.
static var leaves_in_map: bool = true
var _leaf_pieces: Array = [] # [kind, where, colour] of those that are no MultiMesh
var _scale: float = 1.0
var map_options: Dictionary = {"shader_dir": "res://addons/emberlight_map/shaders", "voxel_size": VOXEL, "cascades": 4, "stats": false}

## Materials that could not take part, as "name: why", for whoever asks.
var left_out: Dictionary = {}

var _core: RefCounted = null
var _map: Object = null
var _compositor: Compositor = null
var _own: Array[CompositorEffect] = []
var _camera: Camera3D = null
var _world: Node = null
var _sky := RID()
## Bumped by every attach and detach, so one that waits notices it is late.
var _turn: int = 0
## Material RID -> [the shader RID it had, its owner, whether it is clear].
static var _swapped: Dictionary = {}
## Our shaders by the original's RID, and the originals of standard materials
## by the settings that decide their code.
var _shaders: Dictionary = {}
static var _standard: Dictionary = {}
## Every changed shader made since the game started, by the original's code:
## compiling them anew at each area or switch is slow, and the graphics
## driver keeps some memory of each.
static var _made: Dictionary = {}
var _asked: RID


func _ready() -> void:
	add_to_group(&"_native_shader_source_visualizer") # see _shader_of
	if not _library_ready():
		push_warning("Emberlight is not available; the game keeps its own light.")
		return
	WorldManager.world_focused.connect(_attach)
	WorldManager.world_loading.connect(func(_scene: PackedScene) -> void: _detach())
	if WorldManager.current_world():
		_attach(WorldManager.current_world())


func _exit_tree() -> void:
	_detach()


func _library_ready() -> bool:
	if not (ResourceLoader.exists(EFFECT) and ResourceLoader.exists(INCLUDE) and (on_screen or FileAccess.file_exists(LIBRARY))):
		return false
	if on_screen:
		return RenderingServer.get_rendering_device() != null
	if not ClassDB.class_exists(&"BrixelizerMap") and not GDExtensionManager.is_extension_loaded(LIBRARY):
		GDExtensionManager.load_extension(LIBRARY)
	return ClassDB.class_exists(&"BrixelizerMap") and RenderingServer.get_rendering_device() != null


## Sets everything up for `world`, once it stands: its geometry in the map,
## its materials, the passes on the camera. Getting ready is spread over many
## frames, in the light the area had; then all of it changes in one.
func _attach(world: Node) -> void:
	_detach()
	var turn := _turn
	var area := WorldManager.current_area()
	if area == null:
		return
	# The area's own set-up runs in its first frames, and what was freed just
	# now is only given back after some.
	if not await _frames(4, turn):
		return
	var there_is_room := _room_on_the_card()
	if not await _frames(4, turn) or not is_instance_valid(world):
		return
	if not there_is_room:
		_give_up()
		return
	_world = world
	var effect: GDScript = load(EFFECT)
	if effect == null or not effect.can_instantiate():
		push_warning("Emberlight's script does not load; the game keeps its own light.")
		return
	_core = effect.Core.new()
	_slice = Time.get_ticks_usec()
	_core.off_screen = effect.OffScreen.FILL if on_screen else effect.OffScreen.BRIXELIZER_MAP
	if not on_screen and not await _make_map(turn):
		return
	if reflections:
		_core.reflections = load(REFLECTIONS).new(_core)
		if on_screen:
			_core.reflections.off_screen = _core.reflections.OffScreen.PICTURE
	# Its pictures are made now and handed to the materials as they are taken
	# up: a texture put in later makes Godot go through everything drawn with
	# the material again, which in the overworld took most of a second.
	var view := world.get_viewport()
	RenderingServer.call_on_render_thread(_make_pictures.bind(_core, Vector2i(view.get_visible_rect().size * view.scaling_3d_scale)))
	if not await _frames(2, turn):
		return
	if _core.failed:
		_give_up()
		return
	_warm = 0
	get_tree().node_added.connect(_on_node_added)
	_new_nodes.append_array(world.find_children("*", "GeometryInstance3D", true, false))
	_new_nodes.append_array(world.find_children("*", "Terrain3D", true, false))
	while not _new_nodes.is_empty():
		await _take_node(_new_nodes.pop_back(), turn)
		if turn != _turn or not await _breathe(turn):
			return
	while not on_screen and _warm < WARM_FRAMES or not _scatter_settled:
		if not await _frames(1, turn):
			return
	_warm = -1
	if not is_instance_valid(world) or not world.is_inside_tree():
		return
	_floor = _flat_ambient() * ambient_floor
	var background := _background()
	_sky = _background_cube(background)
	_open = _open_light(background)
	if not _sky.is_valid():
		_give_up()
		return
	if reflections:
		_core.reflections.set_sky(background)
	_core.sky = _sky
	_sky_key = []
	_sky_from = Vector3.ZERO # nothing to glide from: another area's sky, or an old one
	_sky_sides = []
	_glide_left = 0
	_feed(0.0)
	_compositor = Compositor.new()
	# Kept before anything see-through: SightMask's darkness is one, and must
	# not be taken for a dark wall.
	_own = effect.pair(_core, true)
	_compositor.compositor_effects = _own
	_hang_on(world.get_viewport().get_camera_3d())
	for rid: RID in _swapped:
		if _swapped[rid][1].get_ref() != null:
			_light_up(rid)


## The map of the area and all that stands in it, for rays that leave the picture.
func _make_map(turn: int) -> bool:
	if not await _place_geometry(turn):
		return false
	map_options["center"] = _centre()
	# Seen from high up (the overworld) everything is wider and coarser.
	var eye := _world.get_viewport().get_camera_3d() as Camera3D
	_scale = clampf(eye.global_position.distance_to(map_options.center) / 20.0, 1.0, 4.0) if eye else 1.0
	map_options["voxel_size"] = VOXEL * _scale
	_core.store_spacing = _scale
	if not _map.setup(map_options) or not _map.get_map().values().all(func(v: Variant) -> bool: return not v is RID or v.is_valid()):
		_give_up()
		return false
	# Its first update paints whatever is there in one go, later ones on a
	# thread: so the first finds it empty.
	_map.update(map_options.center)
	for piece in _pieces:
		piece.id = _map.add_static(piece.mesh, piece.at, piece.color)
	for piece in _leaf_pieces:
		_map.add_static_leaves(piece[0], piece[1], piece[2])
	for tile in _ground:
		_map.add_static(tile[0], Transform3D(), tile[1])
	_ground.clear()
	_core.map = _map
	return true


static func _make_pictures(core: RefCounted, size: Vector2i) -> void:
	core.setup(size)
	if core.reflections and core.active:
		core.reflections._start()
		if not core.reflections.failed:
			core.reflections.setup(size)


## Lets the game draw when this frame's share is used up; false when let go.
var _slice: int = 0
func _breathe(turn: int) -> bool:
	if Time.get_ticks_usec() - _slice < (BUDGET_UNSEEN if _unseen() else BUDGET) * 1000.0 and _put_in < PUT_IN:
		return true
	_put_in = 0
	return await _frames(1, turn)


func _unseen() -> bool:
	var fade := get_node_or_null(^"/root/ScreenFade")
	return fade != null and fade.is_covered()


## Waits that many frames; false when it was let go meanwhile.
func _frames(count: int, turn: int) -> bool:
	for i in count:
		await get_tree().process_frame
		_slice = Time.get_ticks_usec()
		if turn != _turn or not is_inside_tree():
			return false
	return true


## Whether the card can still give ROOM_NEEDED: takes it and gives it back.
## Asked first because the engine itself goes down when an upload finds no
## memory, while a plain picture that does not fit only comes back empty.
func _room_on_the_card() -> bool:
	var rd := RenderingServer.get_rendering_device()
	var format := RDTextureFormat.new()
	format.width = 4096
	format.height = 4096
	format.format = RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT # 128 MB
	format.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT
	var taken: Array[RID] = []
	var enough := true
	for i in ceili((ROOM_ON_SCREEN if on_screen else ROOM_NEEDED) / 128.0):
		var piece := rd.texture_create(format, RDTextureView.new())
		if not piece.is_valid():
			enough = false
			break
		taken.append(piece)
	for piece in taken:
		rd.free_rid(piece)
	return enough


## Something it needs could not be had, most likely memory on the graphics
## card: everything back to the game's own light until the area changes.
func _give_up() -> void:
	push_warning("Emberlight could not start (no video memory left?); the game keeps its own light.")
	_detach()


## Puts every shader back and frees all of it.
func _detach() -> void:
	_turn += 1
	_warm = -1
	if get_tree().node_added.is_connected(_on_node_added):
		get_tree().node_added.disconnect(_on_node_added)
	for rid: RID in _swapped:
		if _swapped[rid][1].get_ref() == null:
			continue # the material went with its owner
		for param in [&"ember_light", &"ember_mirror", &"ember_on", &"ember_mirror_on", &"ember_mirror_all", &"ember_floor", &"ember_open"]:
			RenderingServer.material_set_param(rid, param, null)
		RenderingServer.material_set_shader(rid, _swapped[rid][0])
	_swapped.clear()
	_shaders.clear()
	left_out.clear()
	_pieces.clear()
	_leaf_pieces.clear()
	_loose.clear()
	_seen_to.clear()
	_scatter.clear()
	_patches.clear()
	_patches_in.clear()
	_scatter_settled = true
	_scatter_at = Vector3.INF
	_places_due = 0
	_ground.clear()
	_people.clear()
	for env: Environment in _hushed:
		env.sdfgi_enabled = _hushed[env][0]
		env.ssil_enabled = _hushed[env][1]
	_hushed.clear()
	_new_nodes.clear()
	_hang_on(null)
	_compositor = null
	if _core:
		_core.free_all()
	if _map:
		_map.release()
	if _sky.is_valid():
		RenderingServer.get_rendering_device().free_rid(_sky)
	_core = null
	_map = null
	_sky = RID()
	_world = null


## Frames the map has run ahead of the change, -1 when it does not.
var _warm: int = -1


func _process(delta: float) -> void:
	if _map and _warm >= 0 and is_instance_valid(_world) and _world.is_inside_tree():
		_warm += 1
		_feed_scatter(_centre())
		_map.update(_centre())
	if _compositor == null:
		return
	if _core.failed:
		_give_up()
		return
	if not is_instance_valid(_world) or not _world.is_inside_tree():
		_detach()
		return
	_hang_on((_world as Node3D).get_viewport().get_camera_3d())
	_feed(delta)
	_take_next()


## The passes run for the camera on screen, whichever that is (a cutscene has
## its own), and for no other view of this world.
func _hang_on(camera: Camera3D) -> void:
	# The camera's own passes (the mouths of pits) run after ours.
	var all := _own.duplicate()
	if camera and camera.compositor:
		all.append_array(camera.compositor.compositor_effects)
	if _compositor and _compositor.compositor_effects != all:
		_compositor.compositor_effects = all
		if camera:
			RenderingServer.camera_set_compositor(camera.get_camera_rid(), _compositor.get_rid())
	if camera == _camera:
		return
	if is_instance_valid(_camera):
		RenderingServer.camera_set_compositor(_camera.get_camera_rid(), _camera.compositor.get_rid() if _camera.compositor else RID())
	_camera = camera
	if camera:
		RenderingServer.camera_set_compositor(camera.get_camera_rid(), _compositor.get_rid())


## What changes from frame to frame.
func _feed(delta: float) -> void:
	_feed_sun()
	_hush()
	_feed_sky(delta)
	if on_screen:
		return
	_core.map_center = _centre()
	_core.lamps = _lamps()
	var moving: Array = []
	var shapes: Array = []
	_feed_pieces(delta, moving, shapes)
	_feed_scatter(_core.map_center)
	_feed_people(moving, shapes)
	_core.moving = moving
	_map.set_dynamic(shapes)


## Where the camera looks, at eye height over the party's floor.
func _centre() -> Vector3:
	var camera := (_world as Node3D).get_viewport().get_camera_3d()
	var y := EYE
	for unit in PartyManager.members:
		if is_instance_valid(unit) and unit.is_inside_tree() and unit.get_viewport() == _world.get_viewport():
			y = unit.global_position.y + EYE
			if camera == null:
				return Vector3(unit.global_position.x, y, unit.global_position.z)
			break
	if camera == null:
		return Vector3(0.0, y, 0.0)
	var at := camera.global_position
	var ahead := -camera.global_basis.z
	var t := (y - at.y) / ahead.y if absf(ahead.y) > 0.05 else 6.0
	return at + ahead * clampf(t, 2.0, 20.0 if ahead.y > -0.4 else 90.0)


## The room's lamps as Emberlight wants them, the nearest first. Lights that
## reach only some things (a character's own rig) are not the room's.
func _lamps() -> Array:
	var found: Array = []
	var centre: Vector3 = _core.map_center
	for lamp: OmniLight3D in _omnis():
		if not lamp.is_visible_in_tree() or lamp.light_energy <= 0.0:
			continue
		var gone := lamp.global_position.distance_to(centre) - lamp.omni_range
		var c := lamp.light_color.srgb_to_linear() * lamp.light_energy
		found.append([gone, [lamp.global_position, lamp.omni_range, Vector3(c.r, c.g, c.b), lamp.omni_attenuation]])
	found.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	return found.slice(0, MAX_LAMPS).map(func(f: Array) -> Array: return f[1])


## The sun or the moon: the area's strongest directional light.
func _feed_sun() -> void:
	if _sun_turn != _turn:
		_sun_turn = _turn
		_suns = _world.find_children("*", "DirectionalLight3D", true, false)
	_core.sun_color = Vector3.ZERO
	for sun: Variant in _suns:
		if not is_instance_valid(sun) or not sun.is_inside_tree() or not sun.is_visible_in_tree() \
				or not sun.light_cull_mask & 1 or sun.light_negative or sun.sky_mode == DirectionalLight3D.SKY_MODE_SKY_ONLY:
			continue
		var c: Color = sun.light_color.srgb_to_linear() * sun.light_energy
		var light := Vector3(c.r, c.g, c.b)
		if light.length_squared() > _core.sun_color.length_squared():
			_core.sun_color = light
			_core.sun_dir = sun.global_basis.z.normalized()


var _suns: Array = []
var _sun_turn: int = -1


## Godot's own bounced light would write over ours, or add it twice. Its
## switches as they were: Environment -> [sdfgi, ssil].
var _hushed: Dictionary = {}
func _hush() -> void:
	var camera := (_world as Node3D).get_viewport().get_camera_3d()
	for env: Environment in [(_world as Node3D).get_world_3d().environment, camera.environment if camera else null]:
		if env and (env.sdfgi_enabled or env.ssil_enabled):
			if not _hushed.has(env):
				_hushed[env] = [env.sdfgi_enabled, env.ssil_enabled]
			env.sdfgi_enabled = false
			env.ssil_enabled = false


## The sky is read back from the card when it has changed enough to show, and
## once more a little later: Godot draws its cubemap over several frames.
## What is on show glides to the latest reading: at sunset a reading differs
## from the last by an eighth, and all at once that is a visible step.
const GLIDE_EVERY := 0.1
const GLIDE_SHARE := 0.08
## The sun further than this (degrees) from the last reading: a jump or a
## time-lapse, not the clock running. Taken at once, and read again soon.
const SKY_JUMP_DEG := 2.0
var _sky_from := Vector3.ZERO
## [on show, latest reading] of the cube's six sides and of the panorama.
var _sky_sides: Array = []
var _sky_around: Array = []
var _open_to: float = 1.0
var _glide_wait: float = 0.0
var _glide_left: int = 0
var _sky_key: Array = []
var _sky_wait: float = -1.0
var _sky_again: bool = false
var _floor := Vector3.ZERO
func _feed_sky(delta: float) -> void:
	var flat := _flat_ambient() * ambient_floor
	if (flat - _floor).length() > 0.02 * maxf(_floor.length(), 0.005):
		_floor = flat
		for rid: RID in _swapped:
			if _swapped[rid][1].get_ref() != null:
				RenderingServer.material_set_param(rid, &"ember_floor", _floor)
	var env := _environment()
	if env == null or env.background_mode != Environment.BG_SKY or env.sky == null:
		return
	var key := [_core.sun_dir.snappedf(0.01), _core.sun_color.snappedf(0.05), snappedf(_sky_share(env), 0.02)]
	if key != _sky_key:
		_sky_key = key
		_sky_again = true
		if _sky_wait < 0.0:
			_sky_wait = 0.4
	_glide(delta)
	if _sky_wait < 0.0:
		return
	_sky_wait -= delta
	if _sky_wait >= 0.0:
		return
	if _sky_again:
		_sky_again = false
		_sky_wait = 3.0 # the area's sky rig takes up to 2 to follow
	var sun_now: Vector3 = _core.sun_dir
	var jumped := _sky_from == Vector3.ZERO or rad_to_deg(sun_now.angle_to(_sky_from)) > SKY_JUMP_DEG
	if jumped and _sky_wait >= 0.0:
		_sky_wait = 0.4
		_sky_again = true
	_sky_from = sun_now
	var background := _background()
	var sides: Array[Image] = []
	for data in _cube_layers(background):
		sides.append(Image.create_from_data(CUBE, CUBE, false, Image.FORMAT_RGBAH, data))
	_open_to = _open_light(background)
	if jumped or _sky_sides.is_empty():
		_sky_sides = [sides.map(_with_alpha.bind(1.0)), []]
		_sky_around = [_with_alpha(background, 1.0), null]
		_glide_left = 0
		_open = _open_to
		_show_sky()
		return
	_sky_sides[1] = sides.map(_with_alpha.bind(GLIDE_SHARE))
	_sky_around[1] = _with_alpha(background, GLIDE_SHARE)
	_glide_left = 60


func _glide(delta: float) -> void:
	if _glide_left <= 0:
		return
	_glide_wait -= delta
	if _glide_wait > 0.0:
		return
	_glide_wait = GLIDE_EVERY
	_glide_left -= 1
	for i in 6:
		_sky_sides[0][i].blend_rect(_sky_sides[1][i], Rect2i(0, 0, CUBE, CUBE), Vector2i.ZERO)
	_sky_around[0].blend_rect(_sky_around[1], Rect2i(Vector2i.ZERO, _sky_around[1].get_size()), Vector2i.ZERO)
	_open = lerpf(_open, _open_to, GLIDE_SHARE)
	_show_sky()


func _show_sky() -> void:
	for i in 6:
		RenderingServer.get_rendering_device().texture_update(_sky, i, _sky_sides[0][i].get_data())
	for rid: RID in _swapped:
		if _swapped[rid][2] and _swapped[rid][1].get_ref() != null:
			RenderingServer.material_set_param(rid, &"ember_open", _open)
	if _core.reflections:
		_core.reflections.set_sky(_sky_around[0])


## A copy whose every pixel has this alpha: the share a blend takes of it.
static func _with_alpha(image: Image, alpha: float) -> Image:
	var copy := image.duplicate() as Image
	copy.convert(Image.FORMAT_RGBAF)
	var data := copy.get_data().to_float32_array()
	for i in range(3, data.size(), 4):
		data[i] = alpha
	copy = Image.create_from_data(copy.get_width(), copy.get_height(), false, Image.FORMAT_RGBAF, data.to_byte_array())
	copy.convert(Image.FORMAT_RGBAH)
	return copy


func _environment() -> Environment:
	return (_world as Node3D).get_world_3d().environment


## How much of the sky's own brightness lights the area.
func _sky_share(env: Environment) -> float:
	if env.ambient_light_source == Environment.AMBIENT_SOURCE_COLOR or env.ambient_light_source == Environment.AMBIENT_SOURCE_DISABLED:
		return 0.0
	return env.ambient_light_energy * env.ambient_light_sky_contribution


var _omni_cache: Array = []
var _omni_turn: int = -1
func _omnis() -> Array:
	if _omni_turn != _turn:
		_omni_turn = _turn
		_omni_cache = _world.find_children("*", "OmniLight3D", true, false).filter(func(l: OmniLight3D) -> bool:
			return (l.get(&"light_group") == null or l.get(&"light_group") == 0) and l.light_cull_mask & 1 and not l.light_negative)
	return _omni_cache.filter(func(l: Variant) -> bool: return is_instance_valid(l) and l.is_inside_tree())


# --- Geometry -------------------------------------------------------------

## What stands in the map: {node, mesh (in the map), box (its own AABB),
## color (linear), at (where it was last), id (-1 while it moves), still
## (seconds)}. A door, a dragged crate or a lift is one of these: while it
## moves it is handed over anew every frame, at rest it is part of the room.
var _pieces: Array = []
## Those of them that move now, and the last one looked at.
var _loose: Array = []
var _next_piece: int = -1


func _feed_pieces(delta: float, moving: Array, shapes: Array) -> void:
	for n in mini(LOOKED_AT, _pieces.size()):
		_next_piece = _next_piece + 1 if _next_piece + 1 < _pieces.size() else 0
		var piece: Dictionary = _pieces[_next_piece]
		if piece.id < 0:
			continue
		if not is_instance_valid(piece.node) or not piece.node.is_inside_tree() or piece.node.global_transform != piece.at:
			_map.remove_static(piece.id)
			piece.id = -1
			piece.still = 0.0
			_loose.append(piece)
	for i in range(_loose.size() - 1, -1, -1):
		var piece: Dictionary = _loose[i]
		if not is_instance_valid(piece.node) or not piece.node.is_inside_tree():
			_loose.remove_at(i)
			_pieces.erase(piece)
			continue
		if _in_a_pit(piece.node): # taken up anew once out
			piece.still = 0.0
			continue
		var at: Transform3D = piece.node.global_transform
		if at != piece.at:
			piece.at = at
			piece.still = 0.0
		piece.still += delta
		if piece.still >= SETTLE or moving.size() >= MAX_MOVING:
			piece.id = _map.add_static(piece.mesh, at, piece.color)
			_loose.remove_at(i)
			continue
		shapes.append_array([piece.mesh, at])
		var size := at.basis.get_scale().abs()
		moving.append([Transform3D(at.basis.orthonormalized(), at * piece.box.get_center()),
				(piece.box.size * 0.5 * size).max(Vector3.ONE * 0.02), Vector3(piece.color.r, piece.color.g, piece.color.b)])


## Every solid mesh of the world as one shape with one colour a surface.
func _place_geometry(turn: int) -> bool:
	_map = ClassDB.instantiate(&"BrixelizerMap")
	var limb := _limb_mesh()
	_limb = _map.add_mesh(limb[0], limb[1])
	var known: Dictionary = {}
	var wide: Array[int] = [] # the sources spread over many squares
	for node: Variant in _world.find_children("*", "MeshInstance3D", true, false):
		if not is_instance_valid(node) or not node.is_inside_tree() or node.mesh == null or not node.is_visible_in_tree() or _belongs_to_a_unit(node) or _in_a_pit(node):
			continue
		for s in node.mesh.get_surface_count():
			_place(node, node.mesh, s, node.get_active_material(s), known)
		if not await _breathe(turn):
			return false
	for node: Variant in _world.find_children("*", "MultiMeshInstance3D", true, false):
		if not is_instance_valid(node) or not node.is_inside_tree():
			continue
		var many: MultiMesh = node.multimesh
		if many == null or many.mesh == null or many.transform_format != MultiMesh.TRANSFORM_3D or not node.is_visible_in_tree():
			continue
		var size := many.mesh.get_aabb().size
		if size[size.max_axis_index()] < SCATTER_SIZE * 0.25: # grass and pebbles, whatever their scale
			continue
		var kinds: Array[Material] = []
		for s in many.mesh.get_surface_count():
			kinds.append(node.material_override if node.material_override else many.mesh.surface_get_material(s))
		var looks: Array = [] # [mesh or leaves in the map, colour, whether it is leaves] of each surface that counts
		for s in kinds.size():
			var leaves := _leaves(node, many.mesh, s, kinds[s], known)
			if leaves >= 0:
				looks.append([leaves, _map.get_leaves_color(leaves), true])
				continue
			var color := _colour_in_map(kinds[s], known)
			if color.a > 0.0:
				var shape := _shape(many.mesh, s, known)
				if shape >= 0:
					looks.append([shape, color, false])
		if looks.is_empty():
			continue
		var source := _scatter.size()
		_scatter.append([node, looks, PackedFloat32Array()])
		# A small group is one entry in its square, read when the map gets there:
		# its places have to come from the card, and the overworld has 58,000.
		var around: AABB = node.global_transform * node.get_aabb()
		if maxf(around.size.x, around.size.z) < PATCH * 2.0:
			_into_patch(around.get_center(), source, -1)
		else:
			wide.append(source)
			_ask_places(source)
		if not await _breathe(turn):
			return false
	while _places_due > 0:
		if not await _frames(1, turn):
			return false
	for source in wide:
		for i in _places_in(source):
			if i % 256 == 255 and not await _breathe(turn):
				return false
			if not is_instance_valid(_scatter[source][0]):
				break
			if _is_big(source, i):
				_into_patch((_scatter[source][0].global_transform * _place_of(source, i)).origin, source, i)
		if not await _breathe(turn):
			return false
	for terrain: Variant in _world.find_children("*", "Terrain3D", true, false):
		if is_instance_valid(terrain) and not await _place_ground(terrain, turn):
			return false
	return true


func _count(many: MultiMesh) -> int:
	return many.instance_count if many.visible_instance_count < 0 else many.visible_instance_count


## Asks the card where the things of a source stand. MultiMesh's own
## get_instance_transform() does too, the first time, but holds the game up
## until the card has finished all it has to do: 10 to 30 ms each in a fight.
## The answer to this comes some frames later. `patch` is the square whose
## entry it is for, if any.
var _places_due: int = 0
func _ask_places(source: int, patch: Variant = null) -> void:
	var many: MultiMesh = _scatter[source][0].multimesh
	var bytes := _count(many) * _stride(many) * 4
	var buffer := RenderingServer.multimesh_get_buffer_rd_rid(many.get_rid())
	if bytes == 0 or not buffer.is_valid():
		return
	_places_due += 1
	RenderingServer.call_on_render_thread(_ask_card.bind(buffer, bytes, _take_places.bind(source, patch, _turn)))


static func _ask_card(buffer: RID, bytes: int, then: Callable) -> void:
	var answer := func(data: PackedByteArray) -> void: then.call_deferred(data)
	if RenderingServer.get_rendering_device().buffer_get_data_async(buffer, answer, 0, bytes) != OK:
		then.call_deferred(PackedByteArray())


func _take_places(data: PackedByteArray, source: int, patch: Variant, turn: int) -> void:
	if turn != _turn:
		return
	_places_due -= 1
	_scatter[source][2] = data.to_float32_array()
	if patch == null or not is_instance_valid(_scatter[source][0]) or _scatter[source][0].multimesh == null:
		return
	for i in _places_in(source):
		if _is_big(source, i):
			_patches[patch].append(source)
			_patches[patch].append(i)
	_scatter_settled = false


## Numbers the card keeps for each thing of a MultiMesh; its place is the first 12.
static func _stride(many: MultiMesh) -> int:
	return 12 + (4 if many.use_colors else 0) + (4 if many.use_custom_data else 0)


func _places_in(source: int) -> int:
	if not is_instance_valid(_scatter[source][0]) or _scatter[source][0].multimesh == null:
		return 0
	return _scatter[source][2].size() / _stride(_scatter[source][0].multimesh)


func _place_of(source: int, i: int) -> Transform3D:
	var f: PackedFloat32Array = _scatter[source][2]
	var k := i * _stride(_scatter[source][0].multimesh)
	return Transform3D(Vector3(f[k], f[k + 4], f[k + 8]), Vector3(f[k + 1], f[k + 5], f[k + 9]),
			Vector3(f[k + 2], f[k + 6], f[k + 10]), Vector3(f[k + 3], f[k + 7], f[k + 11]))


func _is_big(source: int, i: int) -> bool:
	var node: MultiMeshInstance3D = _scatter[source][0]
	var at := _place_of(source, i)
	var real := node.multimesh.mesh.get_aabb().size * at.basis.get_scale().abs() * node.global_basis.get_scale().abs()
	return real[real.max_axis_index()] >= SCATTER_SIZE


func _into_patch(place: Vector3, source: int, i: int) -> void:
	var patch := Vector2i(floori(place.x / PATCH), floori(place.z / PATCH))
	if not _patches.has(patch):
		_patches[patch] = PackedInt32Array()
	_patches[patch].append(source)
	_patches[patch].append(i)


## One surface of a mesh.
func _place(node: GeometryInstance3D, mesh: Mesh, s: int, material: Material, known: Dictionary) -> void:
	var leaves := _leaves(node, mesh, s, material, known)
	if leaves >= 0:
		_leaf_pieces.append([leaves, node.global_transform, _map.get_leaves_color(leaves)])
		return
	var color := _colour_in_map(material, known)
	if color.a <= 0.0:
		return
	var shape := _shape(mesh, s, known)
	if shape >= 0:
		_pieces.append({"node": node, "mesh": shape, "box": mesh.get_aabb(), "color": color,
				"at": node.global_transform, "id": -1, "still": 0.0})


## A cut-out surface as the map's own leaves, or -1. Of a plant drawn as
## several versions, one for each distance, only the nearest counts, or its
## leaves would be there twice.
func _leaves(node: GeometryInstance3D, mesh: Mesh, s: int, material: Material, known: Dictionary) -> int:
	if not leaves_in_map or material == null or not _has_holes(material) or not _map.has_method(&"add_leaves"):
		return -1
	if node.visibility_range_begin > 0.0 or node.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
		return -1
	var size := mesh.get_aabb().size
	if size[size.max_axis_index()] < SCATTER_SIZE * 0.25:
		return -1
	var key := [mesh.get_rid(), s, material]
	if not known.has(key):
		known[key] = -1
		var picture := _cut_out(material, known)
		if not picture.is_empty() and mesh is ArrayMesh and mesh.surface_get_primitive_type(s) == Mesh.PRIMITIVE_TRIANGLES:
			var arrays := mesh.surface_get_arrays(s)
			var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var index: Variant = arrays[Mesh.ARRAY_INDEX]
			if index == null or index.is_empty():
				index = PackedInt32Array(range(points.size()))
			if arrays[Mesh.ARRAY_TEX_UV] != null:
				known[key] = _map.add_leaves(points, index, arrays[Mesh.ARRAY_TEX_UV], picture[0], picture[1], picture[2], 0.5)
				_core.leaves = _core.leaves or known[key] >= 0
	return known[key]


## The picture that cuts a material's holes, [RGBA8 bytes, width, height], or
## nothing: its first one with see-through places.
func _cut_out(material: Material, known: Dictionary) -> Array:
	var pictures: Array = []
	if material is BaseMaterial3D:
		pictures.append(material.albedo_texture)
	elif material is ShaderMaterial and material.shader:
		for uniform in material.shader.get_shader_uniform_list():
			pictures.append(material.get_shader_parameter(uniform.name))
	for picture: Variant in pictures:
		if not picture is Texture2D:
			continue
		var key := [picture]
		if not known.has(key):
			known[key] = []
			var image: Image = picture.get_image()
			if image:
				if image.is_compressed():
					image.decompress()
				image.clear_mipmaps()
				if image.detect_alpha() != Image.ALPHA_NONE:
					image.convert(Image.FORMAT_RGBA8)
					known[key] = [image.get_data(), image.get_width(), image.get_height()]
		if not known[key].is_empty():
			return known[key]
	return []


## A surface as the map's own mesh, or -1.
func _shape(mesh: Mesh, s: int, known: Dictionary) -> int:
	var key := [mesh.get_rid(), s]
	if not known.has(key):
		known[key] = -1
		if mesh is PrimitiveMesh or (mesh is ArrayMesh and mesh.surface_get_primitive_type(s) == Mesh.PRIMITIVE_TRIANGLES):
			var arrays := mesh.surface_get_arrays(s)
			var index: Variant = arrays[Mesh.ARRAY_INDEX]
			var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			if points.size() >= 3:
				if index == null or index.is_empty():
					index = PackedInt32Array(range(points.size()))
				if not _is_strands(points, index):
					known[key] = _map.add_mesh(points, index)
	return known[key]


## A big mesh is judged by its first 3000 triangles, and only looked at whole
## when those are strands.
static func _is_strands(points: PackedVector3Array, index: PackedInt32Array) -> bool:
	return _strand_width(points, index.slice(0, 9000)) < VOXEL * STRAND \
			and (index.size() <= 9000 or _strand_width(points, index) < VOXEL * STRAND)


## How wide the pieces of a mesh are for their length, on the mean, counted by
## their surface: a blade of grass its width, a beam its girth.
static func _strand_width(points: PackedVector3Array, index: PackedInt32Array) -> float:
	var corner: Dictionary = {} # corners that lie together are one
	var of := PackedInt32Array()
	of.resize(index.size())
	for i in index.size():
		of[i] = corner.get_or_add(points[index[i]].snappedf(0.0005), i)
	var up := PackedInt32Array(range(index.size())) # each corner's way to the first of its piece
	for i in range(0, index.size() - 2, 3):
		var a := _first(up, of[i])
		for k in [1, 2]:
			up[_first(up, of[i + k])] = a
	var areas: Dictionary = {}
	var boxes: Dictionary = {}
	for i in range(0, index.size() - 2, 3):
		var p := points[index[i]]
		var q := points[index[i + 1]]
		var r := points[index[i + 2]]
		var piece := _first(up, of[i])
		areas[piece] = areas.get(piece, 0.0) + (q - p).cross(r - p).length() * 0.5
		boxes[piece] = boxes.get(piece, AABB(p, Vector3.ZERO)).expand(p).expand(q).expand(r)
	var sum := 0.0
	var all := 0.0
	for piece: int in areas:
		sum += areas[piece] * areas[piece] / maxf(boxes[piece].size.length(), 1e-6)
		all += areas[piece]
	return sum / all if all > 0.0 else 0.0


static func _first(up: PackedInt32Array, i: int) -> int:
	var top := i
	while up[top] != top:
		top = up[top]
	while up[i] != top:
		var next := up[i]
		up[i] = top
		i = next
	return top


## Scattered things (MultiMeshes) stand still and can be a hundred thousand,
## so only those the map reaches are in it. Their sources, [node, looks, their
## places as the card has them]; the squares they stand in, [source, instance,
## source, ...] each, where instance -1 is a whole group not asked for yet and
## -2 one that was (its things follow at the end of the list); and for the
## squares in the map [how far it is taken up, the ids, whether it is leaving].
var _scatter: Array = []
var _patches: Dictionary = {}
var _patches_in: Dictionary = {}
var _scatter_settled: bool = true
var _scatter_at := Vector3.INF
func _feed_scatter(centre: Vector3) -> void:
	if _patches.is_empty() or (_scatter_settled and centre.distance_squared_to(_scatter_at) < 4.0):
		return
	_scatter_settled = _places_due == 0
	_scatter_at = centre
	var reach := VOXEL * _scale * 256.0 # the widest of its size levels
	var here := Vector2(centre.x, centre.z) / PATCH - Vector2(0.5, 0.5)
	var until := Time.get_ticks_usec() + int((TAKEN_UP if _compositor else BUDGET) * 1000.0)
	for patch: Vector2i in _patches_in.keys():
		var leaving: Array = _patches_in[patch]
		if leaving[2] or here.distance_to(patch) * PATCH > reach + PATCH * 2.0:
			leaving[2] = true
			var ids: Array = leaving[1]
			while not ids.is_empty() and Time.get_ticks_usec() < until:
				_map.remove_static(ids.pop_back())
			if ids.is_empty():
				_patches_in.erase(patch)
			else:
				_scatter_settled = false
	var far := ceili(reach / PATCH)
	for z in range(floori(here.y) - far, ceili(here.y) + far + 1):
		for x in range(floori(here.x) - far, ceili(here.x) + far + 1):
			var patch := Vector2i(x, z)
			if not _patches.has(patch) or here.distance_to(patch) * PATCH > reach:
				continue
			if not _patches_in.has(patch):
				_patches_in[patch] = [0, [], false]
			var state: Array = _patches_in[patch]
			if state[2]:
				_scatter_settled = false
				continue
			var things: PackedInt32Array = _patches[patch]
			while state[0] < things.size():
				if Time.get_ticks_usec() > until:
					_scatter_settled = false
					return
				var source: Array = _scatter[things[state[0]]]
				var i := things[state[0] + 1]
				if not is_instance_valid(source[0]) or source[0].multimesh == null:
					pass
				elif i == -1:
					things[state[0] + 1] = -2
					_patches[patch] = things
					_ask_places(things[state[0]], patch)
					_scatter_settled = false
				elif i >= 0:
					var at: Transform3D = source[0].global_transform * _place_of(things[state[0]], i)
					for look: Array in source[1]:
						state[1].append(_map.add_static_leaves(look[0], at, look[1]) if look[2] else _map.add_static(look[0], at, look[1]))
				state[0] += 2


## The colour the map keeps for a material; see-through (a = 0) for one that
## does not belong in it.
func _colour_in_map(material: Material, known: Dictionary) -> Color:
	if not known.has(material):
		var c := Color.TRANSPARENT
		if _is_solid(material) and not _has_holes(material):
			c = _colour_of(material)
			c.a = 1.0
		known[material] = c
	return known[material]


## Ground of a Terrain3D, which is no mesh of the scene: its heights as drawn, in
## square tiles that each have the mean colour of what is painted on them.
## [mesh, colour] each, put in the map once that is set up.
var _ground: Array = []
func _place_ground(terrain: Node, turn: int) -> bool:
	var data: Object = terrain.data
	if data == null or terrain.assets == null:
		return true
	var step: float = terrain.vertex_spacing
	var side: int = int(terrain.region_size)
	var cells := maxi(roundi(GROUND_TILE / step), 1)
	var across := ceili(float(side) / cells)
	# The stored heights are not what is drawn: displacement pushes the ground by
	# a few centimetres on the GPU, and light that thinks a dip is buried goes black.
	var offsets: Dictionary = {}
	var baked := func(region: Vector2i, image: Image) -> void: offsets[region] = image
	terrain.displacement_baked.connect(baked)
	var waiting := 0
	for region: Vector2i in data.get_region_locations():
		waiting += int(terrain.bake_displacement(region))
	while offsets.size() < waiting:
		if not await _frames(1, turn):
			if is_instance_valid(terrain):
				terrain.displacement_baked.disconnect(baked)
			return false
	terrain.displacement_baked.disconnect(baked)
	var tiles: Array = []
	for region: Vector2i in data.get_region_locations():
		for i in across * across:
			tiles.append([region * side + Vector2i(i % across, i / across) * cells, Vector2i(mini(cells, side - i % across * cells) + 1, mini(cells, side - i / across * cells) + 1), region * side, offsets.get(region)])
	var made: Array = []
	made.resize(tiles.size())
	# The heights are the terrain's own: a world left while the threads still read
	# them must not be freed under them, so its going stops them and waits.
	var over := [false]
	var work := WorkerThreadPool.add_group_task(func(i: int) -> void:
		if not over[0]:
			made[i] = _ground_tile(data, step, tiles[i]), tiles.size())
	var finish := func() -> void:
		if not over[0]:
			over[0] = true
			WorkerThreadPool.wait_for_group_task_completion(work)
	terrain.tree_exiting.connect(finish)
	while not over[0] and not WorkerThreadPool.is_group_task_completed(work):
		if not await _frames(1, turn):
			finish.call()
			return false
	if over[0]:
		return false
	finish.call()
	terrain.tree_exiting.disconnect(finish)
	var paints: Dictionary = {}
	for tile: Array in made:
		if tile[1].is_empty():
			continue
		var sum := Color(0, 0, 0)
		for paint: Vector3 in tile[2]:
			sum += _paint(terrain, int(paint.x), paints).lerp(_paint(terrain, int(paint.y), paints), clampf(paint.z, 0.0, 1.0))
		_ground.append([_map.add_mesh(tile[0], tile[1]), sum / tile[2].size() if tile[2] else Color(0.2, 0.2, 0.2)])
		if not await _breathe(turn):
			return false
	return true


## One tile, on a thread of its own: [points, index, [texture, texture over it,
## how much of that] at 16 places].
static func _ground_tile(data: Object, step: float, tile: Array) -> Array:
	var corner: Vector2i = tile[0]
	var size: Vector2i = tile[1]
	var in_region: Vector2i = corner - tile[2]
	var offsets: Image = tile[3] # null where nothing is displaced
	var points := PackedVector3Array()
	points.resize(size.x * size.y)
	for z in size.y:
		for x in size.x:
			var at := Vector3((corner.x + x) * step, 0.0, (corner.y + z) * step)
			at.y = data.get_height(at)
			if offsets:
				var push := offsets.get_pixel(in_region.x + x, in_region.y + z)
				at += Vector3(push.r, push.g, push.b)
			points[z * size.x + x] = at
	var index := PackedInt32Array()
	for z in size.y - 1:
		for x in size.x - 1:
			var a := z * size.x + x
			var c := a + size.x
			if is_finite(points[a].y + points[a + 1].y + points[c].y + points[c + 1].y): # no hole
				index.append_array([a, a + 1, c, a + 1, c + 1, c])
	var paints: Array[Vector3] = []
	for i in 16:
		var at := points[int(fposmod(i * 0.7548776662, 1.0) * size.y) * size.x + int(fposmod(i * 0.5698402910, 1.0) * size.x)]
		var paint: Vector3 = data.get_texture_id(at) if is_finite(at.y) else Vector3(NAN, 0, 0)
		if is_finite(paint.x):
			paints.append(paint)
	for i in points.size():
		if not is_finite(points[i].y):
			points[i].y = 0.0
	return [points, index, paints]


func _paint(terrain: Node, id: int, known: Dictionary) -> Color:
	if not known.has(id):
		var asset: Object = terrain.assets.get_texture_asset(id) if id < terrain.assets.get_texture_count() else null
		known[id] = Color(0.2, 0.2, 0.2) if asset == null or asset.albedo_texture == null \
				else asset.albedo_color.srgb_to_linear() * _mean(asset.albedo_texture)
	return known[id]


## What is in a pit is not in the room, though it may be at the same place
## (Space). Its light comes in by the mouth (MouthLight).
func _in_a_pit(node: Node) -> bool:
	while node and node != _world:
		if node is Pit or Space.of(node) != Space.WORLD:
			return true
		node = node.get_parent()
	return false


func _belongs_to_a_unit(node: Node) -> bool:
	while node and node != _world:
		if node is Unit:
			return true
		node = node.get_parent()
	return false


## True for a material light bounces off: not see-through, not an overlay.
func _is_solid(material: Material) -> bool:
	if material == null:
		return true
	if material is BaseMaterial3D:
		return material.shading_mode != BaseMaterial3D.SHADING_MODE_UNSHADED \
				and material.transparency != BaseMaterial3D.TRANSPARENCY_ALPHA \
				and material.blend_mode == BaseMaterial3D.BLEND_MODE_MIX
	if material is ShaderMaterial and material.shader:
		return _why_not(RenderingServer.shader_get_code(material.shader.get_rid())) == ""
	return false


## True for leaves, grilles and the like: the map would take them for solid.
func _has_holes(material: Material) -> bool:
	if material is BaseMaterial3D:
		return material.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED
	if material is ShaderMaterial and material.shader:
		var code := RenderingServer.shader_get_code(material.shader.get_rid())
		return code.contains("ALPHA_SCISSOR_THRESHOLD") or code.contains("ALPHA_HASH_SCALE") or code.contains("discard")
	return false


## The one linear colour the map keeps for a surface: its colour times its
## picture's mean.
## By file, kept while the game runs: reading a picture back is slow.
static var _means: Dictionary = {}
func _colour_of(material: Material) -> Color:
	if material is BaseMaterial3D:
		var c: Color = material.albedo_color.srgb_to_linear()
		return c * _mean(material.albedo_texture) if material.albedo_texture else c
	var colour := Color.WHITE
	var known := false
	if material is ShaderMaterial and material.shader:
		for uniform in material.shader.get_shader_uniform_list():
			var name := String(uniform.name).to_lower()
			if not (name.contains("albedo") or name.contains("color") or name.contains("base") or name == "tint" or name == "picture"):
				continue
			var value: Variant = material.get_shader_parameter(uniform.name)
			if value is Texture2D and not known:
				colour *= _mean(value)
				known = true
			elif value is Color and name in ["albedo", "albedo_color", "color", "base_color", "tint"]:
				colour *= value.srgb_to_linear()
				known = true
	return colour if known else Color(0.4, 0.4, 0.4)


## The mean of a picture in linear light, from 4096 places spread evenly but
## in no grid, which a chequered picture would fool.
func _mean(texture: Texture2D) -> Color:
	var key: Variant = texture.resource_path if texture.resource_path != "" else texture.get_rid()
	if not _means.has(key):
		var image := texture.get_image()
		if image == null:
			return Color(0.5, 0.5, 0.5)
		if image.is_compressed():
			image.decompress()
		var sum := Vector3.ZERO
		for i in 4096:
			var c := image.get_pixel(int(fposmod(i * 0.7548776662, 1.0) * image.get_width()), int(fposmod(i * 0.5698402910, 1.0) * image.get_height())).srgb_to_linear()
			sum += Vector3(c.r, c.g, c.b)
		sum /= 4096.0
		_means[key] = Color(sum.x, sum.y, sum.z)
	return _means[key]


## The area's flat ambient light, linear, which Emberlight takes the place of:
## all of it indoors, under a sky the part the sky does not give (what keeps a
## night readable).
func _flat_ambient() -> Vector3:
	var env := _environment()
	var c := Color.BLACK
	if env == null or env.ambient_light_source == Environment.AMBIENT_SOURCE_DISABLED:
		return Vector3.ZERO
	if env.ambient_light_source == Environment.AMBIENT_SOURCE_COLOR:
		c = env.ambient_light_color.srgb_to_linear() * env.ambient_light_energy
	elif env.background_mode == Environment.BG_COLOR:
		c = env.background_color.srgb_to_linear() * env.background_energy_multiplier
	elif env.background_mode == Environment.BG_SKY:
		c = env.ambient_light_color.srgb_to_linear() * env.ambient_light_energy * (1.0 - env.ambient_light_sky_contribution)
	return Vector3(c.r, c.g, c.b)


## What shows where there is nothing, linear, all round: the sky, or the
## plain background colour. On screen only, most of the directions that meet
## nothing meet a wall or a ceiling out of sight, so under no sky it is the
## area's flat ambient light.
func _background() -> Image:
	var env := _environment()
	if env and env.background_mode == Environment.BG_SKY and env.sky:
		var image := RenderingServer.sky_bake_panorama(env.sky.get_rid(), env.background_energy_multiplier, false, Vector2i(128, 64))
		if image and not image.is_empty():
			image.convert(Image.FORMAT_RGBAH)
			return image
	var c := Color.BLACK
	if on_screen:
		var flat := _flat_ambient()
		c = Color(flat.x, flat.y, flat.z)
	elif env and env.background_mode == Environment.BG_COLOR:
		c = env.background_color.srgb_to_linear() * env.background_energy_multiplier
	var plain := Image.create_empty(4, 4, false, Image.FORMAT_RGBAH)
	plain.fill(Color(c.r, c.g, c.b))
	return plain


## The light that comes from an open sky, as one number.
var _open: float = 0.0
func _open_light(around: Image) -> float:
	var env := _environment()
	var share := _sky_share(env) if env and env.background_mode == Environment.BG_SKY else 1.0
	var sum := 0.0
	var weight := 0.0
	for y in 8:
		var up := cos((y + 0.5) / 8.0 * PI * 0.5)
		for x in 32:
			var c := around.get_pixel(x * around.get_width() / 32, y * around.get_height() / 16)
			var w := up * sqrt(1.0 - up * up)
			sum += (c.r + c.g + c.b) * w
			weight += w
	return sum / weight * share


const CUBE := 16
## What a ray meets that leaves the area, as the six sides of a cube.
func _cube_layers(around: Image) -> Array[PackedByteArray]:
	var env := _environment()
	var share := _sky_share(env) if env and env.background_mode == Environment.BG_SKY else 1.0
	var w := around.get_width()
	var h := around.get_height()
	var layers: Array[PackedByteArray] = []
	for face in 6:
		var side := Image.create_empty(CUBE, CUBE, false, Image.FORMAT_RGBAH)
		for y in CUBE:
			for x in CUBE:
				var u := (x + 0.5) * 2.0 / CUBE - 1.0
				var v := (y + 0.5) * 2.0 / CUBE - 1.0
				var d: Vector3
				match face:
					0: d = Vector3(1, -v, -u)
					1: d = Vector3(-1, -v, u)
					2: d = Vector3(u, 1, v)
					3: d = Vector3(u, -1, -v)
					4: d = Vector3(u, -v, 1)
					_: d = Vector3(-u, -v, -1)
				d = d.normalized()
				side.set_pixel(x, y, around.get_pixel(mini(int(fposmod(atan2(-d.x, -d.z) / TAU, 1.0) * w), w - 1), mini(int(acos(d.y) / PI * h), h - 1)) * share)
		layers.append(side.get_data())
	return layers


func _background_cube(around: Image) -> RID:
	var format := RDTextureFormat.new()
	format.texture_type = RenderingDevice.TEXTURE_TYPE_CUBE
	format.width = CUBE
	format.height = CUBE
	format.array_layers = 6
	format.format = RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
	format.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT
	return RenderingServer.get_rendering_device().texture_create(format, RDTextureView.new(), _cube_layers(around))


# --- People ---------------------------------------------------------------

## A limb: from this bone to that one, half its width and depth as a share of
## the height of the body. Kept a little inside the skin: a shape that stands
## out of it leaves a dark patch there.
const LIMBS := [
	["Hips", "Chest", 0.075, 0.05], ["Chest", "Neck", 0.082, 0.055], ["Head", "", 0.04, 0.05],
	["LeftUpperArm", "LeftLowerArm", 0.022, 0.022], ["RightUpperArm", "RightLowerArm", 0.022, 0.022],
	["LeftLowerArm", "LeftHand", 0.017, 0.017], ["RightLowerArm", "RightHand", 0.017, 0.017],
	["LeftUpperLeg", "LeftLowerLeg", 0.036, 0.036], ["RightUpperLeg", "RightLowerLeg", 0.036, 0.036],
	["LeftLowerLeg", "LeftFoot", 0.024, 0.024], ["RightLowerLeg", "RightFoot", 0.024, 0.024]]
## The map's one limb, 1 m in every direction from its middle.
var _limb: int = -1
## Unit -> {skeleton, bones: [[from, to, half width, half depth]], color}.
var _people: Dictionary = {}


func _feed_people(moving: Array, shapes: Array) -> void:
	var near: Array = []
	for unit: Node3D in get_tree().get_nodes_in_group(&"units"):
		if unit.is_visible_in_tree() and unit.get_viewport() == _world.get_viewport() and Space.of(unit) == Space.WORLD:
			near.append([unit.global_position.distance_squared_to(_core.map_center), unit])
	if near.size() > MAX_PEOPLE:
		near.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for entry in near.slice(0, MAX_PEOPLE):
		var body := _body_of(entry[1])
		var skeleton: Skeleton3D = body.skeleton
		if skeleton == null:
			continue
		for limb in body.limbs:
			if moving.size() >= MAX_MOVING:
				return
			var pose := skeleton.global_transform * skeleton.get_bone_global_pose(limb[0])
			var a := pose.origin
			var b: Vector3 = (skeleton.global_transform * skeleton.get_bone_global_pose(limb[1])).origin if limb[1] >= 0 else a + Vector3.UP * body.tall * 0.1
			var y := b - a
			var half := Vector3(limb[2], y.length() * 0.5, limb[3])
			if half.y < 0.01:
				continue
			y /= half.y * 2.0
			var x := (pose.basis.x - y * pose.basis.x.dot(y)).normalized()
			var at := Transform3D(Basis(x, y, x.cross(y)), (a + b) * 0.5)
			shapes.append_array([_limb, Transform3D(at.basis * Basis.from_scale(half), at.origin)])
			moving.append([at, half * 1.25, body.color])


func _body_of(unit: Node3D) -> Dictionary:
	if _people.has(unit) and (_people[unit].skeleton == null or is_instance_valid(_people[unit].skeleton)):
		return _people[unit]
	var body := {"skeleton": null, "limbs": [], "color": Vector3.ONE * 0.2, "tall": 1.75}
	_people[unit] = body
	for skeleton: Skeleton3D in unit.find_children("*", "Skeleton3D", true, false):
		if skeleton.find_bone("Hips") >= 0 and skeleton.find_bone("Head") >= 0 and skeleton.is_visible_in_tree():
			body.skeleton = skeleton
			break
	if body.skeleton == null:
		return body
	var bones: Skeleton3D = body.skeleton
	body.tall = maxf((bones.global_basis * bones.get_bone_global_rest(bones.find_bone("Head")).origin).length() * 1.13, 0.3)
	for limb in LIMBS:
		var from := bones.find_bone(limb[0])
		var to := bones.find_bone(limb[1]) if limb[1] != "" else -1
		if from >= 0 and (to >= 0 or limb[1] == ""):
			body.limbs.append([from, to, limb[2] * body.tall, limb[3] * body.tall])
	var sum := Vector3.ZERO
	var count := 0
	for mesh: MeshInstance3D in unit.find_children("*", "MeshInstance3D", true, false):
		if mesh.skeleton.is_empty() or mesh.mesh == null or not mesh.is_visible_in_tree():
			continue
		for material in _materials_of(mesh):
			if _is_solid(material):
				var c := _colour_of(material)
				sum += Vector3(c.r, c.g, c.b)
				count += 1
	if count > 0:
		body.color = sum / count
	return body


## Round in the middle and at both ends, 10 corners around.
static func _limb_mesh() -> Array:
	var points := PackedVector3Array()
	var index := PackedInt32Array()
	var rows := [[-1.0, 0.05], [-0.95, 0.5], [-0.75, 0.9], [0.0, 1.0], [0.75, 0.9], [0.95, 0.5], [1.0, 0.05]]
	for row in rows:
		for k in 10:
			points.append(Vector3(cos(k * TAU / 10) * row[1], row[0], sin(k * TAU / 10) * row[1]))
	for j in rows.size() - 1:
		for k in 10:
			var a := j * 10 + k
			var b := j * 10 + (k + 1) % 10
			index.append_array([a, b, a + 10, b, b + 10, a + 10])
	return [points, index]


# --- Materials ------------------------------------------------------------

## Nodes whose materials are still to be taken, and whether that is going on.
var _new_nodes: Array = []
var _taking: bool = false


func _on_node_added(node: Node) -> void:
	if node is GeometryInstance3D and _world and _world.is_ancestor_of(node):
		_new_nodes.append(node)


func _take_next() -> void:
	if _taking:
		return
	_taking = true
	var turn := _turn
	while turn == _turn and not _new_nodes.is_empty():
		await _take_node(_new_nodes.pop_front(), turn)
	_taking = false


## RIDs of the materials looked at since the start, so none is done twice.
var _seen_to: Dictionary = {}


func _take_node(node: Variant, turn: int) -> void:
	if not is_instance_valid(node) or not node.is_inside_tree():
		return
	if node.is_class("Terrain3D"): # draws with a material that is no Material
		_have(node.material.get_material_rid(), node.material.get_shader_rid(), node.material, "the ground")
		return
	for material in _materials_of(node):
		await _take(material, turn)


func _materials_of(node: GeometryInstance3D) -> Array[Material]:
	var found: Array[Material] = []
	if node.material_override:
		found.append(node.material_override)
	elif node is MeshInstance3D and node.mesh:
		for s in node.mesh.get_surface_count():
			found.append(node.get_active_material(s))
	elif node is MultiMeshInstance3D and node.multimesh and node.multimesh.mesh:
		for s in node.multimesh.mesh.get_surface_count():
			found.append(node.multimesh.mesh.surface_get_material(s))
	if node.material_overlay:
		found.append(node.material_overlay)
	var all := found.duplicate()
	for material in all:
		while material and material.next_pass:
			material = material.next_pass
			found.append(material)
	return found.filter(func(m: Material) -> bool: return m != null)


func _take(material: Material, turn: int) -> void:
	var rid := material.get_rid()
	if _swapped.has(rid) or left_out.has(rid) or _seen_to.has(rid):
		return
	_seen_to[rid] = true
	var original := await _shader_of(material)
	if turn != _turn:
		return
	if not original.is_valid():
		left_out[rid] = "%s: no shader" % _name_of(material)
		return
	_have(rid, original, material, _name_of(material))


## Puts our copy of the shader `original` behind the material `rid`, which
## lives as long as `owner`. Until it is lit up the copy draws just what the
## original does, so while getting ready these go in a few a frame: Godot
## prepares anew whatever wears one, and all in one frame held the game up for
## a second.
func _have(rid: RID, original: RID, owner: Object, called: String) -> void:
	if not _shaders.has(original):
		_shaders[original] = _with_call(original)
	var ours: Variant = _shaders[original]
	if ours is String:
		left_out[rid] = "%s: %s" % [called, ours]
		return
	_swapped[rid] = [original, weakref(owner), ours.code.contains(CALL_CLEAR)]
	RenderingServer.material_set_shader(rid, ours.get_rid())
	RenderingServer.material_set_param(rid, &"ember_light", _core.output.get_rid())
	if _core.reflections:
		RenderingServer.material_set_param(rid, &"ember_mirror", _core.reflections.output.get_rid())
	_put_in += 1
	if _compositor:
		_light_up(rid)


var _put_in: int = 0


func _light_up(rid: RID) -> void:
	RenderingServer.material_set_param(rid, &"ember_on", 1.0)
	RenderingServer.material_set_param(rid, &"ember_floor", _floor)
	RenderingServer.material_set_param(rid, &"ember_open", _open)
	RenderingServer.material_set_param(rid, &"ember_mirror_on", 1.0)
	if _core.reflections:
		RenderingServer.material_set_param(rid, &"ember_mirror_all", 1.0)


## Whether that material wears one of our shaders now that writes depth.
static func has_taken(material: Material) -> bool:
	var rid := material.get_rid()
	return _swapped.has(rid) and not _swapped[rid][2]


func _name_of(material: Material) -> String:
	if material is ShaderMaterial and material.shader:
		return material.shader.resource_path
	return material.resource_path if material.resource_path != "" else material.get_class()


## The shader behind a material. A standard material does not say which it is,
## but Godot hands it to any node of this group that has _inspect_shader (the
## editor's "convert to ShaderMaterial" uses it), one a frame. Materials with
## the same settings share a shader, so each is asked for once.
func _shader_of(material: Material) -> RID:
	if material is ShaderMaterial:
		return material.shader.get_rid() if material.shader else RID()
	if not material is BaseMaterial3D:
		return RID()
	var key: Array = []
	for p in material.get_property_list():
		if p.type == TYPE_BOOL or p.type == TYPE_INT:
			key.append(material.get(p.name))
		elif p.type == TYPE_OBJECT and p.name != "script" and p.name != "next_pass":
			key.append(material.get(p.name) != null)
	if not _standard.has(key):
		_asked = RID()
		material.inspect_native_shader_code()
		for i in 3:
			await get_tree().process_frame
			_slice = Time.get_ticks_usec()
			if _asked.is_valid():
				break
		_standard[key] = [_asked, material.duplicate()] # which keeps that shader alive
	return _standard[key][0]


func _inspect_shader(shader: RID) -> void:
	_asked = shader


const CLEAR := "see-through"
## Why a shader cannot take Emberlight's light like a wall does, or "".
func _why_not(code: String) -> String:
	if not code.contains("shader_type spatial"):
		return "not a surface"
	var modes := ""
	for line in code.split(";"):
		if line.strip_edges().begins_with("render_mode"):
			modes += line
	if modes.contains("unshaded"):
		return "unshaded"
	if modes.contains("blend_") and not modes.contains("blend_mix"):
		return "only adds or takes"
	if RegEx.create_from_string("\\bIRRADIANCE\\s*[*+-]?=").search(code):
		return "sets IRRADIANCE itself"
	var alpha := RegEx.create_from_string("\\bALPHA\\s*[*+-]?=")
	if alpha.search(code) and not (code.contains("ALPHA_SCISSOR_THRESHOLD") or code.contains("ALPHA_HASH_SCALE") or modes.contains("depth_prepass_alpha")):
		return CLEAR
	return ""


## The same shader with Emberlight's call at the end of fragment(), or the
## reason there is none.
func _with_call(original: RID) -> Variant:
	var code := RenderingServer.shader_get_code(original)
	if not _made.has(code):
		_made[code] = _changed(code)
	return _made[code]


func _changed(code: String) -> Variant:
	var why := _why_not(code)
	if why != "" and why != CLEAR:
		return why
	var call_it := CALL_CLEAR if why == CLEAR else CALL
	var include := "\n#include \"%s\"\n" % INCLUDE
	var start := RegEx.create_from_string("void\\s+fragment\\s*\\(\\s*\\)\\s*\\{").search(code)
	if start == null:
		code += "%svoid fragment() {\n%s\n}\n" % [include, call_it]
	else:
		var depth := 1
		var i := start.get_end()
		while i < code.length() and depth > 0:
			depth += 1 if code[i] == "{" else -1 if code[i] == "}" else 0
			i += 1
		if depth != 0:
			return "fragment() not understood"
		var body := code.substr(start.get_end(), i - 1 - start.get_end())
		body = RegEx.create_from_string("\\breturn\\s*;").sub(body, "{ %s return; }" % call_it, true)
		code = code.substr(0, start.get_start()) + include + start.get_string() + body + "\n" + call_it + "\n" + code.substr(i - 1)
	# For a body in a pit, drawn late (Pit._draw_late); early it changes nothing.
	if why == "" and not code.contains("depth_draw_always") and not code.contains("depth_draw_never"):
		code = code.replace("depth_draw_opaque", "depth_draw_always") if code.contains("depth_draw_opaque") \
			else code.replace("shader_type spatial;", "shader_type spatial;\nrender_mode depth_draw_always;")
	var shader := Shader.new()
	shader.code = code
	if not RenderingServer.get_shader_parameter_list(shader.get_rid()).any(func(p: Dictionary) -> bool: return p.name == "ember_light"):
		return "does not compile with the call"
	return shader
