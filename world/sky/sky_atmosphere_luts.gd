## Builds the LUTs for world/sky/sky_atmosphere.gdshaderinc on the GPU with
## RenderingDevice compute and hands them to a sky ShaderMaterial as
## Texture2DRD. Port of the LUT passes of Hillaire 2020:
##   https://github.com/sebh/UnrealEngineSkyAtmosphere
##   (Resources/RenderSkyRayMarching.hlsl: TransmittanceLutPS, NewMultiScattCS,
##   SkyViewLutPS). MIT License, Copyright (c) 2020 Epic Games, Inc.
##   The MIT notice is reproduced in sky_atmosphere.gdshaderinc.
##
## LUTs (RGBA16F):
##   transmittance 256x64   atmosphere settings only      40 samples / texel
##   multiscatter   32x32   atmosphere settings only      64 dirs x 20 samples
##   ambient        32x32   atmosphere settings only      64 dirs x 8-24 (CHANGE:
##                          upper-hemisphere fluence for clouds, all orders)
##   sky-view      192x108  sun elevation + camera height  8-32 samples
## The first three are remade only when an atmo_* setting changes; the
## sky-view LUT when the sun's elevation or the camera height changes
## (azimuth is free, so a sun turning in yaw costs nothing). Each rewrite
## bumps atmo_lut_epoch on the material: changing a Texture2DRD's contents
## does not by itself make the sky redraw.
##
## The GLSL is assembled at runtime from the ATMO_CORE block of the include
## (one copy of the maths) plus the kernels below, so no .glsl import is
## needed.
class_name SkyAtmosphereLuts
extends Node

const INCLUDE_PATH := "res://world/sky/sky_atmosphere.gdshaderinc"

const TRANSMITTANCE_SIZE := Vector2i(256, 64)
const MS_SIZE := Vector2i(32, 32)
const SKYVIEW_SIZE := Vector2i(192, 108)

## SKYVIEW_2 is a second sky-view bake (same kernel) for a second body: the
## day/night rig's moon while the sky cross-fades from the set sun to it.
enum Kind { TRANSMITTANCE, MULTISCATTER, AMBIENT, SKYVIEW, SKYVIEW_2 }
const _KERNEL_COUNT := 4

## Sky material using sky_atmosphere.gdshaderinc. If empty, taken from the
## WorldEnvironment found in the current scene.
## Switching material unbinds the LUTs from the old one, so a cached sky
## resource never holds our Texture2DRDs past this node.
@export var sky_material: ShaderMaterial:
	set(value):
		if value != sky_material:
			_unbind(sky_material)
		sky_material = value
## The sun. If empty, the first DirectionalLight3D in the scene.
@export var sun: DirectionalLight3D
## Sky-view samples per texel: quadratic, min for short rays, max for long.
@export var skyview_samples := Vector2(8.0, 32.0)
## Toward the body lighting the sky (sun or moon), used for the sky-view bake
## instead of the sun light's direction. Vector3.ZERO (the default) = follow
## the light. The day/night rig sets it to the realistic sky's
## sky_tod_body_dir, because with sky_tod 1 the light is LIGHT_ONLY and may
## point at the moon while the sky is still lit by the sun, or the reverse.
var body_direction_override := Vector3.ZERO
## Toward a second body to bake into atmo_skyview_lut_2, or Vector3.ZERO
## (the default) for none. The sky shader's atmo_sky reads whichever of the
## two bakes was made nearest the elevation it is asked about
## (atmo_skyview_mu holds the two bakes' sin(elevation); 9 = no bake).
var second_body_direction := Vector3.ZERO

var _rd: RenderingDevice
var _shaders: Array[RID] = []
var _pipelines: Array[RID] = []
var _sets: Array[RID] = []
var _tex: Array[RID] = []          # by Kind
var _dummy: RID
var _sampler: RID
var _rt_ready := false
var _textures: Array[Texture2DRD] = []
var _settings_key := []
var _sky_key := Vector2(INF, INF)
var _sky_key_2 := Vector2(INF, INF)
var _epoch := 0.0
var _failed := false

