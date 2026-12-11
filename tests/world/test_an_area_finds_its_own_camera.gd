extends AiTestCase
## GameArea.get_tactical_camera() with no export set takes the first
## Camera3D under the area, but never one inside a nested viewport: that
## camera renders the nested viewport, not the world. Terrain3D's picking
## camera (Terrain3D/MouseViewport/MouseCamera) sits ahead of the quarry's
## CRPGCamera, and picking it left the view on the parked cinematic camera,
## facing the horizon, after every load.


func run() -> void:
	var area := GameArea.new()
	var terrain := Node3D.new()
	var picking := SubViewport.new()
	var picking_camera := Camera3D.new()
	picking.add_child(picking_camera)
	terrain.add_child(picking)
	area.add_child(terrain)
	var world_camera := Camera3D.new()
	area.add_child(world_camera)

	check("the area's camera is the one that renders the world",
		area.get_tactical_camera() == world_camera)
	area.free()
