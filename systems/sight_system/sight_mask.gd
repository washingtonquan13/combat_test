class_name SightMask
extends Node3D
## What the party can see, and darkness over everything else.
##
## An experiment, placed in one area's scene (B7). The area's floor is cut
## into a grid of CELL-sized cells, and each cell is marked as blocking
## sight or not by asking physics what stands there at eye height. On the
## GPU, every cell then marches a ray to each party member over that grid
## (sight_visibility.gdshader); a full-screen pass darkens the rendered
## level by the result (sight_darken.gdshader), and units the party cannot
## see are hidden outright.
##
## Doors are re-asked when they finish opening or closing, so a shut door
## blocks sight and an open one does not.
##
## The node stands on the floor: its own height is the floor's top, and
## sight is sampled EYE_HEIGHT above it. `center` and `size` give the grid's
## footprint in world XZ.
##
## Modes (F7 cycles them while playing):
## - OFF: nothing darkened, nothing hidden.
## - DIABLO: a soft light around each member; everything else is black.
## - NOX: hard line-of-sight edges to a long range; out of sight is dimmed,
##   not black, so the layout still reads.
## - FOG: classic fog of war. Never seen is black, seen before is dimmed,
##   in sight is clear.

enum Mode { OFF, DIABLO, NOX, FOG }

const CELL := 0.25
const EYE_HEIGHT := 1.5
const MAX_MEMBERS := 8
## How often units are re-checked for being in sight, in seconds.
const UNIT_CHECK := 0.1
## The thickest wall a cell may see out of, in cells (as the GPU march).
const MAX_WALL_CELLS := 3.0

@export var mode: Mode = Mode.DIABLO:
	set(value):
		mode = value
		if is_node_ready():
			_apply_mode()
@export var center := Vector2.ZERO
@export var size := Vector2(20.0, 20.0)
## DIABLO's light radius, in metres.
@export var light_radius := 9.0
## NOX and FOG's sight range, in metres.
@export var sight_range := 30.0

var _grid := Vector2i.ZERO
var _origin := Vector2.ZERO
var _cells := PackedByteArray()
var _image: Image
var _occluder_texture: ImageTexture
var _sight_viewport: SubViewport
var _sight_material: ShaderMaterial
var _memory_viewport: SubViewport
var _memory_material: ShaderMaterial
## Black, drawn only in memory's first frame: a viewport clears to the
## project's default clear colour (grey), which would read as half-seen.
var _memory_clear: ColorRect
var _darken: MeshInstance3D
var _darken_material: ShaderMaterial
var _hidden: Array[Unit] = []
var _last_members := PackedVector2Array()
var _check_timer := 0.0
var _toast: Label
var _toast_time := 0.0
var _baked := false
## Memory adds the sight texture, so it renders the frame after sight does.
var _memory_pending := false


func _ready() -> void:
	_grid = Vector2i(ceili(size.x / CELL), ceili(size.y / CELL))
	_origin = center - Vector2(_grid) * CELL * 0.5
	_cells.resize(_grid.x * _grid.y)
	_image = Image.create(_grid.x, _grid.y, false, Image.FORMAT_R8)
	_occluder_texture = ImageTexture.create_from_image(_image)
	_build_passes()
	_build_toast()
	_apply_mode()
	# Physics knows the level's colliders only after a physics frame.
	await get_tree().physics_frame
	await get_tree().physics_frame
	_bake(Rect2i(Vector2i.ZERO, _grid))
	_baked = true
	for door in get_tree().root.find_children("*", "SlidingDoor", true, false):
		if _in_my_world(door):
			door.opened.connect(_on_door_moved.bind(door))
			door.closed.connect(_on_door_moved.bind(door))


func _exit_tree() -> void:
	_reveal_all()


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key and key.pressed and not key.echo and key.keycode == KEY_F7:
		mode = ((mode + 1) % Mode.size()) as Mode
		_show_toast("Sight: %s" % Mode.keys()[mode].capitalize())
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if _toast_time > 0.0:
		_toast_time -= delta
		_toast.visible = _toast_time > 0.0
	if mode == Mode.OFF or not _baked:
		return
	var members := _member_cells()
	if members != _last_members:
		_last_members = members
		_sight_material.set_shader_parameter("members", _padded(members))
		_sight_material.set_shader_parameter("member_count", members.size())
		_sight_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
		_memory_pending = true
	elif _memory_pending:
		_memory_pending = false
		_memory_material.set_shader_parameter("armed", true)
		_memory_clear.visible = false
		_memory_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	_check_timer -= delta
	if _check_timer <= 0.0:
		_check_timer = UNIT_CHECK
		_update_units(members)


