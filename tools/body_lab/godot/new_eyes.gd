extends RefCounted
## Puts a face that was fitted to Vitruvian's own eyes (reports/body_lab/heads/eye_unit/ID: worn.json, worn.bin, skin.png; the head it
## was made from: game.json, game.bin) on a person while bake_person.gd or bake_harpy.gd makes them, and makes that face's EyeUnit.

const HOME := "res://reports/body_lab/heads/eye_unit/"
const PORT := "res://reports/eyes/"
const SHADERS := "res://systems/unit_system/eye/"
const Unit_ := preload("res://systems/unit_system/eye/eye_unit.gd")
const Worn := preload("res://systems/unit_system/eye/worn_eyes.gd")
const Shade := preload("res://tools/body_lab/eye/eye_shade.gd")
const Vit := preload("res://tools/body_lab/eye/vitruvian_eye.gd")
const SIDES: Array[String] = ["Left", "Right"]
const PICTURES: Array[String] = ["white_colour", "white_relief", "iris_colour", "iris_relief"]
## How wide each is kept; they are made four times as wide. Against that, uncompressed, no more than a few pixels of the eye differ, by at most
## 10 of 255, both 30 cm and 8 cm away.
const PICTURE_SIZE := 1024
## Rough enough for the wet surface to show a lamp as a soft highlight.
const LAMP_SOFT := 0.16
## Smallest movement of the face, in ball radii, that the eye is told of.
const MOVES := 0.0002
## A point of the face this little off the first head's is the same point, in metres.
const SAME := 0.00002

## What a face's eyes have that the rest of eye.json, written for the eye before this one, does not say: shader settings (eye_look.gdshaderinc).
const OWN := {
	"harpy": {iris_boost = 1.35, iris_bend = Vector3.ONE, iris_tint = Vector3.ONE, white_tint = Vector3(0.02, 0.019, 0.021), redness = 0.0,
			glow_share = 1.0 / 3.0},
}

## Whose iris is another strength than in eye.json. The hero's is the dark brown of the colour files, as approved.
const BOOST := {"m1": 0.4}

var folder: String
var _face_id: String
var middles := {}
var radius: float
var _worn: Dictionary
var _game: Dictionary
var _worn_bytes: PackedByteArray
var _game_bytes: PackedByteArray


## Null if this face has not been fitted.
static func of(face: String) -> RefCounted:
	if not FileAccess.file_exists(HOME + face + "/worn.json"):
		return null
	return (load("res://tools/body_lab/godot/new_eyes.gd") as GDScript).new(HOME + face + "/")


func _init(from: String) -> void:
	folder = ProjectSettings.globalize_path(from)
	_face_id = from.trim_suffix("/").get_file()
	_worn = JSON.parse_string(FileAccess.get_file_as_string(from + "worn.json"))
	_game = JSON.parse_string(FileAccess.get_file_as_string(from + "game.json"))
	_worn_bytes = FileAccess.get_file_as_bytes(from + "worn.bin")
	_game_bytes = FileAccess.get_file_as_bytes(from + "game.bin")
	radius = _worn.r
	for side in SIDES:
		middles[side] = Vector3(_worn[side][0], _worn[side][1], _worn[side][2])


func has(part: String) -> bool:
	return _worn.parts.has(part.to_pascal_case())


