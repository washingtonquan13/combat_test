## Where the face is round one eyeball, for what mirrors it, the eye's glass and the wet strip, and where the lids' edge is, for the white. What the lids do to the light is the
## renderer's own shadows.
extends Node
const WIDE := 128 # triangles in a row of the picture that carries them
const REACH := 4.8 # ball radii: farther parts of the face change nothing
var mirrors: Array[ShaderMaterial] = []
var whites: Array[ShaderMaterial] = []
var _edge: PackedInt32Array
var _corners: PackedInt32Array
var _near := PackedInt32Array() # the corners of the triangles within reach, which stay the same ones as the face moves
var _picture: ImageTexture

## The face's triangles, three points each, and the points round the lids' opening, in order, at most 24.
func begin(corners: PackedInt32Array, edge: PackedInt32Array) -> void:
	_corners = corners
	_edge = edge

## The eye this is for, from vitruvian_eye.gd.
func of_eye(eye: Node3D) -> void:
	mirrors.append(eye.get_node("White").material_override)
	whites.append(eye.get_node("Within").material_override)

## Where the points are now, in the eye's own space (its middle at 0, its radius 1).
func face_is(points: PackedVector3Array) -> void:
	var edge := PackedVector3Array()
	for i in _edge:
		edge.append(points[i])
	for m in whites:
		m.set_shader_parameter("lid_edge", edge)
		m.set_shader_parameter("edge_points", edge.size())
	if _near.is_empty():
		for i in range(0, _corners.size(), 3):
			if points[_corners[i]].length() < REACH:
				_near.append_array([_corners[i], _corners[i + 1], _corners[i + 2]])
	var near := PackedVector4Array()
	near.resize(ceili(_near.size() / 3.0 / WIDE) * WIDE * 3)
	for i in _near.size():
		var point := points[_near[i]]
		near[i] = Vector4(point.x, point.y, point.z, 0.0)
	var drawn := Image.create_from_data(WIDE * 3, near.size() / (WIDE * 3), false, Image.FORMAT_RGBAF, near.to_byte_array())
	if _picture:
		_picture.update(drawn)
	else:
		_picture = ImageTexture.create_from_image(drawn)
	for m in mirrors:
		m.set_shader_parameter("faces", _picture)
		m.set_shader_parameter("count", _near.size() / 3)
