## One look of the sky and its light at one sun elevation: every value the
## day/night rig blends. A key of a SkyTimeProfile. The day and dusk keys of
## world/sky/profiles/temperate.tres are copies of the shipped quarry looks
## (quarry_environment.tres + quarry_day_sky.tres + the scene's sun, and
## dusk_environment.tres + quarry_dusk_sky.tres + the old _go_dusk() (now the rig, step 8)).
## Owner doc: docs/systems/sky.md.
class_name SkyMood
extends Resource

## Sun elevation (degrees) this key sits at in its profile. Not blended.
@export var elevation_deg := 0.0

@export_group("Environment")
@export var ambient_light_energy := 1.0
## Night use: the ambient floor colour. The source stays SKY; the shader
## mixes this colour (times ambient_light_energy) with the sky cubemap by
## ambient_light_sky_contribution.
@export var ambient_light_color := Color(0, 0, 0)
## Night use: 1 = the sky alone lights the ambient (the day look); lower lets
## the floor colour in.
@export var ambient_light_sky_contribution := 1.0
@export var volumetric_fog_density := 0.006
@export var volumetric_fog_albedo := Color(1, 1, 1)
@export var adjustment_contrast := 1.0
## Night use: below 1 drains colour as the eye's would in moonlight.
@export var adjustment_saturation := 1.0
@export var tonemap_exposure := 1.0

@export_group("Sky material")
@export var sky_exposure := 5.0
@export var light_color_amount := 0.5
@export var atmo_haze_strength := 0.0
@export var cloud_coverage := 0.6
@export var sun_disk_intensity := 200.0
@export var dither_strength := 0.008
@export var stars_intensity := 0.0
@export var sky_grade_amount := 0.0
@export var sky_grade_full_deg := 5.0
@export var sky_grade_zero_deg := 20.0
@export var sky_zenith_tint := Vector3.ONE
@export var sky_horizon_tint := Vector3.ONE
@export var sky_horizon_tint_away := Vector3.ONE
@export var sky_horizon_tint_width := 0.2
@export var sky_tint_toward_sun := 0.0
@export var sky_grade_saturation := 1.0

@export_group("Light")
@export var light_color := Color(1, 1, 1)
@export var light_energy := 1.0
@export var light_volumetric_fog_energy := 1.0
## Night use: the ground light's energy when it follows a full moon.
@export var moon_energy := 0.0
## Twilight use: brightens the sun's energy on the sky alone (not the
## ground light) by this many stops (x2 each): the eye adapting as the set
## sun's sky darkens. In stops so the linear blend between keys is a
## geometric one, like the sky's own fall-off below the horizon. 0 by day.
@export var sun_sky_stops := 0.0
## Twilight use: the sky's light on the scene (its radiance cubemap: ambient
## and reflections) differs from the sky you see by this many stops, so the
## seen sky's fade can be shaped without relighting the ground. 0 = the same.
@export var sun_light_stops := 0.0
## Night use: the moon's irradiance on the sky (sky_tod_body_energy while the
## moon is the sky's body), separate from moon_energy so the sky can take
## over from the set sun's at the same brightness.
@export var moon_sky_energy := 0.0

## Every blended field, by group. The names match the Environment, sky
## material uniform and DirectionalLight3D property they drive, except
## moon_energy, sun_sky_stops, sun_light_stops and moon_sky_energy (the rig's own).
const ENVIRONMENT_FIELDS: Array[StringName] = [
	&"ambient_light_energy", &"ambient_light_color", &"ambient_light_sky_contribution",
	&"volumetric_fog_density", &"volumetric_fog_albedo", &"adjustment_contrast",
	&"adjustment_saturation", &"tonemap_exposure",
]
const MATERIAL_FIELDS: Array[StringName] = [
	&"sky_exposure", &"light_color_amount", &"atmo_haze_strength", &"cloud_coverage",
	&"sun_disk_intensity", &"dither_strength", &"stars_intensity",
	&"sky_grade_amount", &"sky_grade_full_deg", &"sky_grade_zero_deg",
	&"sky_zenith_tint", &"sky_horizon_tint", &"sky_horizon_tint_away",
	&"sky_horizon_tint_width", &"sky_tint_toward_sun", &"sky_grade_saturation",
]
const LIGHT_FIELDS: Array[StringName] = [
	&"light_color", &"light_energy", &"light_volumetric_fog_energy", &"moon_energy",
	&"sun_sky_stops", &"sun_light_stops", &"moon_sky_energy",
]


static var _all_fields: Array[StringName] = []


## ENVIRONMENT_FIELDS + MATERIAL_FIELDS + LIGHT_FIELDS, built once.
static func all_fields() -> Array[StringName]:
	if _all_fields.is_empty():
		_all_fields.append_array(ENVIRONMENT_FIELDS)
		_all_fields.append_array(MATERIAL_FIELDS)
		_all_fields.append_array(LIGHT_FIELDS)
	return _all_fields


## A new mood between a (t = 0) and b (t = 1). Exact at both ends.
static func lerp_moods(a: SkyMood, b: SkyMood, t: float) -> SkyMood:
	# By path, not SkyMood.new(): that needs the global class cache, which a
	# headless --script run may not have for a new class.
	var out: SkyMood = load("res://world/sky/sky_mood.gd").new()
	out.set_lerp(a, b, t)
	return out


## Writes the blend of a and b into this mood, allocation-free. Each field is
## a * (1 - t) + b * t, so t = 0 and t = 1 give a and b bit for bit.
## elevation_deg is blended too, for reference.
func set_lerp(a: SkyMood, b: SkyMood, t: float) -> void:
	var s := 1.0 - t
	elevation_deg = a.elevation_deg * s + b.elevation_deg * t
	for f: StringName in all_fields():
		var va: Variant = a.get(f)
		var vb: Variant = b.get(f)
		set(f, va * s + vb * t)


## Copies every field (and elevation_deg) from other.
func copy_from(other: SkyMood) -> void:
	elevation_deg = other.elevation_deg
	for f: StringName in all_fields():
		set(f, other.get(f))
