class_name MouthLight
extends Node3D
## The light that goes in and out of a pit by its mouth.
##
## IN. The floor over a pit is not
## cut, so for the lamps out there it is whole and keeps their light out. So
## those don't light what is in the pit at all. The strongest of them have a
## twin each that lights nothing else, and whose light comes past a floor with
## the mouth in it: the collar, which casts shadows and is never drawn.
##
## The sun's twin is a spotlight some way off, for a second sun would halve the
## sharpness of the first one's shadows. What stands between a lamp and the
## mouth (a wall, a cliff) casts no shadow for a twin: rays to the mouth say
## how much of its light gets there.
##
## OUT. The strongest lights in the pit (a fire, a lamp someone carries) have a
## twin each that lights all but what is in pits, past the same collar.

const MOST := 4
const MOST_OUT := 2
const COLLAR := 40.0
const SUN_AWAY := 15.0
const LOOKS_AGAIN := 0.25
## Background light comes in by the mouth alone: all of it GLOW_FROM over the
## mouth, none that much under it and FADES_IN further down.
const GLOW_FROM := 2.0
const FADES_IN := 5.5
## Of the light that shines in, how much comes back off the rock.
const BOUNCED := 0.03
## And of a light in the pit, what its walls send out by the mouth.
const GLOWS := 0.35

var look: int # the pit's render layer
var seen := true # the camera is over the floor
var outline: PackedVector3Array # the mouth's edge, from the pit
var _lamps := {} # Light3D out there -> how much of its light gets to the mouth
var _twins := {} # Light3D -> its twin
var _shares := {} # Light3D -> the share its twin shows now, on its way to that
var _inside := {} # Light3D in the pit -> its twin for the world out there, or null
var _since := LOOKS_AGAIN
var _collar := MeshInstance3D.new()
var _dark := ReflectionProbe.new()
var _glow := SpotLight3D.new()


func _ready() -> void:
	var points := PackedVector3Array()
	for i in outline.size() + 1:
		var at := outline[i % outline.size()]
		points.append(at)
		points.append(Vector3(at.x, 0.0, at.z).normalized() * COLLAR)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	var plate := ArrayMesh.new()
	plate.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLE_STRIP, arrays)
	_collar.mesh = plate
	_collar.layers = look
	_collar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	var both := StandardMaterial3D.new()
	both.cull_mode = BaseMaterial3D.CULL_DISABLED
	_collar.material_override = both
	add_child(_collar, false, INTERNAL_MODE_BACK)
	# A reflection probe that sees nothing takes the place of the background
	# light, whatever makes that (flat, the sky, SDFGI, Emberlight), the more
	# the deeper: its edge is that soft. Its sides are too far off to matter.
	_dark.reflection_mask = look
	_dark.cull_mask = 0
	_dark.interior = true
	_dark.ambient_mode = ReflectionProbe.AMBIENT_COLOR
	_dark.ambient_color = Color.BLACK
	_dark.blend_distance = FADES_IN
	_dark.size = Vector3(20.0, 40.0, 20.0)
	_dark.position.y = GLOW_FROM - 20.0
	add_child(_dark, false, INTERNAL_MODE_BACK)
	# The walls round a fire shine too, softly and to all sides: a wide light
	# in the mouth, that needs no shadow, for the floor beside it faces away.
	_glow.light_cull_mask = 0xFFFFF & ~Space.ALL_LOOKS
	_glow.spot_angle = 85.0
	_glow.spot_angle_attenuation = 0.6
	_glow.spot_range = 7.0
	_glow.light_specular = 0.0
	_glow.light_volumetric_fog_energy = 0.0
	_glow.light_bake_mode = Light3D.BAKE_DISABLED
	_glow.rotation.x = PI / 2.0 # upward
	_glow.position.y = -0.15
	_glow.hide()
	add_child(_glow, false, INTERNAL_MODE_BACK)


## How far open the mouth is.
func widen(share: float) -> void:
	_collar.scale = Vector3(share, 1.0, share)


func add(lamp: Light3D) -> void:
	if not _lamps.has(lamp):
		_lamps[lamp] = 0.0
		_since = LOOKS_AGAIN


## A light in the pit, which itself shines on nothing out of it.
func add_inside(lamp: Light3D) -> void:
	if not _inside.has(lamp) and not lamp is DirectionalLight3D and not lamp.light_negative:
		_inside[lamp] = null
		_since = LOOKS_AGAIN


