## Vitruvian's own eye, from build_eye.py's files: white and cornea, iris, pupil, each its own piece. Put at a ball's middle, scaled by its radius.
extends Node3D

static func make(folder: String, side: String, radius: float) -> Node3D:
	var own: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(folder + "/eye.json"))[side]
	var eye := Node3D.new()
	eye.scale = Vector3.ONE * radius
	var here: String = (load("res://tools/body_lab/eye/vitruvian_eye.gd") as Script).resource_path.get_base_dir()
	for part: String in ["white"]:
		var d: Dictionary = own[part]
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = _three(d.p)
		arrays[Mesh.ARRAY_NORMAL] = _three(d.n)
		arrays[Mesh.ARRAY_TANGENT] = PackedFloat32Array(d.t)
		var uvs := PackedVector2Array()
		for i in d.uv.size() / 2:
			uvs.append(Vector2(d.uv[i * 2], d.uv[i * 2 + 1]))
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_INDEX] = PackedInt32Array(d.i)
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var m := ShaderMaterial.new()
		m.shader = load(here + "/eye_%s.gdshader" % part)
		if part == "white":
			for more: String in ["within", "seen", "shadow"]:
				var also := ShaderMaterial.new()
				also.shader = load(here + "/eye_%s.gdshader" % more)
				also.set_shader_parameter("white_colour", _picture(folder + "/white_colour.png"))
				also.set_shader_parameter("white_relief", _picture(folder + "/white_relief.png"))
				also.set_shader_parameter("side", 1.0 if side == "Left" else -1.0)
				if more == "seen":
					also.set_shader_parameter("iris_colour", _picture(folder + "/iris_colour.png"))
					also.set_shader_parameter("iris_relief", _picture(folder + "/iris_relief.png"))
				if more == "within":
					also.set_shader_parameter("skin_distance", _skin_distance())
				var piece := MeshInstance3D.new()
				piece.name = more.capitalize()
				piece.mesh = mesh
				piece.material_override = also
				also.render_priority = 1 if more != "shadow" else 0
				piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if more == "shadow" else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				eye.add_child(piece)
		for picture: String in ["white_colour", "white_relief"]:
			m.set_shader_parameter(picture, _picture(folder + "/" + picture + ".png"))
		var shown := MeshInstance3D.new()
		shown.name = part.capitalize()
		shown.mesh = mesh
		shown.material_override = m
		shown.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		eye.add_child(shown)
	return eye

static var _read := {}
static func _picture(path: String) -> Texture2D:
	if not _read.has(path):
		var image := Image.load_from_file(path)
		image.generate_mipmaps()
		_read[path] = ImageTexture.create_from_image(image)
	return _read[path]

static func _three(flat: Array) -> PackedVector3Array:
	var out := PackedVector3Array()
	for i in flat.size() / 3:
		out.append(Vector3(flat[i * 3], flat[i * 3 + 1], flat[i * 3 + 2]))
	return out

## For each shade of white, the distance eye_within.gdshader asks for: Blender finds it by halving, as here.
static var _distance: ImageTexture
static func _skin_distance() -> Texture2D:
	if _distance:
		return _distance
	var inv := 1.0 / 1.4
	var f := inv * (-1.440 * inv + 0.710) + 0.668 + 0.0636 * 1.4
	var a := (4.0 / 3.0) * (1.0 + f) / (1.0 - f)
	var found := PackedFloat32Array()
	for i in 1024:
		var low := 0.0
		var high := 1.0
		for k in 24:
			var mid := 0.5 * (low + high)
			var s := sqrt(3.0 * (1.0 - mid))
			if 0.5 * mid * (1.0 + exp(-a * s)) * exp(-s) <= i / 1023.0:
				low = mid
			else:
				high = mid
		found.append(sqrt(3.0 * (1.0 - low)))
	_distance = ImageTexture.create_from_image(Image.create_from_data(1024, 1, false, Image.FORMAT_RF, found.to_byte_array()))
	return _distance
