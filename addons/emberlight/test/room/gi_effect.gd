# Runs Brixelizer (or the path-traced reference) after the depth prepass, before anything is lit,
# and keeps the lit picture afterwards.
class_name GIEffect extends CompositorEffect

enum Job { BEFORE_LIGHTING, KEEP_PICTURE }
var job: Job
var shared: Dictionary # bx, env, noise, reference, frame, fresh

func _init(p_job := Job.BEFORE_LIGHTING, p_shared := {}) -> void:
	job = p_job
	shared = p_shared
	needs_normal_roughness = job == Job.BEFORE_LIGHTING
	effect_callback_type = EFFECT_CALLBACK_TYPE_PRE_OPAQUE if job == Job.BEFORE_LIGHTING else EFFECT_CALLBACK_TYPE_POST_TRANSPARENT

func _render_callback(_type: int, data: RenderData) -> void:
	var buffers: RenderSceneBuffersRD = data.get_render_scene_buffers()
	if buffers == null or not shared.get("active", false):
		return
	if job == Job.KEEP_PICTURE:
		if shared.get("grab", "") != "":
			_save_picture(buffers.get_color_layer(0), buffers.get_internal_size(), shared.grab)
			shared.grab = ""
		if shared.get("small", "") != "":
			_save_picture(buffers.get_color_layer(0), buffers.get_internal_size(), shared.small, shared.get("block", 8))
			shared.small = ""
		if shared.has("bx"):
			shared.bx.capture_color(buffers.get_color_layer(0))
		return
	var scene: RenderSceneData = data.get_render_scene_data()
	var depth := buffers.get_depth_layer(0)
	var normals := buffers.get_texture("forward_clustered", "normal_roughness")
	var proj := scene.get_cam_projection()
	if shared.has("reference"):
		shared.reference.trace(depth, normals, scene.get_cam_transform(), proj, buffers.get_internal_size())
	elif shared.has("bx"):
		var n: int = shared.frame
		shared.frame = n + 1
		shared.ok = shared.bx.render(depth, normals, scene.get_cam_transform(), proj, shared.env, shared.noise[n % shared.noise.size()])

func _save_picture(color: RID, full: Vector2i, path: String, block := 1) -> void:
	var size := full / block
	var rd := RenderingServer.get_rendering_device()
	var src := RDShaderSource.new()
	src.source_compute = "#version 450\n#extension GL_EXT_samplerless_texture_functions : require\nlayout(local_size_x = 8, local_size_y = 8) in;\nlayout(set = 0, binding = 0) uniform texture2D src;\nlayout(set = 0, binding = 1, rgba16f) uniform writeonly image2D dst;\nvoid main() { ivec2 p = ivec2(gl_GlobalInvocationID.xy); if (all(lessThan(p, imageSize(dst)))) { vec4 c = vec4(0); for (int y = 0; y < B; y++) for (int x = 0; x < B; x++) c += texelFetch(src, p * B + ivec2(x, y), 0); imageStore(dst, p, c / float(B * B)); } }".replace("B", str(block))
	var shader := rd.shader_create_from_spirv(rd.shader_compile_spirv_from_source(src))
	var pipe := rd.compute_pipeline_create(shader)
	var tf := RDTextureFormat.new()
	tf.width = size.x; tf.height = size.y; tf.format = RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
	tf.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT
	var dst := rd.texture_create(tf, RDTextureView.new())
	var a := RDUniform.new(); a.binding = 0; a.uniform_type = RenderingDevice.UNIFORM_TYPE_TEXTURE; a.add_id(color)
	var b := RDUniform.new(); b.binding = 1; b.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE; b.add_id(dst)
	var set_ := rd.uniform_set_create([a, b], shader, 0)
	var l := rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(l, pipe); rd.compute_list_bind_uniform_set(l, set_, 0)
	rd.compute_list_dispatch(l, ceili(size.x / 8.0), ceili(size.y / 8.0), 1)
	rd.compute_list_end()
	FileAccess.open(path, FileAccess.WRITE).store_buffer(rd.texture_get_data(dst, 0))
	for r in [set_, pipe, shader, dst]: rd.free_rid(r)
