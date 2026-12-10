class_name ThrowTrail
extends MeshInstance3D
## A faint ribbon behind a thrown thing (ThrowSpin.trail_width): the last
## LIFE seconds of where `follow` has been, drawn as a strip turned to the
## camera that thins and fades toward its tail. Lives in world space beside
## the flight, so it stays put while the thing turns. finish() lets it fade
## out and free itself once the flight is over.

## How long a piece of the ribbon lasts, seconds.
const LIFE: float = 0.22

var follow: Node3D
var width: float = 0.04
var color: Color = Color(1, 1, 1, 0.2)

var _points: Array = []   # [position, time]
var _clock: float = 0.0
var _done: bool = false
var _strip: ImmediateMesh


static func behind(node: Node3D, spin: ThrowSpin) -> ThrowTrail:
	var marker := Node3D.new()
	marker.name = "TrailFrom"
	node.add_child(marker)
	marker.position = Vector3.UP * spin.trail_from
	var trail := ThrowTrail.new()
	trail.follow = marker
	trail.width = spin.trail_width
	trail.color = spin.trail_color
	WorldManager.world_of(node).add_child(trail)
	return trail


func _ready() -> void:
	top_level = true
	global_transform = Transform3D.IDENTITY
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_strip = ImmediateMesh.new()
	mesh = _strip
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.vertex_color_use_as_albedo = true
	material.no_depth_test = false
	material_override = material


## The flight is over: the ribbon fades from its head and goes.
func finish() -> void:
	_done = true


func _process(delta: float) -> void:
	_clock += delta
	if not _done and is_instance_valid(follow) and follow.is_inside_tree():
		_points.append([follow.global_position, _clock])
	while not _points.is_empty() and _clock - _points[0][1] > LIFE:
		_points.pop_front()
	if _done and _points.is_empty():
		queue_free()
		return
	_rebuild()


func _rebuild() -> void:
	_strip.clear_surfaces()
	if _points.size() < 2:
		return
	var camera: Camera3D = get_viewport().get_camera_3d()
	var eye: Vector3 = camera.global_position if camera else Vector3.UP * 100.0
	_strip.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in _points.size():
		var p: Vector3 = _points[i][0]
		var along: Vector3 = (_points[mini(i + 1, _points.size() - 1)][0] - _points[maxi(i - 1, 0)][0])
		var side: Vector3 = along.cross(eye - p)
		side = side.normalized() if side.length() > 0.00001 else Vector3.RIGHT
		var fresh: float = 1.0 - clampf((_clock - _points[i][1]) / LIFE, 0.0, 1.0)
		var shade := Color(color, color.a * fresh * fresh)
		var half: float = width * 0.5 * fresh
		_strip.surface_set_color(shade)
		_strip.surface_add_vertex(p + side * half)
		_strip.surface_set_color(shade)
		_strip.surface_add_vertex(p - side * half)
	_strip.surface_end()
