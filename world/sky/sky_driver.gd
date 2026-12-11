## Drives the realistic sky (world/sky/realistic_sky.gdshader) of the
## WorldEnvironment it is given: owns the SkyAtmosphereLuts node that bakes the
## atmosphere LUTs (sky-view rebaked when the sun's height changes), and steps
## the clouds' `cloud_time` uniform once per `time_step` seconds. Every uniform
## change redraws the radiance cubemap, so cloud_time is never set per frame.
## Follows environment swaps (e.g. the quarry's dusk): whichever sky material
## the WorldEnvironment holds is the one driven. Owner doc: docs/systems/sky.md.
class_name SkyDriver
extends Node

## The environment whose sky is driven; its sky material must be a
## ShaderMaterial using sky_atmosphere.gdshaderinc (others are ignored).
@export var world_environment: WorldEnvironment
@export var sun: DirectionalLight3D
## Seconds between cloud_time updates (cloud drift is km/h: a 1 s step moves
## the field ~5 m at 18 km/h, invisible as a jump).
@export var time_step := 1.0

var _luts: SkyAtmosphereLuts
var _clock := 0.0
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
	_clock += delta
	if _clock - _last_step >= time_step:
		_last_step = floorf(_clock / time_step) * time_step
		mat.set_shader_parameter("cloud_time", _last_step)
