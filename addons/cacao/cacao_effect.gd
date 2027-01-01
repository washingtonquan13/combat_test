## AMD FidelityFX CACAO (ambient occlusion) in place of Godot's own SSAO, without touching the engine, a material or an Environment.
## It follows the area's Environment: SSAO on or off, radius, intensity, power, detail, horizon, sharpness, light_affect, ao_channel_affect.
##     var cacao := preload("res://addons/cacao/cacao_effect.gd").new()
##     cacao.switch_on(camera)      # and cacao.switch_off()
## Shaders, order of passes, formats and constants are AMD's: Copyright (c) 2020-2021 Advanced Micro Devices, Inc., MIT, see
## LICENSE_AMD_FidelityFX.txt; parts Copyright (c) 2016 Intel Corporation, MIT. What was changed in them: src/build_shaders.py.
extends CompositorEffect

const DIR := "res://addons/cacao/shaders/"
const SETTING := "rendering/environment/ssao/"
const KINDS := {"texture": RenderingDevice.UNIFORM_TYPE_TEXTURE, "image": RenderingDevice.UNIFORM_TYPE_IMAGE, "sampler": RenderingDevice.UNIFORM_TYPE_SAMPLER, "ubo": RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER}
const SLICE_2D_ARRAY := 3 as RenderingDevice.TextureSliceType # all layers of one mip: RenderingDevice takes it, its script constants leave it out
const LAYERS: Array[int] = [0, 1, 2, 3]

# Start out as the project's settings for Godot's SSAO, which mean the same here.
var quality: int = ProjectSettings.get_setting(SETTING + "quality")   # 0 to 4: 3, 5, 12 sample pairs at 1, 2, 3; 4 takes 5 to 32 where they are needed
var half_size: bool = ProjectSettings.get_setting(SETTING + "half_size")
var adaptive: float = ProjectSettings.get_setting(SETTING + "adaptive_target")
var blur: int = ProjectSettings.get_setting(SETTING + "blur_passes")  # 0 to 8
var fade := Vector2(ProjectSettings.get_setting(SETTING + "fadeout_from"), ProjectSettings.get_setting(SETTING + "fadeout_to"))

var _camera: Camera3D
var _environment: Environment
var _failed := false
var _rd: RenderingDevice
var _passes := {}                  # name: [shader, pipeline, bindings]
var _bound := {}                   # name in the shaders: what is bound there
var _fixed: Array[RID] = []; var _sized: Array[RID] = []; var _ubos: Array[RID] = []
var _sizes := {}; var _made_for := []; var _constants := PackedFloat32Array()


func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_PRE_OPAQUE
	needs_normal_roughness = true
	access_resolved_depth = true


## Emberlight takes over what hangs on the camera's compositor, so both go together.
func switch_on(camera: Camera3D) -> void:
	_leave_camera()
	_camera = camera
	if camera.compositor == null:
		camera.compositor = Compositor.new()
	var all := camera.compositor.compositor_effects
	all.append(self); camera.compositor.compositor_effects = all
	RenderingServer.frame_post_draw.connect(_hold_back_godots)
	_hold_back_godots()


func switch_off() -> void:
	_leave_camera()
	_free_all()


# Shaders and textures stay, for the next camera.
func _leave_camera() -> void:
	if not RenderingServer.frame_post_draw.is_connected(_hold_back_godots): return
	RenderingServer.frame_post_draw.disconnect(_hold_back_godots)
	if is_instance_valid(_camera) and _camera.compositor:
		var all := _camera.compositor.compositor_effects
		all.erase(self); _camera.compositor.compositor_effects = all
	if _environment: _tell(_environment.ssao_enabled)
	_camera = null; _environment = null


# Godot asks twice a frame whether SSAO is on: before PRE_OPAQUE effects run, to know whether to do its own, and after them, to
# know whether materials shall read the result. So the renderer hears "off" between frames and "on" from _render_callback.
func _hold_back_godots() -> void:
	if not is_instance_valid(_camera): _leave_camera(); return
	if not _camera.is_inside_tree(): return
	var now := _camera.environment if _camera.environment else _camera.get_world_3d().environment
	if now != _environment and _environment: _tell(_environment.ssao_enabled)
	_environment = now
	if _environment: _tell(false)


