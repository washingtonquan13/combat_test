extends RefCounted
## Adds makeup and tattoos to a HumanShaders skin material, without editing that shader.
## A makeup look is a .json: {"mask": "makeup.png", "flakes": 0.5, "lipstick": {"colour": "#a03040", "strength": 0.8, "roughness": 0.35, "metallic": 0.0}, ...}
## with any of lipstick, eyeshadow, liner, blush. A tattoo folder holds tattoo_0.png (face), _1 (torso), _2 (arms), _3 (legs),
## and may hold tattoo.json: {"opacity": 0.88, "age": 0.25, "tint": "#2b3a45"}. makeup_mask.py and tattoo_bake.py make the pictures.

const SKIN := "res://addons/human_shaders/skin_shader.gdshader"
const LAYERS := "res://tools/body_lab/godot/skin_layers/skin_layers.gdshaderinc"
const START := "void fragment() {"
const END := "}\nfloat DistributionGGX("
## What our code relies on in the skin shader.
const NEEDED := ["uniform sampler2D texture_albedo", "varying vec3 final_albedo;", "varying float final_metallic;", "NORMAL_MAP = normal_final;"]
## Added at the end of the skin shader's fragment(). Metal is passed on to the engine too, which then tints the sky's
## reflection with it; the skin shader alone would leave metal black away from lamps.
const CALL := """	if (use_tattoo || use_makeup) {
		vec3 layer_skin = final_albedo;
		float layer_metal = final_metallic;
		float layer_scatter = SSS_STRENGTH;
		vec3 layer_bump = NORMAL_MAP;
		float layer_rough = ROUGHNESS;
		skin_layers(UV, layer_skin, layer_rough, layer_metal, layer_scatter, layer_bump);
		final_albedo = layer_skin;
		final_metallic = layer_metal;
		ALBEDO = layer_skin;
		METALLIC = layer_metal;
		ROUGHNESS = layer_rough;
		SSS_STRENGTH = layer_scatter;
		NORMAL_MAP = layer_bump;
	}
"""
const PRODUCTS := ["lipstick", "eyeshadow", "liner", "blush"]

static var _shader: Shader


## The skin shader with the layers built in, or null and an error if that shader has changed too much to add them.
static func shader() -> Shader:
	if _shader:
		return _shader
	var code := (load(SKIN) as Shader).code.replace("\r\n", "\n")
	for text: String in [START, END] + NEEDED:
		if code.count(text) != 1:
			push_error("skin_layers: expected '%s' once in %s, found it %d times" % [text.c_escape(), SKIN, code.count(text)])
			return null
	code = code.replace(START, "#include \"%s\"\n%s" % [LAYERS, START])
	code = code.replace(END, CALL + END)
	_shader = Shader.new()
	_shader.code = code
	if _shader.get_shader_uniform_list().is_empty():
		push_error("skin_layers: the joined skin shader does not compile")
		_shader = null
	return _shader


## Puts a tattoo sheet and, on the face (sheet "0"), a makeup look on [param skin]. Leaves it untouched when neither applies.
static func add(skin: ShaderMaterial, sheet: String, makeup: String, tattoos: String) -> void:
	var ink := "%s/tattoo_%s.png" % [tattoos, sheet]
	var inked := tattoos != "" and FileAccess.file_exists(ink)
	var painted := makeup != "" and sheet == "0"
	if not inked and not painted:
		return
	if shader() == null:
		return
	skin.shader = shader()
	if inked:
		_ink(skin, ink, tattoos + "/tattoo.json")
	if painted:
		_paint(skin, makeup)


static func _ink(skin: ShaderMaterial, picture: String, settings: String) -> void:
	var own := _read(settings) if FileAccess.file_exists(settings) else {}
	skin.set_shader_parameter("use_tattoo", true)
	skin.set_shader_parameter("tattoo_sheet", _picture(picture))
	for key: String in own:
		skin.set_shader_parameter("tattoo_" + key, Color(own[key]) if key == "tint" else own[key])


static func _paint(skin: ShaderMaterial, file: String) -> void:
	var look := _read(file)
	if not look.has("mask"):
		push_error("skin_layers: no mask named in " + file)
		return
	skin.set_shader_parameter("use_makeup", true)
	skin.set_shader_parameter("makeup_mask", _picture(file.get_base_dir().path_join(look["mask"])))
	if look.has("flakes"):
		skin.set_shader_parameter("makeup_flakes", look["flakes"])
	for product: String in PRODUCTS:
		if not look.has(product):
			continue
		var p: Dictionary = look[product]
		skin.set_shader_parameter(product + "_colour", Color(p["colour"]))
		skin.set_shader_parameter(product, Vector3(p["strength"], p.get("roughness", 0.5), p.get("metallic", 0.0)))


static func _read(file: String) -> Dictionary:
	var found: Variant = JSON.parse_string(FileAccess.get_file_as_string(file))
	if found is Dictionary:
		return found
	push_error("skin_layers: unreadable " + file)
	return {}


static func _picture(path: String) -> Texture2D:
	var image := Image.load_from_file(path)
	if image == null:
		push_error("skin_layers: no picture " + path)
		return null
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)