const _KERNELS := """
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

void main() {
	ivec2 px = ivec2(gl_GlobalInvocationID.xy);
	ivec2 size = imageSize(out_lut);
	if (px.x >= size.x || px.y >= size.y) {
		return;
	}
	vec2 uv = (vec2(px) + 0.5) / vec2(size);
	vec3 result = vec3(0.0);
	vec3 f;
	vec3 tr;
#if LUT_KIND == 0
	// TransmittanceLutPS: optical depth to the top (or the ground), 40 steps.
	float r;
	float mu;
	atmo_transmittance_params(uv, r, mu);
	vec3 o = vec3(0.0, r, 0.0);
	vec3 d = vec3(sqrt(max(0.0, 1.0 - mu * mu)), mu, 0.0);
	float tb = atmo_ray_sphere(o, d, ATMO_RB);
	float tt = atmo_ray_sphere(o, d, ATMO_RT);
	float t_max = tb >= 0.0 ? min(tb, tt) : tt;
	vec3 od = vec3(0.0);
	for (int i = 0; i < 40; i++) {
		float t = t_max * (float(i) + 0.3) / 40.0;
		vec3 sr;
		float sm;
		vec3 ext;
		atmo_medium(length(o + t * d) - ATMO_RB, sr, sm, ext);
		od += ext * (t_max / 40.0);
	}
	result = exp(-od);
#else
	vec2 unit = clamp(vec2(atmo_sub_to_unit(uv.x, float(size.x)), atmo_sub_to_unit(uv.y, float(size.y))), 0.0, 1.0);
#if LUT_KIND == 3
	// SkyViewLutPS (ground on and lit, Mie + Rayleigh phase, multi-scatter).
	float r = ATMO_RB + max(LUT_CAMERA_KM, ATMO_RADIUS_OFFSET);
	float vzc;
	float lvc;
	atmo_skyview_params(uv, r, vzc, lvc);
	float mu_s = LUT_SUN_MU;
	vec3 sun = vec3(0.0, mu_s, sqrt(max(0.0, 1.0 - mu_s * mu_s)));
	float s = sqrt(max(0.0, 1.0 - vzc * vzc));
	vec3 d = normalize(vec3(s * sqrt(max(0.0, 1.0 - lvc * lvc)), vzc, s * lvc));
	result = atmo_integrate(vec3(0.0, r, 0.0), d, sun, LUT_SAMPLES.x, LUT_SAMPLES.y,
			true, true, true, true, 1e9, f, tr);
#else
	float mu_s = unit.x * 2.0 - 1.0;
	float r = ATMO_RB + ATMO_RADIUS_OFFSET + unit.y * (ATMO_RT - ATMO_RB - 2.0 * ATMO_RADIUS_OFFSET);
	vec3 o = vec3(0.0, r, 0.0);
	vec3 sun = vec3(0.0, mu_s, sqrt(max(0.0, 1.0 - mu_s * mu_s)));
	vec3 l_sum = vec3(0.0);
	vec3 f_sum = vec3(0.0);
	for (int i = 0; i < 8; i++) {
		for (int j = 0; j < 8; j++) {
			float theta = 2.0 * ATMO_PI * (float(i) + 0.5) / 8.0;
#if LUT_KIND == 1
			// NewMultiScattCS: 64 directions over the sphere, isotropic
			// phase, ground on; result L2 / (1 - f_ms).
			float cos_phi = 1.0 - 2.0 * (float(j) + 0.5) / 8.0;
#else
			// Ambient (CHANGE): upper hemisphere only, all orders.
			float cos_phi = (float(j) + 0.5) / 8.0;
#endif
			float sin_phi = sqrt(max(0.0, 1.0 - cos_phi * cos_phi));
			vec3 d = vec3(cos(theta) * sin_phi, cos_phi, sin(theta) * sin_phi);
#if LUT_KIND == 1
			l_sum += atmo_integrate(o, d, sun, 20.0, 20.0, false, true, false, false, 1e9, f, tr);
			f_sum += f;
#else
			l_sum += atmo_integrate(o, d, sun, 8.0, 24.0, true, false, false, true, 1e9, f, tr);
#endif
		}
	}
#if LUT_KIND == 1
	vec3 l2 = l_sum / 64.0;
	vec3 f_ms = f_sum / 64.0;
	result = l2 / max(vec3(1e-4), 1.0 - f_ms);
#else
	result = 2.0 * ATMO_PI * l_sum / 64.0;
#endif
#endif
#endif
	imageStore(out_lut, px, vec4(result, 1.0));
}
"""

