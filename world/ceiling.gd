@tool
class_name Ceiling
extends Area3D
## A greybox ceiling: one exported size drives the BoxMesh and the
## BoxShape3D, as ProtoBlock does for floors and walls. It is in
## WallCutaway.GROUP, and fades while the party is under it or under any other
## ceiling of the area.
##
## It is an Area3D, not a StaticBody3D, on purpose:
## - NavigationGrid bakes static bodies only (navigation_grid.cpp), and it
##   turns any open cell the outside can't reach solid (the seal, see
##   navigation_authoring.md). A room with walls, a ceiling and a shut door
##   would be all sealed cells and nobody could walk in it.
## - Nothing stands on it, and the camera's sweeps, its ceiling probes and
##   the mouse ray (bodies only) never meet it, and it is not
##   input_ray_pickable, so it never pulls the
##   camera in or catches a click.
## The cutaway's box query does take areas (WallCutaway.setup), which is
## how it finds this.
##
## Limits: it stops nothing. A flier rises through it, a lobbed arc passes
## it, and line of sight ignores it. Fine for rooms the party walks in; a
## room with a flier or an arc over the walls needs a real roof.

## Physics layer the ceiling sits on: no mask uses it, so no body, ray or
## area meets it except the cutaway's all-layer query.
const LAYER: int = 1 << 22

@export var size: Vector3 = Vector3(4, 0.2, 4):
	set(value):
		size = value
		_sync_shapes()

@onready var _mesh_instance: MeshInstance3D = $MeshInstance3D
@onready var _collision_shape: CollisionShape3D = $CollisionShape3D


func _ready() -> void:
	_sync_shapes()


## Whether a point is under this ceiling, however far down.
func is_over(point: Vector3) -> bool:
	var at := to_local(point)
	return at.y < 0.0 and absf(at.x) <= size.x * 0.5 and absf(at.z) <= size.z * 0.5


func _sync_shapes() -> void:
	if not is_node_ready():
		return
	var mesh: BoxMesh = _mesh_instance.mesh
	if mesh:
		mesh.size = size
	var shape: BoxShape3D = _collision_shape.shape
	if shape:
		shape.size = size
