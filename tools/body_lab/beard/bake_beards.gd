extends Node
## Puts beards into the game: hairs (groom.py) as meshes, faces (field.py) as beard_face.gd resources, stubble as pictures.
## Needs a real renderer (not --headless). -- FROM TO     FROM holds {coily,wavy,straight -> m1,m3,m2}/, the same with _stubble
## (groom.py only_stubble=1), and field_{m1,m2,m3}/

const Face := preload("res://systems/unit_system/beard_face.gd")
const TYPES := {"coily": "m1", "straight": "m2", "wavy": "m3"}
## Each man's beard, by eye beside his own head hair.
const COLOURS := {
	"m1": {tint = Color(0.058, 0.049, 0.045), other = Color(0.075, 0.058, 0.05), shine = 1.3, bounce = 1.45,
			stubble_tint = Color(0.058, 0.049, 0.045), stubble_other = Color(0.075, 0.058, 0.05), stubble_shade = 0.25},
	"m2": {tint = Color(0.050, 0.048, 0.050), other = Color(0.09, 0.075, 0.07), shine = 1.1, bounce = 1.3,
			stubble_tint = Color(0.050, 0.048, 0.050), stubble_other = Color(0.09, 0.075, 0.07), stubble_shade = 0.3},
	"m3": {tint = Color(0.32, 0.235, 0.165), other = Color(0.60, 0.44, 0.29), shine = 0.9, bounce = 1.1,
			stubble_tint = Color(0.200, 0.140, 0.104), stubble_other = Color(0.36, 0.20, 0.115), stubble_shade = 0.35}}
const FIELD := Vector2i(256, 240)
const MOVE := Vector2i(128, 120)
## Share of the hairs sent from afar, by the size of the error; the shader would leave the rest out anyway.
const FEWER := {0.0008: 0.32, 0.002: 0.13, 0.006: 0.07}


func _ready() -> void:
	var from := OS.get_cmdline_user_args()[0]
	var to := OS.get_cmdline_user_args()[1]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(to))
	for type: String in TYPES:
		_keep(_hairs(from.path_join(TYPES[type])), to.path_join("hairs_%s.res" % type))
		_keep(_stubble(from.path_join(TYPES[type]).path_join("stubble.png")), to.path_join("roots_%s.res" % type))
		_keep(_stubble(from.path_join(TYPES[type] + "_stubble").path_join("stubble.png")), to.path_join("stubble_%s.res" % type))
	for id: String in COLOURS:
		_keep(_face(from.path_join("field_" + id), COLOURS[id]), to.path_join("face_%s.res" % id))
	get_tree().quit()


func _keep(what: Resource, at: String) -> void:
	var error := ResourceSaver.save(what, at, ResourceSaver.FLAG_COMPRESS)
	print("BAKED %s %s %.1f MB" % [at, error_string(error), FileAccess.get_file_as_bytes(at).size() / 1048576.0])


func _hairs(dir: String) -> ArrayMesh:
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir + "/groom.json"))
	var raw := FileAccess.get_file_as_bytes(dir + "/groom.bin")
	var n := int(info.points)
	var at := [0]
	var take := func(floats: int) -> PackedByteArray:
		at[0] += n * floats * 4
		return raw.slice(at[0] - n * floats * 4, at[0])
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	# The shader does not read VERTEX. It is where the hair rests, so that any other material finds ribbons with no width.
	a[Mesh.ARRAY_VERTEX] = _as(take.call(3), TYPE_PACKED_VECTOR3_ARRAY, n)
	a[Mesh.ARRAY_NORMAL] = _as(take.call(3), TYPE_PACKED_VECTOR3_ARRAY, n)
	a[Mesh.ARRAY_CUSTOM0] = take.call(4).to_float32_array()
	a[Mesh.ARRAY_CUSTOM1] = take.call(4).to_float32_array()
	a[Mesh.ARRAY_TEX_UV] = _as(take.call(2), TYPE_PACKED_VECTOR2_ARRAY, n)
	a[Mesh.ARRAY_COLOR] = _as(take.call(4), TYPE_PACKED_COLOR_ARRAY, n)
	var index := raw.slice(at[0]).to_int32_array()
	a[Mesh.ARRAY_INDEX] = index
	var one := (int(info.rows) - 1) * 6
	var fewer := {}
	for error: float in FEWER:
		fewer[error] = index.slice(0, int(index.size() / one * FEWER[error]) * one)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], fewer,
			(Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT))
	mesh.custom_aabb = mesh.get_aabb().grow(0.03) # the jaw opens
	return mesh


func _as(raw: PackedByteArray, type: int, n: int) -> Variant:
	var head := PackedByteArray()
	head.resize(8)
	head.encode_u32(0, type)
	head.encode_u32(4, n)
	return bytes_to_var(head + raw)


func _stubble(file: String) -> ImageTexture:
	var image := Image.load_from_file(file)
	image.generate_mipmaps()
	image.compress(Image.COMPRESS_BPTC, Image.COMPRESS_SOURCE_GENERIC)
	return ImageTexture.create_from_image(image)


func _face(dir: String, colours: Dictionary) -> Resource:
	var face := Face.new()
	face.place = _field(dir + "/place.bin")
	face.out = _field(dir + "/out.bin")
	face.shapes = PackedStringArray(JSON.parse_string(FileAccess.get_file_as_string(dir + "/field.json")).shapes)
	var raw := FileAccess.get_file_as_bytes(dir + "/moves.bin")
	var one := MOVE.x * MOVE.y * 8
	var layers: Array[Image] = []
	for i in face.shapes.size():
		layers.append(Image.create_from_data(MOVE.x, MOVE.y, false, Image.FORMAT_RGBAH, raw.slice(i * one, (i + 1) * one)))
	face.moves = Texture2DArray.new()
	face.moves.create_from_images(layers)
	for setting: String in colours:
		face.set(setting, colours[setting])
	return face


func _field(file: String) -> ImageTexture:
	return ImageTexture.create_from_image(Image.create_from_data(FIELD.x, FIELD.y, false, Image.FORMAT_RGBAF, FileAccess.get_file_as_bytes(file)))
