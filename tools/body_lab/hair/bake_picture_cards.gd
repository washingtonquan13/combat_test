extends SceneTree
## A hairstyle of single hairs made into one of few textured triangles; picture_cards.py does the work in between.
## Both run with --headless -s:
## -- dump STYLE_FOLDER WHO OUT_DIR          cut.res and its fit to WHO, whom it was groomed on -> files for picture_cards.py
## -- bake CARDS_DIR STYLE_FOLDER NEW_FOLDER what that wrote -> NEW_FOLDER: cut.res that moves and shines as the old one does, and its fits

const Cut := preload("res://systems/unit_system/hair_cut.gd")
const CUSTOMS := (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) \
		| (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM2_SHIFT)


func _init() -> void:
	var said := OS.get_cmdline_user_args()
	if said[0] == "dump":
		_dump(said[1], said[2], said[3])
	else:
		_bake(said[1], said[2], said[3])
	quit()


func _dump(style: String, who: String, out: String) -> void:
	DirAccess.make_dir_recursive_absolute(out)
	var cut: Resource = load(style + "/cut.res")
	var rest: Image = load(style + "/on_%s.res" % who).guides_rest.get_image()
	FileAccess.open(out + "/cards.raw", FileAccess.WRITE).store_buffer(cut.cards.get_image().get_data())
	FileAccess.open(out + "/rest.raw", FileAccess.WRITE).store_buffer(rest.get_data())
	var triangles := range(cut.hairs.get_surface_count()).map(func(i: int) -> int: return cut.hairs.surface_get_array_index_len(i) / 3)
	FileAccess.open(out + "/cut.json", FileAccess.WRITE).store_string(JSON.stringify({low = [cut.low.x, cut.low.y, cut.low.z],
			high = [cut.high.x, cut.high.y, cut.high.z], groups = cut.groups, tris = triangles, guides = [rest.get_width(), rest.get_height()]}))
	print("DUMPED ", triangles, " triangles")


func _bake(cards: String, style: String, folder: String) -> void:
	assert(folder != style)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(cards + "/cards.json"))
	var raw := FileAccess.get_file_as_bytes(cards + "/cards.bin")
	var old: Resource = load(style + "/cut.res")
	var cut := Cut.new()
	for same: String in ["low", "high", "bone_names", "bone_parents", "guides_which", "guides_weight", "swing", "cords", "shine", "glow",
			"roughness", "scatter", "shadow_strength", "lone"]:
		cut.set(same, old.get(same))
	cut.hairs = ArrayMesh.new()
	cut.shadow = ArrayMesh.new()
	var atlases: Array[String] = []
	var at := 0
	for part: Dictionary in info.surfaces:
		if not part.atlas in atlases:
			atlases.append(part.atlas)
			for picture: String in ["way", "look"]:
				cut.pictures.append(_picture("%s/%s_%s.png" % [cards, part.atlas, picture]))
		var n := int(part.points)
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		for what: Array in [[Mesh.ARRAY_VERTEX, 3], [Mesh.ARRAY_NORMAL, 3], [Mesh.ARRAY_TANGENT, 4], [Mesh.ARRAY_TEX_UV, 2], [Mesh.ARRAY_CUSTOM0, 4],
				[Mesh.ARRAY_CUSTOM2, 4], [Mesh.ARRAY_CUSTOM1, 4]]:
			var bytes := raw.slice(at, at + n * what[1] * 4)
			at += bytes.size()
			arrays[what[0]] = _vectors(bytes, TYPE_PACKED_VECTOR3_ARRAY if what[1] == 3 else TYPE_PACKED_VECTOR2_ARRAY, n) if what[1] < 4 else bytes.to_float32_array()
		if part.get("toned", false): # how much lighter or darker this lock is than the one whose picture it wears
			var tones := raw.slice(at, at + n * 4).to_float32_array()
			at += n * 4
			var colours := PackedColorArray()
			for tone in tones:
				colours.append(Color(tone, fposmod(tone * 7919.0, 1.0), 0.0))
			arrays[Mesh.ARRAY_COLOR] = colours
		arrays[Mesh.ARRAY_INDEX] = raw.slice(at, at + int(part.triangles) * 12).to_int32_array()
		at += int(part.triangles) * 12
		var group := {soft = part.soft, pictures = atlases.find(part.atlas) * 2, fades = 1.0 if part.name == "fins" else 0.0, spread = info.get("spread", 0.11), locks = info.get("loose", false), tips = part.name == "tips"}
		if part.name == "tips" and info.has("ends_lone"):
			group.lone = info.ends_lone
		if info.has("shadow_round"):
			group.shadow_round = info.shadow_round
			group.shadow_out = info.shadow_out
		cut.hairs.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, CUSTOMS)
		cut.groups.append(group)
		if part.shadow:
			cut.shadow.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, CUSTOMS)
			cut.shadow_groups.append(group)
	print("BAKED ", error_string(ResourceSaver.save(cut, folder + "/cut.res", ResourceSaver.FLAG_COMPRESS)))
	for file in DirAccess.get_files_at(style):
		if file.begins_with("on_"): # the same cords lie in the same places
			DirAccess.copy_absolute(ProjectSettings.globalize_path(style + "/" + file), ProjectSettings.globalize_path(folder + "/" + file))


func _picture(file: String) -> ImageTexture:
	var image := Image.load_from_file(file)
	image.generate_mipmaps()
	print(file.get_file(), " ", image.get_size(), " ", error_string(image.compress(Image.COMPRESS_BPTC, Image.COMPRESS_SOURCE_GENERIC)))
	return ImageTexture.create_from_image(image)


## Raw numbers as vectors, which a PackedByteArray cannot give by itself: put behind the eight bytes Godot writes before such an array.
func _vectors(raw: PackedByteArray, type: int, count: int) -> Variant:
	var head := PackedByteArray()
	head.resize(8)
	head.encode_u32(0, type)
	head.encode_u32(4, count)
	return bytes_to_var(head + raw)
