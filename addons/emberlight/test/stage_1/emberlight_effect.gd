# Emberlight: bounced light from the picture itself, with radiance cascades. No engine change, no compiled library.
# Put two of these on the camera's Compositor: EmberlightEffect.pair() makes them. Materials read "output"
# (light arriving, divided by pi) and write it to IRRADIANCE.
class_name EmberlightEffect extends CompositorEffect

enum Stage { LIGHT, KEEP_PICTURE }
const DIR := "res://addons/emberlight/"

class Core extends RefCounted:
	# Settings
	var active := true
	var spacing := 4.0     # pixels between nearest-cascade probes
	var interval := 8.0    # length of the nearest cascade's rays, in pixels at the probe's distance; doubles each cascade
	var levels := 5
	var thickness := 0.15  # metres: how deep a thing on the picture is taken to be
	var max_steps := 8.0
	var stride := 0.5      # step length as a share of the probe spacing
	var fill := true       # true: directions the picture does not show get the picture's mean colour; false: black
	var overlap := 1.0     # how far a cascade's rays run past their end, in probe spacings
	var exact_joints := false # join every ray to each coarser probe's own start (up to 4 times the rays)
	var sky: RID           # cube map, or empty for black
	var output := Texture2DRD.new()
	# State
	var rd: RenderingDevice
	var size := Vector2i.ZERO
	var shaders := {}; var pipes := {}; var owned: Array[RID] = []
	var z: RID; var nrm: RID; var lit: RID; var out: RID; var probe_light: RID; var black_cube: RID
	var z_mips: Array[RID] = []; var lit_mips: Array[RID] = []; var casc: Array[RID] = []
	var ubo: RID; var sampler: RID; var frames := 0; var prev_vp := Projection(); var layout := []

	func _shader(name: String, file: String, uses_frame: bool, define := "") -> void:
		var text := "#version 450\n#extension GL_EXT_samplerless_texture_functions : require\n" + define
		if uses_frame:
			text += FileAccess.get_file_as_string(DIR + "common.glslinc")
			if name == "cascade": text += FileAccess.get_file_as_string(DIR + "trace_screen.glslinc")
		var src := RDShaderSource.new(); src.source_compute = text + FileAccess.get_file_as_string(DIR + file)
		var spirv := rd.shader_compile_spirv_from_source(src)
		if spirv.compile_error_compute != "": push_error("Emberlight %s: %s" % [name, spirv.compile_error_compute]); active = false; return
		shaders[name] = rd.shader_create_from_spirv(spirv); pipes[name] = rd.compute_pipeline_create(shaders[name])

	func _tex(s: Vector2i, format: int, mips := 1, cube := false) -> RID:
		var tf := RDTextureFormat.new()
		tf.width = s.x; tf.height = s.y; tf.format = format; tf.mipmaps = mips
		if cube: tf.texture_type = RenderingDevice.TEXTURE_TYPE_CUBE; tf.array_layers = 6
		tf.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT
		var t := rd.texture_create(tf, RDTextureView.new())
		rd.texture_clear(t, Color(0, 0, 0, 0), 0, mips, 0, 6 if cube else 1)
		owned.append(t); return t

	func _views(t: RID, mips: int) -> Array[RID]:
		var a: Array[RID] = []
		for m in mips:
			var v := rd.texture_create_shared_from_slice(RDTextureView.new(), t, 0, m); a.append(v)
		return a

	func setup(s: Vector2i) -> void:
		if rd == null:
			rd = RenderingServer.get_rendering_device()
			_shader("prepare", "prepare.glsl.txt", false); _shader("half_z", "half.glsl.txt", false); _shader("half_lit", "half.glsl.txt", false, "#define COLOR\n")
			_shader("keep", "keep.glsl.txt", false); _shader("cascade", "cascade.glsl.txt", true); _shader("gather", "gather.glsl.txt", true); _shader("resolve", "resolve.glsl.txt", true)
			if not active: return
			ubo = rd.uniform_buffer_create(272)
			var ss := RDSamplerState.new()
			ss.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR; ss.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR; ss.mip_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
			sampler = rd.sampler_create(ss)
		_free_textures()
		size = s; frames = 0
		z = _tex(s, RenderingDevice.DATA_FORMAT_R32_SFLOAT, 5); z_mips = _views(z, 5)
		nrm = _tex(s, RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT)
		var lm := int(floor(log(maxi(s.x, s.y)) / log(2.0))) + 1
		lit = _tex(s, RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT, lm); lit_mips = _views(lit, lm)
		out = _tex(s, RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT)
		black_cube = _tex(Vector2i(4, 4), RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT, 1, true)
		layout.clear(); casc.clear()
		for i in levels:
			var sp := spacing * pow(2.0, i); var n := 4 << i
			var pr := Vector2i(ceili(s.x / sp), ceili(s.y / sp))
			# Rays of cascade i run from interval * (2^i - 1) to interval * (2^(i+1) - 1); the last goes on to the edge of the picture.
			layout.append({"sp": sp, "n": n, "probes": pr, "t0": interval * (pow(2.0, i) - 1.0), "t1": interval * (pow(2.0, i + 1) - 1.0) if i < levels - 1 else 1e5})
			casc.append(_tex(pr * n, RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT))
		probe_light = _tex(layout[0].probes, RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT)
		output.set_deferred("texture_rd_rid", out)

	func _free_textures() -> void:
		for t in owned: rd.free_rid(t) # The mip views go with their textures.
		owned.clear()

	func free_all() -> void:
		if rd == null: return
		output.texture_rd_rid = RID()
		_free_textures()
		for s in shaders.values(): rd.free_rid(s) # The pipelines go with their shaders.
		if ubo: rd.free_rid(ubo); rd.free_rid(sampler)
		shaders.clear(); pipes.clear(); rd = null; size = Vector2i.ZERO

	func _u(binding: int, type: int, ids: Array) -> RDUniform:
		var u := RDUniform.new(); u.binding = binding; u.uniform_type = type
		for i in ids: u.add_id(i)
		return u

	func run(name: String, sets: Array[RDUniform], pc: PackedByteArray, groups_for: Vector2i) -> void:
		var l := rd.compute_list_begin()
		rd.compute_list_bind_compute_pipeline(l, pipes[name])
		rd.compute_list_bind_uniform_set(l, UniformSetCacheRD.get_cache(shaders[name], 0, sets), 0)
		if name in ["cascade", "gather", "resolve"]:
			var f: Array[RDUniform] = [_u(0, RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER, [ubo]), _u(1, RenderingDevice.UNIFORM_TYPE_TEXTURE, [z]), _u(2, RenderingDevice.UNIFORM_TYPE_TEXTURE, [nrm])]
			f.append_array([_u(3, RenderingDevice.UNIFORM_TYPE_TEXTURE, [lit]), _u(4, RenderingDevice.UNIFORM_TYPE_TEXTURE, [sky if sky.is_valid() else black_cube]), _u(5, RenderingDevice.UNIFORM_TYPE_SAMPLER, [sampler])])
			rd.compute_list_bind_uniform_set(l, UniformSetCacheRD.get_cache(shaders[name], 1, f), 1)
		if pc.size() > 0: rd.compute_list_set_push_constant(l, pc, pc.size())
		rd.compute_list_dispatch(l, ceili(groups_for.x / 8.0), ceili(groups_for.y / 8.0), 1)
		rd.compute_list_end()

	func _mat(p: Projection) -> PackedFloat32Array:
		var f := PackedFloat32Array()
		for c in 4: for r in 4: f.append(p[c][r])
		return f

	func light(depth: RID, normals: RID, cam: Transform3D, proj: Projection, s: Vector2i) -> void:
		if s != size: setup(s)
		if not active: return
		const T := RenderingDevice.UNIFORM_TYPE_TEXTURE; const I := RenderingDevice.UNIFORM_TYPE_IMAGE
		var none := PackedByteArray()
		rd.capture_timestamp("el_prepare")
		var pc := _mat(Projection(cam)); pc.append_array([proj[2][2], proj[3][2], 0.0, 0.0])
		run("prepare", [_u(0, T, [depth]), _u(1, T, [normals]), _u(2, I, [z_mips[0]]), _u(3, I, [nrm])], pc.to_byte_array(), s)
		for m in range(1, 5): run("half_z", [_u(0, T, [z_mips[m - 1]]), _u(1, I, [z_mips[m]])], none, Vector2i(maxi(s.x >> m, 1), maxi(s.y >> m, 1)))
		var f := _mat(Projection(cam.affine_inverse())); f.append_array(_mat(Projection(cam))); f.append_array(_mat(prev_vp))
		f.append_array([proj[0][0], proj[1][1], proj[2][0], proj[2][1], proj[2][2], proj[3][2], 0.05, 0.0])
		var ub := f.to_byte_array(); ub.append_array(PackedInt32Array([s.x, s.y]).to_byte_array())
		ub.append_array(PackedFloat32Array([2.0 / (absf(proj[1][1]) * s.y), thickness, spacing, interval, max_steps, stride, float(fill), float(frames > 0), levels, 1.0]).to_byte_array())
		rd.buffer_update(ubo, 0, ub.size(), ub)
		for i in range(levels - 1, -1, -1):
			rd.capture_timestamp("el_cascade%d" % i)
			var c: Dictionary = layout[i]; var last: bool = i == levels - 1
			var nx: Vector2i = Vector2i.ONE if last else layout[i + 1].probes
			var b := PackedInt32Array([c.probes.x, c.probes.y, nx.x, nx.y, c.n, i, int(last), int(exact_joints)]).to_byte_array()
			b.append_array(PackedFloat32Array([c.sp, c.t0, c.t1, 0.0 if last else overlap]).to_byte_array())
			run("cascade", [_u(0, I, [casc[i]]), _u(1, T, [probe_light if last else casc[i + 1]])], b, c.probes * c.n)
		rd.capture_timestamp("el_resolve")
		var gp := PackedFloat32Array([spacing]).to_byte_array(); gp.append_array(PackedInt32Array([4, 0, 0]).to_byte_array())
		run("gather", [_u(0, T, [casc[0]]), _u(1, I, [probe_light])], gp, layout[0].probes)
		run("resolve", [_u(0, T, [probe_light]), _u(1, I, [out])], gp, s)
		rd.capture_timestamp("el_end")
		prev_vp = proj * Projection(cam.affine_inverse())

	func keep(color: RID, s: Vector2i) -> void:
		if s != size or not active: return
		const T := RenderingDevice.UNIFORM_TYPE_TEXTURE; const I := RenderingDevice.UNIFORM_TYPE_IMAGE
		rd.capture_timestamp("el_keep")
		run("keep", [_u(0, T, [color]), _u(1, I, [lit_mips[0]])], PackedByteArray(), s)
		for m in range(1, lit_mips.size()): run("half_lit", [_u(0, T, [lit_mips[m - 1]]), _u(1, I, [lit_mips[m]])], PackedByteArray(), Vector2i(maxi(s.x >> m, 1), maxi(s.y >> m, 1)))
		rd.capture_timestamp("el_keep_end")
		frames += 1

@export var stage := Stage.LIGHT
var core: Core

static func pair(c: Core) -> Array[CompositorEffect]:
	var a: Array[CompositorEffect] = []
	for s in [Stage.LIGHT, Stage.KEEP_PICTURE]: a.append(EmberlightEffect.new(s, c))
	return a

func _init(p_stage := Stage.LIGHT, p_core: Core = null) -> void:
	stage = p_stage; core = p_core if p_core else Core.new()
	needs_normal_roughness = stage == Stage.LIGHT
	effect_callback_type = EFFECT_CALLBACK_TYPE_PRE_OPAQUE if stage == Stage.LIGHT else EFFECT_CALLBACK_TYPE_POST_TRANSPARENT

func _render_callback(_type: int, data: RenderData) -> void:
	var b: RenderSceneBuffersRD = data.get_render_scene_buffers()
	if b == null or not core.active: return
	if stage == Stage.KEEP_PICTURE: core.keep(b.get_color_layer(0), b.get_internal_size()); return
	var sd: RenderSceneData = data.get_render_scene_data()
	core.light(b.get_depth_layer(0), b.get_texture("forward_clustered", "normal_roughness"), sd.get_cam_transform(), sd.get_cam_projection(), b.get_internal_size())
