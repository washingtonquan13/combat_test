# Reflections: AMD FidelityFX SSSR with its denoiser for what is on the picture, Emberlight's map for the rest.
# Part of Emberlight, runs right after its bounced light: core.reflections = EmberlightReflections.new(core). Materials read "output", see emberlight.gdshaderinc.
# SSSR and the denoiser: Copyright (C) 2024 Advanced Micro Devices, Inc., MIT licence, see LICENSE_AMD_FidelityFX.txt in this folder.
class_name EmberlightReflections extends RefCounted

enum OffScreen { PICTURE, MAP } # who answers for what the picture does not show: a still all-round picture (set_sky), or the map
const DIR := "res://addons/emberlight/reflections/shaders/"
const T := RenderingDevice.UNIFORM_TYPE_TEXTURE
const I := RenderingDevice.UNIFORM_TYPE_IMAGE
const KINDS := {"texture": T, "image": I, "sampler": RenderingDevice.UNIFORM_TYPE_SAMPLER, "ssbo": RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, "ubo": RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER}

# Settings. AMD's own sample values unless noted; the changes were measured, see README.md.
var active := true
var stability := 0.7            # how far old light may stray from the new before it is cut; higher = calmer, more smearing
var history := 32.0             # longest memory in frames
var thickness := 0.15           # metres: how far behind a surface a ray may pass and still count as a hit (AMD: 0.015)
var max_roughness := 0.65       # rougher surfaces get no rays (AMD: 0.447; its 0.2 is this number squared)
var fade := 0.8                 # ours: where the hand-over to Godot's own reflection starts, as a share of the limit
var variance_limit := 0.0       # extra rays where the picture changed more than this
var guided := true
var rays_per_quad := 1          # 1, 2 or 4 rays for 4 pixels
var max_steps := 128
var min_occupancy := 4          # rays give up when this few of a group are still running
var sky_factor := 1.0
var margin := 0.3                # metres: how far before the place where the picture lost a ray the map takes over
var off_screen := OffScreen.MAP
var glowing := []               # [point, point, radius, linear colour] of flames, bulbs, tubes: seen in reflections even when off the picture
var ember: RefCounted            # EmberlightEffect.Core
# Ours; false = AMD's way
var denoise := true
var fresh_average := true       # use this frame's local average and history length, AMD's code uses last frame's
var fix_edges := true           # AMD's code leaves black pixels where shiny meets rough
var exact_hits := true          # compare hits with the full-size depth, AMD's code uses the half-size one
var even_blur := true           # AMD's blur leaves out neighbours of another brightness, which removes the glow of small lamps
var follow_things := true      # reflections on moving things keep their history (needs Godot's motion vectors); false: only the camera's movement is known
var better_noise := true        # R2 sequence, whose grain averages out over time; AMD's leaves some for good
var accumulate := 0             # test only: plain average over this many frames, no denoiser
var output := Texture2DRD.new()
# State
var rd: RenderingDevice
var size := Vector2i.ZERO
var frame := 0
var shaders := {}; var pipes := {}; var binds := {}
var tex := {}; var mips := []; var owned: Array[RID] = []; var fixed: Array[RID] = []
var bufs := {}; var prev_vp := Projection(); var was_inv_vp := Projection(); var was_prev_vp := Projection(); var moved_known := false; var sky_img: Image; var sky_new := false; var failed := false; var empty := RID()

func _init(p_ember: RefCounted) -> void:
	ember = p_ember
	# An empty picture until the first real one, or materials would show Godot's magenta "missing" pattern.
	var im := Image.create_empty(1, 1, false, Image.FORMAT_RGBAH); RenderingServer.call_on_render_thread(func() -> void:
		var r := RenderingServer.get_rendering_device(); if r == null or output.texture_rd_rid.is_valid(): return
		var tf := RDTextureFormat.new(); tf.format = RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT; tf.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT
		empty = r.texture_create(tf, RDTextureView.new(), [im.get_data()]); output.set_deferred("texture_rd_rid", empty))

