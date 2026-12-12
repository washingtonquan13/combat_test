class_name CharacterLightRig
extends Node3D
## One character's own lighting, after Larian's gameplay character lights in
## Baldur's Gate 3: a soft key, a fill, a rim and an eye light that travel
## with the character, on top of the world's light.
##
## THE FOUR LIGHTS (all SpotLight3D, placed round the character relative to
## the camera, see the *_PLACE constants):
## - Key: about 35 degrees off the view axis on the camera's left and a
##   little above, so the face is modelled, not flat; its shadow edges are
##   blurred wide (shadow_blur) so the nose and brow throw soft shadows.
## - Fill: on the camera's right, at about half the key, with a dim
##   specular and blurrier shadows still, so the shadow side never goes
##   black (dark skin included) and adds no second hot highlight.
## - Rim: behind and above, to part the head and shoulders from the scene.
## - Eye: close to the lens, almost no diffuse light (light_energy) but a
##   strong specular (light_specular), so it puts a catchlight in the wet,
##   glossy eyes and only a faint sheen on rougher skin. Its own light, not a
##   tuned key: the key sits 35 degrees off axis, so its glint lands at the
##   eye's edge, and a key bright enough to glint would flatten the face.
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
## EVERY CAMERA. The same rig lights the character in play, in a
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

## Azimuth (degrees round the character, 0 = toward the camera, positive =
## camera's right) and elevation of each light. The key's 30/20 put it
## about 35 degrees off the view axis.
const KEY_PLACE := Vector2(-30.0, 20.0)
const FILL_PLACE := Vector2(55.0, 0.0)
const RIM_PLACE := Vector2(155.0, 40.0)
const EYE_PLACE := Vector2(6.0, 6.0)

## Shadow edge blur of each light (SpotLight3D.shadow_blur): the key soft,
## the fill softer, the rim and eye light crisp (the old rig's 1.0).
const KEY_SHADOW_BLUR: float = 2.5
const FILL_SHADOW_BLUR: float = 4.0
const RIM_SHADOW_BLUR: float = 1.0
const EYE_SHADOW_BLUR: float = 1.0

## Specular multipliers (Light3D.light_specular). The fill's is low so the
## shadow side gets light but no shine. The eye light's is high against its
## tiny diffuse energy: a catchlight in the eyes, a faint sheen on skin.
const KEY_SPECULAR: float = 1.0
const FILL_SPECULAR: float = 0.25
const RIM_SPECULAR: float = 1.0
const EYE_SPECULAR: float = 16.0

## Share of the scene's main DirectionalLight3D colour the lights take (0 =
## the authored colours, 1 = the sun's or moon's own). Kept low so dusk and
## moonlight tint the face without staining it.
const TIME_OF_DAY_SHARE: float = 0.3

## Energies at exposure 1 (before the exposure is divided out).
@export var key_energy: float = 1.1
@export var fill_energy: float = 0.55
@export var rim_energy: float = 1.4
@export var eye_energy: float = 0.06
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
## [SpotLight3D, place, aim height, authored energy, authored colour].
var _lights: Array = []
## The size the lights are placed for now; 0 before the first fit.
var _fitted: float = 0.0


# In _init, not _ready: a unit hands over its body (adopt) while it is still
# entering the tree, before this node's _ready has run.
func _init() -> void:
	if ClassDB.class_has_method(&"Light3D", &"set_light_group"):
		_group = _next_group
		_next_group += 1


func _ready() -> void:
	_host = get_parent() as Node3D
	top_level = true
	_light("Key", key_color, key_energy, KEY_PLACE, AIM_HEIGHT, SPOT_ANGLE, KEY_SHADOW_BLUR, KEY_SPECULAR)
	_light("Fill", fill_color, fill_energy, FILL_PLACE, AIM_HEIGHT, SPOT_ANGLE, FILL_SHADOW_BLUR, FILL_SPECULAR)
	_light("Rim", rim_color, rim_energy, RIM_PLACE, AIM_HEIGHT, SPOT_ANGLE, RIM_SHADOW_BLUR, RIM_SPECULAR)
	_light("Eye", eye_color, eye_energy, EYE_PLACE, EYE_HEIGHT, EYE_SPOT_ANGLE, EYE_SHADOW_BLUR, EYE_SPECULAR)
	_follow()


func _light(light_name: String, color: Color, energy: float, place: Vector2,
		aim: float, angle: float, blur: float, specular: float) -> void:
	var light := SpotLight3D.new()
	light.name = light_name
	light.light_color = color
	light.light_energy = energy
	light.spot_angle = angle
	light.spot_angle_attenuation = 0.6
	# No fall-off with distance inside the reach: the spot stands off the
	# character only so its cone covers the body.
	light.spot_attenuation = 0.0
	light.light_specular = specular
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
	_lights.append([light, place, aim, energy, color])


## Makes everything visible under node part of what this rig lights. For the
## body, and for anything the unit comes to hold or wear afterwards.
func adopt(node: Node) -> void:
	if _group == 0:
		return
	var parts: Array[Node] = node.find_children("*", "GeometryInstance3D", true, false)
	if node is GeometryInstance3D:
		parts.append(node)
	for part in parts:
		part.set(&"light_group", _group)


## Places the spots for a body `size` times the one the constants describe.
func _fit(size: float) -> void:
	_fitted = size
	for entry in _lights:
		var light: SpotLight3D = entry[0]
		var place: Vector2 = entry[1]
		var aim: float = entry[2]
		var azimuth := deg_to_rad(place.x)
		var elevation := deg_to_rad(place.y)
		var offset := Vector3(sin(azimuth) * cos(elevation), sin(elevation), cos(azimuth) * cos(elevation)) * DISTANCE * size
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
	if not is_equal_approx(size, _fitted):
		_fit(size)
	var yaw := camera.global_rotation.y
	var seen: Node3D = shown_as if is_instance_valid(shown_as) and shown_as.is_inside_tree() else _host
	global_transform = Transform3D(Basis(Vector3.UP, yaw), seen.global_position)
	_shade(camera)


## Sets each light's energy and colour for what the camera shows now: the
## authored energy over the exposure, the authored colour a share of the way
## to the main light's. Pure function of this frame's scene, so the same at
## any frame rate.
func _shade(camera: Camera3D) -> void:
	var exposure := _exposure(camera)
	var sun := _main_light(get_viewport())
	for entry in _lights:
		var light: SpotLight3D = entry[0]
		var energy: float = entry[3] / exposure
		var color: Color = entry[4]
		if sun:
			color = color.lerp(sun.light_color, TIME_OF_DAY_SHARE)
		if light.light_energy != energy:
			light.light_energy = energy
		if light.light_color != color:
			light.light_color = color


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
