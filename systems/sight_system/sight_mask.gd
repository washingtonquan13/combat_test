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
## see are hidden outright, by the same LineOfSight rule that
## targeting and detection use.
##
## Doors are re-asked when they finish opening or closing, so a shut door
## blocks sight and an open one does not.
##
## The node stands on the floor: its own height is the floor's top, and
## sight is sampled EYE_HEIGHT above it. `center` and `size` give the grid's
## footprint in world XZ.
##
## Sight is 2D, so one node covers one floor. A level with floors stacked
## gives each floor its own node with `band_height` set: each then darkens
## only what stands in its band, sees only through the members standing
## there, and hides only the units standing there.
##
## Outdoors, set `darken_floor` off: nothing is baked or drawn, and the
## node only hides the units the party cannot see (as Larian's games do
## outdoors). The flat grid can't say what a hillside hides; LineOfSight
## can.
##
## Seen-before memory is saved with the area (`persistent_id`, through
## WorldManager's save_state/load_state contract), so FOG remembers a level
## across travel and load. Cells come back already faded in.
##
## While a cinematic plays, no unit is hidden: a scene's stand-ins hang
## under their units, and the director owns what is shown.
##
## The game uses OFF (BG3 has no fog of war in the world, only on its map).
## The other modes can be turned back on per area, with `mode` in the
## inspector (and `darken_floor` for the darkness):
## - OFF: nothing darkened, and only invisible units hidden.
## - DIABLO: a soft light around each member; everything else is black.
## - NOX: hard line-of-sight edges to a long range; out of sight is dimmed,
##   not black, so the layout still reads.
## - FOG: classic fog of war. Never seen is black, seen before is dimmed,
##   in sight is clear.

enum Mode { OFF, DIABLO, NOX, FOG }

const CELL := 0.25
const EYE_HEIGHT := 1.5
const MAX_MEMBERS := 8
const MAX_MOUTHS := 8
## How often units are re-checked for being in sight, in seconds.
const UNIT_CHECK := 0.1
## Seconds a cell takes to fade in when it comes into sight, or out when
## it leaves. Units still appear and vanish at once.
const FADE := 0.5
const GROUP := &"sight_masks"
## How far below the floor's top a thing still stands on it (a unit's
## origin may sit a little low; a floor's top face is at the node).
const BAND_BELOW := 0.5

@export var mode: Mode = Mode.OFF:
	set(value):
		mode = value
		if is_node_ready():
			_apply_mode()
## Darken the floor out of sight. Off for outdoor areas: units are still
## hidden, the ground is left as it is.
@export var darken_floor := true
## Set to save what the party has seen with the area. Empty = forget on
## every load. Unused with `darken_floor` off: there is nothing to remember.
@export var persistent_id: StringName = &""
@export var center := Vector2.ZERO
@export var size := Vector2(20.0, 20.0)
## DIABLO's light radius, in metres.
@export var light_radius := 9.0
## NOX and FOG's sight range, in metres.
@export var sight_range := 30.0
## How tall this node's floor is, from its top to the next floor's. 0 = no
## limit, above or below: the only floor in the level.
@export var band_height := 0.0:
	set(value):
		band_height = value
		if _darken_material != null:
			_darken_material.set_shader_parameter("band_height", value)

var _grid := Vector2i.ZERO
var _origin := Vector2.ZERO
var _cells := PackedByteArray()
var _image: Image
var _occluder_texture: ImageTexture
var _sight_viewport: SubViewport
var _sight_material: ShaderMaterial
## The two state viewports (sight_memory.gdshader), each drawn from the
## other's last frame. `_front` is the one drawn last, which the darkness reads.
var _state_viewports: Array[SubViewport] = []
var _state_materials: Array[ShaderMaterial] = []
var _front := 0
## Seen-before cells to start from, one byte per cell.
var _seed_image: Image
var _fresh := true
## A saved memory handed in by load_state before _ready, used as the seed.
var _pending_memory: Dictionary = {}
var _sight_asked := false
var _sight_drawn := false
## Seconds left in which the state still changes and must be drawn.
var _settle := 0.0
var _darken: MeshInstance3D
var _darken_material: ShaderMaterial
var _hidden: Array[Unit] = []
var _last_members := PackedVector2Array()
## Which of the members are down a pit: they light only its mouth.
var _in_pit := PackedFloat32Array()
var _mouths := PackedVector4Array() # what the darkness was last told of
var _check_timer := 0.0
var _baked := false


func _ready() -> void:
	add_to_group(GROUP)
	if not darken_floor:
		_apply_mode()
		return
	_grid = Vector2i(ceili(size.x / CELL), ceili(size.y / CELL))
	_origin = center - Vector2(_grid) * CELL * 0.5
	_cells.resize(_grid.x * _grid.y)
	_image = Image.create(_grid.x, _grid.y, false, Image.FORMAT_R8)
	_seed_image = Image.create(_grid.x, _grid.y, false, Image.FORMAT_R8)
	_restore_seed()
	_occluder_texture = ImageTexture.create_from_image(_image)
	_build_passes()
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


