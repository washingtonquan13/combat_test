# Emberlight: bounced light from the picture itself, with radiance cascades. No engine change, no compiled library.
# Put two of these on the camera's Compositor: EmberlightEffect.pair() makes them. Materials read "output"
# (light arriving, divided by pi) and write it to IRRADIANCE.
class_name EmberlightEffect extends CompositorEffect

enum OffScreen { SDFGI, BRIXELIZER_MAP, FILL }
enum Stage { LIGHT, KEEP_PICTURE, KEEP_MOTION }
const DIR := "res://addons/emberlight/"

class Core extends RefCounted:
	# Settings
	var active := true
	var failed := false                # no memory left on the card, or a pass that does not compile: it has switched itself off; call free_all()
	var probe_spacing := 0.0           # pixels between the nearest probes; 0: chosen by the height of the picture
	var spacing := 8.0
	var interval := 16.0   # length of the nearest cascade's rays, in pixels at the probe's distance; doubles each cascade
	var levels := 4
	var thickness := 0.15  # metres: how deep a thing on the picture is taken to be
	var max_steps := 8.0
	var stride := 0.5      # step length as a share of the probe spacing
	var overlap := 1.0     # how far a cascade's rays run past their end, in probe spacings
	var fresh := 0.1       # share of this frame in the light while the camera moves; 1: nothing is taken over from the last frames
	var slack := 0.02      # how far beyond the probes around a pixel its earlier light may lie
	var output := Texture2DRD.new()
	var off_screen := OffScreen.SDFGI # who answers for what the picture does not show. SDFGI: Godot does, through the materials' AO. FILL: nobody, its light is taken from "sky".
	# Only for BRIXELIZER_MAP
	var map: Object                   # BrixelizerMap, set up, with its meshes placed
	var map_center := Vector3.ZERO    # the map and the store lie around this point
	var lamps := []                   # [position, range, linear colour * energy, attenuation] each
	var sun_dir := Vector3.UP; var sun_color := Vector3.ZERO
	var moving := []                  # [Transform3D, half size, linear colour] of things that move
	var sky: RID                      # small cube map of the sky; for FILL of what stands in for all that is not on the picture
	var store_was: Array[Vector4] = [] # where the two grids lay last frame
	var store_spacing := 1.0          # metres between the store's points; a second grid is 4 times as wide
	var feedback := true              # later bounces for what the camera does not see; false: one bounce there
	var leaves := false               # the map has leaves (add_leaves): they thin out the light that passes through them
	var gi_cache: Object              # test: BrixelizerGI whose radiance cache gives the later bounces instead of the store
	var fan_below := 0                # from this cascade on, probes without neighbours follow one ray a direction instead of four
	var reflections: RefCounted       # null: no reflections. EmberlightReflections.new(core) switches them on (needs the map for what is off the picture)
	var test := {}         # only for the test room: exact shapes instead of the unknown share
	# State
	var rd: RenderingDevice
	var size := Vector2i.ZERO
	var shaders := {}; var pipes := {}; var owned: Array[RID] = []
	var reflect_list: RID              # rays of the reflections part, see reflections/
	var z: RID; var nrm: RID; var nrm_was: RID; var nrm_pair: Array[RID] = []; var lit: RID; var out: RID; var hist_pair: Array[RID] = []; var hist_z: RID; var probe_light: RID; var probe_at: RID
	var z_mips: Array[RID] = []; var z_pair := [] # this frame's depth and the last one's take turns
	var lit_mips: Array[RID] = []; var casc: Array[RID] = []
	var seen_buf: RID; var list: RID; var far_list: RID; var scene_ubo: RID; var store: Array[RID] = []; var store_dist: Array[RID] = []; var map_set: Array[RDUniform] = []
	var ubo: RID; var sampler: RID; var frames := 0; var prev_vp := Projection(); var layout := []

	func _shader(name: String, file: String, uses_frame: bool, define := "") -> void:
		var text := "#version 450\n#extension GL_EXT_samplerless_texture_functions : require\n" + define
		if uses_frame:
			text += FileAccess.get_file_as_string(DIR + "common.glslinc")
			if name == "cascade" and test.has("glsl"): text += "#define EXACT\n" + test.glsl
			if name in ["cascade", "own", "far", "store", "reflect"] and off_screen == OffScreen.BRIXELIZER_MAP: text += "#define MAP\n" + ("#define LEAVES\n" if leaves else "") + ("#define STORE_PASS\n" if name == "store" else "") + test.get("defs", "") + ("#define GI_CACHE\n" if gi_cache else "") + FileAccess.get_file_as_string(DIR + "map.glslinc")
			if name in ["cascade", "gather"] and off_screen == OffScreen.FILL: text += "#define FILL\n" + test.get("defs", "")
			if name in ["cascade", "own", "far", "reflect"]: text += FileAccess.get_file_as_string(DIR + "trace_screen.glslinc")
		var src := RDShaderSource.new(); src.source_compute = text + FileAccess.get_file_as_string(DIR + file)
		var spirv := rd.shader_compile_spirv_from_source(src)
		if spirv.compile_error_compute != "": push_error("Emberlight %s: %s" % [name, spirv.compile_error_compute]); fail(); return
		shaders[name] = rd.shader_create_from_spirv(spirv); pipes[name] = rd.compute_pipeline_create(shaders[name])

	func fail() -> void: active = false; failed = true

	func _tex(s: Vector2i, format: int, mips := 1, cube := false) -> RID:
		var tf := RDTextureFormat.new()
		tf.width = s.x; tf.height = s.y; tf.format = format; tf.mipmaps = mips
		if cube: tf.texture_type = RenderingDevice.TEXTURE_TYPE_CUBE; tf.array_layers = 6
		tf.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT
		var t := rd.texture_create(tf, RDTextureView.new())
		if not t.is_valid(): fail(); return t
		rd.texture_clear(t, Color(0, 0, 0, 0), 0, mips, 0, 6 if cube else 1)
		owned.append(t); return t

	func _views(t: RID, mips: int) -> Array[RID]:
		var a: Array[RID] = []
		if not t.is_valid(): return a
		for m in mips:
			var v := rd.texture_create_shared_from_slice(RDTextureView.new(), t, 0, m); a.append(v)
		return a

	func setup(s: Vector2i) -> void:
		spacing = probe_spacing if probe_spacing > 0.0 else maxf(8.0, roundf(8.0 * sqrt(s.y / 720.0))) # 8 at 720 lines, 10 at 1080, 14 at 2160
		if rd == null:
			rd = RenderingServer.get_rendering_device()
			_shader("prepare", "prepare.glsl.txt", false)
			_shader("keep", "keep.glsl.txt", false); _shader("cascade", "cascade.glsl.txt", true); _shader("gather", "gather.glsl.txt", true); _shader("resolve", "resolve.glsl.txt", true)
			if off_screen == OffScreen.BRIXELIZER_MAP: _shader("store", "store.glsl.txt", true); _shader("own", "own.glsl.txt", true); _shader("far", "far.glsl.txt", true); _shader("reflect", "reflections/reflect.glsl.txt", true, "#define HIT_LOD g_lod\nfloat g_lod = 0.0;\n"); scene_ubo = rd.uniform_buffer_create(16 * 7 + 32 * 16 + 80 * 160); seen_buf = rd.storage_buffer_create((4 << 20) + 4 * 4096)
			if not active: return
			ubo = rd.uniform_buffer_create(272)
			var ss := RDSamplerState.new()
			ss.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR; ss.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR; ss.mip_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
			sampler = rd.sampler_create(ss)
		_free_textures()
		size = s; frames = 0
		z_pair.clear()
		for i in 2: var t := _tex(s, RenderingDevice.DATA_FORMAT_R32_SFLOAT, 5); z_pair.append([t, _views(t, 5)])
		nrm_pair.clear(); for i in 2: nrm_pair.append(_tex(s, RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT)) # world normal, roughness; the last frame's is for the reflections
		var lm := 6 # averaged pictures down to 1/32, enough for the widest probe spacing
		lit = _tex(s, RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT, lm); lit_mips = _views(lit, lm)
		out = _tex(s, RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT)
		hist_pair.clear(); for i in 2: hist_pair.append(_tex(s, RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT)) # the last result, written and read in turn
		layout.clear(); casc.clear()
		for i in levels:
			var sp := spacing * pow(2.0, i); var n := 4 << i
			var pr := Vector2i(ceili(s.x / sp), ceili(s.y / sp))
			# Rays of cascade i run from interval * (2^i - 1) to interval * (2^(i+1) - 1); the last goes on to the edge of the picture.
			layout.append({"sp": sp, "n": n, "probes": pr, "t0": interval * (pow(2.0, i) - 1.0), "t1": interval * (pow(2.0, i + 1) - 1.0) if i < levels - 1 else 1e5})
			casc.append(_tex(pr * n, RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT))
		probe_light = _tex(layout[0].probes, RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT); probe_at = _tex(layout[0].probes, RenderingDevice.DATA_FORMAT_R32G32B32A32_SFLOAT)
		if off_screen == OffScreen.BRIXELIZER_MAP:
			var most := 0 # rays a level can have
			for c in layout: most = maxi(most, (c.probes.x * c.n + 8) * (c.probes.y * c.n + 8))
			list = rd.storage_buffer_create(16 + 8 * most, PackedByteArray(), RenderingDevice.STORAGE_BUFFER_USAGE_DISPATCH_INDIRECT); far_list = rd.storage_buffer_create(16 + 8 * most, PackedByteArray(), RenderingDevice.STORAGE_BUFFER_USAGE_DISPATCH_INDIRECT); owned.append_array([list, far_list])
			store.clear(); store_dist.clear(); store_was.clear()
			for i in 2: # written and read in turn
				store.append(_tex(Vector2i(2048, 128), RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT)); store_dist.append(_tex(Vector2i(2048, 128), RenderingDevice.DATA_FORMAT_R16G16_SFLOAT))
		for t in owned + ([scene_ubo, seen_buf] if off_screen == OffScreen.BRIXELIZER_MAP else []): if not t.is_valid(): fail()
		if active: output.set_deferred("texture_rd_rid", out)

	func _free_textures() -> void:
		for t in owned: if t.is_valid(): rd.free_rid(t) # The mip views go with their textures.
		owned.clear()

	func free_all() -> void:
		if reflections: reflections.free_all(); reflections.ember = null; reflections = null
		if rd == null: return
		output.texture_rd_rid = RID()
		_free_textures()
		for s in shaders.values(): if s.is_valid(): rd.free_rid(s) # The pipelines go with their shaders.
		for t: RID in [scene_ubo, seen_buf, ubo, sampler]: if t.is_valid(): rd.free_rid(t)
		shaders.clear(); pipes.clear(); rd = null; size = Vector2i.ZERO

	func _u(binding: int, type: int, ids: Array) -> RDUniform:
		var u := RDUniform.new(); u.binding = binding; u.uniform_type = type
		for i in ids: u.add_id(i)
		return u

	func run(name: String, sets: Array[RDUniform], pc: PackedByteArray, groups_for: Vector2i) -> void:
		var extra: Array[RDUniform] = []
		if name == "cascade" and test.has("glsl"): extra = test.uniforms.call(rd, frames)
		if name in ["cascade", "own", "far", "store", "reflect"] and off_screen == OffScreen.BRIXELIZER_MAP: extra = map_set
		var l := rd.compute_list_begin()
		rd.compute_list_bind_compute_pipeline(l, pipes[name])
		rd.compute_list_bind_uniform_set(l, UniformSetCacheRD.get_cache(shaders[name], 0, sets), 0)
		if name in ["cascade", "own", "far", "gather", "resolve", "store", "reflect"]:
			var f: Array[RDUniform] = [_u(0, RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER, [ubo]), _u(1, RenderingDevice.UNIFORM_TYPE_TEXTURE, [z]), _u(2, RenderingDevice.UNIFORM_TYPE_TEXTURE, [nrm])]
			f.append_array([_u(3, RenderingDevice.UNIFORM_TYPE_TEXTURE, [lit]), _u(4, RenderingDevice.UNIFORM_TYPE_SAMPLER, [sampler]), _u(5, RenderingDevice.UNIFORM_TYPE_TEXTURE, [hist_z])])
			rd.compute_list_bind_uniform_set(l, UniformSetCacheRD.get_cache(shaders[name], 1, f), 1)
		if extra: rd.compute_list_bind_uniform_set(l, UniformSetCacheRD.get_cache(shaders[name], 2, extra), 2)
		if pc.size() > 0: rd.compute_list_set_push_constant(l, pc, pc.size())
		if name in ["own", "far", "reflect"]: rd.compute_list_dispatch_indirect(l, list if name == "own" else far_list if name == "far" else reflect_list, 0)
		else: rd.compute_list_dispatch(l, ceili(groups_for.x / 8.0), ceili(groups_for.y / 8.0), 1)
		rd.compute_list_end()

	func _mat(p: Projection) -> PackedFloat32Array:
		var f := PackedFloat32Array()
		for c in 4: for r in 4: f.append(p[c][r])
		return f

	# The map brought up to date, then the store: the near grid every frame, a quarter of the wide one.
	func world() -> void:
		# Brixelizer renews one of its size levels a call, the finest every second time: twice a frame keeps moving bodies where they are.
		var t0 := Time.get_ticks_usec()
		for k in (test.get("updates", 2) if moving.size() > 0 else 1): if not map.update(map_center): fail(); return
		if test.has("cpu"): test.cpu = Time.get_ticks_usec() - t0
		rd.capture_timestamp("el_store")
		const T := RenderingDevice.UNIFORM_TYPE_TEXTURE; const B := RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
		var m: Dictionary = map.get_map()
		var u := PackedInt32Array([m.cascades, mini(lamps.size(), 16), mini(moving.size(), 160), frames]).to_byte_array()
		var f := PackedFloat32Array([sun_dir.x, sun_dir.y, sun_dir.z, float(feedback), sun_color.x, sun_color.y, sun_color.z, 0.0])
		var now: Array[Vector4] = []
		for l in 2:
			var sp := store_spacing * (1.0 if l == 0 else 4.0); var c := (map_center / sp).round() * sp - Vector3(7.5, 3.5, 7.5) * sp
			f.append_array([c.x, c.y, c.z, sp]); now.append(Vector4(c.x, c.y, c.z, sp))
		for l in 2: var w: Vector4 = store_was[l] if store_was.size() > 0 else Vector4(1e6, 0, 0, 0); f.append_array([w.x, w.y, w.z, w.w])
		var wide_moved := store_was.is_empty() or store_was[1] != now[1]; store_was = now
		for i in 16:
			if i < lamps.size():
				var p: Vector3 = lamps[i][0]; var c: Vector3 = lamps[i][2]; f.append_array([p.x, p.y, p.z, lamps[i][1], c.x, c.y, c.z, lamps[i][3]])
			else: f.append_array([0, 0, 0, 1, 0, 0, 0, 2])
		for i in mini(moving.size(), 160):
			if true:
				var x: Transform3D = moving[i][0].affine_inverse(); var h: Vector3 = moving[i][1]; var c: Vector3 = moving[i][2]
				for r in 3: f.append_array([x.basis[0][r], x.basis[1][r], x.basis[2][r], x.origin[r]])
				f.append_array([h.x, h.y, h.z, 0, c.x, c.y, c.z, 0])
		u.append_array(f.to_byte_array()); rd.buffer_update(scene_ubo, 0, u.size(), u)
		var r := frames & 1
		map_set = [_u(0, T, [m.atlas]), _u(1, RenderingDevice.UNIFORM_TYPE_SAMPLER, [sampler]), _u(2, B, [m.aabbs]), _u(3, B, [m.maps]), _u(4, B, [m.trees]), _u(5, RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER, [m.info]), _u(6, B, [m.colors]),
			_u(7, RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER, [scene_ubo]), _u(8, T, [sky]), _u(9, T, [store[r]]), _u(10, T, [store_dist[r]]), _u(14, B, [seen_buf])]
		if leaves: map_set.append(_u(15, B, [m.leaves]))
		if gi_cache:
			var g: Dictionary = gi_cache.get_cache(); map_set.append_array([_u(11, B, [g.maps]), _u(12, B, [g.sh]), _u(13, RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER, [g.info])]); return
		var dst: Array[RDUniform] = [_u(0, RenderingDevice.UNIFORM_TYPE_IMAGE, [store[1 - r]]), _u(1, RenderingDevice.UNIFORM_TYPE_IMAGE, [store_dist[1 - r]])]
		# The wide grid is renewed in quarters, so what is not renewed has to be carried over.
		for t in [[store[r], store[1 - r]], [store_dist[r], store_dist[1 - r]]]: rd.texture_copy(t[0], t[1], Vector3.ZERO, Vector3.ZERO, Vector3(2048, 128, 1), 0, 0, 0, 0)
		run("store", dst, PackedInt32Array([0, 0, 1, 0]).to_byte_array(), Vector2i(2048 * 8, 1))
		run("store", dst, PackedInt32Array([1, frames & 3, 4, 0]).to_byte_array(), Vector2i(512 * 8, 1))
		if wide_moved: run("store", dst, PackedInt32Array([1, 0, 1, 1]).to_byte_array(), Vector2i(2048 * 8, 1))
		map_set[9] = _u(9, T, [store[1 - r]]); map_set[10] = _u(10, T, [store_dist[1 - r]])

	func light(depth: RID, normals: RID, cam: Transform3D, proj: Projection, s: Vector2i) -> void:
		if s != size: setup(s)
		if not active: return
		const T := RenderingDevice.UNIFORM_TYPE_TEXTURE; const I := RenderingDevice.UNIFORM_TYPE_IMAGE
		z = z_pair[frames & 1][0]; z_mips.assign(z_pair[frames & 1][1]); hist_z = z_pair[1 - (frames & 1)][0]; nrm = nrm_pair[frames & 1]; nrm_was = nrm_pair[1 - (frames & 1)]
		rd.capture_timestamp("el_prepare")
		var pc := _mat(Projection(cam)); pc.append_array([proj[2][2], proj[3][2], 0.0, 0.0])
		run("prepare", [_u(0, T, [depth]), _u(1, T, [normals]), _u(2, I, [z_mips[0]]), _u(3, I, [nrm]), _u(4, I, [z_mips[1]]), _u(5, I, [z_mips[2]]), _u(6, I, [z_mips[3]]), _u(7, I, [z_mips[4]])], pc.to_byte_array(), s)
		var f := _mat(Projection(cam.affine_inverse())); f.append_array(_mat(Projection(cam))); f.append_array(_mat(prev_vp))
		f.append_array([proj[0][0], proj[1][1], proj[2][0], proj[2][1], proj[2][2], proj[3][2], 0.05, 0.0])
		var ub := f.to_byte_array(); ub.append_array(PackedInt32Array([s.x, s.y]).to_byte_array())
		ub.append_array(PackedFloat32Array([2.0 / (absf(proj[1][1]) * s.y), thickness, spacing, interval, max_steps, stride, 0.0, float(frames > 0), levels, 1.0]).to_byte_array())
		rd.buffer_update(ubo, 0, ub.size(), ub)
		if off_screen == OffScreen.BRIXELIZER_MAP: world()
		if not active: return
		for i in range(levels - 1, -1, -1):
			rd.capture_timestamp("el_cascade%d" % i)
			var c: Dictionary = layout[i]; var last: bool = i == levels - 1
			var nx: Vector2i = Vector2i.ONE if last else layout[i + 1].probes
			var b := PackedInt32Array([c.probes.x, c.probes.y, nx.x, nx.y, c.n, i, int(last), 1 if i >= fan_below else 4]).to_byte_array()
			b.append_array(PackedFloat32Array([c.sp, c.t0, c.t1, 0.0 if last else overlap]).to_byte_array())
			var sets: Array[RDUniform] = [_u(0, I, [casc[i]]), _u(1, T, [probe_light if last else casc[i + 1]])]
			if off_screen == OffScreen.BRIXELIZER_MAP:
				for l in [list, far_list]: sets.append(_u(sets.size(), RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, [l])); rd.buffer_update(l, 0, 16, PackedInt32Array([0, 1, 1, 0]).to_byte_array())
			if off_screen == OffScreen.FILL: sets.append(_u(2, T, [hist_pair[frames & 1]]))
			run("cascade", sets, b, c.probes * c.n)
			if off_screen == OffScreen.BRIXELIZER_MAP:
				rd.capture_timestamp("el_far%d" % i); run("far", [sets[0], sets[2], sets[3]], b, Vector2i.ZERO)
				if not last: rd.capture_timestamp("el_own%d" % i); run("own", [sets[0], sets[2]], b, Vector2i.ZERO)
				if test.get("count", false) and frames % 60 == 59: print("rays level ", i, " of ", c.probes * c.n, ": map ", rd.buffer_get_data(far_list, 12, 4).to_int32_array(), " own x 4 ", rd.buffer_get_data(list, 12, 4).to_int32_array())
		rd.capture_timestamp("el_gather")
		var gp := PackedFloat32Array([spacing]).to_byte_array(); gp.append_array(PackedInt32Array([4, 0, 0]).to_byte_array())
		var near: Array[RDUniform] = [_u(0, T, [casc[0]]), _u(1, I, [probe_light]), _u(2, I, [probe_at])]
		if off_screen == OffScreen.FILL: near.append_array([_u(3, T, [sky]), _u(4, RenderingDevice.UNIFORM_TYPE_SAMPLER, [sampler])])
		run("gather", near, gp, layout[0].probes)
		rd.capture_timestamp("el_resolve")
		run("resolve", [_u(0, T, [probe_light]), _u(1, T, [probe_at]), _u(2, T, [hist_pair[frames & 1]]), _u(3, I, [out]), _u(4, I, [hist_pair[1 - (frames & 1)]])], PackedFloat32Array([spacing, fresh, slack, 0.0]).to_byte_array(), s)
		rd.capture_timestamp("el_end")
		prev_vp = proj * Projection(cam.affine_inverse())

	func keep(color: RID, s: Vector2i) -> void:
		if s != size or not active: return
		const T := RenderingDevice.UNIFORM_TYPE_TEXTURE; const I := RenderingDevice.UNIFORM_TYPE_IMAGE
		rd.capture_timestamp("el_keep")
		var u: Array[RDUniform] = [_u(0, T, [color])]; for m in lit_mips: u.append(_u(u.size(), I, [m]))
		run("keep", u, PackedInt32Array([int(reflections != null or spacing < 8.0), 0, 0, 0]).to_byte_array(), Vector2i(ceili(s.x / 4.0), ceili(s.y / 4.0))) # a group does 32 x 32 pixels
		rd.capture_timestamp("el_keep_end")
		frames += 1

