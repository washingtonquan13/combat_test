## Where the face is round one eyeball, for what mirrors it, the eye's glass and the wet strip, and where the lids' edge is, for the white.
## What the lids do to the light is the renderer's own shadows. The face's triangles are kept in a tree of boxes, so that a mirrored ray
## tries only the few it can meet. All of it in the socket's space: the eye's middle at 0, its radius 1, not turned with its gaze.
extends Node
const WIDE := 64 # things in a row of each picture
const REACH := 4.8 # ball radii: farther parts of the face change nothing
const LEAF := 6 # most triangles in a box at the tree's end
const ROOM := 0.012 # a box is this much wider than what it holds, so small moves stay inside
var mirrors: Array[ShaderMaterial] = []
var whites: Array[ShaderMaterial] = []
var _edge: PackedInt32Array
var _corners: PackedInt32Array
var _movers: PackedInt32Array
var _sorted := PackedInt32Array() # the corners of the triangles within reach, box after box
var _next := PackedInt32Array() # by box: which one follows if this one is missed. A box's first half comes right after it
var _first := PackedInt32Array() # its first triangle, or -1 if it holds two boxes
var _many := PackedInt32Array()
var _boxes: Array[AABB] = []
var _holds: Array[PackedInt32Array] = [] # the points in it, if it is at the tree's end
var _moving := PackedInt32Array() # boxes that change as the face moves, last first
var _ends: Array[PackedInt32Array] = [] # for _follow(): a moving box at the tree's end, then its points
var _above := PackedInt32Array() # a moving box above others, then its two halves
var _nodes: ImageTexture
var _node_image := PackedVector4Array()
var _points: ImageTexture

## The face's triangles, three points each; the points round the lids' opening, in order, at most 24; the points that ever move by more than
## a hundredth of the eye.
func begin(corners: PackedInt32Array, edge: PackedInt32Array, movers: PackedInt32Array) -> void:
	_corners = corners
	_edge = edge
	_movers = movers

## The eye this is for, from vitruvian_eye.gd.
func of_eye(eye: Node3D) -> void:
	mirrors.append(eye.get_node("White").material_override)
	whites.append(eye.get_node("Within").material_override)
	whites.append(eye.get_node("Seen").material_override) # for lid_light

## Where the points are now, and how the eye is turned in its socket.
func face_is(points: PackedVector3Array, turned := Basis.IDENTITY) -> void:
	if _boxes.is_empty():
		_build(points)
	else:
		_follow(points)
		_nodes.update(_picture(_node_image.to_byte_array(), 16, Image.FORMAT_RGBAF))
	var drawn := _picture(points.to_byte_array(), 12, Image.FORMAT_RGBF)
	if _points:
		_points.update(drawn)
	else:
		_points = ImageTexture.create_from_image(drawn)
		for m in mirrors:
			m.set_shader_parameter("face_points", _points)
	for m in mirrors:
		m.set_shader_parameter("eye_turned", turned)
	var edge := PackedVector3Array()
	for i in _edge:
		edge.append(points[i] * turned) # into the eye's own space
	for m in whites:
		m.set_shader_parameter("lid_edge", edge)
		m.set_shader_parameter("edge_points", edge.size())

## The boxes round what moved, at the tree's ends and then upwards.
func _follow(points: PackedVector3Array) -> void:
	var wide := Vector4(ROOM, ROOM, ROOM, 0.0)
	for end in _ends:
		var at := end[0]
		var p := points[end[1]]
		var low := p
		var high := p
		for k in range(2, end.size()):
			p = points[end[k]]
			low = low.min(p)
			high = high.max(p)
		_node_image[at] = Vector4(low.x, low.y, low.z, _node_image[at].w) - wide
		_node_image[at + 1] = Vector4(high.x, high.y, high.z, _node_image[at + 1].w) + wide
	for i in range(0, _above.size(), 3):
		var at := _above[i]
		var a := _above[i + 1]
		var b := _above[i + 2]
		var low := _node_image[a].min(_node_image[b])
		var high := _node_image[a + 1].max(_node_image[b + 1])
		low.w = _node_image[at].w
		high.w = -1.0
		_node_image[at] = low
		_node_image[at + 1] = high

