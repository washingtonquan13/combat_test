class_name CharacterLightRig
extends Node3D
## One character's own lighting, after Larian's gameplay character lights in
## Baldur's Gate 3: a soft key, a fill, a rim and an eye light that travel
## with the character, on top of the world's light.
##
## TWO SETUPS, one for each way a character is looked at (LOOKS), as Larian
## has them (reports/bg3_character_shaders/study.md); GameMode picks:
## - TALK, in a conversation or a cutscene: the key stands well to the side,
##   so half the face falls into soft shade and has a shape; a fill at about
##   a quarter of it from the other side; a rim behind. The key takes
##   the side the face is turned to (_side), so the shade is always on the
##   side nearer the lens and a face is never lit from behind.
## - PLAY, everywhere else: no key. The sun and the lamps are the key; a weak
##   fill by the camera keeps the front readable, and the key's own light
##   goes behind as a second rim, so the figure parts from the ground.
##
## THE FOUR LIGHTS (all SpotLight3D, placed round the character relative to
## the camera): Key and Fill have wide, blurred shadow edges (shadow_blur),
## and the fill a dim specular, so it adds no second hot highlight.
## - Eye: close to the lens, almost no diffuse light (light_energy) but a
##   strong specular (light_specular), so it puts a catchlight in the wet,
##   glossy eyes and only a faint sheen on rougher skin (our skin shader
##   takes no light's shine above 1). Its own light, not a tuned key: the key
##   sits far off axis, so its glint lands at the eye's edge.
## Softness comes from shadow_blur, not light_size: on the patched 4.4.1 a
## SpotLight3D with a light_size draws its reflection in the eye's clear coat
## as a large blown-out white shape (reports/characters/light_rig_v2/), so
## every light here is a point (light_size 0).
##
## ON SCREEN THE SAME AT EVERY HOUR. Each frame the energies are divided by
## the exposure of the Environment the camera on screen renders with
## (_exposure: the camera's own Environment, else its world's, as the engine
## picks; times the CameraAttributes exposure multiplier the same way). A
## day/night cycle that opens the exposure at night therefore no longer
## multiplies the rig with it: the face keeps its daytime lift instead of
## reading as a studio portrait pasted on a dark world. A scene with no
## Environment, or no day/night (an interior, a cutscene), has exposure 1 and
## gets the authored energies.
##
## THE HOUR'S COLOUR, MUTED. The lights take TIME_OF_DAY_SHARE of the colour
## of the scene's main DirectionalLight3D (warm at dusk, blue moonlight at
## night), never all of it, so skin keeps its own tone, dark skin above all.
## No DirectionalLight3D (an interior): the authored colours.
##
## UNITS ONLY. The spots reach Unit.RENDER_LAYER alone, and only that layer
## casts into their shadow maps, so the level neither receives the light nor
## pays to be drawn into its shadows. Every light casts a shadow: without one
## a rim bleeds round onto the face, the inside of a mouth lights up and the
## eye light glints off teeth.
##
## ONE CHARACTER ONLY, on the patched engine (godot_patches/): the rig takes
## a light group of its own and gives it to its lights and to the host's
## meshes, and a grouped light lights and takes shadows from its own group
## alone. Stock Godot has no light groups; there the rig still works, but
## only reach keeps it off a neighbour: each spot ends a little past the
## character it is aimed at.
##
## Owned by the Unit it is a child of (Unit.light_as_body builds it and hands
## it the body and every held or carried item). It follows the unit's
## position and turns with the current camera's yaw, so the lit side faces
## the lens. It is sized to the unit: the constants below are for a body 2 m
## tall and scale with Unit.height and Unit.radius.
##
## EVERY CAMERA. One rig, in one of its two setups, lights the body in play, in a
## conversation and in a cutscene; whichever camera is on screen is the one
## it turns to and whose exposure it reads. While a copy of the body is shown
## somewhere else (a StandIn, a CutsceneRole's body) the rig goes with the
## copy: whoever raises the copy says so through Unit.light_follows. A copy
## is a duplicate of the body, so its meshes already carry the rig's light
## group.

