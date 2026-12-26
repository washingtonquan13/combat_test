extends Node
## Moves the feathers on a body or a wing (feathers.gdshader, wing_feathers.gdshader): tells the shader how the air blows
## and how each part of the body under the feathers moves. Sits under the skeleton that carries the feathers. The feathers
## trail a moving limb, throw forward when it stops, and ruffle in the wind (Wind, as the hair).

## The feathered meshes, all on the parent skeleton. Each gets a material of its own here, so that no two bodies share one.
@export var feathered: Array[MeshInstance3D] = []
## The parts the feathers hang on, each a line between two joints; exactly 7, as the shader has room for.
@export var parts: Array = [["Hips", "Spine"], ["Spine", "UpperChest"], ["UpperChest", "Neck"], ["LeftUpperLeg", "LeftLowerLeg"],
		["LeftLowerLeg", "LeftFoot"], ["RightUpperLeg", "RightLowerLeg"], ["RightLowerLeg", "RightFoot"]]
## Seconds over which movement is evened out, and how far behind a feather's own weight lets it trail.
const EVEN := 0.035
const TRAIL := 0.13
## What a change of speed counts for against the speed itself: feathers are light, but they are not weightless.
const WEIGHT := 2.2
## A body does not move this fast by itself: it was put somewhere else.
const JUMP := 25.0
const SEEN := 25.0

var body: Skeleton3D

var _coats: Array[ShaderMaterial] = []
var _from := PackedInt32Array()
var _to := PackedInt32Array()
var _last: Array[Transform3D] = []
var _move := PackedVector3Array()
var _spin := PackedVector3Array()
var _move_late := PackedVector3Array()
var _spin_late := PackedVector3Array()
var _wind := Vector3.ZERO
var _beat := 0.0


func _ready() -> void:
	body = get_parent()
	for mesh in feathered:
		var own: ShaderMaterial = mesh.get_active_material(0).duplicate()
		mesh.set_surface_override_material(0, own)
		_coats.append(own)
	for part: Array in parts:
		_from.append(body.find_bone(part[0]))
		_to.append(body.find_bone(part[1]))
	for list: PackedVector3Array in [_move, _spin, _move_late, _spin_late]:
		list.resize(parts.size())


func _physics_process(delta: float) -> void:
	var camera := body.get_viewport().get_camera_3d()
	if not camera or camera.global_position.distance_squared_to(body.global_position) > SEEN * SEEN:
		_last.clear()
		return
	feel(Wind.at(body.get_world_3d(), body.global_transform * body.get_bone_global_pose(_to[1]).origin), delta)


func feel(wind: Vector3, delta: float) -> void:
	var here := body.global_transform
	var turned := here.basis.orthonormalized().inverse()
	var poses: Array[Transform3D] = []
	var from := PackedVector3Array()
	var to := PackedVector3Array()
	var move := PackedVector3Array()
	var spin := PackedVector3Array()
	var even := 1.0 - exp(-delta / EVEN)
	var late := 1.0 - exp(-delta / TRAIL)
	for i in _from.size():
		var pose := body.get_bone_global_pose(_from[i])
		from.append(pose.origin)
		to.append(body.get_bone_global_pose(_to[i]).origin)
		var now := here * pose
		poses.append(now)
		var by := Vector3.ZERO
		var round_ := Vector3.ZERO
		if not _last.is_empty():
			by = (now.origin - _last[i].origin) / delta
			var q := (now.basis.orthonormalized() * _last[i].basis.orthonormalized().inverse()).get_rotation_quaternion()
			round_ = q.get_axis() * wrapf(q.get_angle(), -PI, PI) / delta if q.get_angle() > 1e-5 else Vector3.ZERO
			if by.length() > JUMP:
				by = Vector3.ZERO
				round_ = Vector3.ZERO
		_move[i] = _move[i].lerp(by, even)
		_spin[i] = _spin[i].lerp(round_, even)
		_move_late[i] = _move_late[i].lerp(_move[i], late)
		_spin_late[i] = _spin_late[i].lerp(_spin[i], late)
		move.append(turned * (_move[i] + (_move[i] - _move_late[i]) * WEIGHT))
		spin.append(turned * (_spin[i] + (_spin[i] - _spin_late[i]) * WEIGHT))
	_last = poses
	_wind = _wind.lerp(wind, 1.0 - exp(-delta / 0.05))
	# Runs on with the air, so a change of speed never makes the flutter jump.
	_beat = fposmod(_beat + delta * (1.5 + 0.9 * (_wind - _move_late[1]).length()), 1000.0 * TAU)
	for coat in _coats:
		coat.set_shader_parameter("wind", turned * _wind)
		coat.set_shader_parameter("beat", _beat)
		coat.set_shader_parameter("part_from", from)
		coat.set_shader_parameter("part_to", to)
		coat.set_shader_parameter("part_move", move)
		coat.set_shader_parameter("part_spin", spin)