func set_sky(panorama: Image) -> void: # e.g. RenderingServer.sky_bake_panorama(sky, 1.0, false, Vector2i(512, 256)); call again when the sky changes
	var im := panorama.duplicate() as Image; im.convert(Image.FORMAT_RGBAH); im.generate_mipmaps(); sky_img = im; sky_new = true

func _tex(s: Vector2i, format: int, levels := 1) -> RID:
	var tf := RDTextureFormat.new(); tf.width = s.x; tf.height = s.y; tf.format = format; tf.mipmaps = levels
	tf.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT
	var t := rd.texture_create(tf, RDTextureView.new())
	if not t.is_valid(): failed = true; return t
	rd.texture_clear(t, Color(0, 0, 0, 0), 0, levels, 0, 1); owned.append(t); return t

func _start() -> void:
	rd = RenderingServer.get_rendering_device()
	binds = JSON.parse_string(FileAccess.get_file_as_string(DIR + "bindings.json"))
	for n: String in binds:
		var sp := RDShaderSPIRV.new(); sp.bytecode_compute = FileAccess.get_file_as_bytes(DIR + n + ".spv")
		shaders[n] = rd.shader_create_from_spirv(sp, n); pipes[n] = rd.compute_pipeline_create(shaders[n])
		if not pipes[n].is_valid(): push_error("SSSR: pass %s failed" % n); failed = true
	bufs.ubo = rd.uniform_buffer_create(464); bufs.dn = rd.uniform_buffer_create(240); bufs.prep = rd.uniform_buffer_create(272)
	bufs.glow = rd.storage_buffer_create(48 * 64)
	bufs.counter = rd.storage_buffer_create(16, PackedInt32Array([0, 0, 0, 0]).to_byte_array())
	bufs.args = rd.storage_buffer_create(24, PackedInt32Array([0, 1, 1, 0, 1, 1]).to_byte_array(), RenderingDevice.STORAGE_BUFFER_USAGE_DISPATCH_INDIRECT)
	var ss := RDSamplerState.new()
	ss.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR; ss.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR; ss.mip_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	bufs.clamped = rd.sampler_create(ss)
	ss.repeat_u = RenderingDevice.SAMPLER_REPEAT_MODE_REPEAT; bufs.around = rd.sampler_create(ss)
	var nb := FileAccess.get_file_as_bytes(DIR + "noise.bin")
	for e in [["sobol", Vector2i(256, 256), 0, 65536], ["scramble", Vector2i(512, 256), 65536, 196608]]:
		var tf := RDTextureFormat.new(); tf.width = e[1].x; tf.height = e[1].y; tf.format = RenderingDevice.DATA_FORMAT_R8_UINT
		tf.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT
		bufs[e[0]] = rd.texture_create(tf, RDTextureView.new(), [nb.slice(e[2], e[3])])

func _sky() -> void:
	sky_new = false
	if bufs.has("sky"): rd.free_rid(bufs.sky)
	var tf := RDTextureFormat.new(); tf.width = sky_img.get_width(); tf.height = sky_img.get_height(); tf.format = RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
	tf.mipmaps = sky_img.get_mipmap_count() + 1; tf.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT
	bufs.sky = rd.texture_create(tf, RDTextureView.new(), [sky_img.get_data()])