# --- The grid ----------------------------------------------------------

func _bake(rect: Rect2i) -> void:
	var space := get_world_3d().direct_space_state
	# A cell-sized box, not a point: a door leaf is thinner than a cell
	# and falls between point samples.
	var box := BoxShape3D.new()
	box.size = Vector3(CELL, 0.1, CELL)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = box
	var y := global_position.y + EYE_HEIGHT
	for cy in range(rect.position.y, rect.end.y):
		for cx in range(rect.position.x, rect.end.x):
			var world := _origin + (Vector2(cx, cy) + Vector2(0.5, 0.5)) * CELL
			query.transform = Transform3D(Basis.IDENTITY, Vector3(world.x, y, world.y))
			var blocked := false
			for hit in space.intersect_shape(query, 8):
				if hit.collider is StaticBody3D:
					blocked = true
					break
			_cells[cy * _grid.x + cx] = 1 if blocked else 0
			_image.set_pixel(cx, cy, Color(1.0 if blocked else 0.0, 0.0, 0.0))
	_occluder_texture.update(_image)
	_last_members = PackedVector2Array()


func _on_door_moved(door: Node3D) -> void:
	# The leaves have stopped; physics has their final place a frame on.
	await get_tree().physics_frame
	var at := _to_cell(door.global_position)
	var reach := ceili(1.6 / CELL)
	var rect := Rect2i(at - Vector2i(reach, reach), Vector2i(reach, reach) * 2 + Vector2i.ONE)
	_bake(rect.intersection(Rect2i(Vector2i.ZERO, _grid)))


func _to_cell(world: Vector3) -> Vector2i:
	var c := (Vector2(world.x, world.z) - _origin) / CELL
	return Vector2i(floori(c.x), floori(c.y))


func _blocked(cell: Vector2i) -> bool:
	if cell.x < 0 or cell.y < 0 or cell.x >= _grid.x or cell.y >= _grid.y:
		return true
	return _cells[cell.y * _grid.x + cell.x] == 1


## The same rule the GPU uses: march from `to` toward `from`, step out of
## any wall `to` stands in, then any blocked cell stops the ray.
func _sees(from: Vector2, to: Vector2) -> bool:
	var delta := from - to
	var length := delta.length()
	if length < 0.5:
		return true
	var dir := delta / length
	var t := 0.0
	while t < length and _blocked(Vector2i((to + dir * t).floor())):
		t += 0.5
		if t > MAX_WALL_CELLS:
			return false
	while t < length:
		if _blocked(Vector2i((to + dir * t).floor())):
			return false
		t += 0.5
	return true


# --- Who sees what -----------------------------------------------------

func _in_my_world(node: Node) -> bool:
	return node is Node3D and node.is_inside_tree() and (node as Node3D).get_world_3d() == get_world_3d()


func _member_cells() -> PackedVector2Array:
	var out := PackedVector2Array()
	for unit in PartyManager.members:
		if out.size() >= MAX_MEMBERS:
			break
		if _in_my_world(unit) and unit.is_alive():
			var p := unit.global_position
			out.append((Vector2(p.x, p.z) - _origin) / CELL)
	return out


func _padded(cells: PackedVector2Array) -> PackedVector2Array:
	var out := cells.duplicate()
	out.resize(MAX_MEMBERS)
	return out


func _range_cells() -> float:
	return (light_radius * 0.85 if mode == Mode.DIABLO else sight_range) / CELL


func _update_units(members: PackedVector2Array) -> void:
	var range_cells := _range_cells()
	for unit in UnitQuery.all_units(get_tree()):
		if not _in_my_world(unit) or PartyManager.is_member(unit):
			continue
		var p := unit.global_position
		var at := (Vector2(p.x, p.z) - _origin) / CELL
		var seen := false
		for m in members:
			if m.distance_to(at) <= range_cells and _sees(m, at):
				seen = true
				break
		if seen and unit in _hidden:
			_hidden.erase(unit)
			unit.visible = true
		elif not seen and unit.visible and unit not in _hidden:
			_hidden.append(unit)
			unit.visible = false
	_hidden = _hidden.filter(func(u): return is_instance_valid(u))


