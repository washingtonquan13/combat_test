extends RefCounted
## Puts the painted skin, the eyes and the lid edges on a body-lab body. The exported file names each surface after the sheet it uses.

const SKIN := "res://reports/body_lab/skin/"
const EYE := preload("res://tools/body_lab/godot/eye.gdshader")
const SHEETS := {head = 0, torso = 1, arms = 2, legs = 3}
const BALL_MM := {male = 12.92, female = 12.09}


static func dress(mesh: MeshInstance3D, body: String, tone: String, eye_colour: String) -> void:
	for i in mesh.mesh.get_surface_count():
		var part: String = mesh.mesh.surface_get_material(i).resource_name
		if SHEETS.has(part):
			mesh.set_surface_override_material(i, _skin(body, SHEETS[part], tone))
		elif part.begins_with("eye_"):
			mesh.set_surface_override_material(i, _eye(body, eye_colour))
		elif part.begins_with("lid_"):
			mesh.set_surface_override_material(i, _lid())


## The middle of the left eye's front, in the body's own rest space.
static func eye_middle(mesh: MeshInstance3D) -> Vector3:
	for i in mesh.mesh.get_surface_count():
		if mesh.mesh.surface_get_material(i).resource_name == "eye_left":
			var points: PackedVector3Array = mesh.mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]
			var box := AABB(points[0], Vector3.ZERO)
			for p in points:
				box = box.expand(p)
			return box.get_center()
	return Vector3.ZERO


static func _sheet(file: String, largest: int, normal := false) -> ImageTexture:
	var image := Image.load_from_file(ProjectSettings.globalize_path(SKIN + file + ".png"))
	if image.get_width() > largest:
		image.resize(largest, largest, Image.INTERPOLATE_TRILINEAR)
	image.generate_mipmaps(normal)
	return ImageTexture.create_from_image(image)


static func _skin(body: String, sheet: int, tone: String) -> StandardMaterial3D:
	var size := 4096 if sheet == 0 else 2048
	var m := StandardMaterial3D.new()
	m.albedo_texture = _sheet("%s_%d_colour_%s" % [body, sheet, tone], size)
	m.roughness_texture = _sheet("%s_%d_rough" % [body, sheet], size)
	m.normal_enabled = true
	m.normal_texture = _sheet("%s_%d_normal" % [body, sheet], size, true)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m.subsurf_scatter_enabled = true
	m.subsurf_scatter_skin_mode = true
	m.subsurf_scatter_strength = 0.35
	return m


static func _lid() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.3
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.subsurf_scatter_enabled = true
	m.subsurf_scatter_skin_mode = true
	m.subsurf_scatter_strength = 0.35
	return m


static func _eye(body: String, colour: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = EYE
	m.set_shader_parameter("white_picture", _sheet("eye_white", 1024))
	m.set_shader_parameter("iris_picture", _sheet("eye_iris_" + colour, 1024))
	m.set_shader_parameter("ball", BALL_MM[body])
	return m