func _process(delta: float) -> void:
	_since += delta
	if _since >= LOOKS_AGAIN:
		_since = 0.0
		_choose()
		_choose_out()
	var glow := Color.BLACK
	for lamp: Variant in _inside:
		if _inside[lamp] != null and is_instance_valid(lamp):
			_shine_out(lamp, _inside[lamp])
			var deep := maxf(global_position.y - lamp.global_position.y, 0.0)
			glow += lamp.light_color.srgb_to_linear() * lamp.light_energy * GLOWS / (1.0 + deep * 0.5) * _collar.scale.x
	_glow.visible = seen and glow.get_luminance() > 0.001
	if _glow.visible: # the rock keeps more of the blue
		_glow.light_color = Color(1.0, 0.85 * glow.g / glow.r, 0.7 * glow.b / glow.r).linear_to_srgb() if glow.r > maxf(glow.g, glow.b) else glow.linear_to_srgb()
		_glow.light_energy = maxf(glow.r, maxf(glow.g, glow.b))
	var back := Color.BLACK
	for lamp: Variant in _twins.keys():
		var share: float = _lamps.get(lamp, 0.0) if is_instance_valid(lamp) else 0.0
		_shares[lamp] = move_toward(_shares[lamp], share, delta * 4.0)
		if is_instance_valid(lamp) and (_shares[lamp] > 0.0 or share > 0.0):
			_follow(lamp, _twins[lamp], _shares[lamp])
			back += lamp.light_color.srgb_to_linear() * _power(lamp) * _shares[lamp] * BOUNCED
		else:
			_twins[lamp].queue_free()
			_twins.erase(lamp)
			_shares.erase(lamp)
	_shine_back(back)


## The rock's own brownish grey is in what comes back.
func _shine_back(light: Color) -> void:
	_dark.ambient_color = Color(light.r, light.g * 0.9, light.b * 0.8).linear_to_srgb()


## Which lamps have a twin: the strongest at the mouth.
func _choose() -> void:
	var strong: Array = []
	for lamp: Variant in _lamps.keys():
		if not is_instance_valid(lamp) or not lamp.is_inside_tree():
			_lamps.erase(lamp)
			continue
		_lamps[lamp] = 0.0
		var power := _power(lamp)
		if power > 0.002:
			strong.append([power, lamp])
	strong.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	for one: Array in strong.slice(0, MOST):
		var lamp: Light3D = one[1]
		_lamps[lamp] = _gets_here(lamp)
		if _lamps[lamp] > 0.0 and not _twins.has(lamp):
			_twins[lamp] = _twin_of(lamp)
			# With the pit the light is there at once; later ones come up.
			_shares[lamp] = _lamps[lamp] if Time.get_ticks_msec() - _born < 1500 else 0.0


var _born := Time.get_ticks_msec()


func _power(lamp: Light3D) -> float:
	if not lamp.is_visible_in_tree() or lamp.light_negative:
		return 0.0
	var strength := lamp.light_energy * lamp.light_color.get_luminance()
	if lamp is DirectionalLight3D:
		return strength if lamp.global_basis.z.y > 0.05 and lamp.sky_mode != DirectionalLight3D.SKY_MODE_SKY_ONLY else 0.0
	var way := global_position - lamp.global_position
	var far: float = lamp.omni_range if lamp is OmniLight3D else lamp.spot_range
	var fade: float = lamp.omni_attenuation if lamp is OmniLight3D else lamp.spot_attenuation
	var near := maxf(way.length() - 1.0, 0.1)
	if way.y >= 0.0 or near >= far:
		return 0.0
	if lamp is SpotLight3D and way.angle_to(-lamp.global_basis.z) > deg_to_rad(lamp.spot_angle) + atan(1.8 / near):
		return 0.0
	return strength * pow(1.0 - pow(near / far, 4.0), 2.0) * pow(near, -fade)