func _process(delta: float) -> void:
	if mode != Mode.OFF and darken_floor and _baked:
		_draw_floor(delta)
	if CinematicDirector.is_active():
		_reveal_all()
		_check_timer = 0.0
		return
	_check_timer -= delta
	if _check_timer <= 0.0:
		_check_timer = UNIT_CHECK
		_update_units()


func _draw_floor(delta: float) -> void:
	# Sight asked for last frame has drawn by now. (A state drawn in the
	# same frame as sight may read the sight before; the next one catches up.)
	_sight_drawn = _sight_drawn or _sight_asked
	var members := _member_cells()
	if members != _last_members:
		_last_members = members
		_sight_material.set_shader_parameter("members", _padded(members))
		_sight_material.set_shader_parameter("in_pit", _in_pit)
		_sight_material.set_shader_parameter("member_count", members.size())
		_sight_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
		_sight_asked = true
		_settle = FADE + 0.2
	_draw_state(delta)
	var mouths := Pit.mouths_in(get_world_3d(), get_tree(), MAX_MOUTHS)
	if mouths != _mouths:
		_mouths = mouths
		_darken_material.set_shader_parameter("mouth_count", mouths.size())
		mouths = mouths.duplicate()
		mouths.resize(MAX_MOUTHS)
		_darken_material.set_shader_parameter("mouths", mouths)


# --- The grid ----------------------------------------------------------

func _bake(rect: Rect2i) -> void:
	var space := get_world_3d().direct_space_state
	# A cell-sized box, not a point: a door leaf is thinner than a cell
	# and falls between point samples.
	var box := BoxShape3D.new()
	box.size = Vector3(CELL, 0.1, CELL)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = box
	query.collision_mask = Space.LAYERS[0] - 1 # not a pit's walls
	var y := global_position.y + EYE_HEIGHT
	# Props tagged as blocking sight, cut at eye height (SightTags).
	var blockers: Array[Rect2] = []
	for blocker in SightTags.blocker_boxes(get_tree(), get_world_3d()):
		if blocker.position.y <= y and blocker.end.y >= y:
			blockers.append(Rect2(blocker.position.x, blocker.position.z, blocker.size.x, blocker.size.z))
	for cy in range(rect.position.y, rect.end.y):
		for cx in range(rect.position.x, rect.end.x):
			var world := _origin + (Vector2(cx, cy) + Vector2(0.5, 0.5)) * CELL
			query.transform = Transform3D(Basis.IDENTITY, Vector3(world.x, y, world.y))
			var blocked := false
			for hit in space.intersect_shape(query, 8):
				if hit.collider is StaticBody3D and not SightTags.is_see_through(hit.collider):
					blocked = true
					break
			if not blocked:
				for area in blockers:
					if area.has_point(world):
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


# --- Who sees what -----------------------------------------------------

func _in_my_world(node: Node) -> bool:
	return node is Node3D and node.is_inside_tree() and (node as Node3D).get_world_3d() == get_world_3d()


## Whether a height stands on this node's floor. Whoever is in a pit is of
## the floor its mouth is in (Space.outside), whatever is under that.
func on_my_floor(y: float) -> bool:
	if band_height <= 0.0:
		return true
	var floor_y := global_position.y
	return y >= floor_y - BAND_BELOW and y < floor_y + band_height


func _member_cells() -> PackedVector2Array:
	var out := PackedVector2Array()
	_in_pit.resize(MAX_MEMBERS)
	for unit in PartyManager.members:
		if out.size() >= MAX_MEMBERS:
			break
		if _in_my_world(unit) and unit.is_alive() and on_my_floor(Space.outside(unit).y):
			var p := Space.outside(unit)
			_in_pit[out.size()] = 0.0 if Space.of(unit) == Space.WORLD else 1.0
			out.append((Vector2(p.x, p.z) - _origin) / CELL)
	return out


func _padded(cells: PackedVector2Array) -> PackedVector2Array:
	var out := cells.duplicate()
	out.resize(MAX_MEMBERS)
	return out


## Units are judged by LineOfSight.can_see, not by the grid, through the
## eyes of every member, whichever floor they stand on (floors and ceilings
## block the trace): the rule
## targeting, detection and sight-blocking clouds answer with, plus the
## designer's sight tags (SightTags), which the grid honours too. Untagged,
## a unit shown is a unit the party could shoot. The grid only paints the
## floor, so a head over a low crate can show above dark floor.
func _update_units() -> void:
	var eyes: Array[Unit] = []
	for unit in PartyManager.members:
		if _in_my_world(unit) and unit.is_alive():
			eyes.append(unit)
	var reach := light_radius * 0.85 if mode == Mode.DIABLO else sight_range
	for unit in UnitQuery.all_units(get_tree()):
		if not _in_my_world(unit) or PartyManager.is_member(unit):
			continue
		if not on_my_floor(Space.outside(unit).y):
			# Another floor's node owns it; if this one hid it before the
			# unit changed floors, let it go.
			if unit in _hidden:
				_hidden.erase(unit)
				unit.visible = true
			continue
		var seen := mode == Mode.OFF and not unit.is_invisible()
		for eye in eyes:
			# Invisible is unseen wherever it stands (Unit.is_invisible).
			if unit.is_invisible():
				break
			if seen:
				break
			if eye.distance_to(unit) <= reach and LineOfSight.can_see(eye, unit, DetectionManager.OBSTRUCTION_MASK):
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


