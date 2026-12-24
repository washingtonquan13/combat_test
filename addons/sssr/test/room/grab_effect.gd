# Runs the path-traced reference before lighting, and saves the lit picture (before tone mapping) for measuring.
class_name GrabEffect extends CompositorEffect
var shared: Dictionary # reference, grab (path), block
var pre: bool
var shader: RID; var pipe: RID
func _init(p_pre := false, p_shared := {}) -> void:
	pre = p_pre; shared = p_shared; effect_callback_type = EFFECT_CALLBACK_TYPE_PRE_OPAQUE if pre else EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
func _render_callback(_type: int, data: RenderData) -> void:
	var b: RenderSceneBuffersRD = data.get_render_scene_buffers(); if b == null: return
	if pre:
		var s: RenderSceneData = data.get_render_scene_data(); shared.reference.trace(s.get_cam_transform(), s.get_cam_projection(), b.get_internal_size())
	elif shared.get("grab", "") != "": save(b.get_color_layer(0), b.get_internal_size(), shared.grab, shared.get("block", 1)); shared.grab = ""
func save(color: RID, full: Vector2i, path: String, block: int) -> void:
	var size := full / block; var rd := RenderingServer.get_rendering_device()
	if not shader.is_valid():
		var src := RDShaderSource.new()
		src.source_compute = "#version 450\n#extension GL_EXT_samplerless_texture_functions : require\nlayout(local_size_x = 8, local_size_y = 8) in;\nlayout(set = 0, binding = 0) uniform texture2D src;\nlayout(set = 0, binding = 1, rgba16f) uniform writeonly image2D dst;\nlayout(push_constant) uniform PC { int b, x, y, z; } pc;\nvoid main() { ivec2 p = ivec2(gl_GlobalInvocationID.xy); if (all(lessThan(p, imageSize(dst)))) { vec4 c = vec4(0); for (int y = 0; y < pc.b; y++) for (int x = 0; x < pc.b; x++) c += texelFetch(src, p * pc.b + ivec2(x, y), 0); imageStore(dst, p, c / float(pc.b * pc.b)); } }"
		shader = rd.shader_create_from_spirv(rd.shader_compile_spirv_from_source(src)); pipe = rd.compute_pipeline_create(shader)
	var tf := RDTextureFormat.new(); tf.width = size.x; tf.height = size.y; tf.format = RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
	tf.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT
	var dst := rd.texture_create(tf, RDTextureView.new())
	var x := RDUniform.new(); x.binding = 0; x.uniform_type = RenderingDevice.UNIFORM_TYPE_TEXTURE; x.add_id(color)
	var y := RDUniform.new(); y.binding = 1; y.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE; y.add_id(dst)
	var st := rd.uniform_set_create([x, y], shader, 0); var l := rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(l, pipe); rd.compute_list_bind_uniform_set(l, st, 0); rd.compute_list_set_push_constant(l, PackedInt32Array([block, 0, 0, 0]).to_byte_array(), 16)
	rd.compute_list_dispatch(l, ceili(size.x / 8.0), ceili(size.y / 8.0), 1); rd.compute_list_end()
	FileAccess.open(path, FileAccess.WRITE).store_buffer(rd.texture_get_data(dst, 0))
	rd.free_rid(st); rd.free_rid(dst)
