## Drives the realistic sky (world/sky/realistic_sky.gdshader) of the
## WorldEnvironment it is given: owns the SkyAtmosphereLuts node that bakes the
## atmosphere LUTs (sky-view rebaked when the sun's height changes), and runs
## the cloud clock. The visible sky reads it every frame from the
## `sky_cloud_clock` shader global, which never redraws the radiance cubemap;
## the cubemap reads the material's `cloud_time`, stepped once per `time_step`
## seconds because every uniform change redraws it. A 1 Hz clock on screen
## made the clouds jump once a second.
## Follows environment swaps: whichever sky material the WorldEnvironment
## holds is the one driven.
##
## With a `profile` it is also the day/night rig: the time of day (GameClock,
## or a pin) sets the ground light, the Environment and the sky material.
##  - Every frame: the light (direction, colour, energy) and the Environment
##    mood fields, and, in the focused world only, the shader globals
##    `sky_sun_dir`, `sky_moon_dir`, `sky_star_angle`.
##  - On a sky step (every `sky_step_seconds` while the time moves, every
##    frame through a time-lapse or a jump): the material's mood fields and
##    `sky_tod_*` uniforms, and the LUT body direction. Each step redraws the
##    radiance cubemap and may rebake the sky-view LUT, so it is coarse.
##  - One light: the sun, faded out between `sun_fade_from_deg` and
##    `sun_fade_to_deg`, then the moon. Its energy never reaches 0, so
##    Shadows (Shadow Step, obscurity) always has a shadowed light to read.
## It owns copies of the Environment and sky material, so the shipped .tres
## files are never changed in memory. Owner doc: docs/systems/sky.md.
class_name SkyDriver
extends Node

# By path, not class_name: headless runs do not refresh the global class
# cache, which does not know the step-7 classes until an editor scan.
const Cel := preload("res://world/sky/celestial.gd")
const Mood := preload("res://world/sky/sky_mood.gd")
const Profile := preload("res://world/sky/sky_time_profile.gd")
const Painting := preload("res://world/sky/sky_painting.gd")
const CloudShadowMap := preload("res://world/sky/cloud_shadow_map.gd")
## Every SkyDriver joins this group (the debug Time tab finds the focused one).
const GROUP := &"sky_rig"
## How much the night floor colour is lifted under bounced light; see _drive.
const BOUNCED_FLOOR_LIFT := 2.0

## The environment whose sky is driven; its sky material must be a
## ShaderMaterial using sky_atmosphere.gdshaderinc (others are ignored).
@export var world_environment: WorldEnvironment
@export var sun: DirectionalLight3D
## Seconds between cloud_time (cubemap) updates. Only ambient light and
## reflections see this clock, so a coarse step does not show.
@export var time_step := 1.0
## Cloud clock seconds per real second: how fast the wind carries
## the clouds (SkyPainting's wind_speed is at 6) and their shadows. Not tied to
## the game day's 20x: at 20 the clouds time-lapse and break immersion
## (user, 12-11). Real time, not the game clock's: a time-lapse or a jump
## does not race the clouds.
@export var cloud_clock_rate := 6.0

@export_group("Day/night")
## The climate. Null: no day/night, the scene's light and Environment are
## left as authored and the sky runs `sky_tod` 0.
@export var profile: Profile
## The area's painted clouds. Null: a clear sky. Needs a profile.
@export var painting: Painting:
	set(value):
		painting = value
		_step_due = true
## Area pin: the hour (0-24) this area always shows, or -1 for the live
## clock. A script pin (pin()) wins over it.
@export var pinned_hour := -1.0:
	set(value):
		pinned_hour = value
		_target_changed()
## Real seconds between sky steps while the time moves at the live rate
## (2 s is ~0.17 degrees of sun).
@export var sky_step_seconds := 2.0
## A pin or unpin while the screen shows runs the time there at this rate,
## the short way round the clock. Under ScreenFade's black it snaps.
@export var lapse_hours_per_second := 4.0

