extends SubViewport
## Swings the guide hairs of one person, off screen, once a frame (hair_guides.gdshader). The hairs themselves only read how far their guides
## have gone, so a hundred thousand of them cost little more swinging than still. Put it beside the hair, under the body it belongs to.

## Beyond this many metres from the camera the hair stays as it last hung.
const SEEN := 18.0
const SHADER := "res://tools/body_lab/hair/hair_guides.gdshader"

var material := ShaderMaterial.new()
var _hair: Skeleton3D
var _back: Array[Transform3D] = []
var _rows := PackedFloat32Array()
var _image: Image
var _picture: ImageTexture


## The skeleton the springs swing; the guides' three pictures, rest, which, weight; every material that draws the hair.
func setup(hair: Skeleton3D, pictures: Dictionary, drawn: Array[ShaderMaterial]) -> void:
	_hair = hair
	for bone in hair.get_bone_count():
		_back.append(hair.get_bone_global_rest(bone).affine_inverse())
	_rows.resize(_back.size() * 12)
	_write()
	_image = Image.create_from_data(3, _back.size(), false, Image.FORMAT_RGBAF, _rows.to_byte_array())
	_picture = ImageTexture.create_from_image(_image)
	material.shader = load(SHADER)
	material.set_shader_parameter("bones", _picture)
	for named: String in pictures:
		material.set_shader_parameter(named + "_picture", pictures[named])
	size = (pictures.rest as Texture2D).get_size()
	disable_3d = true
	use_hdr_2d = true
	transparent_bg = true
	render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var sheet := ColorRect.new()
	sheet.size = size
	sheet.material = material
	add_child(sheet)
	for one in drawn:
		one.set_shader_parameter("guides", get_texture())
		one.set_shader_parameter("guides_on", 1.0)
	hair.skeleton_updated.connect(_tell)


func _tell() -> void:
	if not (_hair.is_inside_tree() and _hair.is_visible_in_tree()):
		return
	var camera := _hair.get_viewport().get_camera_3d()
	var near := not camera or camera.global_position.distance_squared_to(_hair.global_position) < SEEN * SEEN
	if near:
		render_target_update_mode = SubViewport.UPDATE_ALWAYS
	else:
		# Once more, or somebody first met from afar has a picture never drawn, and hair that follows nothing.
		if render_target_update_mode == SubViewport.UPDATE_ALWAYS:
			render_target_update_mode = SubViewport.UPDATE_ONCE
		return
	_write()
	_image.set_data(3, _back.size(), false, Image.FORMAT_RGBAF, _rows.to_byte_array())
	_picture.update(_image)


func _write() -> void:
	var k := 0
	for bone in _back.size():
		var goes := _hair.get_bone_global_pose(bone) * _back[bone]
		for row in 3:
			_rows[k] = goes.basis.x[row]
			_rows[k + 1] = goes.basis.y[row]
			_rows[k + 2] = goes.basis.z[row]
			_rows[k + 3] = goes.origin[row]
			k += 4