const _HEADER := """#version 450
#define LUT_KIND %d
layout(rgba16f, set = 0, binding = 0) uniform restrict writeonly image2D out_lut;
layout(set = 0, binding = 1) uniform sampler2D atmo_transmittance_lut;
layout(set = 0, binding = 2) uniform sampler2D atmo_multiscatter_lut;
layout(set = 0, binding = 3) uniform sampler2D atmo_ambient_lut;
layout(push_constant, std430) uniform Params {
	vec4 p0;  // rayleigh, mie, ozone, density
	vec4 p1;  // mie g, camera km, sun mu, unused
	vec4 p2;  // ground albedo rgb, haze
	vec4 p3;  // sky-view samples min, max
} pc;
#define atmo_rayleigh_strength pc.p0.x
#define atmo_mie_strength pc.p0.y
#define atmo_ozone_strength pc.p0.z
#define atmo_density pc.p0.w
#define atmo_mie_g pc.p1.x
#define LUT_CAMERA_KM pc.p1.y
#define LUT_SUN_MU pc.p1.z
#define atmo_ground_albedo pc.p2.xyz
#define atmo_haze_strength pc.p2.w
#define LUT_SAMPLES pc.p3.xy
"""

const _DEFAULTS := {
	"atmo_camera_altitude_m": 300.0,
	"atmo_rayleigh_strength": 1.0,
	"atmo_mie_strength": 1.0,
	"atmo_ozone_strength": 1.0,
	"atmo_density": 1.0,
	"atmo_mie_g": 0.8,
	"atmo_haze_strength": 0.0,
	"atmo_ground_albedo": Vector3(0.3, 0.3, 0.3),
}


func _ready() -> void:
	_rd = RenderingServer.get_rendering_device()
	if _rd == null:
		push_error("SkyAtmosphereLuts: needs Forward+ or Mobile (RenderingDevice).")
		_failed = true
		return
	var src := FileAccess.get_file_as_string(INCLUDE_PATH)
	var a := src.find("// ATMO_CORE_BEGIN")
	var b := src.find("// ATMO_CORE_END")
	if a < 0 or b < a:
		push_error("SkyAtmosphereLuts: ATMO_CORE markers missing in " + INCLUDE_PATH)
		_failed = true
		return
	var core := src.substr(a, b - a)
	RenderingServer.call_on_render_thread(_rt_init.bind(core))


func _resolve() -> void:
	if sky_material == null:
		var env := _find(get_tree().root, "WorldEnvironment") as WorldEnvironment
		if env and env.environment and env.environment.sky:
			sky_material = env.environment.sky.sky_material as ShaderMaterial
	if sun == null:
		sun = _find(get_tree().root, "DirectionalLight3D") as DirectionalLight3D


func _find(n: Node, cls: String) -> Node:
	if n.is_class(cls):
		return n
	for c in n.get_children():
		var f := _find(c, cls)
		if f:
			return f
	return null


func _param(name: String) -> Variant:
	var v: Variant = sky_material.get_shader_parameter(name)
	return _DEFAULTS[name] if v == null else v


func _process(_delta: float) -> void:
	refresh()


## Gives the sky material its LUTs and bakes the stale ones. Called every
## frame, and by SkyDriver.snap(): a sky drawn without its LUTs reads them as
## white, and the ambient light keeps that for about 14 frames.
func refresh() -> void:
	if _failed or not _rt_ready:
		return
	_resolve()
	if sky_material == null:
		return
	if _textures.is_empty():
		for kind in Kind.size():
			var t := Texture2DRD.new()
			t.texture_rd_rid = _tex[kind]
			_textures.append(t)
	if sky_material.get_shader_parameter("atmo_transmittance_lut") != _textures[0]:
		sky_material.set_shader_parameter("atmo_transmittance_lut", _textures[Kind.TRANSMITTANCE])
		sky_material.set_shader_parameter("atmo_multiscatter_lut", _textures[Kind.MULTISCATTER])
		sky_material.set_shader_parameter("atmo_ambient_lut", _textures[Kind.AMBIENT])
		sky_material.set_shader_parameter("atmo_skyview_lut", _textures[Kind.SKYVIEW])
		sky_material.set_shader_parameter("atmo_skyview_lut_2", _textures[Kind.SKYVIEW_2])
	update_now()


