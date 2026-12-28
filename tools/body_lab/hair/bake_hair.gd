extends Node
## Puts hairstyles into the game (systems/unit_system/hair_style.gd). Needs a real renderer (not --headless).
## -- cut CARDS_DIR STRIPS_DIR LOOK.json OUT_FOLDER            what pack.py and strips.py wrote -> cut.res
## -- fit FIT.bin STRIPS_DIR OUT_FOLDER WHO                    what fit.py wrote -> on_WHO.res
## -- head BODY_DIR LOOK.json OUT_FILE [BARE_SKIN.png]         what body.sh wrote -> the person's own file
## -- lists CUT.res                                           puts right the shorter lists of one baked before 2026-12-28
## Several jobs may follow each other, parted by "+".

const Cut := preload("res://systems/unit_system/hair_cut.gd")
const Fit := preload("res://systems/unit_system/hair_fit.gd")
const Head := preload("res://systems/unit_system/hair_head.gd")
const HairBody := preload("res://systems/unit_system/hair_body.gd")


func _ready() -> void:
	for job in " ".join(OS.get_cmdline_user_args()).split(" + "):
		var said := job.split(" ")
		match said[0]:
			"cut": _keep(_cut(said[1], said[2], _json(said[3])), said[4].path_join("cut.res"))
			"fit": _keep(_fit(said[1], said[2]), said[3].path_join("on_%s.res" % said[4]))
			"lists":
				var cut := load(said[1])
				for mesh: ArrayMesh in [cut.hairs, cut.shadow]:
					_put_lists_right(mesh)
				_keep(cut, said[1])
			"head": _keep(_head(said[1], _json(said[2]), said[4] if said.size() > 4 else ""), said[3])
	get_tree().quit()


func _keep(what: Resource, at: String) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(at.get_base_dir()))
	var error := ResourceSaver.save(what, at, ResourceSaver.FLAG_COMPRESS)
	print("BAKED %s %s %.1f MB" % [at, error_string(error), FileAccess.open(at, FileAccess.READ).get_length() / 1048576.0])


func _json(file: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(file))


func _vec(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])


func _cut(cards: String, strips: String, look: Dictionary) -> Resource:
	var info := _json(cards + "/cards.json")
	var raw := FileAccess.get_file_as_bytes(cards + "/cards.bin")
	var size := Vector2i(int(info.size[0]), int(info.size[1]))
	var at := size.x * size.y * 4
	var cut := Cut.new()
	cut.cards = ImageTexture.create_from_image(Image.create_from_data(size.x, size.y, false, Image.FORMAT_RGBA8, raw.slice(0, at)))
	cut.low = _vec(info.low)
	cut.high = _vec(info.high)
	cut.hairs = ArrayMesh.new()
	cut.shadow = ArrayMesh.new()
	for group: Dictionary in info.groups:
		var kept := {rows = int(group.rows), hairs_at = int(group.hairs_at), points_at = int(group.points_at), soft = bool(group.soft)}
		var index := raw.slice(at, at + int(group.index) * 4).to_int32_array()
		at += int(group.index) * 4
		var fewer := {}
		for pixel: String in group.fewer:
			var count := int(group.fewer[pixel])
			if count > 0 and count < index.size():
				fewer[float(pixel) * 0.001] = index.slice(0, count)
		_surface(cut.hairs, index, fewer)
		cut.groups.append(kept)
		if int(group.cast) > 0:
			_surface(cut.shadow, raw.slice(at, at + int(group.cast) * 4).to_int32_array(), {})
			cut.shadow_groups.append(kept)
			at += int(group.cast) * 4
	for mesh: ArrayMesh in [cut.hairs, cut.shadow]:
		mesh.custom_aabb = AABB(cut.low, cut.high - cut.low)
		_put_lists_right(mesh)
	var bones := _json(strips + "/bones.json")
	cut.bone_names = PackedStringArray(bones.names)
	for parent: float in bones.parents:
		cut.bone_parents.append(int(parent))
	var guides := FileAccess.get_file_as_bytes(strips + "/guides.bin")
	cut.guides_which = _guides(guides, 1)
	cut.guides_weight = _guides(guides, 2)
	cut.swing = look.swing
	cut.cords = look.get("cords", false)
	for setting: String in ["shine", "glow", "roughness", "scatter", "shadow_strength", "lone"]:
		cut.set(setting, look.get(setting, cut.get(setting)))
	return cut


