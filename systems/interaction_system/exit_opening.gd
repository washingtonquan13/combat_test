class_name ExitOpening
extends MeshInstance3D
## The shape of a way out: the hole itself (a doorway, a cave mouth, the
## end of a road), which has no mesh of its own to outline. A direct child
## of the thing that carries the travel verb, beside its AreaExit.
##
## Never drawn. It is on no layer until something outlines it
## (UnitOutline.mark: ExitHover, InteractableHighlight), and then only on
## the outline mask's. The thing's own meshes aren't outlined when it has
## one of these (InteractableHighlight._meshes).
##
## Place it at the front of the frame it stands in, not deep in the hole:
## the line falls just outside the shape, and a frame nearer the camera
## than the shape would hide it.

## The opening's corners in order round it, in metres: x along, y up.
@export var corners: PackedVector2Array = []:
	set(value):
		corners = value
		_build()


func _init() -> void:
	layers = 0
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


static func find_on(node: Node) -> ExitOpening:
	for child in node.get_children():
		if child is ExitOpening:
			return child
	return null


## Whether any verb `node` offers `actor` now takes the party elsewhere.
static func leads_away(node: Node, actor: Unit) -> bool:
	if actor == null or not node.has_method(&"get_interactions"):
		return false
	for option: InteractionOption in node.call(&"get_interactions", actor):
		if option is TravelInteraction or option is ElevatorInteraction:
			return true
	return false


func _build() -> void:
	mesh = null
	var triangles := Geometry2D.triangulate_polygon(corners)
	if triangles.is_empty():
		if not corners.is_empty():
			push_warning("%s: its corners make no shape." % name)
		return
	var points := PackedVector3Array()
	for corner in corners:
		points.append(Vector3(corner.x, corner.y, 0.0))
	take_shape(points, triangles)


## A shape that isn't flat, in place of the corners' (CliffMouth's, which
## lies on the cliff).
func take_shape(points: PackedVector3Array, triangles: PackedInt32Array) -> void:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_INDEX] = triangles
	var shape := ArrayMesh.new()
	shape.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	# Its own material, for the outline's mask pass to hang on.
	var clear := StandardMaterial3D.new()
	clear.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	clear.albedo_color = Color(0, 0, 0, 0)
	clear.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shape.surface_set_material(0, clear)
	mesh = shape
