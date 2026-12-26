extends Node
## Emberlight (addons/emberlight) in the game: bounced light and reflections
## for the area on screen, in place of its flat ambient light. A test, off
## unless GameSettings.global_illumination is on; GameSettings makes this node when it
## goes on and frees it when it goes off, so off costs nothing. Only areas
## whose id starts with one of AREAS.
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

const AREAS: Array[String] = ["shelter"]
const EFFECT := "res://addons/emberlight/emberlight_effect.gd"
const INCLUDE := "res://addons/emberlight/emberlight.gdshaderinc"
const LIBRARY := "res://addons/emberlight_map/emberlight_map.gdextension"
const CALL := "ember_light_and_mirror(SCREEN_UV, PROJECTION_MATRIX, VIEWPORT_SIZE, IRRADIANCE, RADIANCE);"
const REFLECTIONS := "res://addons/emberlight/reflections/reflections.gd"
const MAX_LAMPS := 16
## Video memory that has to be free, MB. It takes about 600 with reflections.
const ROOM_NEEDED := 768
const MAX_MOVING := 160
const MAX_PEOPLE := 10
## Seconds a thing must stand still to be part of the room again.
const SETTLE := 0.5
## Metres over the party's feet: the middle of the room, where the map lies.
const EYE := 1.4

## Set before it enters the tree: with or without reflections.
var reflections: bool = true
## How much of the area's flat ambient light stays where no other light
## comes: 1 leaves an unlit room as dark as without Emberlight, 0 black.
var ambient_floor: float = 1.0
## Given to the map's setup().
var map_options: Dictionary = {"shader_dir": "res://addons/emberlight_map/shaders", "voxel_size": 0.2, "cascades": 4, "stats": false}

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
## Material RID -> the shader RID it had.
static var _swapped: Dictionary = {}
## Our shaders by the original's RID, and the originals of standard materials
## by the settings that decide their code.
var _shaders: Dictionary = {}
var _standard: Dictionary = {}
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
	if not (ResourceLoader.exists(EFFECT) and ResourceLoader.exists(INCLUDE) and FileAccess.file_exists(LIBRARY)):
		return false
	if not ClassDB.class_exists(&"BrixelizerMap") and not GDExtensionManager.is_extension_loaded(LIBRARY):
		GDExtensionManager.load_extension(LIBRARY)
	return ClassDB.class_exists(&"BrixelizerMap") and RenderingServer.get_rendering_device() != null


## Sets everything up for `world`, once it stands: its geometry in the map,
## its materials, the passes on the camera.
func _attach(world: Node) -> void:
	_detach()
	var turn := _turn
	var area := WorldManager.current_area()
	if area == null or not AREAS.any(func(a: String) -> bool: return String(area.id).begins_with(a)):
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
	_place_geometry()
	map_options["center"] = _centre()
	if not _map.setup(map_options) or not _map.get_map().values().all(func(v: Variant) -> bool: return not v is RID or v.is_valid()):
		_give_up()
		return
	for piece in _pieces:
		piece.id = _map.add_static(piece.mesh, piece.at, piece.color)
	_sky = _background_cube()
	if not _sky.is_valid():
		_give_up()
		return
	if reflections:
		_core.reflections = load(REFLECTIONS).new(_core)
		_core.reflections.set_sky(_background())
	_core.map = _map
	_core.sky = _sky
	_core.off_screen = effect.OffScreen.BRIXELIZER_MAP
	_feed(0.0)
	_compositor = Compositor.new()
	# Kept before anything see-through: SightMask's darkness is one, and must
	# not be taken for a dark wall.
	_own = effect.pair(_core, true)
	_compositor.compositor_effects = _own
	_hang_on(world.get_viewport().get_camera_3d())
	get_tree().node_added.connect(_on_node_added)
	for node in world.find_children("*", "GeometryInstance3D", true, false):
		_new_nodes.append(node)


## Waits that many frames; false when it was let go meanwhile.
func _frames(count: int, turn: int) -> bool:
	for i in count:
		await get_tree().process_frame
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
		for param in [&"ember_light", &"ember_mirror", &"ember_on", &"ember_mirror_on", &"ember_floor"]:
			RenderingServer.material_set_param(rid, param, null)
		RenderingServer.material_set_shader(rid, _swapped[rid][0])
	_swapped.clear()
	_shaders.clear()
	_standard.clear()
	left_out.clear()
	_pieces.clear()
	_people.clear()
	_means.clear()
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
	_core.map_center = _centre()
	_core.lamps = _lamps()
	var moving: Array = []
	var shapes: Array = []
	_feed_pieces(delta, moving, shapes)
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
	return at + ahead * clampf(t, 2.0, 20.0)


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


