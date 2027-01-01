extends Node
## Close up, a face looks as it does from FROM metres, as through a portrait lens: the nose does not swell and the ears do not
## shrink. VitruvianBody makes one for each person. It tells every mesh on them where the head is while the camera is nearer than
## that, and portrait.gdshaderinc does the rest. Further off it costs one distance a frame.

const FROM := 1.4
## From between the eyes to the middle of the head: back and down, metres.
const BACK := 0.08
const DOWN := 0.015

var body: Skeleton3D
var eye_left: Node3D
var eye_right: Node3D
var _on := false


func _ready() -> void:
	if not eye_left or not eye_right:
		return
	var eye := (eye_left as MeshInstance3D).get_active_material(0) as ShaderMaterial if eye_left is MeshInstance3D else null
	# The HumanShaders eye, where brobpy's is not installed, knows nothing of this and would leave its socket.
	if eye_left is not MeshInstance3D or eye and eye.shader and eye.shader.code.contains("portrait_clip"):
		# After the skeleton and the camera have moved for this frame.
		RenderingServer.frame_pre_draw.connect(_tell)


func _tell() -> void:
	if not is_inside_tree():
		return
	var camera := get_viewport().get_camera_3d()
	var at := middle()
	var near := camera != null and camera.projection == Camera3D.PROJECTION_PERSPECTIVE and camera.global_position.distance_to(at) < FROM
	if not near and not _on:
		return
	_on = near
	var head := Vector4(at.x, at.y, at.z, FROM) if near else Vector4.ZERO
	# Asked anew each time: clothes and hair change.
	for part: GeometryInstance3D in body.get_parent().find_children("*", "GeometryInstance3D", true, false):
		part.set_instance_shader_parameter(&"portrait_head", head)


## The middle of the head, in the world. The eyes hang from the head's own node, which is upright and faces +Z.
func middle() -> Vector3:
	var head := eye_left.get_parent() as Node3D
	return head.global_transform * ((eye_left.position + eye_right.position) * 0.5 - Vector3(0.0, DOWN, BACK))
