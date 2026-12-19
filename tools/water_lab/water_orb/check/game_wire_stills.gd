extends Node
## LAB CHECK: Water Orb's GAME scene (scenes/vfx/water_orb/water_orb.tscn)
## spawned the way SpawnParticleStep does it (add_child, then
## global_position), in the water lab world with physics bodies added for
## the floor and pillar, so the orb finds the wall by ray and brings its own
## particle colliders. Stills around the slam (<ms>_game.png, <ms>_close.png).
##   godot.console.exe --path . --position 1960,40 --resolution 320x180 \
##       --fixed-fps 30 res://tools/water_lab/water_orb/check/game_wire_stills.tscn -- <out_dir>

const BoltLab := preload("res://tools/water_lab/water_bolt/water_bolt_lab.gd")
const Lab := preload("res://tools/water_lab/water_orb/water_orb_lab.gd")
const ORB_SCENE := preload("res://scenes/vfx/water_orb/water_orb.tscn")
const FPS := 30
const TIMES := [1.0, 1.267, 1.4, 1.467, 1.5, 1.533, 1.6, 1.7, 2.1, 3.0]
const FORM_CAM_UNTIL := 1.49


func _ready() -> void:
	var args := Array(OS.get_cmdline_user_args()).filter(func(x: String) -> bool: return not x.begins_with("--"))
	var out: String = args[0] if args.size() > 0 else "user://water_orb_game_wire"
	DirAccess.make_dir_recursive_absolute(out)
	var vp := _viewport()
	vp.own_world_3d = true
	add_child(vp)
	preload("res://tools/render_preview.gd").attach(vp)
	var stage := Node3D.new()
	vp.add_child(stage)
	BoltLab.build_world(stage)
	_physics_box(stage, Vector3(40, 2, 40), Vector3(0, -1, 0))
	_physics_box(stage, BoltLab.PILLAR_SIZE, BoltLab.PILLAR_POS)
	BoltLab.make_camera(stage).current = true
	var vp2 := _viewport()
	add_child(vp2)
	vp2.world_3d = vp.find_world_3d()
	var close := Lab.make_impact_camera(vp2)
	close.current = true
	var impact_xf := close.global_transform
	var form_cam := Lab.make_form_camera(vp2)
	close.global_transform = form_cam.global_transform
	close.fov = form_cam.fov
	form_cam.queue_free()
	for i in 6:
		await get_tree().physics_frame
	# as SpawnParticleStep.play: into the world, THEN placed
	var orb: Node3D = ORB_SCENE.instantiate()
	stage.add_child(orb)
	orb.global_position = Lab.TARGET
	var n := int(ceil(float(TIMES.back()) * FPS)) + 1
	for f in n:
		await RenderingServer.frame_post_draw
		if f == 2:
			print("WATER ORB GAME WIRE: wall found at %s normal %s (lab passes %s %s)" % [
				orb._wall_pt, orb._wall_n, Lab.WALL_POINT, Lab.WALL_NORMAL])
		var t := float(f) / FPS
		for s: float in TIMES:
			if absf(t - s) < 0.5 / FPS:
				var tag := "%04d" % int(round(s * 1000))
				vp.get_texture().get_image().save_png("%s/%s_game.png" % [out, tag])
				vp2.get_texture().get_image().save_png("%s/%s_close.png" % [out, tag])
		if t + 0.5 / FPS >= FORM_CAM_UNTIL:
			close.global_transform = impact_xf
			close.fov = 50.0
	print("WATER ORB GAME WIRE: done")
	get_tree().quit()


func _physics_box(parent: Node, size: Vector3, pos: Vector3) -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	parent.add_child(body)
	body.position = pos


func _viewport() -> SubViewport:
	var vp := SubViewport.new()
	vp.size = Vector2i(1280, 720)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.msaa_3d = Viewport.MSAA_2X
	return vp
