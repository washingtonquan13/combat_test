extends "res://tools/body_lab/godot/head_stage.gd"
## A finished head on the shared full body, for judging the model. The head folder also holds body.glb, body.json and the b* sheets.
## Chest and hips are always under plain opaque covers.
## --head=DIR --out=DIR --look [--only=front,hand]

const BODY_PORES := {"1": 54.0, "2": 95.0, "3": 150.0}
const COVER := "shader_type spatial;
render_mode unshaded;
uniform vec2 span;
void fragment() {
	if (UV.y < span.x || UV.y > span.y) { discard; }
	ALBEDO = vec3(0.075);
}"


func _load_head() -> bool:
	if not super():
		return false
	for mesh: MeshInstance3D in _head.find_children("*", "MeshInstance3D", true, false):
		if mesh.has_meta("hair") or mesh.mesh is not ArrayMesh:
			continue
		for i in mesh.mesh.get_surface_count():
			var part := mesh.mesh.surface_get_material(i)
			if part and part.resource_name in ["skin_1", "skin_2"]:
				mesh.set_surface_override_material(i, _nothing())
	var place: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(_dir + "/body.json"))
	var b: Array = place["basis"]
	var o: Array = place["origin"]
	_head.transform = Transform3D(Basis(Vector3(b[0], b[1], b[2]), Vector3(b[3], b[4], b[5]), Vector3(b[6], b[7], b[8])), Vector3(o[0], o[1], o[2]))
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(_dir + "/body.glb", state, 8) != OK:
		push_error("No body in " + _dir)
		return false
	var body := doc.generate_scene(state)
	_view.add_child(body)
	for mesh: MeshInstance3D in body.find_children("*", "MeshInstance3D", true, false):
		for i in mesh.mesh.get_surface_count():
			mesh.set_surface_override_material(i, _body_material(mesh.mesh.surface_get_material(i).resource_name))
	return true


func _nothing() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = Shader.new()
	m.shader.code = "shader_type spatial; void fragment() { discard; }"
	return m


func _body_material(part: String) -> ShaderMaterial:
	if part.begins_with("cover"):
		var c := ShaderMaterial.new()
		c.shader = Shader.new()
		c.shader.code = COVER
		c.set_shader_parameter("span", Vector2(1.13, 1.29) if part == "cover_top" else Vector2(0.755, 1.0))
		return c
	var n := part.get_slice("_", 1)
	var m := _skin("0")
	m.set_shader_parameter("texture_albedo", _sheet(_dir + "/bskin%s.png" % n))
	m.set_shader_parameter("texture_normal", _sheet(_dir + "/bnorm%s.png" % n))
	m.set_shader_parameter("texture_roughness", _sheet(_dir + "/brough%s.png" % n))
	m.set_shader_parameter("micro_detail_scale", BODY_PORES[n])
	return _layered(m, n)


func _build_stage() -> void:
	super()
	_view.size = Vector2i(1100, 1500)
	for sun: DirectionalLight3D in _view.find_children("*", "DirectionalLight3D", true, false):
		sun.directional_shadow_max_distance = 9.0
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(30, 30)
	floor_mesh.mesh = plane
	var grey := StandardMaterial3D.new()
	grey.albedo_color = Color(0.16, 0.165, 0.18)
	grey.roughness = 1.0
	floor_mesh.material_override = grey
	_view.add_child(floor_mesh)


func _look() -> void:
	var only: PackedStringArray = _opt.get("only", "").split(",", false)
	for view: Array in [["front", 0.0, 1.84, Vector3(0, 0.86, 0)], ["quarter", 40.0, 1.84, Vector3(0, 0.86, 0)],
			["side", 90.0, 1.84, Vector3(0, 0.86, 0)], ["back", 180.0, 1.84, Vector3(0, 0.86, 0)],
			["bust", 0.0, 0.62, Vector3(0, 1.46, 0)], ["bust_quarter", 40.0, 0.62, Vector3(0, 1.46, 0)],
			["bust_back", 180.0, 0.62, Vector3(0, 1.46, 0)],
			["hand", 30.0, 0.34, Vector3(0.52, 0.95, 0.03)], ["hand_side", 90.0, 0.34, Vector3(0.52, 0.95, 0.03)],
			["palm", -35.0, 0.34, Vector3(0.52, 0.95, 0.03)],
			["legs", 20.0, 0.85, Vector3(0, 0.38, 0)], ["feet", 30.0, 1.05, Vector3(0, 0.12, 0.05)]]:
		if not only.is_empty() and view[0] not in only:
			continue
		for sun: DirectionalLight3D in _view.find_children("*", "DirectionalLight3D", true, false):
			if not sun.has_meta("turn"):
				sun.set_meta("turn", sun.rotation_degrees.y)
			sun.rotation_degrees.y = sun.get_meta("turn") + view[1] # the light follows the camera, so every side is judged alike
		_frame(view[1], view[2], view[3])
		await _wait(4)
		await _shot("full_" + view[0])