## The strongest lights in the pit have a twin out there.
func _choose_out() -> void:
	var strong: Array = []
	for lamp: Variant in _inside.keys():
		var gone: bool = not is_instance_valid(lamp) or not lamp.is_inside_tree() or not lamp.light_cull_mask & look
		var power: float = 0.0 if gone or not lamp.is_visible_in_tree() else lamp.light_energy * lamp.light_color.get_luminance() / maxf(lamp.global_position.distance_to(global_position), 1.0)
		if power > 0.0:
			strong.append([power, lamp])
		elif _inside[lamp] != null:
			_inside[lamp].queue_free()
			_inside[lamp] = null
		if gone:
			_inside.erase(lamp)
	strong.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	for i in strong.size():
		var lamp: Light3D = strong[i][1]
		if i >= MOST_OUT:
			if _inside[lamp] != null:
				_inside[lamp].queue_free()
				_inside[lamp] = null
		elif _inside[lamp] == null:
			var twin := SpotLight3D.new()
			twin.spot_range = lamp.omni_range if lamp is OmniLight3D else lamp.spot_range
			twin.spot_attenuation = lamp.omni_attenuation if lamp is OmniLight3D else lamp.spot_attenuation
			twin.spot_angle_attenuation = 0.01 # as bright to the edge, which is the mouth's
			twin.light_specular = lamp.light_specular
			twin.light_size = lamp.light_size
			twin.shadow_blur = lamp.shadow_blur
			twin.shadow_enabled = true
			twin.light_cull_mask = 0xFFFFF & ~Space.ALL_LOOKS
			twin.shadow_caster_mask = look # the collar, and whoever is in its way in the pit
			# It lights neither, so they need no room for their own shadow: the
			# other way round, or it leaks onto the floor, which touches the collar.
			twin.shadow_bias = -0.05 # from -0.6 on it swallows the light itself
			twin.shadow_normal_bias = 0.0
			twin.light_bake_mode = Light3D.BAKE_DISABLED
			add_child(twin, false, INTERNAL_MODE_BACK)
			_inside[lamp] = twin


## Stands the twin where the lamp is, turned to the mouth and just wide enough
## for it. It would shine on the room below too, where that is between the two;
## but one behind the mouth is not drawn (Pit._is_behind), and from under the
## floor there is no mouth.
func _shine_out(lamp: Light3D, twin: SpotLight3D) -> void:
	twin.light_color = lamp.light_color
	twin.light_energy = lamp.light_energy
	twin.visible = seen and lamp.is_visible_in_tree()
	var from := lamp.global_position
	var up := global_position - from
	if up.length() < 0.05:
		up = Vector3.UP
	twin.look_at_from_position(from, from + up, Vector3.FORWARD if absf(up.normalized().y) > 0.9 else Vector3.UP)
	var wide := 0.0
	for i in 8:
		wide = maxf(wide, up.angle_to(global_position + outline[i * outline.size() / 8] * _collar.scale - from))
	twin.spot_angle = clampf(rad_to_deg(wide) + 3.0, 5.0, 80.0)


## The share of the mouth a lamp has a clear way to.
func _gets_here(lamp: Light3D) -> float:
	if not lamp.shadow_enabled:
		return 1.0
	var clear := 0
	for i in 5:
		var at := global_position + Vector3.UP * 0.2
		if i > 0:
			at += outline[(i - 1) * outline.size() / 4] * 0.7
		var from: Vector3 = at + lamp.global_basis.z * 60.0 if lamp is DirectionalLight3D else lamp.global_position
		# From the mouth out, stopping short of whatever holds the lamp.
		if Space.clear(get_world_3d(), at, Space.WORLD, from.move_toward(at, 0.3), Space.WORLD):
			clear += 1
	return clear / 5.0


func _twin_of(lamp: Light3D) -> Light3D:
	var twin: Light3D = OmniLight3D.new() if lamp is OmniLight3D else SpotLight3D.new()
	var sun := lamp is DirectionalLight3D
	for one: Dictionary in lamp.get_property_list():
		var what: String = one.name
		if one.usage & PROPERTY_USAGE_STORAGE and what in twin and not sun \
				and (what.begins_with("light_") or what.begins_with("omni_") or what.begins_with("spot_") or what.begins_with("shadow_") or what.begins_with("distance_")):
			twin.set(what, lamp.get(what))
	if sun:
		var spot := twin as SpotLight3D
		spot.spot_range = SUN_AWAY * 6.0
		spot.spot_attenuation = 0.0 # as bright however far
		spot.spot_angle = rad_to_deg(atan(3.0 / SUN_AWAY))
		spot.spot_angle_attenuation = 0.01 # and to the edge
		spot.light_specular = lamp.light_specular
		spot.shadow_opacity = lamp.shadow_opacity
	twin.shadow_enabled = true
	twin.light_cull_mask = look
	twin.shadow_caster_mask = look
	twin.light_volumetric_fog_energy = 0.0
	twin.light_bake_mode = Light3D.BAKE_DISABLED # its lamp bounces already
	add_child(twin, false, INTERNAL_MODE_BACK)
	return twin


func _follow(lamp: Light3D, twin: Light3D, share: float) -> void:
	twin.light_color = lamp.light_color
	twin.light_energy = lamp.light_energy * share
	twin.visible = lamp.is_visible_in_tree()
	twin.global_transform = lamp.global_transform.orthonormalized()
	if lamp is DirectionalLight3D:
		twin.global_position = global_position + lamp.global_basis.z.normalized() * SUN_AWAY
