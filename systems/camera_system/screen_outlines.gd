class_name ScreenOutlines
extends Node
## Draws every screen-space outline on this camera's screen (the area-target
## outline, PropDrag's ghost): one line round each mesh UnitOutline lit,
## whatever its shape, at the same pixel width near or far.
##
## Two steps. A SubViewport sharing the camera's World3D, whose camera
## copies the player's camera just before every frame is drawn
## (RenderingServer.frame_pre_draw) and sees only UnitOutline.MASK_BIT,
## draws the lit meshes alone: their own materials lay down depth, and the
## mask pass UnitOutline appended writes metres, palette slot and COVERED
## where each is the nearest surface (outline_mask.gdshader). Then a
## full-screen quad on COMPOSITE_BIT, a layer only this camera sees, draws
## the line wherever an uncovered pixel has a covered one within its width,
## unless what the player sees there stands in front of the lit surface
## (outline_composite.gdshader). The viewport draws only while a lit mesh
## shows in this world; the rest of the time it costs nothing.
##
## Owned by CRPGCamera, which creates one as its child (_setup_outlines),
## like XRaySilhouettes: what shows on screen is this camera's question.

const COMPOSITE_SHADER: Shader = preload("res://systems/camera_system/outline_composite.gdshader")
## The composite quad's layer: layer 22, outside every default mask, so
## only a camera that asks for it (setup) draws the line.
const COMPOSITE_BIT: int = 1 << 21

## Pixels from the silhouette the line reaches.
var width: float = 2.0

var _camera: Camera3D
var _viewport: SubViewport
var _mask_camera: Camera3D
var _quad: MeshInstance3D
var _material: ShaderMaterial


func setup(camera: Camera3D) -> void:
	_camera = camera
	_camera.cull_mask |= COMPOSITE_BIT
	_build()


func _build() -> void:
	_viewport = SubViewport.new()
	_viewport.name = "OutlineMask"
	# Float colour, so the metres the mask pass writes arrive unclamped.
	_viewport.use_hdr_2d = true
	_viewport.transparent_bg = true
	_viewport.msaa_3d = Viewport.MSAA_DISABLED
	_viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	_viewport.use_taa = false
	_viewport.positional_shadow_atlas_size = 0
	_viewport.debug_draw = Viewport.DEBUG_DRAW_UNSHADED
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_viewport.size = Vector2i(2, 2)
	add_child(_viewport)

	_mask_camera = Camera3D.new()
	_mask_camera.name = "MaskCamera"
	_mask_camera.cull_mask = UnitOutline.MASK_BIT
	_mask_camera.environment = Environment.new()
	_mask_camera.attributes = CameraAttributesPractical.new()
	_viewport.add_child(_mask_camera)
	_mask_camera.current = true

	_material = ShaderMaterial.new()
	_material.shader = COMPOSITE_SHADER
	_material.set_shader_parameter("mask", _viewport.get_texture())
	# Over everything else transparent (fire, fog), as the x-ray is.
	_material.render_priority = 10
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	_quad = MeshInstance3D.new()
	_quad.name = "OutlineComposite"
	_quad.mesh = quad
	_quad.material_override = _material
	_quad.layers = COMPOSITE_BIT
	_quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_quad.ignore_occlusion_culling = true
	# The vertex shader pins it to the screen wherever it is.
	_quad.custom_aabb = AABB(Vector3(-1e5, -1e5, -1e5), Vector3(2e5, 2e5, 2e5))
	_quad.visible = false
	add_child(_quad)


func _enter_tree() -> void:
	if not RenderingServer.frame_pre_draw.is_connected(_sync):
		RenderingServer.frame_pre_draw.connect(_sync)


func _exit_tree() -> void:
	if RenderingServer.frame_pre_draw.is_connected(_sync):
		RenderingServer.frame_pre_draw.disconnect(_sync)


## Runs after every node has moved this frame and before anything is
## drawn, so the mask and the screen it is read on share one view.
func _sync() -> void:
	var active: bool = is_instance_valid(_camera) and _camera.is_inside_tree() and _camera.current \
			and UnitOutline.any_shown(_camera.get_world_3d())
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_DISABLED
	_quad.visible = active
	if not active:
		return
	var screen: Vector2 = _camera.get_viewport().get_visible_rect().size
	var wanted := Vector2i(maxi(1, roundi(screen.x)), maxi(1, roundi(screen.y)))
	if _viewport.size != wanted:
		_viewport.size = wanted
	_mask_camera.global_transform = _camera.global_transform
	_mask_camera.projection = _camera.projection
	_mask_camera.keep_aspect = _camera.keep_aspect
	_mask_camera.fov = _camera.fov
	_mask_camera.size = _camera.size
	_mask_camera.frustum_offset = _camera.frustum_offset
	_mask_camera.h_offset = _camera.h_offset
	_mask_camera.v_offset = _camera.v_offset
	_mask_camera.near = _camera.near
	_mask_camera.far = _camera.far
	var colors := PackedColorArray(UnitOutline.palette)
	colors.resize(UnitOutline.PALETTE_SIZE)
	_material.set_shader_parameter("palette", colors)
	_material.set_shader_parameter("width", width)
