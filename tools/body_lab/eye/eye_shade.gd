## What the lids, brow and nose do to the light on one eyeball, drawn from the face's own triangles, anew whenever they are given.
## Nothing baked: eye_horizon.gdshader finds what is free of the face, eye_around.gdshader adds it up.
extends Node
const WIDE := 128 # triangles in a row of the picture that carries them
const REACH := 4.8 # ball radii: farther parts of the face change nothing
const FINE := 256 # points across a map
var _corners: PackedInt32Array
var _clear_from := 0
var _near := PackedInt32Array() # the corners of the triangles within reach, which stay the same ones as the face moves
var _near_clear := 0 # how many triangles of those come before the strip's
var _picture: ImageTexture
var _solid := _pair() # the face
var _all := _pair() # the face and the wet strip, for the white's occlusion node, which takes the strip for solid
## What mirrors the face too: the eye's glass, the wet strip.
var mirrors: Array[ShaderMaterial] = []

static func _pair() -> Array[SubViewport]:
	var found := SubViewport.new()
	found.size = Vector2i(FINE * 4, FINE * 2)
	var added := SubViewport.new()
	added.size = Vector2i(FINE, FINE)
	for view: SubViewport in [found, added]:
		view.disable_3d = true
		view.transparent_bg = true
		view.render_target_update_mode = SubViewport.UPDATE_ONCE
		var sheet := ColorRect.new()
		sheet.size = view.size
		sheet.material = ShaderMaterial.new()
		sheet.material.shader = load("res://tools/body_lab/eye/%s.gdshader" % ("eye_horizon" if view == found else "eye_around"))
		view.add_child(sheet)
	added.add_child(found) # inside it, so that it is drawn first
	return [found, added]

## The face's triangles, three points each; from `clear_from` on they are the wet strip's, which light goes through.
func begin(corners: PackedInt32Array, clear_from: int) -> void:
	_corners = corners
	_clear_from = clear_from
	for pair: Array[SubViewport] in [_solid, _all]:
		add_child(pair[1])
		pair[1].get_child(0).material.set_shader_parameter("horizon", pair[0].get_texture())

## The eye this is for, from vitruvian_eye.gd.
func of_eye(eye: Node3D) -> void:
	for part: String in ["Seen", "Within"]:
		var m: ShaderMaterial = eye.get_node(part).material_override
		m.set_shader_parameter("horizon", _solid[0].get_texture())
		m.set_shader_parameter("around", _solid[1].get_texture())
	eye.get_node("Within").material_override.set_shader_parameter("lid_shade", _all[1].get_texture())
	mirrors.append(eye.get_node("White").material_override)

## Where the points are now, in the eye's own space (its middle at 0, its radius 1).
func face_is(points: PackedVector3Array) -> void:
	if _near.is_empty():
		for i in range(0, _corners.size(), 3):
			if points[_corners[i]].length() < REACH:
				_near.append_array([_corners[i], _corners[i + 1], _corners[i + 2]])
				_near_clear += int(i < _clear_from)
	var all := _near.size() / 3
	var solid := _near_clear
	var near := PackedVector4Array()
	near.resize(ceili(float(all) / WIDE) * WIDE * 3)
	for i in _near.size():
		var point := points[_near[i]]
		near[i] = Vector4(point.x, point.y, point.z, 0.0)
	var drawn := Image.create_from_data(WIDE * 3, near.size() / (WIDE * 3), false, Image.FORMAT_RGBAF, near.to_byte_array())
	if _picture:
		_picture.update(drawn)
	else:
		_picture = ImageTexture.create_from_image(drawn)
	var told: Array[ShaderMaterial] = mirrors.duplicate()
	for pair: Array[SubViewport] in [_solid, _all]:
		told.append(pair[0].get_child(0).material)
		told.append(pair[1].get_child(0).material)
		pair[0].render_target_update_mode = SubViewport.UPDATE_ONCE
		pair[1].render_target_update_mode = SubViewport.UPDATE_ONCE
	for m in told:
		m.set_shader_parameter("faces", _picture)
		m.set_shader_parameter("count", solid)
	for view in _all:
		view.get_child(0).material.set_shader_parameter("count", all)
