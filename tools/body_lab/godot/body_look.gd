extends RefCounted
## Puts the painted skin, the eyes and the lid edges on a body-lab body. The exported file names each surface after the sheet it uses.

const SKIN := "res://reports/body_lab/skin/"
const PARTS := "res://reports/body_lab/parts/sheets/"
const HARPY := {harpy_legs = 10, harpy_talon = 12, harpy_wing = 13}
const EYE := preload("res://tools/body_lab/godot/eye.gdshader")
const HAIR := preload("res://tools/body_lab/godot/hair.gdshader")
const SHADE := preload("res://tools/body_lab/godot/hair_shade.gdshader")
const SHEETS := {head = 0, torso = 1, arms = 2, legs = 3}
const BALL_MM := {male = 12.92, female = 12.09}


static var creases := 0.9       ## how much the crease shadow also blocks direct light and reflections; below 0 switches the sheet off
static var bleed := 0.18        ## how far light spreads under the skin; too much melts the features
static var bumps := true      ## off only to find where a flaw comes from


static func dress(mesh: MeshInstance3D, body: String, tone: String, eye_colour: String) -> void:
	var harpy := false                  # a harpy file: torso, arms and legs take her own repainted sheets
	for i in mesh.mesh.get_surface_count():
		harpy = harpy or mesh.mesh.surface_get_material(i).resource_name == "harpy_feather"
	for i in mesh.mesh.get_surface_count():
		var part: String = mesh.mesh.surface_get_material(i).resource_name
		if harpy and part in ["torso", "arms", "legs"]:
			mesh.set_surface_override_material(i, _part("%s_%d_harpy" % [body, SHEETS[part]], 2048, 0.18))
		elif HARPY.has(part):
			mesh.set_surface_override_material(i, _part("harpy_%d" % HARPY[part], 2048, 0.1 if part == "harpy_wing" else 0.0))
		elif part == "harpy_feather":
			mesh.set_surface_override_material(i, _feather())
		elif SHEETS.has(part):
			mesh.set_surface_override_material(i, _skin(body, SHEETS[part], tone))
		elif part.begins_with("eye_"):
			mesh.set_surface_override_material(i, _eye(body, eye_colour))
		elif part.begins_with("lid_"):
			mesh.set_surface_override_material(i, _lid())


## Hang the eyebrows and eyelashes on the head. They are separate objects, "Brows" (with a soft "BrowShade" under it) and "Lashes", so either can be swapped or left off.
static func add_hair(skeleton: Skeleton3D, body: String, colour: Color) -> void:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(ProjectSettings.globalize_path(SKIN + body + "_hair.glb"), state) != OK:
		push_error("No hair file for " + body)
		return
	var hair := doc.generate_scene(state)
	var holder := BoneAttachment3D.new()
	holder.name = "FaceHair"
	holder.bone_name = "Head"
	skeleton.add_child(holder)
	for part: MeshInstance3D in hair.find_children("*", "MeshInstance3D", true, false):
		part.owner = null
		part.reparent(holder, false)
		part.transform = skeleton.get_bone_global_rest(skeleton.find_bone("Head")).affine_inverse()
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var m := ShaderMaterial.new()
		m.shader = SHADE if part.name == "BrowShade" else HAIR
		var dark := colour.darkened(0.8) if part.name == "Lashes" else colour
		m.set_shader_parameter("colour", dark)
		m.set_shader_parameter("light_colour", dark.lightened(0.05 if part.name == "Lashes" else 0.22))
		part.material_override = m
	hair.free()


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


static func _sheet(file: String, largest: int, normal := false, folder := SKIN) -> ImageTexture:
	var image := Image.load_from_file(ProjectSettings.globalize_path(folder + file + ".png"))
	if image.get_width() > largest:
		image.resize(largest, largest, Image.INTERPOLATE_TRILINEAR)
	image.generate_mipmaps(normal)
	return ImageTexture.create_from_image(image)


static func _skin(body: String, sheet: int, tone: String) -> StandardMaterial3D:
	var size := 4096 if sheet == 0 else 2048
	var m := StandardMaterial3D.new()
	m.albedo_texture = _sheet("%s_%d_colour_%s" % [body, sheet, tone], size)
	m.roughness_texture = _sheet("%s_%d_rough" % [body, sheet], size)
	m.normal_enabled = bumps
	m.normal_texture = _sheet("%s_%d_normal" % [body, sheet], size, true)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m.subsurf_scatter_enabled = true
	m.subsurf_scatter_skin_mode = true
	m.subsurf_scatter_strength = bleed
	if sheet == 0 and creases >= 0.0:                                  # the sky must not shine into nostrils, lid folds and the lip line
		m.ao_enabled = true
		m.ao_texture = _sheet("%s_0_shade" % body, 1024)
		m.ao_light_affect = creases
	return m


## A harpy sheet set (colour, rough, normal) from parts/paint_parts.py; bleed 0 = no light under the surface (scales, claws).
static func _part(sheet: String, size: int, scatter: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = _sheet(sheet + "_colour", size, false, PARTS)
	m.roughness_texture = _sheet(sheet + "_rough", size, false, PARTS)
	m.normal_enabled = bumps
	m.normal_texture = _sheet(sheet + "_normal", size, true, PARTS)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if scatter > 0.0:
		m.subsurf_scatter_enabled = true
		m.subsurf_scatter_skin_mode = true
		m.subsurf_scatter_strength = scatter
	return m


## The feather cards: one atlas with the cut-out in its alpha, seen from both sides.
static func _feather() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = _sheet("harpy_11_feather", 4096, false, PARTS)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	m.alpha_scissor_threshold = 0.5
	m.alpha_antialiasing_mode = BaseMaterial3D.ALPHA_ANTIALIASING_ALPHA_TO_COVERAGE
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 0.7
	m.metallic_specular = 0.25
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m


static func _lid() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.3
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.subsurf_scatter_enabled = true
	m.subsurf_scatter_skin_mode = true
	m.subsurf_scatter_strength = 0.6
	return m


static func _eye(body: String, colour: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = EYE
	m.set_shader_parameter("white_picture", _sheet("eye_white", 1024))
	m.set_shader_parameter("iris_picture", _sheet("eye_iris_" + colour, 1024))
	m.set_shader_parameter("ball", BALL_MM[body])
	return m