func _tell(on: bool) -> void:
	var e := _environment
	RenderingServer.environment_set_ssao(e.get_rid(), on, e.ssao_radius, e.ssao_intensity, e.ssao_power, e.ssao_detail, e.ssao_horizon, e.ssao_sharpness, e.ssao_light_affect, e.ssao_ao_channel_affect)


func _render_callback(_type: int, data: RenderData) -> void:
	var buffers: RenderSceneBuffersRD = data.get_render_scene_buffers()
	if buffers == null or _environment == null or not _environment.ssao_enabled: return
	if _rd == null and not _failed: _start()
	if _failed: return
	var size := buffers.get_internal_size()
	if _made_for != [size, half_size]: _make_textures(size)
	# The texture materials read Godot's SSAO from. Made here as Godot makes it, or the one it made before.
	var result := buffers.create_texture("rb_ssao", "final", RenderingDevice.DATA_FORMAT_R8_UNORM, RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_STORAGE_BIT, RenderingDevice.TEXTURE_SAMPLES_1, size, 1, 1, true, false)
	_update_constants(data.get_render_scene_data().get_cam_projection(), size)
	_occlude(buffers.get_depth_layer(0), buffers.get_texture("forward_clustered", "normal_roughness"), result, size)
	_tell(true)


# FFX_CACAO_VkDraw
func _occlude(depth: RID, normals: RID, result: RID, size: Vector2i) -> void:
	for n in ["g_DepthIn", "g_BilateralUpscaleDepth"]: _bound[n] = depth
	for n in ["g_ApplyOutput", "g_BilateralUpscaleOutput"]: _bound[n] = result
	for n in ["g_ApplyFinalSSAO", "g_BilateralUpscaleInput"]: _bound[n] = _bound.pong if blur > 0 else _bound.ping
	_bound.g_PrepareNormalsFromNormalsInput = normals
	var scale := "Downsampled" if half_size else "Native"
	var layers: Array[int] = [0, 3] if quality == 0 else LAYERS
	_rd.capture_timestamp("ao_prepare")
	_run("Prepare%sDepths%s" % [scale, ["Half", "", "AndMips", "AndMips", "AndMips"][quality]], _groups(_sizes.part, 8))
	_run("Prepare%sNormalsFromInputNormals" % scale, _groups(_sizes.part, 8))
	if quality == 4:
		_rd.capture_timestamp("ao_importance")
		_run("ClearLoadCounter", Vector3i.ONE)
		_bound.g_SSAOOutput = _bound.pong
		_run("GenerateQ3Base", _groups(_sizes.part, 8), LAYERS)
		for n in ["GenerateImportanceMap", "PostprocessImportanceMapA", "PostprocessImportanceMapB"]: _run(n, _groups(_sizes.importance, 8))
	_rd.capture_timestamp("ao_generate")
	_bound.g_SSAOOutput = _bound.ping
	if quality <= 2: _run("GenerateQ%d" % maxi(0, quality - 1), Vector3i((ceili(_sizes.part.x / 4.0) + 4) / 5, ceili(_sizes.part.y / 16.0), 5), layers)
	else: _run("GenerateQ%d" % (quality - 1), _groups(_sizes.part, 8), layers)
	_rd.capture_timestamp("ao_blur")
	if blur > 0: _run("EdgeSensitiveBlur%d" % blur, Vector3i(ceili(_sizes.part.x / (64.0 - 2 * blur)), ceili(_sizes.part.y / (48.0 - 2 * blur)), 1), layers)
	_rd.capture_timestamp("ao_apply")
	if half_size: _run("UpscaleBilateral5x5" + ["Half", "NonSmart", "NonSmart", "Smart", "Smart"][quality], _groups(size, 16))
	else: _run(["NonSmartHalfApply", "NonSmartApply", "Apply", "Apply", "Apply"][quality], _groups(size, 8))
	_rd.capture_timestamp("ao_end")


func _groups(size: Vector2i, of: int) -> Vector3i:
	return Vector3i((size.x + of - 1) / of, (size.y + of - 1) / of, 1)


func _run(pass_name: String, groups: Vector3i, layers: Array[int] = [0]) -> void:
	var p: Array = _passes[pass_name]
	var list := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(list, p[1])
	for layer in layers:
		var uniforms: Array[RDUniform] = []
		for b: Array in p[2]:
			var u := RDUniform.new(); u.binding = int(b[1]); u.uniform_type = KINDS[b[2]]
			u.add_id(_ubos[layer] if b[2] == "ubo" else _bound[b[0]])
			uniforms.append(u)
		_rd.compute_list_bind_uniform_set(list, UniformSetCacheRD.get_cache(p[0], 0, uniforms), 0)
		_rd.compute_list_dispatch(list, groups.x, groups.y, groups.z)
	_rd.compute_list_end()