@export_subgroup("Sun to moon")
## The sun's light fades from full at this elevation...
@export var sun_fade_from_deg := 2.0
## ...to nothing at this one.
@export var sun_fade_to_deg := -1.0
## The moon's light (SkyMood.moon_energy) ramps in from sun_fade_from_deg to
## this many degrees below sun_fade_to_deg; the light blends the two.
@export var moon_ramp_deg := 3.0
## The moon lights as if at least this much of it were lit (new moon).
@export var moon_lit_floor := 0.25
@export var moon_light_color := Color(0.62, 0.74, 1.0)
## The moon's light comes from at least this high, so a low or set moon
## still lights the ground from above.
@export var moon_light_min_elevation_deg := 20.0
## The light never goes below this energy: Shadows only reads a light with
## energy above 0, and the hand-off would otherwise touch 0.
@export var light_energy_floor := 0.02
## Around this sun elevation the sky shader hands over from the sun to the
## moon: both light the sky (air and clouds lit twice, a second
## sky-view bake) across sky_moon_blend_deg either side, weighted by a
## smoothstep, so the change of body never pops.
@export var sky_moon_below_deg := -12.0
## Half the width of the sun-to-moon cross-fade, in degrees of sun elevation
## (1 degree is about 12 real seconds at the default clock).
@export var sky_moon_blend_deg := 3.0
## The moon's light on the clouds relative to its light on the sky
## (shader `sky_tod_moon_cloud_scale`). At 1 moonlit clouds read as day
## cumulus pasted on the night sky.
@export var moon_cloud_scale := 0.5
## The sky never sees the sun lower than this: the atmosphere LUTs resolve
## the sun's sky only to about here (the 32x32 multiple-scattering LUT spans
## about 3.6 degrees a texel at the horizon, and below about -5 its linear
## interpolation of the steep fall-off makes the twilight brighten and dim
## by turns). Deeper, the sky keeps this shape and the keys' sun_sky_stops
## dim it until the moon takes over. The moon's sky is raised to
## moon_light_min_elevation_deg the same way, so a set moon still lights the
## night sky from where the moonlight comes from.
@export var sky_sun_min_deg := -5.0

## One cloud clock for every SkyDriver: the global is shared, and resident
## worlds keep processing, so per-driver clocks would fight over it.
static var _clock := 0.0
static var _clock_frame := -1

var _luts: SkyAtmosphereLuts
var _cloud_shadows: CloudShadowMap
var _last_step := -INF

# --- Day/night state ---
## The Environment this rig made and drives (a copy of the one it found).
var _env: Environment
## The clock seconds on show: the live clock, a pin, or on the way between.
var _shown := NAN
var _lapsing := false
## [holder, hour] pairs from pin(); the last one wins.
var _pins: Array = []
var _step_due := true
var _bounced := false # SDFGI at the last sky step
var _since_step := 0.0
var _step_shown := NAN
var _mood: Mood
var _ready_done := false
## The ground light is the sun alone (no moon blended in) this frame.
var _light_is_sun := true


func _ready() -> void:
	add_to_group(GROUP)
	if profile:
		_mood = Mood.new()
		_own_environment()
		if sun:
			# The sky takes the body from the sky_tod uniforms and globals, so
			# the light can move every frame without redrawing the cubemap.
			sun.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
		var clock := _game_clock()
		if clock:
			clock.time_skipped.connect(_on_time_skipped)
	_luts = SkyAtmosphereLuts.new()
	_luts.name = "SkyAtmosphereLuts"
	_luts.sun = sun
	_luts.sky_material = _material()
	add_child(_luts)
	_cloud_shadows = CloudShadowMap.new()
	_cloud_shadows.name = "CloudShadowMap"
	add_child(_cloud_shadows)
	_ready_done = true
	if profile:
		snap()


# --- Pins ------------------------------------------------------------

## Holds the sky at `hour` (0-24) for `holder` (a cutscene) until
## unpin(holder). The latest script pin wins, over the area pin
## (`pinned_hour`). Not saved. Unpin before freeing the holder: a freed
## holder's pin is dropped without a time-lapse.
func pin(hour: float, holder: Object) -> void:
	_drop_pin(holder)
	_pins.append([holder, fposmod(hour, 24.0)])
	_target_changed()


func unpin(holder: Object) -> void:
	if _drop_pin(holder):
		_target_changed()


## The hour the sky is held at, or -1 when it follows the clock.
func pin_hour() -> float:
	for i in range(_pins.size() - 1, -1, -1):
		if is_instance_valid(_pins[i][0]):
			return _pins[i][1]
	return pinned_hour if pinned_hour >= 0.0 else -1.0


## Jumps to whatever the time should be now (pin or clock) and steps the sky
## this frame, skipping any time-lapse. For tools and loads.
func snap() -> void:
	if not _ready_done or profile == null:
		return
	_shown = _target_seconds()
	_lapsing = false
	_step_due = true
	_drive(0.0)
	# An area is added after the frame's _process calls and drawn in that same
	# frame, so the LUTs cannot wait for their own _process.
	_luts.refresh()


