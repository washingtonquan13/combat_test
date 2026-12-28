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
## As many as buried_edge.gdshader has room for.
const MOST_LAMPS := 48
## Its grid, and how far out it goes, in metres. Rooms are laid out
## on whole metres, so the grid meets their walls.
const STEP := 0.5
const REACH := 2.5
## Far enough out to be black.
const BLACK := 100.0

## Stair shafts behind the walls, and the flights in them. They are for looking into through
## their doorway only: from above the wall's thickness runs on over them, and
## they fade with the wall they stand behind.
@export var shafts: Array[NodePath] = []

## Each room seen from above, and its walls' height; then the shafts.
var _rooms: Array[Rect2] = []
var _heights: Array[float] = []
var _buried: Array[Rect2] = []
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
	for room in _rooms + _buried:
		all = all.merge(room)
	all = all.grow(REACH + STEP)
	var from := Vector2i((all.position / STEP).floor())
	var count := Vector2i((all.end / STEP).ceil()) - from
	var spots := {} # Vector2i -> how far out
	for z in count.y + 1:
		for x in count.x + 1:
			var cell := from + Vector2i(x, z)
			var at := Vector2(cell) * STEP
			var out := _how_far_out(at)
			if out <= REACH + STEP:
				spots[cell] = out
	var walls: Array[ShelterWall] = []
	for wall: ShelterWall in _level().find_children("*", "ShelterWall", true, false):
		walls.append(wall)
	var tools := {} # ShelterWall -> SurfaceTool
	var edges := {} # a cell's side -> [height, wall] of the share on it
	for cell: Vector2i in spots:
		var corners := [cell, cell + Vector2i.RIGHT, cell + Vector2i.ONE, cell + Vector2i.DOWN]
		if not spots.has_all(corners):
			continue
		# Four triangles round the middle, each to its own wall, so where two
		# walls' shares meet at 45 degrees the line between them is straight.
		var middle := (Vector2(cell) + Vector2.ONE * 0.5) * STEP
		var middle_out := _how_far_out(middle)
		for i in 4:
			var a: Vector2i = corners[i]
			var b: Vector2i = corners[(i + 1) % 4]
			var inside := (middle + Vector2(a) * STEP + Vector2(b) * STEP) / 3.0
			if _rooms.any(func(room: Rect2) -> bool: return room.has_point(inside)):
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
			var side := [mini(a.x, b.x), mini(a.y, b.y), maxi(a.x, b.x), maxi(a.y, b.y)]
			if not edges.has(side):
				edges[side] = [high, wall]
			elif not is_equal_approx(edges[side][0], high):
				var other: Array = edges[side]
				_close_drop(tools[wall if high > other[0] else other[1]], a, b, high, other[0])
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
	_hand_over_shafts(walls)
	_light_tops()


## A black face from one height to the other along a cell's side, seen from
## both sides, so nothing behind it shows through the step.
func _close_drop(tool: SurfaceTool, a: Vector2i, b: Vector2i, high: float, low: float) -> void:
	var p := Vector2(a) * STEP
	var q := Vector2(b) * STEP
	var face := [Vector3(p.x, high, p.y), Vector3(q.x, high, q.y), Vector3(q.x, low, q.y), Vector3(p.x, low, p.y)]
	for i in [0, 1, 2, 0, 2, 3, 2, 1, 0, 3, 2, 0]:
		tool.set_uv(Vector2(BLACK, 0.0))
		tool.add_vertex(face[i])


## The point in a room nearest to this one, at the same height.
func nearest_inside(point: Vector3) -> Vector3:
	var at := Vector2(point.x, point.z)
	var best := at
	var least := INF
	for i in _rooms.size():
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
	_buried.clear()
	for roof: Ceiling in _level().find_children("*", "Ceiling", true, false):
		var under := roof.global_position.y - roof.size.y * 0.5
		_rooms.append(_from_above(roof.global_transform * AABB(-roof.size * 0.5, roof.size)))
		_heights.append(under)
	for path in shafts:
		var shaft := get_node_or_null(path) as VisualInstance3D
		if shaft:
			_buried.append(_from_above(shaft.global_transform * shaft.get_aabb()))


## Hangs each shaft under the wall it stands behind, so both fade together.
## In the game only: in the editor it would move the level's own nodes.
func _hand_over_shafts(walls: Array[ShelterWall]) -> void:
	if Engine.is_editor_hint():
		return
	for i in shafts.size():
		var shaft := get_node_or_null(shafts[i]) as MeshInstance3D
		if shaft == null:
			continue
		var wall := _backed_by(_from_above(shaft.global_transform * shaft.get_aabb()).get_center(), walls)
		if wall:
			var place := shaft.global_transform
			shaft.get_parent().remove_child(shaft)
			wall.back_with(shaft)
			shaft.global_transform = place


## The rooms' lamps hang under the ceilings, so none reaches the tops of the
## walls; BG3 hangs its lamps over them instead, and the light that spills
## out is what ties a room to the wall round it. The shader works that spill
## out from where the lamps are.
func _light_tops() -> void:
	var places := PackedVector4Array()
	var colours := PackedVector4Array()
	for lamp: OmniLight3D in _level().find_children("*", "OmniLight3D", true, false):
		var at := lamp.global_position
		if places.size() == MOST_LAMPS or not lamp.visible:
			continue
		if not _rooms.any(func(room: Rect2) -> bool: return room.has_point(Vector2(at.x, at.z))):
			continue
		places.append(Vector4(at.x, at.y, at.z, lamp.omni_range))
		var light := lamp.light_color.srgb_to_linear() * lamp.light_energy
		colours.append(Vector4(light.r, light.g, light.b, 0.0))
	for material: ShaderMaterial in [MATERIAL, ShelterWall.TOP]:
		material.set_shader_parameter("lamps", places.size())
		material.set_shader_parameter("lamp_places", places)
		material.set_shader_parameter("lamp_colours", colours)


static func _from_above(box: AABB) -> Rect2:
	return Rect2(box.position.x, box.position.z, box.size.x, box.size.z)


static func _off(room: Rect2, at: Vector2) -> float:
	return at.distance_to(at.clamp(room.position, room.end))


## How far a spot is from the nearest room or shaft.
func _how_far_out(at: Vector2) -> float:
	var least := INF
	for room in _rooms + _buried:
		least = minf(least, _off(room, at))
	return least


## How high it lies here: as the lowest room it borders, so a hall's wall
## never stands over the home beside it. "Borders" is square, so the drop
## between two heights runs along the grid (_close_drop).
func _height_round(at: Vector2) -> float:
	var low := INF
	var nearest := 0.0
	var least := INF
	for i in _rooms.size():
		if _rooms[i].grow(REACH).has_point(at):
			low = minf(low, _heights[i])
		if _off(_rooms[i], at) < least:
			least = _off(_rooms[i], at)
			nearest = _heights[i]
	return low if low < INF else nearest


## The wall this spot is behind.
func _backed_by(at: Vector2, walls: Array[ShelterWall]) -> ShelterWall:
	var best: ShelterWall = null
	var least := INF
	for wall in walls:
		var here := wall.to_local(Vector3(at.x, wall.global_position.y, at.y))
		if here.z > 0.0:
			continue
		var off := Vector2(here.x - clampf(here.x, 0.0, wall.length()), here.z).length()
		# As near as another is not nearer: a tie goes to the first, always.
		if off < least - 0.0005:
			least = off
			best = wall
	return best
