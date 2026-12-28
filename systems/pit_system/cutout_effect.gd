extends CompositorEffect
## Opens holes in whatever is already drawn. Each hole is a thin closed slab lying in the ground (Pit) or in a cliff (CliffMouth).
## 1. Mark the pixels (stencil) whose surface lies inside the slab: more of its far faces than of its near ones are behind it.
##    So a stone or a tuft on the ground goes with it, and what stands in front stays.
## 2. Set the depth of the marked pixels to infinitely far.
## 3. Put the pit's own walls in the engine's copy of the depth, where the ground on the mouth is: what asks that copy how far
##    off the ground behind it is (flames, fog, soft particles) then works in a pit as anywhere.
## What is drawn afterwards (the pit, in the transparent pass) then shows, however far under the ground.

const CODE := """#version 450
layout(location = 0) in vec3 at;
layout(push_constant, std430) uniform P { mat4 clip; } p;
void main() { gl_Position = p.clip * vec4(at, 1.0); }
"""
const WALL := """#version 450
layout(location = 0) in vec3 at;
layout(location = 0) out vec3 local;
layout(push_constant, std430) uniform P { mat4 clip; vec4 eye; vec4 lens; } p; // eye: from the pit; lens: two of the projection's, the mouth's radius
void main() { local = at; gl_Position = p.clip * vec4(at, 1.0); }
"""
const WALL_DEPTH := """#version 450
layout(location = 0) in vec3 local;
layout(location = 0) out float far;
layout(set = 0, binding = 0) uniform sampler2D drawn;
layout(push_constant, std430) uniform P { mat4 clip; vec4 eye; vec4 lens; } p;
void main() {
	// Where on the way here is what was drawn? On the mouth: the ground that is open there.
	float was = p.lens.y / (texelFetch(drawn, ivec2(gl_FragCoord.xy), 0).r + p.lens.x);
	vec3 on = p.eye.xyz + (local - p.eye.xyz) * was * gl_FragCoord.w;
	float a = atan(on.z, on.x);
	float wave = 1.0 + 0.05 * sin(a * 3.0 + 1.0) + 0.03 * sin(a * 7.0) + 0.015 * sin(a * 13.0 + 2.0); // Pit._wave
	if (abs(on.y) > 0.7 || length(on.xz) > p.lens.z * wave) discard;
	far = gl_FragCoord.z;
}
"""
const MARK := "#version 450\nvoid main() {}"
const FAR := "#version 450\nvoid main() { gl_FragDepth = 0.0; }"

static var _of := {} # World3D's id -> its own

var holes: Array[Dictionary] = [] # {points: PackedVector3Array of the slab's triangles, all wound one way, wall: the same of the pit's walls once they are made, radius of its mouth, at: Transform3D, pit: its id}
var _rd: RenderingDevice
var _shader: Array[RID] = [RID(), RID(), RID()] # by step
var _kept := {} # pit id -> {points or wall: [vertex buffer, vertex array]}
var _sampler: RID
var _pipe := {}
var _format := 0


## The one all holes in `world` share: a camera elsewhere (another area still loaded) must not draw them.
## Null without a graphics card (headless).
static func shared(world: World3D) -> CompositorEffect:
	if world == null or RenderingServer.get_rendering_device() == null:
		return null
	var id := world.get_instance_id()
	if not _of.has(id):
		for old: int in _of.keys():
			if not is_instance_id_valid(old):
				_of.erase(old)
		_of[id] = load("res://systems/pit_system/cutout_effect.gd").new()
	return _of[id]


## Puts `hole` in place of the one with its id; an empty one takes it out.
func put(id: int, hole: Dictionary = {}) -> void:
	var all: Array[Dictionary] = holes.filter(func(other: Dictionary) -> bool: return other.pit != id)
	if not hole.is_empty():
		hole.pit = id
		all.append(hole)
	holes = all


## Has `camera` draw with it.
func on(camera: Camera3D) -> void:
	if camera == null:
		return
	if camera.compositor == null:
		camera.compositor = Compositor.new()
	if not self in camera.compositor.compositor_effects:
		camera.compositor.compositor_effects += [self]


func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_PRE_TRANSPARENT
	RenderingServer.call_on_render_thread(_build)