## The clock seconds the sky shows (moon phase and stars read the whole
## count; the hour is fposmod(shown, DAY_SECONDS)).
func shown_seconds() -> float:
	return _shown


## Removes holder's pin (and any whose holder is freed); true if it had one.
func _drop_pin(holder: Object) -> bool:
	var had := false
	for i in range(_pins.size() - 1, -1, -1):
		if not is_instance_valid(_pins[i][0]):
			_pins.remove_at(i)
		elif _pins[i][0] == holder:
			_pins.remove_at(i)
			had = true
	return had


func _target_changed() -> void:
	if not _ready_done or profile == null:
		return
	if _covered():
		snap()
	else:
		_lapsing = true


func _on_time_skipped(_from: float, _to: float) -> void:
	snap()


func _material() -> ShaderMaterial:
	if world_environment == null or world_environment.environment == null:
		return null
	var sky := world_environment.environment.sky
	if sky == null or not (sky.sky_material is ShaderMaterial):
		return null
	return sky.sky_material as ShaderMaterial


func _process(delta: float) -> void:
	var mat := _material()
	if mat == null:
		return
	if mat != _luts.sky_material:
		# The LUT node binds its textures to the new material and rebakes
		# whatever the new settings and sun make stale.
		_luts.sky_material = mat
		_last_step = -INF
	var frame := Engine.get_process_frames()
	if frame != _clock_frame:
		_clock_frame = frame
		_clock += delta * cloud_clock_rate
		RenderingServer.global_shader_parameter_set(&"sky_cloud_clock", _clock)
	# The cubemap steps every time_step real seconds, whatever the rate.
	var step := time_step * cloud_clock_rate
	if step > 0.0 and _clock - _last_step >= step:
		_last_step = floorf(_clock / step) * step
		mat.set_shader_parameter("cloud_time", _last_step)
	if profile:
		_follow_target(delta)
		_drive(delta)


# --- Day/night -------------------------------------------------------

## Copies the WorldEnvironment's Environment, Sky and sky material so the
## rig's writes never reach the shared .tres resources. Again if something
## swaps the environment later.
func _own_environment() -> void:
	if world_environment == null or world_environment.environment == null:
		return
	if world_environment.environment == _env:
		return
	var env := world_environment.environment.duplicate() as Environment
	if env.sky:
		env.sky = env.sky.duplicate() as Sky
		if env.sky.sky_material:
			env.sky.sky_material = env.sky.sky_material.duplicate() as Material
	_env = env
	world_environment.environment = env
	_step_due = true


## Moves the shown time toward the target: straight there when live or under
## black, at lapse_hours_per_second while a pin change time-lapses.
func _follow_target(delta: float) -> void:
	var target := _target_seconds()
	if is_nan(_shown) or (_lapsing and _covered()):
		_shown = target
		_lapsing = false
		_step_due = true
		return
	if not _lapsing:
		_shown = target
		return
	var day := Cel.DAY_SECONDS
	var diff := fposmod(target - _shown + day * 0.5, day) - day * 0.5
	var move := lapse_hours_per_second / 24.0 * day * delta
	if absf(diff) <= move:
		_shown = target
		_lapsing = false
	else:
		_shown += signf(diff) * move


## Clock seconds the sky should show: the pinned hour on the clock's
## current day, or the clock itself.
func _target_seconds() -> float:
	var clock := _game_clock()
	var seconds: float = clock.seconds if clock else Cel.DAY_HOUR / 24.0 * Cel.DAY_SECONDS
	var h := pin_hour()
	if h < 0.0:
		return seconds
	return floorf(seconds / Cel.DAY_SECONDS) * Cel.DAY_SECONDS + h / 24.0 * Cel.DAY_SECONDS


