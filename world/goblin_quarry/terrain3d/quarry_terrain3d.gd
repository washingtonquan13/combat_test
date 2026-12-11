extends Terrain3D
## The quarry's ground. Terrain3D centres its mesh on a camera it looks for
## only when it has none, so at load it takes whichever camera is current then
## (a cutscene's, before the game camera is made current) and keeps it, and with
## none at all (headless tests) it logs an error and stops. This hands it the
## camera the viewport draws with whenever that changes, and until there is one
## a stand-in that is never current, at the terrain's origin.

var _stand_in: Camera3D


func _enter_tree() -> void:
	if get_camera() == null and get_viewport().get_camera_3d() == null:
		if _stand_in == null:
			_stand_in = Camera3D.new()
			add_child(_stand_in, false, Node.INTERNAL_MODE_BACK)
		set_camera(_stand_in)


func _process(_delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam != null and cam != get_camera():
		set_camera(cam)
