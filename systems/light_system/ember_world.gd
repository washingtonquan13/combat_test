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
## leaves the game as it is with one warning.
##
## See docs/systems/emberlight.md.

const EFFECT := "res://addons/emberlight/emberlight_effect.gd"
const INCLUDE := "res://addons/emberlight/emberlight.gdshaderinc"
## A camera whose cull_mask has this layer brings its own light: materials it
## shares with the area on screen leave Emberlight out in its picture. The
## shader otherwise tells another view only by its size.
const OWN_LIGHT_LAYER := 1 << 30
const VIEW_SIZE := "VIEWPORT_SIZE * float((CAMERA_VISIBLE_LAYERS & (1u << 30u)) == 0u)"
const CALL := "ember_light_and_mirror(SCREEN_UV, PROJECTION_MATRIX, " + VIEW_SIZE + ", IRRADIANCE, RADIANCE); RADIANCE.a *= ember_rough_only(ROUGHNESS);"
## Water and glass, which the light passes never see: they mirror the sky only
## as far as the place behind them is open to it.
const CALL_CLEAR := "ember_clear(SCREEN_UV, PROJECTION_MATRIX, " + VIEW_SIZE + ", ROUGHNESS, IRRADIANCE, RADIANCE);"
## What tools/light_bake worked out for an area (addons/stored_light): light for what the
## picture does not show. An area without a file gets the sky or its flat light there.
const STORED := "res://addons/stored_light/stored_light.gd"
const STORED_OF := "res://world/stored_light/%s.res"
const REFLECTIONS := "res://addons/emberlight/reflections/reflections.gd"
## Video memory that has to be free, MB: more than it takes, so that the game
## keeps some.
const ROOM_NEEDED := 512
## Milliseconds of a frame that getting ready may take: in play, and while the
## screen is black anyway.
const BUDGET := 10.0
const BUDGET_UNSEEN := 60.0
## Shaders changed a frame meanwhile, about.
const PUT_IN := 3

## Set before it enters the tree: with or without reflections.
var reflections: bool = true
## How much of the area's flat ambient light stays where no other light
## comes: 1 leaves an unlit room as dark as without Emberlight, 0 black.
var ambient_floor: float = 1.0

## Materials that could not take part, as "name: why", for whoever asks.
var left_out: Dictionary = {}

var _core: RefCounted = null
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
	if not _available():
		push_warning("Emberlight is not available; the game keeps its own light.")
		return
	WorldManager.world_focused.connect(_attach)
	WorldManager.world_loading.connect(func(_scene: PackedScene) -> void: _detach())
	if WorldManager.current_world():
		_attach(WorldManager.current_world())


func _exit_tree() -> void:
	_detach()


func _available() -> bool:
	return ResourceLoader.exists(EFFECT) and ResourceLoader.exists(INCLUDE) and RenderingServer.get_rendering_device() != null


## Sets everything up for `world`, once it stands: its materials, the passes on
## the camera. Getting ready is spread over many frames, in the light the area
## had; then all of it changes in one.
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
	if reflections:
		_core.reflections = load(REFLECTIONS).new(_core)
	var stored_data: Resource = load(STORED_OF % area.id) if ResourceLoader.exists(STORED_OF % area.id) else null
	# Its pictures are made now and handed to the materials as they are taken
	# up: a texture put in later makes Godot go through everything drawn with
	# the material again, which in the overworld took most of a second.
	var view := world.get_viewport()
	RenderingServer.call_on_render_thread(_make_pictures.bind(_core, stored_data, Vector2i(view.get_visible_rect().size * view.scaling_3d_scale)))
	if not await _frames(2, turn):
		return
	if _core.failed:
		_give_up()
		return
	get_tree().node_added.connect(_on_node_added)
	_lamps.assign(world.find_children("*", "OmniLight3D", true, false) + world.find_children("*", "SpotLight3D", true, false))
	_new_nodes.append_array(world.find_children("*", "GeometryInstance3D", true, false))
	_new_nodes.append_array(world.find_children("*", "Terrain3D", true, false))
	while not _new_nodes.is_empty():
		await _take_node(_new_nodes.pop_back(), turn)
		if turn != _turn or not await _breathe(turn):
			return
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
	if _core.stored:
		_core.stored.sky = _sky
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


