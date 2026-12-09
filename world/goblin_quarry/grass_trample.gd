extends Node3D
## Tells the grass blades where bodies are, so they bend out of the way.
##
## Sits on the quarry's Grass node (the bake puts it there). Every frame it
## gives the nearest level of blades (quarry_blades.gdshader, `trample`) up to
## MAX points: one under each living unit on the ground, and a fading trail of
## the spots it lately left, so grass stays pressed for a moment behind a
## walker. Only the nearest level bends: beyond it a blade is a pixel wide.

const MAX := 16
## A unit leaves a trail point each time it has gone this far (m).
const STEP := 0.3
## How long a trail point takes to spring back (s).
const RECOVER := 2.5

var _material: ShaderMaterial
## Trail points: [where, when left (s)].
var _trail: Array = []
## Unit instance id -> where it last left a trail point.
var _last := {}
var _clock := 0.0


func _ready() -> void:
	for c in get_children():
		if c is MultiMeshInstance3D and String(c.name).begins_with("Blades_L0_"):
			_material = (c as MultiMeshInstance3D).multimesh.mesh.surface_get_material(0)
			break
	set_process(_material != null)


func _process(delta: float) -> void:
	_clock += delta
	var points: Array[Vector4] = []
	for u in get_tree().get_nodes_in_group("units"):
		var unit := u as Node3D
		if unit == null or not unit.is_visible_in_tree() or not unit.is_alive() or unit.is_flying():
			continue
		var at := unit.global_position
		points.append(Vector4(at.x, at.y, at.z, 1.0))
		var id := unit.get_instance_id()
		var last: Vector3 = _last.get(id, at)
		if not _last.has(id):
			_last[id] = at
		elif last.distance_to(at) >= STEP:
			_trail.append([last, _clock])
			_last[id] = at
	while not _trail.is_empty() and _clock - _trail[0][1] >= RECOVER:
		_trail.pop_front()
	for t in _trail:
		var p: Vector3 = t[0]
		points.append(Vector4(p.x, p.y, p.z, 1.0 - (_clock - t[1]) / RECOVER))
	if points.size() > MAX:
		# More than fit: keep the ones nearest the camera.
		var cam := get_viewport().get_camera_3d()
		var eye := cam.global_position if cam else Vector3.ZERO
		points.sort_custom(func(a: Vector4, b: Vector4) -> bool:
			return Vector3(a.x, a.y, a.z).distance_squared_to(eye) < Vector3(b.x, b.y, b.z).distance_squared_to(eye))
		points.resize(MAX)
	_material.set_shader_parameter("trample_count", points.size())
	if not points.is_empty():
		points.resize(MAX)
		_material.set_shader_parameter("trample", points)