func _feed_pieces(delta: float, moving: Array, shapes: Array) -> void:
	for i in range(_pieces.size() - 1, -1, -1):
		var piece: Dictionary = _pieces[i]
		if not is_instance_valid(piece.node) or not piece.node.is_inside_tree():
			if piece.id >= 0:
				_map.remove_static(piece.id)
			_pieces.remove_at(i)
			continue
		var at: Transform3D = piece.node.global_transform
		if at != piece.at:
			if _in_a_pit(piece.node):
				if piece.id >= 0:
					_map.remove_static(piece.id)
					piece.id = -1
				piece.at = Transform3D() # taken up anew once out
				continue
			piece.at = at
			piece.still = 0.0
			if piece.id >= 0:
				_map.remove_static(piece.id)
				piece.id = -1
		if piece.id >= 0:
			continue
		piece.still += delta
		if piece.still >= SETTLE or moving.size() >= MAX_MOVING:
			piece.id = _map.add_static(piece.mesh, at, piece.color)
			continue
		shapes.append_array([piece.mesh, at])
		var size := at.basis.get_scale().abs()
		moving.append([Transform3D(at.basis.orthonormalized(), at * piece.box.get_center()),
				(piece.box.size * 0.5 * size).max(Vector3.ONE * 0.02), Vector3(piece.color.r, piece.color.g, piece.color.b)])


## Every solid mesh of the world as one shape with one colour a surface.
func _place_geometry() -> void:
	_map = ClassDB.instantiate(&"BrixelizerMap")
	var limb := _limb_mesh()
	_limb = _map.add_mesh(limb[0], limb[1])
	var known: Dictionary = {}
	for node: MeshInstance3D in _world.find_children("*", "MeshInstance3D", true, false):
		if node.mesh == null or not node.is_visible_in_tree() or _belongs_to_a_unit(node) or _in_a_pit(node):
			continue
		for s in node.mesh.get_surface_count():
			var material := node.get_active_material(s)
			if not _is_solid(material):
				continue
			var key := [node.mesh.get_rid(), s]
			if not known.has(key):
				var arrays := node.mesh.surface_get_arrays(s)
				var index: Variant = arrays[Mesh.ARRAY_INDEX]
				var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
				known[key] = -1
				if points.size() >= 3 and (node.mesh is PrimitiveMesh or node.mesh.surface_get_primitive_type(s) == Mesh.PRIMITIVE_TRIANGLES):
					if index == null or index.is_empty():
						index = PackedInt32Array(range(points.size()))
					known[key] = _map.add_mesh(points, index)
			if known[key] >= 0:
				_pieces.append({"node": node, "mesh": known[key], "box": node.mesh.get_aabb(), "color": _colour_of(material), "at": node.global_transform, "id": -1, "still": 0.0})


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


## The one linear colour the map keeps for a surface: its colour times its
## picture's mean.
var _means: Dictionary = {}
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
	if not _means.has(texture):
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
		_means[texture] = Color(sum.x, sum.y, sum.z)
	return _means[texture]


## The area's flat ambient light, linear, which Emberlight takes the place of.
func _flat_ambient() -> Vector3:
	var env: Environment = (_world as Node3D).get_world_3d().environment
	var c := Color.BLACK
	if env and env.ambient_light_source == Environment.AMBIENT_SOURCE_COLOR:
		c = env.ambient_light_color.srgb_to_linear() * env.ambient_light_energy
	elif env and env.ambient_light_source == Environment.AMBIENT_SOURCE_BG and env.background_mode == Environment.BG_COLOR:
		c = env.background_color.srgb_to_linear() * env.background_energy_multiplier
	return Vector3(c.r, c.g, c.b)


## What shows where there is nothing: the plain background colour, linear.
func _background() -> Image:
	var env: Environment = (_world as Node3D).get_world_3d().environment
	var c := Color.BLACK
	if env and env.background_mode == Environment.BG_COLOR:
		c = env.background_color.srgb_to_linear() * env.background_energy_multiplier
	var image := Image.create_empty(4, 4, false, Image.FORMAT_RGBAH)
	image.fill(Color(c.r, c.g, c.b))
	return image


