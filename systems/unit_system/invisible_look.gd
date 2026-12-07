class_name InvisibleLook
extends RefCounted
## How an invisible party member looks to the player (BG3's see-through
## shimmer): every surface of every MeshInstance3D under its CharacterModel
## but the foot ring wears invisible_shimmer.gdshader in place of its own
## material: only the outermost layer shows, as the world behind it, faintly
## dark, its edges drawn as bright white lines. Shown by a cast (flash), it
## first floods the body white for FLASH_TIME, fading to the lines; shown
## again on a load it doesn't. Owner: the unit system;
## Unit.refresh_invisible_look switches it, on for a party member while
## Unit.is_invisible(), from InvisibleBehavior. Anyone else invisible is
## never drawn to the party at all (SightMask), so it needs no look.
##
## A surface that cuts holes (hair cards, cut-out cloth) gets its own copy
## carrying its alpha texture, so the holes stay holes (hair cut at
## HAIR_CUTOFF); the body skin's copy keeps its hide mask, so skin under
## worn gear (feet in boots) stays hidden; a film over the eyes
## (eye occlusion, tear line) and the hair's soft-edge pass are not drawn.
##
## Non-destructive: a mesh's own surface overrides (and material_override)
## are kept in a meta and given back. The x-ray silhouette still paints its
## overlay over the body behind walls. A mesh added while it shows (a
## weapon drawn, CCLook.wear) gets it as it enters the tree. A copy of the
## body (StandIn) keeps the look as it was copied.

const SHADER: Shader = preload("res://assets/characters/shaders/invisible_shimmer.gdshader")
## How long the cast's white flash takes to fade to the lines.
const FLASH_TIME: float = 0.6
const FLASH_PARAM: StringName = &"flash"
const OWN_META: StringName = &"invisible_look_own"
## Surfaces whose shaders are films or soft-edge passes: not drawn.
const HIDDEN_SHADERS: Array[String] = ["cc_eye_occlusion", "cc_tearline", "cc_hair_fringe"]
## Hair is cut far lower than its own core pass cuts it: the soft-edge pass
## that draws the strand ends isn't drawn here, so the core alone must keep
## the hair's full shape.
const HAIR_CUTOFF: float = 0.08
const R := Vector4(1, 0, 0, 0)
const A := Vector4(0, 0, 0, 1)

## The shared, solid material; and the per-surface copies, by
## [texture, channel, cutoff, hidden, hide_mask].
static var _material: ShaderMaterial
static var _copies: Dictionary = {}

var _model: Node3D
var _skip: MeshInstance3D
var _shown: Array[MeshInstance3D] = []


func _init(model: Node3D, skip: MeshInstance3D) -> void:
	_model = model
	_skip = skip


func is_shown() -> bool:
	return not _shown.is_empty()


## flash: the status was just cast, so the body flashes white first.
func show(on: bool, flash: bool = false) -> void:
	if not is_instance_valid(_model):
		return
	var tree := _model.get_tree()
	var watching: bool = tree != null and tree.node_added.is_connected(_on_node_added)
	if on:
		for node in _model.find_children("*", "MeshInstance3D", true, false):
			_wear(node as MeshInstance3D)
		if tree and not watching:
			tree.node_added.connect(_on_node_added)
		if flash:
			_flash()
	else:
		for mesh in _shown:
			if is_instance_valid(mesh):
				_take_off(mesh)
		_shown.clear()
		if watching:
			tree.node_added.disconnect(_on_node_added)


## The solid version of the look, the one most surfaces wear.
static func material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = SHADER
	return _material


## Whether mesh wears the look (its first surface drawn with it).
static func is_worn(mesh: MeshInstance3D) -> bool:
	return mesh.get_surface_override_material_count() > 0 and _is_ours(mesh.get_active_material(0))


func _on_node_added(node: Node) -> void:
	if node is MeshInstance3D and is_instance_valid(_model) and _model.is_ancestor_of(node):
		_wear.call_deferred(node)


func _wear(mesh: MeshInstance3D) -> void:
	if not is_instance_valid(mesh) or mesh == _skip or _shown.has(mesh) or mesh.mesh == null:
		return
	if not mesh.has_meta(OWN_META):
		var own: Array = [mesh.material_override]
		for i in mesh.get_surface_override_material_count():
			own.append(mesh.get_surface_override_material(i))
		mesh.set_meta(OWN_META, own)
	for i in mesh.get_surface_override_material_count():
		mesh.set_surface_override_material(i, _for(mesh.get_active_material(i)))
	mesh.material_override = null
	_shown.append(mesh)


## The look for a surface whose own material is source.
static func _for(source: Material) -> ShaderMaterial:
	if _is_ours(source):
		return source as ShaderMaterial
	var tex: Texture2D = null
	var channel := A
	var cutoff := 0.0
	var hidden := false
	var hide_mask := false
	if source is BaseMaterial3D:
		var base := source as BaseMaterial3D
		if base.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
			tex = base.albedo_texture
			cutoff = base.alpha_scissor_threshold if base.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR else 0.5
			hidden = tex == null and base.albedo_color.a < cutoff
	elif source is ShaderMaterial and (source as ShaderMaterial).shader:
		var shader_material := source as ShaderMaterial
		var path := shader_material.shader.resource_path.get_file().get_basename()
		hidden = path in HIDDEN_SHADERS
		hide_mask = path == "cc_skin"
		var opacity = shader_material.get_shader_parameter(&"opacity_map")
		var strands = shader_material.get_shader_parameter(&"strands")
		if opacity is Texture2D:
			tex = opacity
			channel = R
			cutoff = HAIR_CUTOFF
		elif strands is Texture2D:
			tex = strands
			cutoff = HAIR_CUTOFF
	if tex == null and not hidden and not hide_mask:
		return material()
	var key := [tex, channel, cutoff, hidden, hide_mask]
	if not _copies.has(key):
		var copy := material().duplicate() as ShaderMaterial
		copy.set_shader_parameter(&"alpha_tex", tex)
		copy.set_shader_parameter(&"alpha_channel", channel)
		copy.set_shader_parameter(&"cutoff", cutoff if tex else 0.0)
		copy.set_shader_parameter(&"hidden", hidden)
		copy.set_shader_parameter(&"hide_mask", hide_mask)
		_copies[key] = copy
	return _copies[key]


func _flash() -> void:
	var tween := _model.create_tween()
	tween.tween_method(_set_flash, 1.0, 0.0, FLASH_TIME).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)


func _set_flash(value: float) -> void:
	for mesh in _shown:
		if is_instance_valid(mesh):
			mesh.set_instance_shader_parameter(FLASH_PARAM, value)


static func _take_off(mesh: MeshInstance3D) -> void:
	if not mesh.has_meta(OWN_META):
		return
	var own: Array = mesh.get_meta(OWN_META)
	mesh.remove_meta(OWN_META)
	mesh.set_instance_shader_parameter(FLASH_PARAM, 0.0)
	for i in mesh.get_surface_override_material_count():
		if _is_ours(mesh.get_surface_override_material(i)):
			mesh.set_surface_override_material(i, own[i + 1] if i + 1 < own.size() else null)
	if mesh.material_override == null:
		mesh.material_override = own[0]


static func _is_ours(material: Material) -> bool:
	return material is ShaderMaterial and (material as ShaderMaterial).shader == SHADER
