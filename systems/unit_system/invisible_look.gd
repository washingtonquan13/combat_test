class_name InvisibleLook
extends RefCounted
## How an invisible party member looks to the player (BG3's see-through
## shimmer): every MeshInstance3D under its CharacterModel but the foot
## ring is made see-through (GeometryInstance3D.transparency, TRANSPARENCY)
## and wears invisible_shimmer.gdshader as its material_overlay. Owner: the
## unit system; Unit.refresh_invisible_look switches it, on for a party
## member while Unit.is_invisible(), from InvisibleBehavior. Anyone else
## invisible is never drawn to the party at all (SightMask), so it needs no
## look.
##
## Non-destructive, as XRaySilhouettes is: a mesh's own transparency is
## kept in a meta and given back, and the overlay is only cleared if it is
## still ours. Ours wins over the x-ray silhouette (XRaySilhouettes leaves
## someone else's overlay alone and paints again once ours is off). A mesh
## added while it shows (a weapon drawn, CCLook.wear) gets it as it enters
## the tree. A copy of the body (StandIn) keeps the look as it was
## copied, which needs no driving: the shimmer moves by itself.

const SHADER: Shader = preload("res://assets/characters/shaders/invisible_shimmer.gdshader")
## How see-through the body is (0 opaque, 1 gone).
const TRANSPARENCY: float = 0.6
const OWN_META: StringName = &"invisible_look_own_transparency"

static var _material: ShaderMaterial

var _model: Node3D
var _skip: MeshInstance3D
var _shown: Array[MeshInstance3D] = []


func _init(model: Node3D, skip: MeshInstance3D) -> void:
	_model = model
	_skip = skip


func is_shown() -> bool:
	return not _shown.is_empty()


func show(on: bool) -> void:
	if not is_instance_valid(_model):
		return
	var tree := _model.get_tree()
	var watching: bool = tree != null and tree.node_added.is_connected(_on_node_added)
	if on:
		for node in _model.find_children("*", "MeshInstance3D", true, false):
			_wear(node as MeshInstance3D)
		if tree and not watching:
			tree.node_added.connect(_on_node_added)
	else:
		for mesh in _shown:
			if is_instance_valid(mesh):
				_take_off(mesh)
		_shown.clear()
		if watching:
			tree.node_added.disconnect(_on_node_added)


static func material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = SHADER
	return _material


func _on_node_added(node: Node) -> void:
	if node is MeshInstance3D and is_instance_valid(_model) and _model.is_ancestor_of(node):
		_wear.call_deferred(node)


func _wear(mesh: MeshInstance3D) -> void:
	if not is_instance_valid(mesh) or mesh == _skip or _shown.has(mesh):
		return
	if not mesh.has_meta(OWN_META):
		mesh.set_meta(OWN_META, mesh.transparency)
	mesh.transparency = maxf(mesh.transparency, TRANSPARENCY)
	mesh.material_overlay = material()
	_shown.append(mesh)


static func _take_off(mesh: MeshInstance3D) -> void:
	if mesh.has_meta(OWN_META):
		mesh.transparency = mesh.get_meta(OWN_META)
		mesh.remove_meta(OWN_META)
	if _is_ours(mesh.material_overlay):
		mesh.material_overlay = null


static func _is_ours(overlay: Material) -> bool:
	return overlay != null and overlay == _material