## Moves a part's points, its normals and its shapes onto the fitted face. The same face on another body is another neck, so a point that
## was not where the first body had it only moves by as much. Returns false if the part is not the one that was fitted.
func refit(part: String, base: Array, names: PackedStringArray, shapes: Array[Array]) -> bool:
	var named := part.to_pascal_case()
	var to: Dictionary = _worn.parts[named]
	var was: PackedVector3Array = _three(_game_bytes, _game[named].p[0], _game[named].p[1] * 3)
	var points: PackedVector3Array = base[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = base[Mesh.ARRAY_NORMAL]
	var fitted := _three(_worn_bytes, to.p[0], to.p[1])
	if points.size() != was.size() or fitted.size() != was.size():
		push_error("%s has %d points, %d where it was fitted" % [part, points.size(), was.size()])
		return false
	var was_normals := _three(_game_bytes, _game[named].n[0], _game[named].n[1] * 3)
	var fitted_normals := _three(_worn_bytes, to.n[0], to.n[1])
	var elsewhere := 0
	for i in points.size():
		if points[i].distance_to(was[i]) < SAME:
			points[i] = fitted[i]
			normals[i] = fitted_normals[i]
		else:
			elsewhere += 1
			points[i] += fitted[i] - was[i]
			normals[i] = (normals[i] + fitted_normals[i] - was_normals[i]).normalized()
	base[Mesh.ARRAY_VERTEX] = points
	base[Mesh.ARRAY_NORMAL] = normals
	for s in names.size():
		if not to.s.has(names[s]): # one that never moved this part
			shapes[s][Mesh.ARRAY_VERTEX] = points
			shapes[s][Mesh.ARRAY_NORMAL] = normals
			continue
		var moved := _three(_worn_bytes, to.s[names[s]][0], to.s[names[s]][1])
		var leans := _three(_worn_bytes, to.sn[names[s]][0], to.sn[names[s]][1])
		for i in points.size():
			moved[i] = points[i] + moved[i] - fitted[i]
			if normals[i] != fitted_normals[i]:
				leans[i] = (normals[i] + leans[i] - fitted_normals[i]).normalized()
		shapes[s][Mesh.ARRAY_VERTEX] = moved
		shapes[s][Mesh.ARRAY_NORMAL] = leans
	print("  %s is the one fitted to the eyes; %d of %d points were not where the first body has them" % [part, elsewhere, points.size()])
	return true


## The corners of the wet strip on one side.
func strip(base: Array, side: String) -> PackedInt32Array:
	var points: PackedVector3Array = base[Mesh.ARRAY_VERTEX]
	var index: PackedInt32Array = base[Mesh.ARRAY_INDEX]
	var out := PackedInt32Array()
	for i in range(0, index.size(), 3):
		if (points[index[i]].x > 0.0) == (side == "Left"):
			out.append_array([index[i], index[i + 1], index[i + 2]])
	return out


## The four pieces of one eye, without their materials, which worn_eyes.gd gives them.
func eye(unit: Unit_, side: String, baker: Object) -> Node3D:
	var out := Node3D.new()
	out.name = side + "Eye"
	out.transform = unit.places[side]
	for piece: String in ["Within", "Seen", "Shadow", "White"]:
		var part := MeshInstance3D.new()
		part.name = piece
		part.mesh = _ball(side, baker)
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if piece == "Shadow" \
				else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		out.add_child(part)
	return out


func _ball(side: String, baker: Object) -> Mesh:
	var path: String = baker._shared + "eye_%s.res" % side.to_lower()
	if ResourceLoader.exists(path):
		return load(path)
	var own: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(PORT + "port/eye.json"))[side].white
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = Vit._three(own.p)
	arrays[Mesh.ARRAY_NORMAL] = Vit._three(own.n)
	arrays[Mesh.ARRAY_TANGENT] = PackedFloat32Array(own.t)
	var uvs := PackedVector2Array()
	for i in own.uv.size() / 2:
		uvs.append(Vector2(own.uv[i * 2], own.uv[i * 2 + 1]))
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array(own.i)
	var made := ImporterMesh.new()
	made.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays)
	made.generate_lods(25.0, 60.0, [])
	print("  eyeball: %d triangles, coarser ones: " % (own.i.size() / 3), range(made.get_surface_lod_count(0)).map(func(i: int) -> int:
		return made.get_surface_lod_indices(0, i).size() / 3))
	var mesh := made.get_mesh()
	mesh.resource_name = "eyeball"
	return baker._save(mesh, path)