func _surface(mesh: ArrayMesh, index: PackedInt32Array, fewer: Dictionary) -> void:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_INDEX] = index
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], fewer, Mesh.ARRAY_FLAG_USES_EMPTY_VERTEX_ARRAY)


## The shorter lists for hair seen from afar, written again in four bytes a number. For a mesh without points Godot 4.4 writes them
## in two (rendering_server.cpp, mesh_create_surface_data_from_arrays) and reads them in four (mesh_storage.cpp, mesh_add_surface),
## and hair drawn from them flies across the screen.
func _put_lists_right(mesh: ArrayMesh) -> void:
	var surfaces: Array = mesh.get("_surfaces")
	for surface: Dictionary in surfaces:
		if not surface.has("lods"):
			continue
		var all: PackedByteArray = surface.index_data
		assert(all.size() == int(surface.index_count) * 4)
		var lists: Array = surface.lods
		for i in range(1, lists.size(), 2):
			var list: PackedByteArray = lists[i]
			# Each is the first so many of all.
			if list != all.slice(0, list.size()):
				lists[i] = all.slice(0, list.size() * 2)
		surface.lods = lists
	mesh.set("_surfaces", surfaces)


func _guides(raw: PackedByteArray, which: int) -> ImageTexture:
	var size := Vector2i(raw.decode_u32(0), raw.decode_u32(4))
	var one := size.x * size.y * 16
	return ImageTexture.create_from_image(Image.create_from_data(size.x, size.y, false, Image.FORMAT_RGBAF, raw.slice(8 + which * one, 8 + (which + 1) * one)))


func _fit(file: String, strips: String) -> Resource:
	var info := _json(file.get_basename() + ".json")
	var raw := FileAccess.get_file_as_bytes(file)
	var size := Vector3i(int(info.size[0]), int(info.size[1]), int(info.size[2]))
	var layer := size.x * size.y * 8
	var layers: Array[Image] = []
	for z in size.z:
		layers.append(Image.create_from_data(size.x, size.y, false, Image.FORMAT_RGBAH, raw.slice(z * layer, (z + 1) * layer)))
	var fit := Fit.new()
	var volume := ImageTexture3D.new()
	volume.create(Image.FORMAT_RGBAH, size.x, size.y, size.z, false, layers)
	fit.goes = volume
	fit.low = _vec(info.low)
	fit.high = _vec(info.high)
	for joint: Array in info.joints:
		fit.joints.append(_vec(joint))
	fit.room = info.room
	var guides := FileAccess.get_file_as_bytes(strips + "/guides.bin")
	var wide := guides.decode_u32(0)
	fit.guides_rest = ImageTexture.create_from_image(Image.create_from_data(wide, guides.decode_u32(4), false, Image.FORMAT_RGBAF,
			FileAccess.get_file_as_bytes(file.get_basename() + "_guides.bin")))
	return fit


func _head(dir: String, look: Dictionary, bare: String) -> Resource:
	var head := Head.new()
	var size := _json(dir + "/body_shape.json")
	var shapes := _json(dir + "/hair_shapes.json")
	head.capsules = shapes.capsules
	head.stands = shapes.stands
	head.body_shape = load(dir + "/body_shape.res").duplicate()
	head.body_goes = load(dir + "/body_goes.res").duplicate()
	head.body_low = _vec(size.low)
	head.body_high = _vec(size.high)
	head.body_range = Vector2(size.deep, size.out)
	if look.has("skull"):
		head.skull = _vec(look.skull)
		head.skull_size = _vec(look.skull_size)
	head.tint = Color(look.tint[0], look.tint[1], look.tint[2])
	head.other = Color(look.other[0], look.other[1], look.other[2])
	head.shine = look.get("shine", 1.0)
	head.glow = look.get("glow", 1.0)
	if bare:
		var image := Image.load_from_file(bare)
		image.generate_mipmaps()
		image.compress(Image.COMPRESS_BPTC, Image.COMPRESS_SOURCE_SRGB)
		head.bare_skin = ImageTexture.create_from_image(image)
	return head