## Re-checks settings and sun and queues whatever LUTs are stale. Called every
## frame; call it yourself after moving the sun if you need the same frame.
func update_now() -> void:
	if not _rt_ready or sky_material == null:
		return
	var alb: Variant = _param("atmo_ground_albedo")
	var albedo: Vector3
	if alb is Color:
		albedo = Vector3(alb.r, alb.g, alb.b)
	else:
		albedo = alb
	var settings := [_param("atmo_rayleigh_strength"), _param("atmo_mie_strength"),
			_param("atmo_ozone_strength"), _param("atmo_density"), _param("atmo_mie_g"), albedo,
			_param("atmo_haze_strength")]
	var to_sun := sun.global_basis.z.normalized() if sun else Vector3(0, 0.6, -0.8).normalized()
	if body_direction_override != Vector3.ZERO:
		to_sun = body_direction_override.normalized()
	var cam_km: float = float(_param("atmo_camera_altitude_m")) * 0.001
	var sky_key := Vector2(snappedf(to_sun.y, 1e-5), cam_km)
	var push := PackedFloat32Array([
		settings[0], settings[1], settings[2], settings[3],
		settings[4], cam_km, to_sun.y, 0.0,
		albedo.x, albedo.y, albedo.z, settings[6],
		skyview_samples.x, skyview_samples.y, 0.0, 0.0])
	var has_2 := second_body_direction != Vector3.ZERO
	var mu_2 := snappedf(second_body_direction.normalized().y, 1e-5) if has_2 else 9.0
	var sky_key_2 := Vector2(mu_2, cam_km)
	var kinds: Array[int] = []
	var all := settings != _settings_key
	if all:
		_settings_key = settings
		kinds = [Kind.TRANSMITTANCE, Kind.MULTISCATTER, Kind.AMBIENT, Kind.SKYVIEW]
	elif sky_key != _sky_key:
		kinds = [Kind.SKYVIEW]
	if has_2 and (all or sky_key_2 != _sky_key_2):
		kinds.append(Kind.SKYVIEW_2)
	_sky_key = sky_key
	var mu_changed := sky_key_2.x != _sky_key_2.x
	_sky_key_2 = sky_key_2
	if mu_changed or not kinds.is_empty():
		sky_material.set_shader_parameter("atmo_skyview_mu", Vector2(sky_key.x, mu_2))
	if kinds.is_empty():
		return
	var push_2 := push.duplicate()
	push_2[6] = mu_2
	RenderingServer.call_on_render_thread(_rt_dispatch.bind(kinds, push, push_2))
	_epoch = fmod(_epoch + 1.0, 4096.0)
	sky_material.set_shader_parameter("atmo_lut_epoch", _epoch)


func _rt_init(core: String) -> void:
	var ss := RDSamplerState.new()
	ss.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	ss.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	ss.repeat_u = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	ss.repeat_v = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	_sampler = _rd.sampler_create(ss)
	var sizes := [TRANSMITTANCE_SIZE, MS_SIZE, MS_SIZE, SKYVIEW_SIZE, SKYVIEW_SIZE]
	for kind in Kind.size():
		_tex.append(_make_texture(sizes[kind], PackedByteArray()))
	var zero := PackedByteArray()
	zero.resize(8)
	_dummy = _make_texture(Vector2i(1, 1), zero)
	for kind in _KERNEL_COUNT:
		var source := RDShaderSource.new()
		source.language = RenderingDevice.SHADER_LANGUAGE_GLSL
		source.source_compute = (_HEADER % kind) + core + "\n" + _KERNELS
		var spirv := _rd.shader_compile_spirv_from_source(source)
		if spirv.compile_error_compute != "":
			push_error("SkyAtmosphereLuts: kernel %d: %s" % [kind, spirv.compile_error_compute])
			_failed = true
			return
		var shader := _rd.shader_create_from_spirv(spirv, "sky_atmosphere_lut_%d" % kind)
		_shaders.append(shader)
		_pipelines.append(_rd.compute_pipeline_create(shader))
	# Inputs: each pass reads the LUTs made before it, dummies for the rest.
	var inputs := [
		[_dummy, _dummy, _dummy],
		[_tex[Kind.TRANSMITTANCE], _dummy, _dummy],
		[_tex[Kind.TRANSMITTANCE], _tex[Kind.MULTISCATTER], _dummy],
		[_tex[Kind.TRANSMITTANCE], _tex[Kind.MULTISCATTER], _tex[Kind.AMBIENT]],
		[_tex[Kind.TRANSMITTANCE], _tex[Kind.MULTISCATTER], _tex[Kind.AMBIENT]],
	]
	for kind in Kind.size():
		var uniforms: Array[RDUniform] = []
		var u_out := RDUniform.new()
		u_out.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
		u_out.binding = 0
		u_out.add_id(_tex[kind])
		uniforms.append(u_out)
		for i in 3:
			var u := RDUniform.new()
			u.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
			u.binding = i + 1
			u.add_id(_sampler)
			u.add_id(inputs[kind][i])
			uniforms.append(u)
		_sets.append(_rd.uniform_set_create(uniforms, _shaders[_kernel(kind)], 0))
	_rt_ready = true