func setup(s: Vector2i) -> void:
	_free_textures(); size = s; frame = 0
	const F16 := RenderingDevice.DATA_FORMAT_R16_SFLOAT; const RGBA := RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT; const F32 := RenderingDevice.DATA_FORMAT_R32_SFLOAT; const RG := RenderingDevice.DATA_FORMAT_R16G16_SFLOAT
	for k in 2:
		tex["radiance%d" % k] = _tex(s, RGBA); tex["variance%d" % k] = _tex(s, F16)
		tex["count%d" % k] = _tex(s, F16); tex["rough%d" % k] = _tex(s, F16); tex["average%d" % k] = _tex((s + Vector2i(7, 7)) / 8, RGBA)
	tex.depth = _tex(s, F32, 7); tex.depth_old = _tex(s, F32); tex.color = _tex(s, RGBA); tex.moved = _tex(s, RGBA); tex.motion = _tex(s, RG); tex.velocity = _tex(s, RG)
	tex.out = _tex(s, RGBA); tex.noise = _tex(Vector2i(128, 128), RG)
	mips.clear()
	if failed: return # no memory left on the card
	for m in 7: mips.append(rd.texture_create_shared_from_slice(RDTextureView.new(), tex.depth, 0, m))
	var n := ((s.x + 7) / 8) * ((s.y + 7) / 8) * 64 * 4
	for b in ["rays", "tiles"]: bufs[b] = rd.storage_buffer_create(n if b == "rays" else n / 64)
	owned.append_array([bufs.rays, bufs.tiles])
	if off_screen == OffScreen.MAP: bufs.map_rays = rd.storage_buffer_create(16 + n * 3, PackedByteArray(), RenderingDevice.STORAGE_BUFFER_USAGE_DISPATCH_INDIRECT); owned.append(bufs.map_rays)
	for b in bufs.values(): if not b.is_valid(): failed = true; return
	output.set_deferred("texture_rd_rid", tex.out)

func _free_textures() -> void:
	for t in owned: if t.is_valid(): rd.free_rid(t)
	owned.clear(); tex.clear()

func free_all() -> void:
	if empty.is_valid(): RenderingServer.get_rendering_device().free_rid(empty); empty = RID()
	if rd == null: return
	output.texture_rd_rid = RID(); _free_textures()
	bufs.erase("rays"); bufs.erase("tiles"); bufs.erase("map_rays")
	for b in bufs.values(): if b.is_valid(): rd.free_rid(b)
	for s in shaders.values(): if s.is_valid(): rd.free_rid(s)
	bufs.clear(); shaders.clear(); pipes.clear(); rd = null; size = Vector2i.ZERO

func run(pass_name: String, map: Dictionary, groups: Vector2i, indirect := -1, pc := PackedByteArray()) -> void:
	var us: Array[RDUniform] = []
	for b in binds[pass_name]:
		var u := RDUniform.new(); u.binding = int(b[1]); u.uniform_type = KINDS[b[2]]
		var r: Variant = map[b[0]]
		if r is Array: for x: RID in r: u.add_id(x)
		else: u.add_id(r)
		us.append(u)
	var l := rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(l, pipes[pass_name])
	rd.compute_list_bind_uniform_set(l, UniformSetCacheRD.get_cache(shaders[pass_name], 0, us), 0)
	if pc.size() > 0: rd.compute_list_set_push_constant(l, pc, pc.size())
	if indirect >= 0: rd.compute_list_dispatch_indirect(l, bufs.args, indirect)
	else: rd.compute_list_dispatch(l, groups.x, groups.y, 1)
	rd.compute_list_end()

func _mat(p: Projection) -> PackedFloat32Array:
	var f := PackedFloat32Array()
	for c in 4: for r in 4: f.append(p[c][r])
	return f