func _reveal_all() -> void:
	for unit in _hidden:
		if is_instance_valid(unit):
			unit.visible = true
	_hidden.clear()


# --- Passes ------------------------------------------------------------

func _build_passes() -> void:
	_sight_viewport = _make_viewport("Sight")
	_sight_material = ShaderMaterial.new()
	_sight_material.shader = preload("res://systems/sight_system/sight_visibility.gdshader")
	_sight_material.set_shader_parameter("occluders", _occluder_texture)
	_sight_material.set_shader_parameter("grid_size", Vector2(_grid))
	_sight_material.set_shader_parameter("members", _padded(PackedVector2Array()))
	_add_rect(_sight_viewport, _sight_material)

	_memory_viewport = _make_viewport("Memory")
	_memory_viewport.render_target_clear_mode = SubViewport.CLEAR_MODE_NEVER
	_memory_clear = ColorRect.new()
	_memory_clear.color = Color.BLACK
	_memory_clear.size = Vector2(_grid)
	_memory_viewport.add_child(_memory_clear)
	_memory_material = ShaderMaterial.new()
	_memory_material.shader = preload("res://systems/sight_system/sight_memory.gdshader")
	_memory_material.set_shader_parameter("sight", _sight_viewport.get_texture())
	_add_rect(_memory_viewport, _memory_material)

	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	_darken_material = ShaderMaterial.new()
	_darken_material.shader = preload("res://systems/sight_system/sight_darken.gdshader")
	_darken_material.render_priority = 100
	_darken_material.set_shader_parameter("sight", _sight_viewport.get_texture())
	_darken_material.set_shader_parameter("memory", _memory_viewport.get_texture())
	_darken_material.set_shader_parameter("grid_origin", _origin)
	_darken_material.set_shader_parameter("grid_extent", Vector2(_grid) * CELL)
	_darken_material.set_shader_parameter("occluders", _occluder_texture)
	_darken_material.set_shader_parameter("grid_size", Vector2(_grid))
	_darken_material.set_shader_parameter("floor_y", global_position.y)
	quad.material = _darken_material
	_darken = MeshInstance3D.new()
	_darken.name = "Darkness"
	_darken.mesh = quad
	_darken.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_darken.custom_aabb = AABB(Vector3(-1e5, -1e5, -1e5), Vector3(2e5, 2e5, 2e5))
	add_child(_darken)


func _make_viewport(label: String) -> SubViewport:
	var viewport := SubViewport.new()
	viewport.name = label
	viewport.size = _grid
	viewport.disable_3d = true
	viewport.transparent_bg = false
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(viewport)
	return viewport


func _add_rect(viewport: SubViewport, material: ShaderMaterial) -> void:
	var rect := ColorRect.new()
	rect.size = Vector2(_grid)
	rect.material = material
	viewport.add_child(rect)


func _apply_mode() -> void:
	if _darken == null:
		return
	_darken.visible = mode != Mode.OFF
	if mode == Mode.OFF:
		_reveal_all()
		return
	var radius := light_radius if mode == Mode.DIABLO else sight_range
	_sight_material.set_shader_parameter("radius", radius / CELL)
	_sight_material.set_shader_parameter("softness", 0.45 if mode == Mode.DIABLO else 0.04)
	match mode:
		Mode.DIABLO:
			_darken_material.set_shader_parameter("unseen_dark", 1.0)
			_darken_material.set_shader_parameter("remembered_dark", 1.0)
		Mode.NOX:
			_darken_material.set_shader_parameter("unseen_dark", 0.72)
			_darken_material.set_shader_parameter("remembered_dark", 0.72)
		Mode.FOG:
			_darken_material.set_shader_parameter("unseen_dark", 1.0)
			_darken_material.set_shader_parameter("remembered_dark", 0.5)
	_last_members = PackedVector2Array()
	_check_timer = 0.0


func _build_toast() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 100
	add_child(layer)
	_toast = Label.new()
	_toast.position = Vector2(24, 24)
	_toast.add_theme_font_size_override("font_size", 22)
	_toast.visible = false
	layer.add_child(_toast)


func _show_toast(text: String) -> void:
	_toast.text = text
	_toast.visible = true
	_toast_time = 1.5
