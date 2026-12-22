extends "res://tools/body_lab/godot/full_stage.gd"
## Blank clothing templates on the shared body, for judging their shape before any garment is made from them.
## --made=DIR: pieces moulded onto a generated garment (DIR/<piece>.glb, colour.png, normal.png) replace their blanks.
## --head=DIR (a full_stage folder) --clothes=FILE.glb --wear=shirt,trousers --out=DIR --look [--squares] [--form] (form: a grey headless figure instead of her)

const CLOTH := "shader_type spatial;
render_mode cull_disabled;
uniform vec3 colour;
uniform float squares = 0.0;
uniform float side = 1.0;
void fragment() {
	vec2 c = floor(UV * side / 0.03);
	vec3 a = colour * mix(1.0, mod(c.x + c.y, 2.0) > 0.5 ? 1.25 : 0.45, squares);
	ALBEDO = a;
	ROUGHNESS = 0.92;
	SPECULAR = 0.25;
	if (!FRONT_FACING) { NORMAL = -NORMAL; }
}"
const MADE := "shader_type spatial;
render_mode cull_disabled;
uniform sampler2D colour : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D folds : filter_linear_mipmap_anisotropic;   // red along the sheet's u, green along its v
void fragment() {
	ALBEDO = texture(colour, UV).rgb * (FRONT_FACING ? 1.0 : 0.5);
	ROUGHNESS = 0.9;
	SPECULAR = 0.25;
	vec3 n = texture(folds, UV).xyz * 2.0 - 1.0;
	vec3 px = dFdx(VERTEX);
	vec3 py = dFdy(VERTEX);
	vec2 ux = dFdx(UV);
	vec2 uy = dFdy(UV);
	float area = ux.x * uy.y - uy.x * ux.y;
	vec3 along_u = (px * uy.y - py * ux.y) * sign(area);
	vec3 along_v = (py * ux.x - px * uy.x) * sign(area);
	if (dot(along_u, along_u) > 0.0 && dot(along_v, along_v) > 0.0) {
		NORMAL = normalize(NORMAL * n.z + normalize(along_u) * n.x + normalize(along_v) * n.y);
	}
	if (!FRONT_FACING) { NORMAL = -NORMAL; }
}"
const COLOURS := {"shirt": Color(0.62, 0.58, 0.50), "trousers": Color(0.17, 0.20, 0.25), "gloves": Color(0.23, 0.13, 0.08),
		"jacket": Color(0.25, 0.10, 0.09), "skirt": Color(0.13, 0.20, 0.16), "boots": Color(0.16, 0.10, 0.06), "form": Color(0.30, 0.30, 0.31)}

const BOOT_UNDERSIDE := 0.007   # how far a boot reaches below the bare foot


func _load_head() -> bool:
	if not super():
		return false
	var form := _opt.has("form")
	if form:
		for child: Node in _view.get_children():
			if child is Node3D and not (child is Light3D or child is Camera3D) and not child.find_children("*", "MeshInstance3D", true, false).is_empty():
				(child as Node3D).visible = false
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(_opt["clothes"], state, 8) != OK:
		push_error("No clothes at " + _opt["clothes"])
		return false
	var clothes := doc.generate_scene(state)
	_view.add_child(clothes)
	var wear: PackedStringArray = _opt.get("wear", "shirt,trousers").split(",")
	var sides: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(String(_opt["clothes"]).get_base_dir() + "/sides.json"))
	for mesh: MeshInstance3D in clothes.find_children("*", "MeshInstance3D", true, false):
		var piece := String(mesh.name).trim_suffix("_seam")
		var stitch := String(mesh.name).ends_with("_seam")
		mesh.visible = piece in wear or (piece == "form" and form)
		var m := ShaderMaterial.new()
		m.shader = Shader.new()
		m.shader.code = CLOTH
		m.set_shader_parameter("colour", COLOURS[piece] * (0.6 if stitch else 1.0))
		m.set_shader_parameter("side", sides.get(piece, 1.0))
		m.set_shader_parameter("squares", 1.0 if _opt.has("squares") and piece != "form" and not stitch else 0.0)
		mesh.material_override = m
	if _opt.has("made"):
		_put_on_made(clothes, wear)
	if "boots" in wear:   # the cloth goes under the foot, so the floor goes down by its thickness
		for mesh: MeshInstance3D in _view.find_children("*", "MeshInstance3D", true, false):
			if mesh.mesh is PlaneMesh:
				mesh.position.y -= BOOT_UNDERSIDE
	if "shirt" in wear and ("trousers" in wear or "skirt" in wear):
		_cut_covered_skin()
	return true


## Under a shirt and trousers the chest and hip bars are not needed: they go, and so does the skin beneath the cloth.
func _cut_covered_skin() -> void:
	for mesh: MeshInstance3D in _view.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh is not ArrayMesh:
			continue
		var names := []
		for i in mesh.mesh.get_surface_count():
			var part := mesh.mesh.surface_get_material(i)
			names.append(part.resource_name if part else "")
		if "body_1" not in names:
			continue
		for i in names.size():
			if String(names[i]).begins_with("cover") or names[i] == "body_1":
				var hidden := _nothing()
				if names[i] == "body_1":
					hidden = mesh.get_surface_override_material(i)
					hidden.shader = _above(hidden.shader, 1.37)
				mesh.set_surface_override_material(i, hidden)


func _above(from: Shader, height: float) -> Shader:
	var cut := Shader.new()
	var code := from.code
	var at := code.find("{", code.find("void fragment()")) + 1
	cut.code = code.insert(at, "\n	if ((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).y < %.3f) { discard; }\n" % height)
	return cut


## Swaps a blank for the finished piece moulded from it.
func _put_on_made(clothes: Node, wear: PackedStringArray) -> void:
	for piece in wear:
		var folder := "%s/%s" % [_opt["made"], piece]
		var doc := GLTFDocument.new()
		var state := GLTFState.new()
		if not FileAccess.file_exists(folder + "/%s.glb" % _opt.get("fit", "c5")) or doc.append_from_file(folder + "/%s.glb" % _opt.get("fit", "c5"), state, 8) != OK:
			continue
		for mesh: MeshInstance3D in clothes.find_children(piece + "*", "MeshInstance3D", true, false):
			mesh.visible = false
		var made := doc.generate_scene(state)
		_view.add_child(made)
		var m := ShaderMaterial.new()
		m.shader = Shader.new()
		m.shader.code = MADE
		for sheet: String in ["colour", "normal"]:
			var image := Image.load_from_file("%s/%s.png" % [folder, sheet])
			image.generate_mipmaps()
			m.set_shader_parameter("folds" if sheet == "normal" else sheet, ImageTexture.create_from_image(image))
		for mesh: MeshInstance3D in made.find_children("*", "MeshInstance3D", true, false):
			mesh.material_override = m