func reflect_pass(depth: RID, cam: Transform3D, godot_proj: Projection, s: Vector2i) -> void:
	if rd == null: _start()
	if failed: return
	if sky_new: _sky()
	if not bufs.has("sky"): return
	if s != size: setup(s)
	if failed: return
	# Godot's matrix has y pointing down; AMD's code expects up.
	var proj := Projection(Vector4(1, 0, 0, 0), Vector4(0, -1, 0, 0), Vector4(0, 0, 1, 0), Vector4(0, 0, 0, 1)) * godot_proj
	var view := Projection(cam.affine_inverse()); var inv_view := Projection(cam); var vp := proj * view
	if frame == 0: prev_vp = vp
	var inv_vp := inv_view * proj.inverse(); var limit := max_roughness * max_roughness
	var a := frame & 1; var b := 1 - a; var on_map := off_screen == OffScreen.MAP # a: this frame, b: the one before
	var g8 := Vector2i((s.x + 7) / 8, (s.y + 7) / 8)
	if frame == 0: was_inv_vp = inv_vp; was_prev_vp = vp
	var f := _mat(inv_vp); f.append_array(_mat(prev_vp)); f.append_array(_mat(was_inv_vp)); f.append_array(_mat(was_prev_vp)); f.append_array([float(follow_things and moved_known), 0.0, 0.0, 0.0])
	rd.buffer_update(bufs.prep, 0, 272, f.to_byte_array())
	rd.capture_timestamp("sr_prepare")
	run("prepare_shared", {"depth_in": depth, "last_picture": ember.lit_mips[0], "lin": bufs.clamped, "motion_out": tex.motion, "color_out": tex.color, "last_motion": tex.velocity, "last_depth": tex.depth_old, "u": bufs.prep}, g8)
	f = _mat(inv_vp); for m in [proj, proj.inverse(), view, inv_view, prev_vp]: f.append_array(_mat(m))
	var ub := f.to_byte_array(); ub.append_array(PackedInt32Array([s.x, s.y]).to_byte_array())
	ub.append_array(PackedFloat32Array([1.0 / s.x, 1.0 / s.y, 1.0, 0.0]).to_byte_array()); ub.append_array(PackedInt32Array([3, 1]).to_byte_array())
	ub.append_array(PackedFloat32Array([sky_factor, stability, thickness, limit, variance_limit]).to_byte_array())
	ub.append_array(PackedInt32Array([frame, max_steps, min_occupancy, 0, rays_per_quad, int(guided and denoise), 0]).to_byte_array()); ub.resize(464)
	rd.buffer_update(bufs.ubo, 0, 464, ub)
	f = _mat(proj.inverse()); f.append_array(_mat(inv_view)); f.append_array(_mat(prev_vp))
	ub = f.to_byte_array(); ub.append_array(PackedInt32Array([s.x, s.y]).to_byte_array())
	ub.append_array(PackedFloat32Array([1.0 / s.x, 1.0 / s.y, 1.0, 1.0, 1.0, 0.0]).to_byte_array()); ub.append_array(PackedInt32Array([0]).to_byte_array())
	ub.append_array(PackedFloat32Array([stability, limit, history]).to_byte_array())
	rd.buffer_update(bufs.dn, 0, 240, ub)
	rd.capture_timestamp("sr_depth_pyramid")
	run("depth_downsample", {"r_input_depth": depth, "rw_depth_hierarchy": mips}, Vector2i((s.x + 63) / 64, (s.y + 63) / 64))
	var m := {"r_input_normal": ember.nrm, "r_input_material_parameters": ember.nrm, "r_input_environment_map": bufs.sky, "r_depth_hierarchy": tex.depth, "r_input_depth_hierarchy": tex.depth,
		"r_variance": tex["variance%d" % b], "rw_radiance": tex["radiance%d" % a], "rw_ray_list": bufs.rays, "rw_denoiser_tile_list": bufs.tiles, "rw_ray_counter": bufs.counter, "rw_intersection_pass_indirect_args": bufs.args,
		"rw_extracted_roughness": tex["rough%d" % a], "r_extracted_roughness": tex["rough%d" % a], "cbSSSR": bufs.ubo, "s_EnvironmentMapSampler": bufs.around, "r_input_color": tex.color,
		"r_blue_noise_texture": tex.noise, "rw_blue_noise_texture": tex.noise, "r_sobol_buffer": bufs.sobol, "r_scrambling_tile_buffer": bufs.scramble, "cbDenoiserReflections": bufs.dn, "s_LinearSampler": bufs.clamped}
	rd.capture_timestamp("sr_classify")
	m["r_bounced"] = ember.out
	run("classify_map" if on_map else "classify_fixed" if fix_edges else "classify_tiles", m, g8)
	run("noise_r2" if better_noise else "prepare_blue_noise_texture", m, Vector2i(16, 16))
	run("prepare_indirect_args", m, Vector2i.ONE)
	rd.capture_timestamp("sr_trace")
	if on_map: m["rw_map_rays"] = bufs.map_rays; rd.buffer_update(bufs.map_rays, 0, 16, PackedInt32Array([0, 1, 1, 0]).to_byte_array())
	run("intersect_map" if on_map else "intersect_exact" if exact_hits else "intersect", m, Vector2i.ZERO, 0)
	if on_map: rd.capture_timestamp("sr_map"); _through_map(ember.lit.is_valid(), tex["radiance%d" % a])
	rd.capture_timestamp("sr_reproject")
	if denoise:
		m.merge({"r_input_motion_vectors": tex.motion, "r_radiance": tex["radiance%d" % a], "r_radiance_history": tex["radiance%d" % b], "r_sample_count": tex["count%d" % b],
			"r_depth_history": tex.depth_old, "r_normal_history": ember.nrm_was, "r_roughness_history": tex["rough%d" % b], "rw_variance": tex["variance%d" % a], "rw_sample_count": tex["count%d" % a],
			"rw_average_radiance": tex["average%d" % a], "r_average_radiance": tex["average%d" % (a if fresh_average else b)], "rw_reprojected_radiance": tex.moved, "r_reprojected_radiance": tex.moved}, true)
		run("dn_reproject", m, Vector2i.ZERO, 12)
		rd.capture_timestamp("sr_blur")
		m.merge({"r_variance": tex["variance%d" % a], "rw_variance": tex["variance%d" % b], "rw_radiance": tex["radiance%d" % b]}, true)
		run("dn_prefilter_even" if even_blur else "dn_prefilter", m, Vector2i.ZERO, 12)
		rd.capture_timestamp("sr_blend_over_time")
		m.merge({"r_radiance": tex["radiance%d" % b], "rw_radiance": tex["radiance%d" % a], "r_variance": tex["variance%d" % b], "rw_variance": tex["variance%d" % a]}, true)
		if fresh_average: m["r_sample_count"] = tex["count%d" % a]
		run("dn_resolve_temporal", m, Vector2i.ZERO, 12)
	rd.capture_timestamp("sr_compose")
	var avg := 1.0 - 1.0 / minf(frame + 1.0, accumulate) if accumulate > 0 else 0.0
	run("compose", {"result_in": tex["radiance%d" % a], "rough_in": tex["rough%d" % a], "output_out": tex.out}, g8, -1, PackedFloat32Array([limit, fade, avg, 0.0]).to_byte_array())
	rd.texture_copy(tex.depth, tex.depth_old, Vector3.ZERO, Vector3.ZERO, Vector3(s.x, s.y, 1), 0, 0, 0, 0)
	rd.capture_timestamp("sr_end")
	was_inv_vp = inv_vp; was_prev_vp = prev_vp; prev_vp = vp; frame += 1; moved_known = false

