extends Node3D
## The hairs of one beard on one head (BeardStyle on a beard_face.gd). Hangs
## from the head; the shader puts each hair on the skin by the face's own
## pictures, so all this does is tell it which face shapes are on.

const SHADER := preload("res://tools/body_lab/beard/groom.gdshader")
## As many as the shader has room for.
const MOST := 24
const LEAST := 0.002

var skin: MeshInstance3D
var _materials: Array[ShaderMaterial] = []
## The skin's index of each of the face's shapes, -1 where it has none.
var _shapes := PackedInt32Array()
var _last := PackedFloat32Array()


func setup(hairs: Mesh, face: Resource, on: MeshInstance3D) -> void:
	skin = on
	name = "Beard"
	process_priority = 1 # after the face has moved
	for shape: String in face.shapes:
		_shapes.append(skin.find_blend_shape_by_name(shape))
	# Shadows come from fewer, wider hairs: single ones are too thin for a shadow map.
	for caster: bool in [false, true]:
		var material := ShaderMaterial.new()
		material.shader = SHADER
		material.set_shader_parameter(&"field_place", face.place)
		material.set_shader_parameter(&"field_out", face.out)
		material.set_shader_parameter(&"field_moves", face.moves)
		for setting: StringName in [&"tint", &"other", &"shine", &"bounce"]:
			material.set_shader_parameter(setting, face.get(setting))
		if caster:
			material.set_shader_parameter(&"least_pixels", 0.0)
			material.set_shader_parameter(&"share", 0.3)
			material.set_shader_parameter(&"width", 3.0)
		_materials.append(material)
		var part := MeshInstance3D.new()
		part.name = "Shadow" if caster else "Hairs"
		part.mesh = hairs
		part.material_override = material
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if caster \
				else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(part)


## Null is the face's own. How it shines follows the kind of hair, so a colour only changes it by its share.
func wear_colour(colour: HairColour, face: Resource) -> void:
	for material in _materials:
		material.set_shader_parameter(&"tint", colour.tint if colour else face.tint)
		material.set_shader_parameter(&"other", colour.other if colour else face.other)
		material.set_shader_parameter(&"shine", face.shine * (colour.shine if colour else 1.0))


func _process(_delta: float) -> void:
	if not is_visible_in_tree():
		return
	var layers := PackedInt32Array()
	var much := PackedFloat32Array()
	for i in _shapes.size():
		if _shapes[i] < 0:
			continue
		var weight := skin.get_blend_shape_value(_shapes[i])
		if absf(weight) > LEAST and layers.size() < MOST:
			layers.append(i)
			much.append(weight)
	var count := layers.size()
	layers.resize(MOST)
	much.resize(MOST)
	if much == _last:
		return
	_last = much
	for material in _materials:
		material.set_shader_parameter(&"move_layer", layers)
		material.set_shader_parameter(&"move_much", much)
		material.set_shader_parameter(&"move_count", count)