## A body this tall and this wide is lit at the sizes below.
const FIT_HEIGHT: float = 2.0
const FIT_RADIUS: float = 0.5
## Where the key, fill and rim aim, above the character's feet.
const AIM_HEIGHT: float = 1.25
## Where the eye light aims: the eyes of a 2 m body.
const EYE_HEIGHT: float = 1.85
## How far each spot stands from its aim point.
const DISTANCE: float = 3.5
## How far past the aim point a spot still reaches.
const REACH_PAST: float = 1.2
## Cone of the key, fill and rim: the whole body at DISTANCE.
const SPOT_ANGLE: float = 20.0
## Cone of the eye light: the head and shoulders only.
const EYE_SPOT_ANGLE: float = 8.0

enum Look { PLAY, TALK }

## Where each light stands, how bright it is and how much shine it leaves in
## each setup: the azimuth (degrees round the character, 0 = toward the
## camera, positive = camera's right) and the elevation; the energy at
## exposure 1; Light3D.light_specular. The fill's shine is low so the shadow
## side gets light but no second highlight. A rim grazes the skin, where a
## full shine turns cheek and nose chalk white, so its shine is low too. The
## eye light's is high against its tiny energy: a catchlight in the eyes, a
## faint sheen on skin.
const LOOKS := {
	Look.TALK: {
		"Key": [Vector2(-58.0, 22.0), 1.6, 1.0],
		"Fill": [Vector2(32.0, 4.0), 0.42, 0.25],
		"Rim": [Vector2(150.0, 35.0), 2.5, 0.1],
		"Eye": [Vector2(6.0, 6.0), 0.06, 16.0],
	},
	Look.PLAY: {
		"Key": [Vector2(-130.0, 38.0), 4.5, 0.3],
		"Fill": [Vector2(-20.0, 25.0), 0.9, 0.25],
		"Rim": [Vector2(130.0, 38.0), 4.5, 0.3],
		"Eye": [Vector2(6.0, 6.0), 0.06, 16.0],
	},
}
## A face turned less than this from the lens (degrees) leaves the key on
## the side it was, so it does not jump from side to side.
const SIDE_HOLD: float = 12.0

## Shadow edge blur of each light (SpotLight3D.shadow_blur): the key soft,
## the fill softer, the eye light crisp. The rim is soft too: where it skims
## a jaw or an ear a crisp edge breaks up into dots.
const KEY_SHADOW_BLUR: float = 2.5
const FILL_SHADOW_BLUR: float = 4.0
const RIM_SHADOW_BLUR: float = 2.5
const EYE_SHADOW_BLUR: float = 1.0

## Share of the scene's main DirectionalLight3D colour the lights take (0 =
## the authored colours, 1 = the sun's or moon's own). Kept low so dusk and
## moonlight tint the face without staining it.
const TIME_OF_DAY_SHARE: float = 0.3

@export var key_color := Color(1.0, 0.96, 0.9)
@export var fill_color := Color(0.85, 0.9, 1.0)
@export var rim_color := Color(1.0, 0.97, 0.92)
@export var eye_color := Color(1.0, 1.0, 1.0)
@export var shadows: bool = true

## The copy of the host shown on screen in its place, when there is one; the
## rig stands on it until it is freed. Set through Unit.light_follows.
var shown_as: Node3D = null

static var _next_group: int = 1
## Viewport instance id -> its main DirectionalLight3D, or null for none.
static var _suns: Dictionary = {}
## The tree whose node_added empties _suns.
static var _watched: SceneTree = null

var _host: Node3D = null
## This rig's light group; 0 on an engine without light groups.
var _group: int = 0
## [SpotLight3D, aim height, authored colour].
var _lights: Array = []
## What wears our skin shader, told where the rim stands (_tell_skin).
var _skin: Array[GeometryInstance3D] = []
## The size the lights are placed for now; 0 before the first fit.
var _fitted: float = 0.0
var _look: Look = Look.PLAY
## -1 with the key on the camera's left, as authored; 1 with all mirrored.
var _side: float = -1.0


# In _init, not _ready: a unit hands over its body (adopt) while it is still
# entering the tree, before this node's _ready has run.
func _init() -> void:
	if ClassDB.class_has_method(&"Light3D", &"set_light_group"):
		_group = _next_group
		_next_group += 1


