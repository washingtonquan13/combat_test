extends SubViewport
## Swings the guide hairs of one person, off screen, once a frame (hair_guides.gdshader). The hairs themselves only read how far their guides
## have gone, so a hundred thousand of them cost little more swinging than still. Put it beside the hair, under the body it belongs to.

## Beyond this many metres from the camera the hair stays as it last hung.
const SEEN := 18.0
const SHADER := "res://tools/body_lab/hair/hair_guides.gdshader"

var material := ShaderMaterial.new()
var _springs: HairSprings
var _hair: Skeleton3D
var _steps := -1
var _image: Image
var _picture: ImageTexture


## The springs that swing the hair's bones; the guides' three pictures, rest, which, weight; every material that draws the hair.
func setup(springs: HairSprings, pictures: Dictionary, drawn: Array[ShaderMaterial]) -> void:
	_springs = springs
	_hair = springs.get_parent()
	_image = Image.create_from_data(3, _hair.get_bone_count(), false, Image.FORMAT_RGBAF, springs.rows())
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


func _process(_delta: float) -> void:
	if not _springs or _springs.get_steps() == _steps or not _hair.is_visible_in_tree():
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
	_steps = _springs.get_steps()
	_image.set_data(3, _image.get_height(), false, Image.FORMAT_RGBAF, _springs.rows())
	_picture.update(_image)