## Sets everything from _shown. Light, Environment and (focused only) the
## shader globals every call; the material and LUT body on a sky step.
func _drive(delta: float) -> void:
	_own_environment()
	var mat := _material()
	if _env == null or mat == null:
		return
	var day := Cel.DAY_SECONDS
	var f := fposmod(_shown, day) / day
	var phase := profile.moon_phase(_shown / day)
	var sun_dir := profile.sun_dir(f)
	var moon_dir := profile.moon_dir(f, phase)
	var elev := Cel.elevation_deg(sun_dir)
	profile.sample(elev, _mood)
	var ambient := Vector3(0.0, 1.0, 1.0)
	var floor_color := _mood.ambient_light_color.srgb_to_linear()
	var ambient_floor := Vector3(floor_color.r, floor_color.g, floor_color.b)
	if _env.sdfgi_enabled:
		# Bounced light reads the sky's cubemap and passes over these three,
		# so the shader mixes them in there and they go neutral here.
		ambient = Vector3(1.0, _mood.ambient_light_energy, _mood.ambient_light_sky_contribution)
		# Hollows see less sky than open ground, so the floor colour that keeps
		# night readable is lifted for what they lose. All of it at night, next to none at dusk.
		ambient_floor *= 1.0 + BOUNCED_FLOOR_LIFT * (1.0 - _mood.ambient_light_sky_contribution) ** 4
		_mood.ambient_light_energy = 1.0
		_mood.ambient_light_sky_contribution = 1.0

	for field: StringName in Mood.ENVIRONMENT_FIELDS:
		_set_if_changed(_env, field, _mood.get(field))

	# The moon's light at this phase; the keys ramp moon_energy in from 0 at
	# the dusk key, so it is already on when the sun's light goes.
	var lit := maxf(Cel.moon_lit_fraction(phase), moon_lit_floor)
	var moon_energy := _mood.moon_energy * lit
	if sun:
		# One light, two sources: the sun fading out and the moon fading in
		# overlap, and the light is their energy-weighted blend, so its
		# direction, colour and energy are continuous through the hand-off
		# (no switch at a fixed elevation).
		var sun_e := _mood.light_energy
		var moon_e := moon_energy
		if not profile.light_in_keys:
			sun_e *= smoothstep(sun_fade_to_deg, sun_fade_from_deg, elev)
			moon_e *= smoothstep(sun_fade_from_deg, sun_fade_to_deg - moon_ramp_deg, elev)
		var w := moon_e / (sun_e + moon_e) if sun_e + moon_e > 0.0 else 1.0
		_light_is_sun = w <= 0.0
		var to_light := sun_dir
		if w > 0.0:
			to_light = _blend_dir(sun_dir, _at_least(moon_dir, moon_light_min_elevation_deg), w)
		var color := _mood.light_color.lerp(moon_light_color, w) if w > 0.0 else _mood.light_color
		# Turned only when the direction moves: a held time leaves the
		# authored basis (and the shadow maps) untouched.
		if not sun.global_basis.z.is_equal_approx(to_light):
			var up := Vector3.UP if absf(to_light.y) < 0.999 else Vector3.FORWARD
			sun.global_basis = Basis.looking_at(-to_light, up)
		_set_if_changed(sun, &"light_color", color)
		_set_if_changed(sun, &"light_energy", maxf(sun_e + moon_e, light_energy_floor))
		_set_if_changed(sun, &"light_volumetric_fog_energy", _mood.light_volumetric_fog_energy)

		if _drives_globals():  # the cloud clock too is the focused world's
			_cloud_shadows.follow(sun, painting, _clock)

	if _drives_globals():
		RenderingServer.global_shader_parameter_set(&"sky_sun_dir", sun_dir)
		RenderingServer.global_shader_parameter_set(&"sky_moon_dir", moon_dir)
		RenderingServer.global_shader_parameter_set(&"sky_star_angle", Cel.star_angle(_shown))

	# A jump bigger than one step's worth (a skip, a load, a time-lapse
	# frame, the pin's day rolling over) steps now; otherwise every
	# sky_step_seconds while the time moves.
	_since_step += delta
	var moved := absf(_shown - _step_shown) if not is_nan(_step_shown) else INF
	# Who gets the ambient light depends on it, see _drive.
	if _env and _env.sdfgi_enabled != _bounced:
		_bounced = _env.sdfgi_enabled
		_step_due = true
	if not (_step_due or moved > sky_step_seconds
			or (_since_step >= sky_step_seconds and moved > 0.0)):
		return
	_step_due = false
	_since_step = 0.0
	_step_shown = _shown
	for field: StringName in Mood.MATERIAL_FIELDS:
		_set_param_if_changed(mat, field, _mood.get(field))
	_write_painting(mat)
	_set_param_if_changed(mat, &"ambient_in_cubemap", ambient)
	_set_param_if_changed(mat, &"ambient_in_cubemap_floor", ambient_floor)
	_set_param_if_changed(mat, &"sky_tod_sun_min_deg", sky_sun_min_deg)
	_set_param_if_changed(mat, &"sky_tod_moon_min_deg", moon_light_min_elevation_deg)
	var mw := 1.0 - (smoothstep(profile.sky_moon_to_deg, profile.sky_moon_from_deg, elev)
			if profile.light_in_keys
			else smoothstep(sky_moon_below_deg - sky_moon_blend_deg, sky_moon_below_deg + sky_moon_blend_deg, elev))
	var body_dir := _at_least(sun_dir, sky_sun_min_deg)
	if sun and _light_is_sun:
		# The light is the sun alone here: give the sky its exact direction
		# (the light keeps an authored basis that matches within 1e-5).
		body_dir = sun.global_basis.z
	var moon_body_dir := _at_least(moon_dir, moon_light_min_elevation_deg)
	_set_param_if_changed(mat, &"sky_tod", 1)
	_set_param_if_changed(mat, &"sky_tod_body_dir", body_dir)
	# Must match the ground light by day, or the sky and the scene drift.
	_set_param_if_changed(mat, &"sky_tod_body_color",
			profile.sky_sun_color if profile.light_in_keys else _mood.light_color)
	_set_param_if_changed(mat, &"sky_tod_body_energy",
			(profile.sky_sun_energy if profile.light_in_keys else _mood.light_energy)
			* pow(2.0, _mood.sun_sky_stops))
	_set_param_if_changed(mat, &"sky_tod_body_light_scale", pow(2.0, _mood.sun_light_stops))
	# The moon's sky energy is its own key field: the sky hands over from the
	# set sun's at the same brightness, which the ground light's needn't.
	_set_param_if_changed(mat, &"sky_tod_moon_weight", mw)
	_set_param_if_changed(mat, &"sky_tod_moon_cloud_scale", moon_cloud_scale)
	_set_param_if_changed(mat, &"sky_tod_moon_body_dir", moon_body_dir)
	_set_param_if_changed(mat, &"sky_tod_moon_body_color", moon_light_color)
	_set_param_if_changed(mat, &"sky_tod_moon_body_energy", _mood.moon_sky_energy * lit)
	_set_param_if_changed(mat, &"sky_moon_phase", phase)
	if _luts:
		_luts.body_direction_override = body_dir
		_luts.second_body_direction = moon_body_dir if mw > 0.0 else Vector3.ZERO