func _ready() -> void:
	_host = get_parent() as Node3D
	top_level = true
	_light("Key", key_color, AIM_HEIGHT, SPOT_ANGLE, KEY_SHADOW_BLUR)
	_light("Fill", fill_color, AIM_HEIGHT, SPOT_ANGLE, FILL_SHADOW_BLUR)
	_light("Rim", rim_color, AIM_HEIGHT, SPOT_ANGLE, RIM_SHADOW_BLUR)
	_light("Eye", eye_color, EYE_HEIGHT, EYE_SPOT_ANGLE, EYE_SHADOW_BLUR)
	_follow()


func _light(light_name: String, color: Color, aim: float, angle: float,
		blur: float) -> void:
	var light := SpotLight3D.new()
	light.name = light_name
	light.light_color = color
	light.spot_angle = angle
	light.spot_angle_attenuation = 0.6
	# No fall-off with distance inside the reach: the spot stands off the
	# character only so its cone covers the body.
	light.spot_attenuation = 0.0
	light.light_cull_mask = 1 << (Unit.RENDER_LAYER - 1)
	light.shadow_enabled = shadows
	light.shadow_caster_mask = 1 << (Unit.RENDER_LAYER - 1)
	light.shadow_bias = 0.03
	light.shadow_normal_bias = 1.0
	light.shadow_blur = blur
	if _group != 0:
		light.set(&"light_group", _group)
	# The rig is for the character, not the air round them.
	light.light_volumetric_fog_energy = 0.0
	add_child(light)
	_lights.append([light, aim, color])


## Makes everything visible under node part of what this rig lights. For the
## body, and for anything the unit comes to hold or wear afterwards.
func adopt(node: Node) -> void:
	var parts: Array[Node] = node.find_children("*", "GeometryInstance3D", true, false)
	if node is GeometryInstance3D:
		parts.append(node)
	for part in parts:
		if _group != 0:
			part.set(&"light_group", _group)
		if part is MeshInstance3D and part not in _skin and _has_thin_skin(part):
			_skin.append(part)


static func _has_thin_skin(part: MeshInstance3D) -> bool:
	if part.mesh == null:
		return false
	for surface in part.mesh.get_surface_count():
		var material := part.get_active_material(surface) as ShaderMaterial
		if material and material.get_shader_parameter(&"texture_thin"):
			return true
	return false


## Places the spots for a body `size` times the one the constants describe.
func _fit(size: float) -> void:
	_fitted = size
	for entry in _lights:
		var light: SpotLight3D = entry[0]
		var aim: float = entry[1]
		var place: Vector2 = LOOKS[_look][String(light.name)][0]
		var azimuth := deg_to_rad(-place.x * _side)
		var elevation := deg_to_rad(place.y)
		var offset := Vector3(sin(azimuth) * cos(elevation), sin(elevation), cos(azimuth) * cos(elevation)) * DISTANCE * size
		light.light_specular = LOOKS[_look][String(light.name)][2]
		light.spot_range = (DISTANCE + REACH_PAST) * size
		light.position = Vector3(0.0, aim * size, 0.0) + offset
		light.basis = Basis.looking_at(-offset.normalized())


func _process(_delta: float) -> void:
	_follow()


func _follow() -> void:
	if _host == null:
		return
	var camera := get_viewport().get_camera_3d()
	visible = camera != null
	if not visible:
		return
	var size := 1.0
	if _host is Unit:
		var unit := _host as Unit
		size = maxf(unit.height / FIT_HEIGHT, unit.radius / FIT_RADIUS)
	var yaw := camera.global_rotation.y
	var seen: Node3D = shown_as if is_instance_valid(shown_as) and shown_as.is_inside_tree() else _host
	var look := look_now()
	var side := _side_for(seen, yaw) if look == Look.TALK else -1.0
	if look != _look or side != _side or not is_equal_approx(size, _fitted):
		_look = look
		_side = side
		_fit(size)
	global_transform = Transform3D(Basis(Vector3.UP, yaw), seen.global_position)
	_shade(camera)


## The setup the screen calls for now.
static func look_now() -> Look:
	match GameMode.current_mode():
		GameMode.Mode.DIALOGUE, GameMode.Mode.NEGOTIATION, GameMode.Mode.CUTSCENE:
			return Look.TALK
	return Look.PLAY