## `skin` and `lids`: the arrays of the fitted parts as they were baked, and by shape. `into_head`: from their space to the head node's.
## `own`: this person's settings for the eye they had before.
func unit(into_head: Transform3D, own: Dictionary, baker: Object) -> Unit_:
	var out := Unit_.new()
	var pictures := {}
	for picture: String in PICTURES:
		pictures[picture] = _picture(picture, baker)
	var depth: String = baker._shared + "eye_skin_distance.res"
	pictures["skin_distance"] = load(depth) if ResourceLoader.exists(depth) else baker._save(Vit._skin_distance(), depth)
	var skin: Dictionary = _worn.parts.Skin0
	var lids: Dictionary = _worn.parts.Lids
	var points := _three(_worn_bytes, skin.p[0], skin.p[1])
	var first := points.size()
	points.append_array(_three(_worn_bytes, lids.p[0], lids.p[1]))
	var corners := _ints(_game.Skin0.i)
	for i in _ints(_game.Lids.i):
		corners.append(i + first)
	var shapes := {}
	for shape: String in skin.s:
		shapes[shape] = _three(_worn_bytes, skin.s[shape][0], skin.s[shape][1])
		shapes[shape].append_array(_three(_worn_bytes, lids.s[shape][0], lids.s[shape][1]) if lids.s.has(shape) else points.slice(first))
	for shape: String in lids.s:
		if not shapes.has(shape):
			shapes[shape] = points.slice(0, first)
			shapes[shape].append_array(_three(_worn_bytes, lids.s[shape][0], lids.s[shape][1]))
	for shape: String in shapes:
		var there: PackedVector3Array = shapes[shape]
		var near := false
		for i in points.size():
			if there[i].distance_to(points[i]) > MOVES * radius and SIDES.any(func(side: String) -> bool:
					return points[i].distance_to(middles[side]) < (Shade.REACH + 1.0) * radius):
				near = true
				break
		if near:
			out.shapes.append(shape)
	for side in SIDES:
		out.places[side] = into_head * Transform3D(Basis.from_scale(Vector3.ONE * radius), middles[side])
		_face(out, side, points, corners, shapes, first)
		_materials(out, side, pictures, own)
	return out


func _face(out: Unit_, side: String, points: PackedVector3Array, corners: PackedInt32Array, shapes: Dictionary, first: int) -> void:
	var to_socket := Transform3D(Basis.from_scale(Vector3.ONE / radius), -middles[side] / radius)
	var here := to_socket * points
	var edge := PackedInt32Array()
	for i in _worn.edge[side]:
		edge.append(int(i) + first)
	var moves := {}
	var movers := {}
	for shape in out.shapes:
		var there: PackedVector3Array = to_socket * (shapes[shape] as PackedVector3Array)
		var by := {}
		for i in here.size():
			if here[i].length() < Shade.REACH + 1.0 and there[i].distance_to(here[i]) > MOVES:
				by[i] = there[i] - here[i]
				movers[i] = true
		moves[shape] = by
	var tree := Shade.new()
	tree.begin(corners, edge, PackedInt32Array(movers.keys()))
	tree.face_is(here)
	# Only the points that the tree holds are kept, under new numbers.
	var now := {}
	var kept := PackedVector3Array()
	for i in tree._sorted + edge:
		if not now.has(i):
			now[i] = kept.size()
			kept.append(here[i])
	var face := {points = kept, starts = PackedInt32Array([0]), moved = PackedInt32Array(),
			moves = PackedVector3Array(), boxes = tree._node_image, ends = PackedInt32Array(), above = tree._above, edge = PackedInt32Array()}
	for i in edge:
		face.edge.append(now[i])
	for shape: String in moves:
		for i: int in moves[shape]:
			if now.has(i):
				face.moved.append(now[i])
				face.moves.append(moves[shape][i])
		face.starts.append(face.moved.size())
	for end: PackedInt32Array in tree._ends:
		face.ends.append_array([end[0], end.size() - 1])
		for i in end.slice(1):
			face.ends.append(now[i])
	out.faces[side] = face
	var threes := PackedFloat32Array()
	for i in tree._sorted:
		threes.append(now[i])
	var lids := PackedVector3Array()
	for i in face.edge:
		lids.append(kept[i])
	out.set_meta(side, {face_points = _rows(kept.to_byte_array(), 12, Image.FORMAT_RGBF),
			face_triangles = _rows(threes.to_byte_array(), 12, Image.FORMAT_RGBF),
			face_boxes = _rows(tree._node_image.to_byte_array(), 16, Image.FORMAT_RGBAF), boxes = tree._boxes.size(), lid_edge = lids})
	print("  the %s eye knows %d points of the face, %d triangles in %d boxes, %d shapes of %d moves" % [side.to_lower(), kept.size(),
			threes.size() / 3, tree._boxes.size(), out.shapes.size(), face.moved.size()])
	tree.free()