# --- Saving memory -----------------------------------------------------

## What the party has seen, one byte per cell (255 seen), deflated.
## Empty when there is nothing to remember.
func save_state() -> Dictionary:
	if not darken_floor:
		return {}
	var seen := PackedByteArray()
	if _state_viewports.is_empty() or _fresh:
		# Not drawn yet: the seed is still the whole memory.
		if _seed_image == null:
			return _pending_memory.duplicate()
		seen = _seed_image.get_data()
	else:
		var image := _state_viewports[_front].get_texture().get_image()
		image.convert(Image.FORMAT_RGBA8)
		var rgba := image.get_data()
		seen.resize(_grid.x * _grid.y)
		for i in seen.size():
			seen[i] = 255 if rgba[i * 4 + 2] >= 128 else 0
	if not seen.has(255):
		return {}
	return {"grid": _grid, "seen": seen.compress(FileAccess.COMPRESSION_DEFLATE)}


## Called on the area's fresh instance before it enters the tree.
func load_state(state: Dictionary) -> void:
	_pending_memory = state.duplicate()


func _restore_seed() -> void:
	if _pending_memory.is_empty():
		return
	# A memory saved for a different footprint no longer lines up.
	if _pending_memory.get("grid", Vector2i.ZERO) != _grid:
		return
	var seen: PackedByteArray = (_pending_memory["seen"] as PackedByteArray).decompress(
			_grid.x * _grid.y, FileAccess.COMPRESSION_DEFLATE)
	if seen.size() == _grid.x * _grid.y:
		_seed_image.set_data(_grid.x, _grid.y, false, Image.FORMAT_R8, seen)


# --- Passes ------------------------------------------------------------

## Draws the next state from the last one while anything is still fading.
## Every cell sight touches is marked seen, frame by frame, so a member who
## keeps walking is remembered all along the way.
func _draw_state(delta: float) -> void:
	if _settle <= 0.0 and not _fresh:
		return
	_settle -= delta
	var back := 1 - _front
	var material := _state_materials[back]
	material.set_shader_parameter("fresh", _fresh)
	material.set_shader_parameter("sight_ready", _sight_drawn)
	# At least 2/255 a frame: the state is 8 bits a channel, so a smaller
	# step at a high frame rate would round to nothing and never finish.
	material.set_shader_parameter("step_amount", maxf(delta / FADE, 2.0 / 255.0))
	_state_viewports[back].render_target_update_mode = SubViewport.UPDATE_ONCE
	_darken_material.set_shader_parameter("state", _state_viewports[back].get_texture())
	_front = back
	_fresh = false


func _build_passes() -> void:
	_sight_viewport = _make_viewport("Sight")
	_sight_material = ShaderMaterial.new()
	_sight_material.shader = preload("res://systems/sight_system/sight_visibility.gdshader")
	_sight_material.set_shader_parameter("occluders", _occluder_texture)
	_sight_material.set_shader_parameter("grid_size", Vector2(_grid))
	_sight_material.set_shader_parameter("members", _padded(PackedVector2Array()))
	_add_rect(_sight_viewport, _sight_material)

	for i in 2:
		_state_viewports.append(_make_viewport("State%d" % i))
		var material := ShaderMaterial.new()
		material.shader = preload("res://systems/sight_system/sight_memory.gdshader")
		material.set_shader_parameter("sight", _sight_viewport.get_texture())
		material.set_shader_parameter("seed", ImageTexture.create_from_image(_seed_image))
		_state_materials.append(material)
		_add_rect(_state_viewports[i], material)
	for i in 2:
		_state_materials[i].set_shader_parameter("previous", _state_viewports[1 - i].get_texture())

	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	_darken_material = ShaderMaterial.new()
	_darken_material.shader = preload("res://systems/sight_system/sight_darken.gdshader")
	_darken_material.render_priority = 100
	_darken_material.set_shader_parameter("state", _state_viewports[_front].get_texture())
	_darken_material.set_shader_parameter("grid_origin", _origin)
	_darken_material.set_shader_parameter("grid_extent", Vector2(_grid) * CELL)
	_darken_material.set_shader_parameter("occluders", _occluder_texture)
	_darken_material.set_shader_parameter("grid_size", Vector2(_grid))
	_darken_material.set_shader_parameter("floor_y", global_position.y)
	_darken_material.set_shader_parameter("band_below", BAND_BELOW)
	_darken_material.set_shader_parameter("band_height", band_height)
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
	_check_timer = 0.0
	if mode == Mode.OFF:
		_reveal_all()
	if _darken == null:
		return
	_darken.visible = mode != Mode.OFF
	if mode == Mode.OFF:
		return
	var radius := light_radius if mode == Mode.DIABLO else sight_range
	_sight_material.set_shader_parameter("radius", radius / CELL)
	_sight_material.set_shader_parameter("mouth", Pit.RADIUS * 1.1 / CELL)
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
