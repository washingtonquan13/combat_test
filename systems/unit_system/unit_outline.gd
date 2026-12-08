class_name UnitOutline
extends RefCounted
## The area-target outline of one body (owner: the unit system; driven by
## UnitSelection.update_highlight: lit only while an armed area ability
## would catch the unit; hover and selection are the ring alone), and the
## marking every screen-space outline goes through (PropDrag's ghost too).
##
## The outline is drawn on the screen, not by the mesh: a lit mesh joins
## MASK_BIT, a layer only ScreenOutlines' mask camera sees, and gets the
## mask pass (outline_mask.gdshader) appended to the end of each surface
## material's next_pass chain, once, with its colour as the per-instance
## parameter outline_color. The mask camera draws the lit meshes' covered
## pixels; ScreenOutlines' composite draws the line round them. Shared
## materials are fine: another mesh drawing the same material keeps
## alpha 0, which the pass draws as nothing, and draws nothing for any
## other camera at all.
##
## What it outlines: every MeshInstance3D under the CharacterModel, so the
## body, what it wears and what it holds, but not the ring (highlight_mesh)
## nor the parts inside or flat on the head (INSIDE_THE_HEAD, by words in
## their mesh or material names). A mesh put on while the outline shows
## (a weapon drawn, CCLook.wear) is caught as it enters the tree.

const PASS := preload("res://assets/characters/shaders/outline_pass.tres")
const SOLID_PASS := preload("res://assets/characters/shaders/outline_pass_solid.tres")
const PARAMETER := &"outline_color"
const INSIDE_THE_HEAD: Array[String] = ["eyebrow", "eyelash", "groom", "high-poly", "hair_shell", "teeth", "tongue"]
## The layer of a lit mesh: layer 21, above the 20 an editor's layer masks
## (cameras, decals) hold, so no camera, decal or light but the mask
## camera reacts to it. outline_mask.gdshader's MASK_BIT.
const MASK_BIT: int = 1 << 20
## How many outline colours can show at once (the shaders' palette).
const PALETTE_SIZE: int = 8

## Every outline colour shown since start, by slot (the shaders' palette).
static var palette: Array[Color] = []
## instance_id -> MeshInstance3D: every mesh lit now, by anyone.
static var _marked: Dictionary = {}

var _model: Node3D
var _skip: MeshInstance3D
var _color := Color(0, 0, 0, 0)
var _lit: Array[MeshInstance3D] = []


func _init(model: Node3D, skip: MeshInstance3D) -> void:
	_model = model
	_skip = skip


## Shows the outline in `color` (alpha 0 hides it).
func lit(color: Color) -> void:
	if not is_instance_valid(_model):
		return
	_color = color
	var tree := _model.get_tree()
	var watching: bool = tree != null and tree.node_added.is_connected(_on_node_added)
	if color.a > 0.0:
		for node in _model.find_children("*", "MeshInstance3D", true, false):
			_light(node as MeshInstance3D)
		if tree and not watching:
			tree.node_added.connect(_on_node_added)
	else:
		for mesh in _lit:
			if is_instance_valid(mesh):
				unmark(mesh)
		_lit.clear()
		if watching:
			tree.node_added.disconnect(_on_node_added)


## Hides every outline on `model`, and on a copy of one: a duplicate takes
## its meshes' layers and instance parameters with it (StandIn).
static func clear(model: Node) -> void:
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if mesh.get_instance_shader_parameter(PARAMETER) != null or mesh.layers & MASK_BIT:
			unmark(mesh)


## Whether `mesh` can be outlined covered whole (mark's `solid`): nothing
## it draws with cuts holes in it. True for a plain opaque prop; false for
## hair cards, alpha-scissored cloth and anything with a shader of its own,
## which need the body pass to leave their clear parts out.
static func covers_whole(mesh: MeshInstance3D) -> bool:
	if not is_instance_valid(mesh) or mesh.mesh == null or mesh.skin != null:
		return false
	for i in mesh.mesh.get_surface_count():
		var material := mesh.get_active_material(i) as BaseMaterial3D
		if material == null or material.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
			return false
	return true


