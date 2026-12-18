extends Node3D
## LAB ONLY: the water orb cast on a loop at a ground point near the bolt
## lab's stone pillar (same world). Open water_orb_lab.tscn.

const BoltLab := preload("res://tools/water_lab/water_bolt/water_bolt_lab.gd")
const WaterOrb := preload("res://scenes/vfx/water_orb/water_orb.gd")
const TARGET := Vector3(7.5, 0.0, 0.1)      # ground, 1.5 m short of the pillar face
const WALL_POINT := Vector3(9.0, 0.0, 0.1)  # base of the pillar face
const WALL_NORMAL := Vector3(-1, 0, 0)
const CYCLE_LEN := 5.5

var _t := 0.0


static func cast_one(stage: Node) -> Node3D:
	return WaterOrb.cast(stage, TARGET, WALL_POINT, WALL_NORMAL)


func _ready() -> void:
	BoltLab.build_world(self)
	BoltLab.make_camera(self).current = true
	cast_one(self)


func _process(delta: float) -> void:
	_t += delta
	if _t >= CYCLE_LEN:
		_t -= CYCLE_LEN
		cast_one(self)


## Close camera on the impact area (sees the end of the flight too).
static func make_impact_camera(root: Node) -> Camera3D:
	var cam := Camera3D.new()
	cam.fov = 50.0
	root.add_child(cam)
	cam.look_at_from_position(Vector3(4.2, 3.6, 6.8), Vector3(7.6, 0.8, 0.0))
	return cam


## Close camera on the target area that also sees the orb forming overhead.
static func make_form_camera(root: Node) -> Camera3D:
	var cam := Camera3D.new()
	cam.fov = 55.0
	root.add_child(cam)
	cam.look_at_from_position(Vector3(4.0, 2.4, 6.6), Vector3(7.5, 2.4, 0.1))
	return cam