@export var stage := Stage.LIGHT
var core: Core

# before_transparent: the picture is kept before anything see-through is drawn, for games that lay darkness or fog over it.
static func pair(c: Core, before_transparent := false) -> Array[CompositorEffect]:
	var a: Array[CompositorEffect] = []
	for s in [Stage.LIGHT, Stage.KEEP_PICTURE]: a.append(load(DIR + "emberlight_effect.gd").new(s, c)) # by path: works before the editor has listed the class
	if before_transparent:
		a[1].effect_callback_type = EFFECT_CALLBACK_TYPE_PRE_TRANSPARENT; a[1].access_resolved_color = true
		a.append(load(DIR + "emberlight_effect.gd").new(Stage.KEEP_MOTION, c)) # Godot finishes the movement picture only after the see-through things
	return a

func _init(p_stage := Stage.LIGHT, p_core: Core = null) -> void:
	stage = p_stage; core = p_core if p_core else Core.new()
	needs_normal_roughness = stage == Stage.LIGHT
	effect_callback_type = EFFECT_CALLBACK_TYPE_PRE_OPAQUE if stage == Stage.LIGHT else EFFECT_CALLBACK_TYPE_POST_TRANSPARENT

func _render_callback(_type: int, data: RenderData) -> void:
	var b: RenderSceneBuffersRD = data.get_render_scene_buffers()
	if b == null or not core.active: return
	if stage == Stage.KEEP_PICTURE:
		core.keep(b.get_color_layer(0), b.get_internal_size())
		if effect_callback_type == EFFECT_CALLBACK_TYPE_POST_TRANSPARENT: _keep_motion(b)
		return
	if stage == Stage.KEEP_MOTION:
		_keep_motion(b)
		return
	var sd: RenderSceneData = data.get_render_scene_data()
	core.light(b.get_depth_layer(0), b.get_texture("forward_clustered", "normal_roughness"), sd.get_cam_transform(), sd.get_cam_projection(), b.get_internal_size())
	if core.reflections and core.reflections.active and core.active: core.reflections.reflect_pass(b.get_depth_layer(0), sd.get_cam_transform(), sd.get_cam_projection(), b.get_internal_size())
	if core.reflections and core.reflections.failed: core.fail()

func _keep_motion(b: RenderSceneBuffersRD) -> void:
	if core.reflections == null or not core.reflections.active: return
	needs_motion_vectors = core.reflections.follow_things
	if b.has_texture("render_buffers", "velocity"): core.reflections.keep_motion(b.get_velocity_layer(0), b.get_internal_size())
