extends Node
## Siren orb screen post pass, after PoE's PP:326-343.
## Distortion layers render offsets (no colour) into two float buffers from
## cameras that follow the main one: LAYER_SHIM sums Shimmer vectors,
## LAYER_BLUR sums BLUR_WorldNormals screen deltas. A full-screen pass then
## shifts the frame by shim x 0.05 and blurs it one-sided along the blur delta
## (n = min(15, 1 + |delta| / 0.05 x 20) taps, weights 1 - r). Additive signed
## float accumulation is I (PoE's blend state is NOD).
## Occlusion: layers depth-test against LAYER_OCC copies of opaque scenery
## (the lab ground only; the orb is not an occluder - ours, NOT ON DISK).

const LAYER_SHIM := 1 << 19
const LAYER_BLUR := 1 << 20
const LAYER_OCC := 1 << 21

var _cam: Camera3D
var _views: Array[SubViewport] = []
var _cams: Array[Camera3D] = []


static func attach(scene_root: Node, camera: Camera3D) -> void:
	camera.cull_mask &= ~(LAYER_SHIM | LAYER_BLUR | LAYER_OCC)
	var post: Node = load("res://tools/water_lab/siren_orb/siren_post.gd").new()
	post.name = "SirenPost"
	post._cam = camera
	scene_root.add_child(post)
	post._build()


## Depth-only copy of an opaque mesh for the offset cameras.
static func add_occluder(mi: MeshInstance3D) -> void:
	var occ := MeshInstance3D.new()
	occ.mesh = mi.mesh
	occ.layers = LAYER_OCC
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(0, 0, 0)
	occ.material_override = m
	occ.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.add_child(occ)


func _build() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0, 0, 0, 0)
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.tonemap_exposure = 1.0
	env.glow_enabled = false
	for mask in [LAYER_SHIM, LAYER_BLUR]:
		var vp := SubViewport.new()
		vp.use_hdr_2d = true            # RGBA16F, linear tonemap: signed values survive
		vp.transparent_bg = true
		vp.msaa_3d = Viewport.MSAA_DISABLED
		vp.positional_shadow_atlas_size = 0
		vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		add_child(vp)
		var c := Camera3D.new()
		c.cull_mask = mask | LAYER_OCC
		c.environment = env
		vp.add_child(c)
		c.current = true
		_views.append(vp)
		_cams.append(c)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://tools/water_lab/siren_orb/siren_post.gdshader")
	mat.set_shader_parameter("shim_tex", _views[0].get_texture())
	mat.set_shader_parameter("blur_tex", _views[1].get_texture())
	var layer := CanvasLayer.new()
	layer.layer = -100
	add_child(layer)
	var rect := ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.material = mat
	layer.add_child(rect)
	RenderingServer.frame_pre_draw.connect(_sync)
	_sync()


func _exit_tree() -> void:
	if RenderingServer.frame_pre_draw.is_connected(_sync):
		RenderingServer.frame_pre_draw.disconnect(_sync)


func _sync() -> void:
	if not is_instance_valid(_cam) or not _cam.is_inside_tree():
		return
	var size := _cam.get_viewport().get_visible_rect().size
	for i in _views.size():
		_views[i].size = Vector2i(size)
		var c := _cams[i]
		c.global_transform = _cam.global_transform
		c.projection = _cam.projection
		c.fov = _cam.fov
		c.size = _cam.size
		c.near = _cam.near
		c.far = _cam.far
		c.h_offset = _cam.h_offset
		c.v_offset = _cam.v_offset
		c.keep_aspect = _cam.keep_aspect
