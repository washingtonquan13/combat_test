## Drives the realistic sky (world/sky/realistic_sky.gdshader) of the
## WorldEnvironment it is given: owns the SkyAtmosphereLuts node that bakes the
## atmosphere LUTs (sky-view rebaked when the sun's height changes), and runs
## the cloud clock. The visible sky reads it every frame from the
## `sky_cloud_clock` shader global, which never redraws the radiance cubemap;
## the cubemap reads the material's `cloud_time`, stepped once per `time_step`
## seconds because every uniform change redraws it. A 1 Hz clock on screen
## made the clouds jump once a second.
## Follows environment swaps (e.g. the quarry's dusk): whichever sky material
## the WorldEnvironment holds is the one driven. Owner doc: docs/systems/sky.md.
class_name SkyDriver
extends Node

## The environment whose sky is driven; its sky material must be a
## ShaderMaterial using sky_atmosphere.gdshaderinc (others are ignored).
@export var world_environment: WorldEnvironment
@export var sun: DirectionalLight3D
## Seconds between cloud_time (cubemap) updates. Only ambient light and
## reflections see this clock, so a coarse step does not show.
@export var time_step := 1.0

## One cloud clock for every SkyDriver: the global is shared, and resident
## worlds keep processing, so per-driver clocks would fight over it.
static var _clock := 0.0
static var _clock_frame := -1

var _luts: SkyAtmosphereLuts
var _last_step := -INF


func _ready() -> void:
	_luts = SkyAtmosphereLuts.new()
	_luts.name = "SkyAtmosphereLuts"
	_luts.sun = sun
	_luts.sky_material = _material()
	add_child(_luts)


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
		_clock += delta
		RenderingServer.global_shader_parameter_set(&"sky_cloud_clock", _clock)
	if _clock - _last_step >= time_step:
		_last_step = floorf(_clock / time_step) * time_step
		mat.set_shader_parameter("cloud_time", _last_step)