# After the picture is drawn: how everything moved, for the next frame.
func keep_motion(velocity: RID, s: Vector2i) -> void:
	if rd == null or s != size or failed or not follow_things or not velocity.is_valid(): return
	rd.capture_timestamp("sr_keep_motion")
	run("keep_motion", {"velocity_in": velocity, "velocity_out": tex.velocity}, Vector2i((s.x + 7) / 8, (s.y + 7) / 8)); moved_known = true
	rd.capture_timestamp("sr_keep_end")

# Rays the picture had no full answer for, through Emberlight's map.
func _through_map(_ready: bool, radiance: RID) -> void:
	var g := PackedFloat32Array()
	for e in glowing.slice(0, 64): g.append_array([e[0].x, e[0].y, e[0].z, e[2], e[1].x, e[1].y, e[1].z, 0.0, e[3].x, e[3].y, e[3].z, 0.0])
	if g.size() > 0: rd.buffer_update(bufs.glow, 0, g.size() * 4, g.to_byte_array())
	ember.reflect_list = bufs.map_rays
	var sets: Array[RDUniform] = [ember._u(0, I, [radiance]), ember._u(1, RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, [bufs.map_rays]), ember._u(2, T, [bufs.sky]), ember._u(3, RenderingDevice.UNIFORM_TYPE_SAMPLER, [bufs.around]), ember._u(4, RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, [bufs.glow])]
	var pc := PackedInt32Array([mini(glowing.size(), 64)]).to_byte_array(); pc.append_array(PackedFloat32Array([sky_factor, margin, 0.0]).to_byte_array())
	ember.run("reflect", sets, pc, Vector2i.ZERO)
