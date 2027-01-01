## Contact shadows by AMD's CACAO (addons/cacao) in place of Godot's SSAO, for
## the camera on screen, whichever that is. Each area's Environment says whether
## it has any, and how wide and strong.
extends Node

const EFFECT := "res://addons/cacao/cacao_effect.gd"

var _effect: CompositorEffect = null
var _camera: Camera3D = null


func _ready() -> void:
	_effect = load(EFFECT).new()


func _exit_tree() -> void:
	_effect.switch_off()


func _process(_delta: float) -> void:
	var camera := WorldManager.focused_camera()
	if camera and not _wants_them(camera):
		camera = null
	if camera == _camera:
		return
	_camera = camera
	if camera:
		_effect.switch_on(camera)
	else:
		_effect.switch_off()


func _wants_them(camera: Camera3D) -> bool:
	var env := camera.environment if camera.environment else camera.get_world_3d().environment
	return env != null and env.ssao_enabled
