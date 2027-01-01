extends RefCounted
## Where the face round one eye is, by the weights of its blend shapes, and the tree of boxes round it, for eye_mirror.gdshaderinc.
## All in the socket's space: the eye's middle at 0, its radius 1. addons/eye_follow does the same in compiled code, about sixty
## times as fast; this is for where it is not installed.

const WIDE := 64 # things in a row of each picture
const ROOM := 0.012 # a box is this much wider than what it holds

var _rest: PackedVector3Array
var _now: PackedVector3Array
var _starts: PackedInt32Array
var _moved: PackedInt32Array
var _moves: PackedVector3Array
var _boxes: PackedVector4Array
var _ends: PackedInt32Array
var _above: PackedInt32Array


## The points at rest; for each shape where its part of `moved` and `moves` starts, which points it moves and how far; the boxes, two
## corners each; the boxes at the tree's ends that change (place, number of points, points); those above them (place, its two halves).
func setup(points_: PackedVector3Array, starts: PackedInt32Array, moved: PackedInt32Array, moves: PackedVector3Array,
		boxes: PackedVector4Array, ends: PackedInt32Array, above: PackedInt32Array) -> void:
	_rest = points_
	_now = points_
	_starts = starts
	_moved = moved
	_moves = moves
	_boxes = boxes.duplicate()
	_ends = ends
	_above = above


func follow(weights: PackedFloat32Array) -> void:
	_now = _rest.duplicate()
	for s in weights.size():
		var w := weights[s]
		if w == 0.0:
			continue
		for k in range(_starts[s], _starts[s + 1]):
			_now[_moved[k]] += _moves[k] * w
	var wide := Vector3(ROOM, ROOM, ROOM)
	var i := 0
	while i < _ends.size():
		var at := _ends[i]
		var low := _now[_ends[i + 2]]
		var high := low
		for k in range(i + 3, i + 2 + _ends[i + 1]):
			low = low.min(_now[_ends[k]])
			high = high.max(_now[_ends[k]])
		low -= wide
		high += wide
		_boxes[at] = Vector4(low.x, low.y, low.z, _boxes[at].w)
		_boxes[at + 1] = Vector4(high.x, high.y, high.z, _boxes[at + 1].w)
		i += 2 + _ends[i + 1]
	for k in range(0, _above.size(), 3):
		var at := _above[k]
		var low := _boxes[_above[k + 1]].min(_boxes[_above[k + 2]])
		var high := _boxes[_above[k + 1] + 1].max(_boxes[_above[k + 2] + 1])
		low.w = _boxes[at].w
		high.w = -1.0
		_boxes[at] = low
		_boxes[at + 1] = high


func points() -> PackedVector3Array:
	return _now


func points_picture() -> PackedByteArray:
	return _rows(_now.to_byte_array(), 12)


func boxes_picture() -> PackedByteArray:
	return _rows(_boxes.to_byte_array(), 16)


func _rows(bytes: PackedByteArray, each: int) -> PackedByteArray:
	bytes.resize(ceili(bytes.size() / float(each * WIDE)) * WIDE * each)
	return bytes