## From a (w = 0) to b (w = 1), continuous in w. The sun and moon are
## 135-180 degrees apart, where a slerp's plane is ill-defined, so the path
## is lifted over the zenith instead.
static func _blend_dir(a: Vector3, b: Vector3, w: float) -> Vector3:
	if w >= 1.0:
		return b
	var d := a * (1.0 - w) + b * w + Vector3.UP * (2.0 * w * (1.0 - w))
	return d.normalized() if d.length_squared() > 1e-8 else Vector3.UP


## dir raised, about the vertical, to at least min_deg above the horizon.
static func _at_least(dir: Vector3, min_deg: float) -> Vector3:
	if Cel.elevation_deg(dir) >= min_deg:
		return dir
	var flat := Vector3(dir.x, 0.0, dir.z)
	if flat.length_squared() < 1e-8:
		flat = Vector3.FORWARD
	var e := deg_to_rad(min_deg)
	return flat.normalized() * cos(e) + Vector3.UP * sin(e)


static func _set_if_changed(obj: Object, field: StringName, value: Variant) -> void:
	if obj.get(field) != value:
		obj.set(field, value)


func _write_painting(mat: ShaderMaterial) -> void:
	if painting == null:
		_set_param_if_changed(mat, &"paint_amount", 0.0)
		return
	for field: StringName in Painting.MATERIAL_FIELDS + Painting.WIND_FIELDS:
		_set_param_if_changed(mat, field, painting.get(field))


static func _set_param_if_changed(mat: ShaderMaterial, param: StringName, value: Variant) -> void:
	if mat.get_shader_parameter(param) != value:
		mat.set_shader_parameter(param, value)


## Only the world the player looks at writes the shader globals: they are
## shared by every viewport, and resident worlds keep processing. With no
## world focused (tools, the main menu) every rig may write.
func _drives_globals() -> bool:
	var manager := get_node_or_null(^"/root/WorldManager")
	if manager == null:
		return true
	var focused: Viewport = manager.focused_viewport()
	return focused == null or focused == get_viewport()


func _covered() -> bool:
	var fade := get_node_or_null(^"/root/ScreenFade")
	return fade != null and fade.is_covered()


func _game_clock() -> Node:
	return get_node_or_null(^"/root/GameClock")