## Outlines `mesh` in `color` on the screen. `solid`: the mesh is covered
## whole (outline_mask_solid.gdshader), for a prop (covers_whole) or one
## that writes no depth (a see-through ghost); otherwise only where its own
## surface is the nearest (outline_mask.gdshader), which a body needs and
## a static prop comes out patchy with.
static func mark(mesh: MeshInstance3D, color: Color, solid: bool = false) -> bool:
	if not is_instance_valid(mesh) or mesh.mesh == null:
		return false
	var any: bool = false
	var pass_material: Material = SOLID_PASS if solid else PASS
	for i in mesh.mesh.get_surface_count():
		if not solid and _inside_the_head(mesh.mesh.surface_get_material(i)):
			continue
		var material: Material = mesh.get_active_material(i)
		if material == null:
			continue
		_append(material, pass_material)
		any = true
	if not any:
		return false
	_slot(color)
	mesh.set_instance_shader_parameter(PARAMETER, color)
	mesh.layers |= MASK_BIT
	_marked[mesh.get_instance_id()] = mesh
	return true


## Takes `mesh`'s outline off.
static func unmark(mesh: MeshInstance3D) -> void:
	mesh.set_instance_shader_parameter(PARAMETER, Color(0, 0, 0, 0))
	mesh.layers &= ~MASK_BIT
	_marked.erase(mesh.get_instance_id())


## Whether `mesh` shows an outline now, put on by anyone.
static func is_marked(mesh: MeshInstance3D) -> bool:
	return _marked.has(mesh.get_instance_id())


## Whether any mesh in `world` shows an outline now (ScreenOutlines draws
## only then). Forgets freed meshes.
static func any_shown(world: World3D) -> bool:
	for id in _marked.keys():
		# Untyped until known alive: a freed object can't go in a typed var.
		var marked = _marked[id]
		if not is_instance_valid(marked):
			_marked.erase(id)
			continue
		var mesh: MeshInstance3D = marked
		if mesh.is_visible_in_tree() and mesh.get_world_3d() == world:
			return true
	return false


## The palette slot of `color`, added if new. Past PALETTE_SIZE colours
## the last slot is reused (and warned of): nothing shows that many.
static func _slot(color: Color) -> int:
	var at: int = palette.find(color)
	if at >= 0:
		return at
	if palette.size() >= PALETTE_SIZE:
		push_warning("unit_outline.gd: more than %d outline colours; %s draws as %s." % [PALETTE_SIZE, color, palette[-1]])
		return PALETTE_SIZE - 1
	palette.append(color)
	var colors := PackedColorArray(palette)
	colors.resize(PALETTE_SIZE)
	for pass_material: ShaderMaterial in [PASS, SOLID_PASS]:
		pass_material.set_shader_parameter("palette", colors)
	return palette.size() - 1


func _on_node_added(node: Node) -> void:
	if node is MeshInstance3D and is_instance_valid(_model) and _model.is_ancestor_of(node):
		# Its surfaces' materials may still be set by whoever added it.
		_light.call_deferred(node)


func _light(mesh: MeshInstance3D) -> void:
	if not is_instance_valid(mesh) or mesh == _skip or _color.a <= 0.0:
		return
	if mark(mesh, _color) and not _lit.has(mesh):
		_lit.append(mesh)


static func _inside_the_head(imported: Material) -> bool:
	if imported == null:
		return false
	var part: String = imported.resource_name.get_extension()
	return INSIDE_THE_HEAD.any(func(word: String) -> bool: return word in part)


static func _append(material: Material, pass_material: Material) -> void:
	var last: Material = material
	while last.next_pass:
		if last.next_pass == pass_material:
			return
		last = last.next_pass
	last.next_pass = pass_material