func _build() -> void:
	_rd = RenderingServer.get_rendering_device()
	_sampler = _rd.sampler_create(RDSamplerState.new())
	for i in 3:
		var source := RDShaderSource.new()
		source.source_vertex = WALL if i == 2 else CODE
		source.source_fragment = [MARK, FAR, WALL_DEPTH][i]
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
		if step == 2:
			var blend := RDPipelineColorBlendState.new()
			blend.attachments = [RDPipelineColorBlendStateAttachment.new()]
			_pipe[key] = _rd.render_pipeline_create(_shader[step], screen, _format, RenderingDevice.RENDER_PRIMITIVE_TRIANGLES, raster, samples, depth, blend)
			return _pipe[key]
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


## The triangles on the graphics card, kept for as long as the pit is there.
func _array(hole: Dictionary, what: String) -> RID:
	var mine: Dictionary = _kept.get_or_add(hole.pit, {})
	if not mine.has(what):
		var bytes: PackedByteArray = (hole[what] as PackedVector3Array).to_byte_array()
		var buffer := _rd.vertex_buffer_create(bytes.size(), bytes)
		mine[what] = [buffer, _rd.vertex_array_create(hole[what].size(), _format, [buffer])]
	return mine[what][1]


## Lets go of what belonged to pits that are gone.
func _let_go() -> void:
	for pit: int in _kept.keys():
		if not holes.any(func(hole: Dictionary) -> bool: return hole.pit == pit):
			for pair: Array in _kept[pit].values():
				_rd.free_rid(pair[0]) # and the array with it
			_kept.erase(pit)


func _put_wall(hole: Dictionary, buffers: RenderSceneBuffersRD, scene: RenderSceneData, clip: Projection) -> void:
	var frame := FramebufferCacheRD.get_cache_multipass([buffers.get_texture_slice(&"render_buffers", &"back_depth", 0, 0, 1, 1)], [], 1)
	var pipeline := _pipeline(2, _rd.framebuffer_get_format(frame))
	var drawn := RDUniform.new()
	drawn.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
	drawn.binding = 0
	drawn.add_id(_sampler)
	drawn.add_id(buffers.get_depth_layer(0, false))
	var push := _columns(clip * Projection(hole.at))
	var eye: Vector3 = hole.at.affine_inverse() * scene.get_cam_transform().origin
	var lens := scene.get_cam_projection()
	push.append_array([eye.x, eye.y, eye.z, 0.0, lens.z.z, lens.w.z, hole.radius, 0.0])
	var list := _rd.draw_list_begin(frame, RenderingDevice.DRAW_DEFAULT_ALL)
	_rd.draw_list_bind_render_pipeline(list, pipeline)
	_rd.draw_list_bind_uniform_set(list, UniformSetCacheRD.get_cache(_shader[2], 0, [drawn]), 0)
	_rd.draw_list_set_push_constant(list, push.to_byte_array(), 96)
	_rd.draw_list_bind_vertex_array(list, _array(hole, "wall"))
	_rd.draw_list_draw(list, false, 1)
	_rd.draw_list_end()


static func _columns(m: Projection) -> PackedFloat32Array:
	var all := PackedFloat32Array()
	for c in 4:
		all.append_array([m[c].x, m[c].y, m[c].z, m[c].w])
	return all


func _render_callback(_type: int, data: RenderData) -> void:
	_let_go()
	if holes.is_empty():
		return
	var buffers: RenderSceneBuffersRD = data.get_render_scene_buffers()
	var scene: RenderSceneData = data.get_render_scene_data()
	var depth := buffers.get_depth_layer(0, buffers.get_msaa_3d() != RenderingServer.VIEWPORT_MSAA_DISABLED)
	var frame := FramebufferCacheRD.get_cache_multipass([depth], [], 1)
	var screen := _rd.framebuffer_get_format(frame)
	var clip := scene.get_cam_projection() * Projection(scene.get_cam_transform().affine_inverse())
	# A mouth is seen from its open side only (up, for a pit). From behind, the ground is whole.
	var eye := scene.get_cam_transform().origin
	var open := holes.filter(func(hole: Dictionary) -> bool: return (hole.at.affine_inverse() * eye).y > 0.0)
	if open.is_empty():
		return
	for hole in open:
		if hole.has("wall") and buffers.has_texture(&"render_buffers", &"back_depth"):
			_put_wall(hole, buffers, scene, clip)
	for step in 2:
		var list := _rd.draw_list_begin(frame, RenderingDevice.DRAW_DEFAULT_ALL)
		_rd.draw_list_bind_render_pipeline(list, _pipeline(step, screen))
		for hole in open:
			var push := _columns(clip * Projection(hole.at))
			_rd.draw_list_set_push_constant(list, push.to_byte_array(), 64)
			_rd.draw_list_bind_vertex_array(list, _array(hole, "points"))
			_rd.draw_list_draw(list, false, 1)
		_rd.draw_list_end()