func _start() -> void:
	_rd = RenderingServer.get_rendering_device()
	var binds: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DIR + "bindings.json"))
	for n: String in binds:
		var code := RDShaderSPIRV.new(); code.bytecode_compute = FileAccess.get_file_as_bytes(DIR + n + ".spv")
		var shader := _rd.shader_create_from_spirv(code, "CACAO " + n)
		var pipeline := _rd.compute_pipeline_create(shader) if shader.is_valid() else RID()
		_fixed.append(shader)
		if not pipeline.is_valid(): push_error("CACAO: pass %s failed, switched off" % n); _failed = true; _free_all(); return
		_passes[n] = [shader, pipeline, binds[n]]
	for i in LAYERS: _ubos.append(_rd.uniform_buffer_create(384))
	_fixed.append_array(_ubos)
	# Filters and edges as AMD's Vulkan code sets them, whatever the names say.
	for s in [["g_PointClampSampler", 1, 0, RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE], ["g_PointMirrorSampler", 1, 0, RenderingDevice.SAMPLER_REPEAT_MODE_MIRRORED_REPEAT],
			["g_LinearClampSampler", 1, 1, RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE], ["g_ViewspaceDepthTapSampler", 0, 0, RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE]]:
		var state := RDSamplerState.new(); state.min_filter = s[1]; state.mag_filter = s[1]; state.mip_filter = s[2]; state.repeat_u = s[3]; state.repeat_v = s[3]
		_bound[s[0]] = _rd.sampler_create(state); _fixed.append(_bound[s[0]])


func _texture(size: Vector2i, format: int, type := RenderingDevice.TEXTURE_TYPE_2D, mips := 1) -> RID:
	var f := RDTextureFormat.new(); f.width = size.x; f.height = size.y; f.format = format; f.texture_type = type; f.mipmaps = mips
	f.array_layers = 4 if type == RenderingDevice.TEXTURE_TYPE_2D_ARRAY else 1
	f.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT
	if format == RenderingDevice.DATA_FORMAT_R32_UINT: f.usage_bits |= RenderingDevice.TEXTURE_USAGE_STORAGE_ATOMIC_BIT
	_sized.append(_rd.texture_create(f, RDTextureView.new()))
	return _sized[-1]


# FFX_CACAO_UpdateBufferSizeInfo and the table of textures
func _make_textures(size: Vector2i) -> void:
	_free(_sized)
	_made_for = [size, half_size]; _constants.clear()
	var part := (size + Vector2i.ONE) / 2
	if half_size: part = (part + Vector2i.ONE) / 2
	_sizes = {"part": part, "importance": (part + Vector2i.ONE) / 2}
	const ARRAY := RenderingDevice.TEXTURE_TYPE_2D_ARRAY
	var depths := _texture(part, RenderingDevice.DATA_FORMAT_R16_SFLOAT, ARRAY, 4)
	var normals := _texture(part, RenderingDevice.DATA_FORMAT_R8G8B8A8_SNORM, ARRAY)
	_bound.ping = _texture(part, RenderingDevice.DATA_FORMAT_R8G8_UNORM, ARRAY)
	_bound.pong = _texture(part, RenderingDevice.DATA_FORMAT_R8G8_UNORM, ARRAY)
	var importance := _texture(_sizes.importance, RenderingDevice.DATA_FORMAT_R8_UNORM)
	var importance_pong := _texture(_sizes.importance, RenderingDevice.DATA_FORMAT_R8_UNORM)
	var counter := _texture(Vector2i.ONE, RenderingDevice.DATA_FORMAT_R32_UINT, RenderingDevice.TEXTURE_TYPE_1D)
	for i in 4: _bound["g_PrepareDepthsAndMips_OutMip%d" % i] = _rd.texture_create_shared_from_slice(RDTextureView.new(), depths, 0, i, 1, SLICE_2D_ARRAY) # go with their texture
	_bound.g_PrepareDepthsOut = _bound.g_PrepareDepthsAndMips_OutMip0
	for n in ["g_ViewspaceDepthSource", "g_BilateralUpscaleDownscaledDepth"]: _bound[n] = depths
	for n in ["g_PrepareNormals_NormalOut", "g_DeinterleavedNormals"]: _bound[n] = normals
	for n in ["g_ImportanceMap", "g_ImportanceOut", "g_ImportanceAIn", "g_ImportanceBOut"]: _bound[n] = importance
	for n in ["g_ImportanceAOut", "g_ImportanceBIn"]: _bound[n] = importance_pong
	for n in ["g_LoadCounter", "g_ClearLoadCounter_LoadCounter", "g_ImportanceBLoadCounter"]: _bound[n] = counter
	for n in ["g_FinalSSAO", "g_ImportanceFinalSSAO", "g_EdgeSensitiveBlur_Output"]: _bound[n] = _bound.pong
	_bound.g_EdgeSensitiveBlur_Input = _bound.ping


