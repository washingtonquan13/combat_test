extends "res://tools/body_lab/godot/woman_stage.gd"
## Her in clothes that move with her: --model=DIR from reports/body_lab/clothes/scripts/wear.py (model.glb, model.json, worn.glb).
## --made=DIR: pieces with their own colour.png and normal.png. Everything else as woman_stage.gd.

const Clothes := preload("res://tools/body_lab/godot/clothes_stage.gd")

var _worn: Array[MeshInstance3D] = []


func _load_head() -> bool:
	if not super():
		return false
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(_opt["model"] + "/worn.glb", state, 8) != OK:
		push_error("No clothes in " + _opt["model"])
		return false
	var from := doc.generate_scene(state)
	for mesh: MeshInstance3D in from.find_children("*", "MeshInstance3D", true, false):
		mesh.owner = null
		mesh.get_parent().remove_child(mesh)
		_bones.add_child(mesh)
		mesh.skeleton = NodePath("..")
		mesh.extra_cull_margin = 0.5
		mesh.material_override = _cloth(String(mesh.name))
		_worn.append(mesh)
	from.free()
	return true


func _process(_delta: float) -> void:
	if _helpers == null:
		return
	for mesh in _worn: # the cloth takes the same joint corrections as the skin under it
		for i in mesh.get_blend_shape_count():
			mesh.set_blend_shape_value(i, _helpers.mesh.get_blend_shape_value(i))


func _cloth(part: String) -> ShaderMaterial:
	var piece := part.trim_suffix("_seam")
	var m := ShaderMaterial.new()
	m.shader = Shader.new()
	var folder := "%s/%s" % [_opt.get("made", ""), piece]
	if FileAccess.file_exists(folder + "/colour.png"):
		m.shader.code = Clothes.MADE
		for sheet: String in ["colour", "normal"]:
			var image := Image.load_from_file("%s/%s.png" % [folder, sheet])
			image.generate_mipmaps()
			m.set_shader_parameter("folds" if sheet == "normal" else sheet, ImageTexture.create_from_image(image))
	else:
		m.shader.code = Clothes.CLOTH
		m.set_shader_parameter("colour", Clothes.COLOURS[piece] * (0.6 if part.ends_with("_seam") else 1.0))
	return m