## What a ray meets that leaves the area: the plain background colour.
func _background_cube() -> RID:
	var image := _background()
	var format := RDTextureFormat.new()
	format.texture_type = RenderingDevice.TEXTURE_TYPE_CUBE
	format.width = 4
	format.height = 4
	format.array_layers = 6
	format.format = RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
	format.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT
	var layers: Array[PackedByteArray] = []
	for i in 6:
		layers.append(image.get_data())
	return RenderingServer.get_rendering_device().texture_create(format, RDTextureView.new(), layers)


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
		var node: Variant = _new_nodes.pop_front()
		if not is_instance_valid(node):
			continue
		for material in _materials_of(node):
			await _take(material, turn)
	_taking = false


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
	if _swapped.has(rid) or left_out.has(rid):
		return
	var original := await _shader_of(material)
	if turn != _turn or _swapped.has(rid):
		return
	if not original.is_valid():
		left_out[rid] = "%s: no shader" % _name_of(material)
		return
	if not _shaders.has(original):
		_shaders[original] = _with_call(original)
	var ours: Variant = _shaders[original]
	if ours is String:
		left_out[rid] = "%s: %s" % [_name_of(material), ours]
		return
	_swapped[rid] = [original, weakref(material)]
	RenderingServer.material_set_shader(rid, ours.get_rid())
	RenderingServer.material_set_param(rid, &"ember_light", _core.output.get_rid())
	RenderingServer.material_set_param(rid, &"ember_on", 1.0)
	RenderingServer.material_set_param(rid, &"ember_floor", _flat_ambient() * ambient_floor)
	if _core.reflections:
		RenderingServer.material_set_param(rid, &"ember_mirror", _core.reflections.output.get_rid())
		RenderingServer.material_set_param(rid, &"ember_mirror_on", 1.0)


## Whether that material wears one of our shaders now.
static func has_taken(material: Material) -> bool:
	return _swapped.has(material.get_rid())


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
			if _asked.is_valid():
				break
		_standard[key] = _asked
	return _standard[key]


func _inspect_shader(shader: RID) -> void:
	_asked = shader


## Why a shader cannot take Emberlight's light, or "".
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
		return "see-through"
	var alpha := RegEx.create_from_string("\\bALPHA\\s*[*+-]?=")
	if alpha.search(code) and not (code.contains("ALPHA_SCISSOR_THRESHOLD") or code.contains("ALPHA_HASH_SCALE") or modes.contains("depth_prepass_alpha")):
		return "see-through"
	if RegEx.create_from_string("\\bIRRADIANCE\\s*[*+-]?=").search(code):
		return "sets IRRADIANCE itself"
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
	if why != "":
		return why
	var include := "\n#include \"%s\"\n" % INCLUDE
	var start := RegEx.create_from_string("void\\s+fragment\\s*\\(\\s*\\)\\s*\\{").search(code)
	if start == null:
		code += "%svoid fragment() {\n%s\n}\n" % [include, CALL]
	else:
		var depth := 1
		var i := start.get_end()
		while i < code.length() and depth > 0:
			depth += 1 if code[i] == "{" else -1 if code[i] == "}" else 0
			i += 1
		if depth != 0:
			return "fragment() not understood"
		var body := code.substr(start.get_end(), i - 1 - start.get_end())
		body = RegEx.create_from_string("\\breturn\\s*;").sub(body, "{ %s return; }" % CALL, true)
		code = code.substr(0, start.get_start()) + include + start.get_string() + body + "\n" + CALL + "\n" + code.substr(i - 1)
	# For a body in a pit, drawn late (Pit._draw_late); early it changes nothing.
	if not code.contains("depth_draw_always") and not code.contains("depth_draw_never"):
		code = code.replace("depth_draw_opaque", "depth_draw_always") if code.contains("depth_draw_opaque") \
			else code.replace("shader_type spatial;", "shader_type spatial;\nrender_mode depth_draw_always;")
	var shader := Shader.new()
	shader.code = code
	if not RenderingServer.get_shader_parameter_list(shader.get_rid()).any(func(p: Dictionary) -> bool: return p.name == "ember_light"):
		return "does not compile with the call"
	return shader
