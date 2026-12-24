class_name WindZone
extends Node3D
## Wind over an area, or over a box of it. An area without one is still
## air. Several add up.

const Painting := preload("res://world/sky/sky_painting.gd")

## Mean speed in metres a second: 3 a breeze, 8 fresh, 14 a storm.
@export_range(0.0, 30.0, 0.1) var speed := 3.0
## How far gusts and lulls swing the speed either way, as a share of it.
@export_range(0.0, 1.0, 0.01) var gusts := 0.6
## The painted sky whose clouds this wind carries: it then blows their way.
## Without one it blows along this node's -Z.
@export var clouds: Painting
## The box it blows in, centred here. Zero is everywhere in this world.
@export var size := Vector3.ZERO

var _noise := FastNoiseLite.new()


func _init() -> void:
	_noise.frequency = 1.0


func _enter_tree() -> void:
	Wind._enter(self)


func _exit_tree() -> void:
	Wind._leave(self)


func blows(place: Vector3, time: float) -> Vector3:
	if speed <= 0.0 or not is_visible_in_tree():
		return Vector3.ZERO
	if size != Vector3.ZERO and not AABB(-size * 0.5, size).has_point(to_local(place)):
		return Vector3.ZERO
	var along := heading()
	# A gust is a stretch of faster air: it passes one place after another.
	var behind := time - place.dot(along) / maxf(speed, 1.0)
	var gust := _noise.get_noise_1d(behind * 0.35) * 1.6 + _noise.get_noise_1d(behind * 1.3 + 70.0) * 0.6
	var veer := _noise.get_noise_1d(behind * 0.25 + 300.0) * 0.6
	return along.rotated(Vector3.UP, veer) * speed * maxf(0.0, 1.0 + gusts * clampf(gust, -1.0, 1.3))


## Where it blows to.
func heading() -> Vector3:
	if clouds:
		# As the cloud shadows slide (cloud_shadow_map.gd).
		var to := deg_to_rad(clouds.wind_to_deg)
		return Vector3(sin(to), 0.0, cos(to))
	return -global_basis.z.normalized()