# FFX_CACAO_UpdateConstants and FFX_CACAO_UpdatePerPassConstants, in the order of FFX_CACAO_Constants
func _update_constants(proj: Projection, size: Vector2i) -> void:
	var e := _environment
	var tan_half := Vector2(1.0 / absf(proj[0][0]), 1.0 / absf(proj[1][1]))
	var to_view := [tan_half.x * 2.0, tan_half.y * -2.0, -tan_half.x, tan_half.y]
	var radius := e.ssao_radius * (0.8 if quality == 0 else 1.0)
	var near_limit := e.ssao_radius * 1.2 * (1.5 if quality <= 1 else 1.0) / tan_half.y
	var f := PackedFloat32Array([-proj[3][2], -proj[2][2], tan_half.x, tan_half.y]) # Godot's depth runs from 1 near to 0 far; the formula takes either
	f.append_array(to_view); f.append_array(to_view)
	f.append_array([radius, clampf(e.ssao_intensity, 0.0, 10.0), clampf(e.ssao_power, 0.0, 10.0), 0.98])
	f.append_array([-1.0 / (fade.y - fade.x), fade.x / (fade.y - fade.x) + 1.0, clampf(e.ssao_horizon, 0.0, 1.0), 1.0 / near_limit])
	f.append_array([0.9992, -1.0 / radius, 9.0 / (_sizes.importance.x * _sizes.importance.y * 255.0), adaptive])
	f.append_array([clampf(1.0 - e.ssao_sharpness, 0.0, 1.0), 0.0, 5.0, 0.01])
	f.resize(48)
	f.append_array([2.0, -1.0, e.ssao_detail, 0.0])
	for s: Vector2 in [Vector2(_sizes.part), Vector2(size)]: f.append_array([s.x, s.y, 1.0 / s.x, 1.0 / s.y])
	f.append_array([0.0, 0.0, 0.0, 0.0])
	for s: Vector2 in [Vector2(size), Vector2(_sizes.importance), Vector2(_sizes.part)]: f.append_array([s.x, s.y, 1.0 / s.x, 1.0 / s.y])
	f.append_array([0.0, 0.0, 0.0, 0.0])
	f.append_array([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, -1, 0, 0, 0, 0, 1]) # Godot's normals point towards the camera along +z, AMD's along -z
	if f == _constants: return
	_constants = f.duplicate()
	for layer in LAYERS:
		f[62] = (layer % 2) / float(_sizes.part.x); f[63] = (layer / 2) / float(_sizes.part.y)
		for i in 5:
			var b: int = [0, 1, 4, 3, 2][i]
			var angle := (layer + b / 5.0) * PI * 0.5
			var scale := 1.0 + (layer - 1.5 + (b - 2.0) / 5.0) * 0.07
			f[28 + i * 4] = scale * cos(angle); f[29 + i * 4] = -scale * sin(angle); f[30 + i * 4] = -scale * sin(angle); f[31 + i * 4] = -scale * cos(angle)
		var bytes := f.to_byte_array(); bytes.encode_s32(100, layer) # PassIndex
		_rd.buffer_update(_ubos[layer], 0, bytes.size(), bytes)


func _free(what: Array[RID]) -> void:
	for r in what: if r.is_valid(): _rd.free_rid(r)
	what.clear()


func _free_all() -> void:
	if _rd == null: return
	_free(_sized); _free(_fixed) # pipelines go with their shaders
	_ubos.clear(); _passes.clear(); _bound.clear(); _made_for.clear(); _constants.clear(); _rd = null