## Which side the key takes: the one the body shown faces, seen from the
## camera (a bare model faces its own +Z). Unchanged while it looks nearly at
## the lens or away from it.
func _side_for(seen: Node3D, yaw: float) -> float:
	# A unit entering the tree readies its children first: it cannot say yet.
	if not seen.is_node_ready():
		return _side
	var front: Vector3 = seen.visual_forward() if seen.has_method(&"visual_forward") else seen.global_basis.z
	var to_lens := Basis(Vector3.UP, yaw)
	var turned := rad_to_deg(atan2(front.dot(to_lens.x), front.dot(to_lens.z)))
	if absf(turned) < SIDE_HOLD or absf(turned) > 180.0 - SIDE_HOLD:
		return _side
	return signf(turned)


## Sets each light's energy and colour for what the camera shows now: the
## authored energy over the exposure, the authored colour a share of the way
## to the main light's. Pure function of this frame's scene, so the same at
## any frame rate.
func _shade(camera: Camera3D) -> void:
	var exposure := _exposure(camera)
	var sun := _main_light(get_viewport())
	for entry in _lights:
		var light: SpotLight3D = entry[0]
		var energy: float = LOOKS[_look][String(light.name)][1] / exposure
		var color: Color = entry[2]
		if sun:
			color = color.lerp(sun.light_color, TIME_OF_DAY_SHARE)
		if light.light_energy != energy:
			light.light_energy = energy
		if light.light_color != color:
			light.light_color = color
		if light.name == &"Rim":
			_tell_skin(light)


## Tells thin skin (ears) where the rim stands and how bright it is, so it
## glows with the light behind it. By hand, because an ear is in its own
## shadow there, and for the rim alone: it lights this character only and
## nothing stands between.
func _tell_skin(rim: SpotLight3D) -> void:
	var way := rim.global_basis.z
	var light := Vector3(rim.light_color.r, rim.light_color.g, rim.light_color.b) * rim.light_energy
	for i in range(_skin.size() - 1, -1, -1):
		var part = _skin[i]
		if not is_instance_valid(part):
			_skin.remove_at(i)
			continue
		part.set_instance_shader_parameter(&"back_light_way", way)
		part.set_instance_shader_parameter(&"back_light", light)


## The exposure `camera` renders with: the tonemap exposure of the camera's
## Environment, else its world's (the engine's own order), times the
## exposure multiplier of its CameraAttributes, picked the same way. 1 when
## there is neither.
static func _exposure(camera: Camera3D) -> float:
	var world := camera.get_world_3d()
	var env: Environment = camera.environment
	if env == null and world:
		env = world.environment
	if env == null and world:
		env = world.fallback_environment
	var attributes: CameraAttributes = camera.attributes
	if attributes == null and world:
		attributes = world.camera_attributes
	var exposure := env.tonemap_exposure if env else 1.0
	if attributes:
		exposure *= attributes.exposure_multiplier
	return maxf(exposure, 0.01)


## The brightest visible DirectionalLight3D lighting viewport's world (the
## sun or moon), or null. Each world lives in its own viewport, so the
## search stays inside it. Found once per viewport and shared by every rig
## there; searched again when that light is freed or hidden, or when any
## DirectionalLight3D enters the tree.
static func _main_light(viewport: Viewport) -> DirectionalLight3D:
	_watch(viewport.get_tree())
	var id := viewport.get_instance_id()
	if _suns.has(id):
		var known = _suns[id]
		if known == null:
			return null
		if is_instance_valid(known) and (known as DirectionalLight3D).is_visible_in_tree():
			return known
	var best: DirectionalLight3D = null
	for node in viewport.find_children("*", "DirectionalLight3D", true, false):
		var light := node as DirectionalLight3D
		if light.sky_mode == DirectionalLight3D.SKY_MODE_SKY_ONLY or not light.is_visible_in_tree():
			continue
		if best == null or light.light_energy > best.light_energy:
			best = light
	_suns[id] = best
	return best


static func _watch(tree: SceneTree) -> void:
	if tree == null or _watched == tree:
		return
	_watched = tree
	tree.node_added.connect(Callable(CharacterLightRig, &"_on_node_added"))


static func _on_node_added(node: Node) -> void:
	if node is DirectionalLight3D:
		_suns.clear()