func _build(points: PackedVector3Array) -> void:
	var all := PackedInt32Array()
	var middles := PackedVector3Array()
	for i in range(0, _corners.size(), 3):
		middles.append((points[_corners[i]] + points[_corners[i + 1]] + points[_corners[i + 2]]) / 3.0)
		if points[_corners[i]].length() < REACH:
			all.append(i / 3)
	_split(all, middles)
	var moves := {}
	for i in _movers:
		moves[i] = true
	var changes := PackedByteArray()
	changes.resize(_boxes.size())
	_node_image.resize(_boxes.size() * 2)
	for i in range(_boxes.size() - 1, -1, -1):
		if _first[i] < 0:
			changes[i] = changes[i + 1] | changes[_next[i + 1]]
		else:
			for k in _holds[i]:
				if moves.has(k):
					changes[i] = 1
		if changes[i]:
			_moving.append(i)
		_fit(i, points)
		_write(i)
	for i in _moving:
		if _first[i] < 0:
			_above.append_array([i * 2, (i + 1) * 2, _next[i + 1] * 2])
		else:
			var end := PackedInt32Array([i * 2])
			end.append_array(_holds[i])
			_ends.append(end)
	_nodes = ImageTexture.create_from_image(_picture(_node_image.to_byte_array(), 16, Image.FORMAT_RGBAF))
	var threes := PackedFloat32Array()
	for i in _sorted:
		threes.append(i)
	var triangles := ImageTexture.create_from_image(_picture(threes.to_byte_array(), 12, Image.FORMAT_RGBF))
	for m in mirrors:
		m.set_shader_parameter("face_boxes", _nodes)
		m.set_shader_parameter("face_triangles", triangles)
		m.set_shader_parameter("boxes", _boxes.size())

func _split(some: PackedInt32Array, middles: PackedVector3Array) -> void:
	var me := _boxes.size()
	_boxes.append(AABB())
	_next.append(0)
	_first.append(-1)
	_many.append(0)
	_holds.append(PackedInt32Array())
	if some.size() <= LEAF:
		_first[me] = _sorted.size() / 3
		_many[me] = some.size()
		for t in some:
			for k in 3:
				var point := _corners[t * 3 + k]
				_sorted.append(point)
				if not _holds[me].has(point):
					_holds[me].append(point)
	else:
		var box := AABB(middles[some[0]], Vector3.ZERO)
		for t in some:
			box = box.expand(middles[t])
		var axis := box.get_longest_axis_index()
		var order := Array(some)
		order.sort_custom(func(a: int, b: int) -> bool: return middles[a][axis] < middles[b][axis])
		_split(PackedInt32Array(order.slice(0, order.size() / 2)), middles)
		_split(PackedInt32Array(order.slice(order.size() / 2)), middles)
	_next[me] = _boxes.size()

func _fit(i: int, points: PackedVector3Array) -> void:
	if _first[i] < 0:
		_boxes[i] = _boxes[i + 1].merge(_boxes[_next[i + 1]])
		return
	var holds := _holds[i]
	var box := AABB(points[holds[0]], Vector3.ZERO)
	for k in holds:
		box = box.expand(points[k])
	_boxes[i] = box.grow(ROOM)

func _write(i: int) -> void:
	var from := _boxes[i].position
	var to := _boxes[i].end
	_node_image[i * 2] = Vector4(from.x, from.y, from.z, _next[i])
	_node_image[i * 2 + 1] = Vector4(to.x, to.y, to.z, -1 if _first[i] < 0 else _first[i] * 8 + _many[i])

static func _picture(bytes: PackedByteArray, each: int, format: Image.Format) -> Image:
	var high := ceili(bytes.size() / float(each * WIDE))
	bytes.resize(high * WIDE * each)
	return Image.create_from_data(WIDE, high, false, format, bytes)