func _materials(out: Unit_, side: String, pictures: Dictionary, own: Dictionary) -> void:
	var face: Dictionary = out.get_meta(side)
	out.remove_meta(side)
	for piece: String in ["White", "Within", "Seen", "Shadow", "Tear"]:
		var m := ShaderMaterial.new()
		m.shader = load(SHADERS + ("tear" if piece == "Tear" else "eye_" + piece.to_lower()) + ".gdshader")
		m.resource_name = "eyeball" if piece != "Tear" else "lids"
		m.render_priority = 1 if piece in ["Within", "Seen"] else 0
		var set_to := {}
		if piece in ["White", "Within", "Seen"]:
			set_to = {white_colour = pictures.white_colour, white_relief = pictures.white_relief, side = 1.0 if side == "Left" else -1.0,
					lid_light = 1.0, lid_edge = face.lid_edge, edge_points = face.lid_edge.size()}
		if piece == "Within":
			set_to.skin_distance = pictures.skin_distance
		if piece == "Seen":
			set_to.iris_colour = pictures.iris_colour
			set_to.iris_relief = pictures.iris_relief
		if piece in ["White", "Tear"]:
			set_to.merge({face_points = face.face_points, face_triangles = face.face_triangles, face_boxes = face.face_boxes, boxes = face.boxes,
					lamp_soft = LAMP_SOFT})
		if piece == "Tear":
			set_to.eye_at = middles[side]
			set_to.eye_radius = radius
		for setting: String in set_to:
			m.set_shader_parameter(setting, set_to[setting])
		if piece == "Seen":
			var ramp: Texture2D = own.get("iris_ramp", null)
			if not ramp:
				ramp = load("res://data/characters/colours/eyes/dark_brown.tres").iris.duplicate(true)
			Worn.put_colour(m, ramp, BOOST.get(_face_id, own.get("iris_boost", 0.0)))
		if piece in ["White", "Within", "Seen"]:
			for setting: String in OWN.get(_face_id, {}):
				m.set_shader_parameter(setting, OWN[_face_id][setting])
		out.looks[side + piece] = m


func _picture(named: String, baker: Object) -> Texture2D:
	var path: String = baker._shared + "eye_%s.res" % named
	if ResourceLoader.exists(path):
		return load(path)
	var image := Image.load_from_file(PORT + "port/%s.png" % named)
	image.resize(PICTURE_SIZE, PICTURE_SIZE, Image.INTERPOLATE_LANCZOS)
	var relief := named.ends_with("relief")
	image.generate_mipmaps(relief)
	if relief:
		image.compress_from_channels(Image.COMPRESS_S3TC, Image.USED_CHANNELS_RG)
	else:
		image.compress(Image.COMPRESS_BPTC, Image.COMPRESS_SOURCE_SRGB)
	return baker._save(ImageTexture.create_from_image(image), path)


static func _rows(bytes: PackedByteArray, each: int, format: Image.Format) -> ImageTexture:
	return ImageTexture.create_from_image(Shade._picture(bytes, each, format))


static func _three(bytes: PackedByteArray, at: int, count: int) -> PackedVector3Array:
	var b := PackedByteArray()
	b.resize(8)
	b.encode_u32(0, TYPE_PACKED_VECTOR3_ARRAY)
	b.encode_u32(4, count / 3)
	b.append_array(bytes.slice(at, at + count * 4))
	return bytes_to_var(b)


func _ints(at: Array) -> PackedInt32Array:
	return _game_bytes.slice(int(at[0]), int(at[0] + at[1] * 4)).to_int32_array()
