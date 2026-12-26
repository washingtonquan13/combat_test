extends CompositorEffect
## Opens holes in whatever is already drawn. Each hole is a thin closed slab lying in the ground.
## 1. Mark the pixels (stencil) whose surface lies inside the slab: more of its far faces than of its near ones are behind it.
##    So a stone or a tuft on the ground goes with it, and what stands in front stays.
## 2. Set the depth of the marked pixels to infinitely far.
## What is drawn afterwards (the pit, in the transparent pass) then shows, however far under the ground.

const CODE := """#version 450
layout(location = 0) in vec3 at;
layout(push_constant, std430) uniform P { mat4 clip; } p;
void main() { gl_Position = p.clip * vec4(at, 1.0); }
"""
const MARK := "#version 450\nvoid main() {}"
const FAR := "#version 450\nvoid main() { gl_FragDepth = 0.0; }"

var holes: Array[Dictionary] = [] # {points: PackedVector3Array of the slab's triangles, all wound one way, at: Transform3D}
var _rd: RenderingDevice
var _shader: Array[RID] = [RID(), RID()]
var _pipe := {}
var _format := 0


func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_PRE_TRANSPARENT
	RenderingServer.call_on_render_thread(_build)


func _build() -> void:
	_rd = RenderingServer.get_rendering_device()
	for i in 2:
		var source := RDShaderSource.new()
		source.source_vertex = CODE
		source.source_fragment = [MARK, FAR][i]
		var spirv := _rd.shader_compile_spirv_from_source(source)
		if spirv.compile_error_vertex + spirv.compile_error_fragment != "":
			push_error(spirv.compile_error_vertex + spirv.compile_error_fragment)
		_shader[i] = _rd.shader_create_from_spirv(spirv)
	var place := RDVertexAttribute.new()
	place.format = RenderingDevice.DATA_FORMAT_R32G32B32_SFLOAT
	place.stride = 12
	_format = _rd.vertex_format_create([place])


func _pipeline(step: int, screen: int) -> RID:
	var key := Vector2i(step, screen)
	if not _pipe.has(key):
		var raster := RDPipelineRasterizationState.new()
		var samples := RDPipelineMultisampleState.new()
		samples.sample_count = _rd.framebuffer_format_get_texture_samples(screen)
		var depth := RDPipelineDepthStencilState.new()
		depth.enable_depth_test = true
		depth.enable_stencil = true
		depth.depth_compare_operator = RenderingDevice.COMPARE_OP_GREATER_OR_EQUAL if step == 0 else RenderingDevice.COMPARE_OP_ALWAYS
		depth.enable_depth_write = step == 1
		for side: String in ["front", "back"]:
			depth.set(side + "_op_compare", RenderingDevice.COMPARE_OP_ALWAYS if step == 0 else RenderingDevice.COMPARE_OP_NOT_EQUAL)
			depth.set(side + "_op_pass", RenderingDevice.STENCIL_OP_KEEP if step == 0 else RenderingDevice.STENCIL_OP_ZERO)
			depth.set(side + "_op_fail", RenderingDevice.STENCIL_OP_KEEP)
			depth.set(side + "_op_depth_fail", RenderingDevice.STENCIL_OP_KEEP if step == 1 else \
				(RenderingDevice.STENCIL_OP_INCREMENT_AND_WRAP if side == "front" else RenderingDevice.STENCIL_OP_DECREMENT_AND_WRAP))
			depth.set(side + "_op_compare_mask", 255)
			depth.set(side + "_op_write_mask", 255)
			depth.set(side + "_op_reference", 0)
		_pipe[key] = _rd.render_pipeline_create(_shader[step], screen, _format, RenderingDevice.RENDER_PRIMITIVE_TRIANGLES, raster, samples, depth, RDPipelineColorBlendState.new())
	return _pipe[key]


func _render_callback(_type: int, data: RenderData) -> void:
	if holes.is_empty():
		return
	var buffers: RenderSceneBuffersRD = data.get_render_scene_buffers()
	var scene: RenderSceneData = data.get_render_scene_data()
	var depth := buffers.get_depth_layer(0, buffers.get_msaa_3d() != RenderingServer.VIEWPORT_MSAA_DISABLED)
	var frame := FramebufferCacheRD.get_cache_multipass([depth], [], 1)
	var screen := _rd.framebuffer_get_format(frame)
	var clip := scene.get_cam_projection() * Projection(scene.get_cam_transform().affine_inverse())
	# A mouth is seen from above only. From underneath, the ceiling is whole.
	var eye := scene.get_cam_transform().origin
	var open := holes.filter(func(hole: Dictionary) -> bool: return eye.y > hole.at.origin.y)
	if open.is_empty():
		return
	for hole in open:
		if not hole.has("array"):
			var bytes: PackedByteArray = (hole.points as PackedVector3Array).to_byte_array()
			hole.array = _rd.vertex_array_create(hole.points.size(), _format, [_rd.vertex_buffer_create(bytes.size(), bytes)])
	for step in 2:
		var list := _rd.draw_list_begin(frame, RenderingDevice.DRAW_DEFAULT_ALL)
		_rd.draw_list_bind_render_pipeline(list, _pipeline(step, screen))
		for hole in open:
			var m := clip * Projection(hole.at)
			var push := PackedFloat32Array()
			for c in 4:
				push.append_array([m[c].x, m[c].y, m[c].z, m[c].w])
			_rd.draw_list_set_push_constant(list, push.to_byte_array(), 64)
			_rd.draw_list_bind_vertex_array(list, hole.array)
			_rd.draw_list_draw(list, false, 1)
		_rd.draw_list_end()