func _make_texture(size: Vector2i, data: PackedByteArray) -> RID:
	var fmt := RDTextureFormat.new()
	fmt.width = size.x
	fmt.height = size.y
	fmt.format = RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
	fmt.usage_bits = (RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT
			| RenderingDevice.TEXTURE_USAGE_STORAGE_BIT
			| RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT)
	return _rd.texture_create(fmt, RDTextureView.new(), [] if data.is_empty() else [data])


## The kernel a LUT is made by (SKYVIEW_2 runs the sky-view kernel).
static func _kernel(kind: int) -> int:
	return Kind.SKYVIEW if kind == Kind.SKYVIEW_2 else kind


func _rt_dispatch(kinds: Array[int], push: PackedFloat32Array, push_2: PackedFloat32Array) -> void:
	var sizes := [TRANSMITTANCE_SIZE, MS_SIZE, MS_SIZE, SKYVIEW_SIZE, SKYVIEW_SIZE]
	for kind in kinds:
		var size: Vector2i = sizes[kind]
		var bytes := (push_2 if kind == Kind.SKYVIEW_2 else push).to_byte_array()
		var cl := _rd.compute_list_begin()
		_rd.compute_list_bind_compute_pipeline(cl, _pipelines[_kernel(kind)])
		_rd.compute_list_bind_uniform_set(cl, _sets[kind], 0)
		_rd.compute_list_set_push_constant(cl, bytes, bytes.size())
		_rd.compute_list_dispatch(cl, ceili(size.x / 8.0), ceili(size.y / 8.0), 1)
		_rd.compute_list_end()


## Reads a LUT back as an RGBAH Image (debug / probes only; stalls).
func read_lut(kind: int) -> Image:
	if not _rt_ready:
		return null
	var sizes := [TRANSMITTANCE_SIZE, MS_SIZE, MS_SIZE, SKYVIEW_SIZE, SKYVIEW_SIZE]
	var data := _rd.texture_get_data(_tex[kind], 0)
	return Image.create_from_data(sizes[kind].x, sizes[kind].y, false, Image.FORMAT_RGBAH, data)


const _LUT_PARAMS := [&"atmo_transmittance_lut", &"atmo_multiscatter_lut",
		&"atmo_ambient_lut", &"atmo_skyview_lut", &"atmo_skyview_lut_2"]


## Drops our Texture2DRDs from mat. A material that outlives this node (the
## sky .tres stays in the resource cache) would otherwise keep them alive
## until after the RenderingServer is gone at exit: their RS textures then
## leak ("1 RID allocations of type ...TextureStorage::Texture").
func _unbind(mat: ShaderMaterial) -> void:
	if mat == null:
		return
	for p in _LUT_PARAMS:
		if _textures.has(mat.get_shader_parameter(p)):
			mat.set_shader_parameter(p, null)


func _exit_tree() -> void:
	_unbind(sky_material)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _rd:
		_unbind(sky_material)
		for t in _textures:
			t.texture_rd_rid = RID()
		_textures.clear()
		RenderingServer.call_on_render_thread(_rt_free.bind(_rd, _tex.duplicate(),
				_pipelines.duplicate(), _shaders.duplicate(), _sets.duplicate(), _dummy, _sampler))


static func _rt_free(rd: RenderingDevice, tex: Array, pipes: Array, shaders: Array,
		sets: Array, dummy: RID, sampler: RID) -> void:
	for s in sets:
		if s.is_valid() and rd.uniform_set_is_valid(s):
			rd.free_rid(s)
	for p in pipes:
		rd.free_rid(p)
	for s in shaders:
		rd.free_rid(s)
	for t in tex:
		rd.free_rid(t)
	if dummy.is_valid():
		rd.free_rid(dummy)
	if sampler.is_valid():
		rd.free_rid(sampler)