static func _make_pictures(core: RefCounted, stored_data: Resource, size: Vector2i) -> void:
	if stored_data:
		core.stored = load(STORED).new(stored_data)
		if core.stored.failed:
			core.stored.free_all()
			core.stored = null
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
	for i in ceili(ROOM_NEEDED / 128.0):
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
	_seen_to.clear()
	for env: Environment in _hushed:
		env.sdfgi_enabled = _hushed[env][0]
		env.ssil_enabled = _hushed[env][1]
	_hushed.clear()
	_new_nodes.clear()
	_hang_on(null)
	_compositor = null
	if _core:
		_core.free_all()
	if _sky.is_valid():
		RenderingServer.get_rendering_device().free_rid(_sky)
	_core = null
	_sky = RID()
	_world = null


func _process(delta: float) -> void:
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
	_feed_stored()


## The sun or the moon: the area's strongest directional light.
func _feed_sun() -> void:
	if _sun_turn != _turn:
		_sun_turn = _turn
		_suns = _world.find_children("*", "DirectionalLight3D", true, false)
	_sun_color = Vector3.ZERO
	for sun: Variant in _suns:
		if not is_instance_valid(sun) or not sun.is_inside_tree() or not sun.is_visible_in_tree() \
				or not sun.light_cull_mask & 1 or sun.light_negative or sun.sky_mode == DirectionalLight3D.SKY_MODE_SKY_ONLY:
			continue
		var c: Color = sun.light_color.srgb_to_linear() * sun.light_energy
		var light := Vector3(c.r, c.g, c.b)
		if light.length_squared() > _sun_color.length_squared():
			_sun_color = light
			_sun_dir = sun.global_basis.z.normalized()


var _sun_dir := Vector3.UP
var _sun_color := Vector3.ZERO
var _suns: Array = []
var _sun_turn: int = -1


## Every lamp of the area, for its stored light; new ones come in by _on_node_added.
var _lamps: Array = []
func _feed_stored() -> void:
	if _core.stored == null:
		return
	var lit: Array = []
	for i in range(_lamps.size() - 1, -1, -1):
		if not is_instance_valid(_lamps[i]):
			_lamps.remove_at(i)
			continue
		var lamp: Light3D = _lamps[i]
		if lamp.light_energy <= 0.0 or not lamp.is_inside_tree() or not lamp.is_visible_in_tree() \
				or not lamp.light_cull_mask & 1 or lamp.light_negative or lamp.get(&"light_group"):
			continue
		var c := lamp.light_color.srgb_to_linear() * lamp.light_energy
		if lamp is SpotLight3D:
			lit.append([lamp.global_position, lamp.spot_range, Vector3(c.r, c.g, c.b), lamp.spot_attenuation, -lamp.global_basis.z.normalized(), lamp.spot_angle, lamp.spot_angle_attenuation])
		else:
			lit.append([lamp.global_position, lamp.omni_range, Vector3(c.r, c.g, c.b), lamp.omni_attenuation])
	_core.stored.lamps = lit
	_core.stored.sun_dir = _sun_dir
	_core.stored.sun_color = _sun_color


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
	var key := [_sun_dir.snappedf(0.01), _sun_color.snappedf(0.05), snappedf(_sky_share(env), 0.02)]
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
	var sun_now := _sun_dir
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
	if _core.stored:
		_core.stored.sky_is_new = true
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


## What counts as seen where the picture says nothing, linear, all round: the
## sky, or in an area without one its flat ambient light, since most of those
## directions meet a wall or a ceiling out of sight.
func _background() -> Image:
	var env := _environment()
	if env and env.background_mode == Environment.BG_SKY and env.sky:
		var image := RenderingServer.sky_bake_panorama(env.sky.get_rid(), env.background_energy_multiplier, false, Vector2i(128, 64))
		if image and not image.is_empty():
			image.convert(Image.FORMAT_RGBAH)
			return image
	var flat := _flat_ambient()
	var plain := Image.create_empty(4, 4, false, Image.FORMAT_RGBAH)
	plain.fill(Color(flat.x, flat.y, flat.z))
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


# --- Materials ------------------------------------------------------------

## Nodes whose materials are still to be taken, and whether that is going on.
var _new_nodes: Array = []
var _taking: bool = false


func _on_node_added(node: Node) -> void:
	if node is GeometryInstance3D and _world and _world.is_ancestor_of(node):
		_new_nodes.append(node)
	elif (node is OmniLight3D or node is SpotLight3D) and _world and _world.is_ancestor_of(node):
		_lamps.append(node)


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
