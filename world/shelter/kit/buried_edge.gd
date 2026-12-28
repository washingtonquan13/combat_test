@tool
class_name BuriedEdge
extends Node3D
## Makes the outer walls of an underground floor thick: more of the same wall
## behind them, going dark until it is the black of the background. One node a
## level, the last under its LevelGeometry. It asks the level what its rooms
## are (every Ceiling, and shafts), so a floor that changes shape needs
## nothing done here.
##
## It starts at the top of the wall it stands behind and lies flat outward:
## it frames the rooms and hides nothing a wall didn't. Each piece
## hangs under the ShelterWall it backs, so it fades with it (WallCutaway).
## Drawn only: no collision, no shadow, lit by nothing (buried_edge.gdshader).
##
## It is also how far the camera may look: CRPGCamera.keep_to asks
## nearest_inside, so panning stops at the rooms.

const MATERIAL := preload("res://world/shelter/kit/buried_edge.tres")
## Its grid, and how far out it goes, in metres. Rooms are laid out
## on whole metres, so the grid meets their walls.
const STEP := 0.5
const REACH := 2.5

## Drawn things that are dug out too but have no Ceiling: stair and lift
## shafts.
@export var shafts: Array[NodePath] = []

## Each room seen from above, and its walls' height.
var _rooms: Array[Rect2] = []
var _heights: Array[float] = []
## How many of them are rooms; the rest are shafts, not for looking into.
var _open := 0
var _pieces: Array[Node] = []


func _ready() -> void:
	build()


func build() -> void:
	for piece in _pieces:
		if is_instance_valid(piece):
			piece.queue_free()
	_pieces.clear()
	_find_rooms()
	if _rooms.is_empty():
		return
	var all := _rooms[0]
	for room in _rooms:
		all = all.merge(room)
	all = all.grow(REACH + STEP)
	var from := Vector2i((all.position / STEP).floor())
	var count := Vector2i((all.end / STEP).ceil()) - from
	var spots := {} # Vector2i -> how far out
	for z in count.y + 1:
		for x in count.x + 1:
			var cell := from + Vector2i(x, z)
			var at := Vector2(cell) * STEP
			var near := _nearest(at)
			if near.y > REACH + STEP:
				continue
			spots[cell] = near.y
	var walls: Array[ShelterWall] = []
	for wall: ShelterWall in _level().find_children("*", "ShelterWall", true, false):
		walls.append(wall)
	var tools := {} # ShelterWall -> SurfaceTool
	for cell: Vector2i in spots:
		var corners := [cell, cell + Vector2i.RIGHT, cell + Vector2i.ONE, cell + Vector2i.DOWN]
		if not spots.has_all(corners):
			continue
		# Four triangles round the middle, each to its own wall, so where two
		# walls' shares meet at 45 degrees the line between them is straight.
		var middle := (Vector2(cell) + Vector2.ONE * 0.5) * STEP
		var middle_out := _nearest(middle).y
		for i in 4:
			var a: Vector2i = corners[i]
			var b: Vector2i = corners[(i + 1) % 4]
			var inside := (middle + Vector2(a) * STEP + Vector2(b) * STEP) / 3.0
			if _nearest(inside).y <= 0.0:
				continue
			var wall := _backed_by(inside, walls)
			if wall == null:
				continue
			if not tools.has(wall):
				var fresh := SurfaceTool.new()
				fresh.begin(Mesh.PRIMITIVE_TRIANGLES)
				tools[wall] = fresh
			var high := _height_round(inside)
			for corner: Array in [[middle, middle_out], [Vector2(a) * STEP, spots[a]], [Vector2(b) * STEP, spots[b]]]:
				tools[wall].set_uv(Vector2(corner[1], 0.0))
				tools[wall].add_vertex(Vector3(corner[0].x, high, corner[0].y))
	for wall: ShelterWall in tools:
		var tool: SurfaceTool = tools[wall]
		tool.index()
		tool.generate_normals()
		var piece := MeshInstance3D.new()
		piece.name = "Buried"
		piece.mesh = tool.commit()
		piece.material_override = MATERIAL
		piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		piece.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		wall.back_with(piece)
		piece.global_transform = Transform3D.IDENTITY
		_pieces.append(piece)


## The point in a room nearest to this one, at the same height.
func nearest_inside(point: Vector3) -> Vector3:
	var at := Vector2(point.x, point.z)
	var best := at
	var least := INF
	for i in _open:
		var spot := at.clamp(_rooms[i].position, _rooms[i].end)
		var off := spot.distance_squared_to(at)
		if off < least:
			least = off
			best = spot
	return Vector3(best.x, point.y, best.y)


func _level() -> Node:
	return owner if owner else get_parent()


func _find_rooms() -> void:
	_rooms.clear()
	_heights.clear()
	for roof: Ceiling in _level().find_children("*", "Ceiling", true, false):
		var under := roof.global_position.y - roof.size.y * 0.5
		_add(roof.global_transform * AABB(-roof.size * 0.5, roof.size), under)
	_open = _rooms.size()
	for path in shafts:
		var shaft := get_node_or_null(path) as VisualInstance3D
		if shaft:
			var box := shaft.global_transform * shaft.get_aabb()
			_add(box, box.end.y)


func _add(box: AABB, high: float) -> void:
	_rooms.append(Rect2(box.position.x, box.position.z, box.size.x, box.size.z))
	_heights.append(high)


## The nearest room's number, and how far off it is.
func _nearest(at: Vector2) -> Vector2:
	var best := Vector2(0.0, INF)
	for i in _rooms.size():
		var off := at.distance_to(at.clamp(_rooms[i].position, _rooms[i].end))
		if off < best.y:
			best = Vector2(i, off)
	return best


## How high it lies here: as the lowest room it borders, so a hall's wall
## never stands over the home beside it. Two heights meet in a drop,
## left open: it is as black as the backs of the walls.
func _height_round(at: Vector2) -> float:
	var low := INF
	var near := _nearest(at)
	for i in _rooms.size():
		var off := at.distance_to(at.clamp(_rooms[i].position, _rooms[i].end))
		if off < REACH or i == int(near.x):
			low = minf(low, _heights[i])
	return low


## The wall this spot is behind.
func _backed_by(at: Vector2, walls: Array[ShelterWall]) -> ShelterWall:
	var best: ShelterWall = null
	var least := INF
	for wall in walls:
		var here := wall.to_local(Vector3(at.x, wall.global_position.y, at.y))
		if here.z > 0.0:
			continue
		var off := Vector2(here.x - clampf(here.x, 0.0, wall.length()), here.z).length()
		if off < least:
			least = off
			best = wall
	return best
