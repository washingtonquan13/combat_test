extends Node3D
## What a frame of the live overworld would cost with the laboratory's camera and air (greybox_walk.gd VIEWS): milliseconds
## of graphics work, the middle of 40 frames, at four places. Nothing in the live scene is changed. After `--`: dir=OUT saves
## a picture of each. Window of 1920x1080, nothing else running.

const VIEWS := preload("res://tools/overworld_lab/greybox_walk.gd").VIEWS
const PLACES := {"town": Vector3(-1000, 8, 1000), "city": Vector3(-201, 5, -560), "forest": Vector3(607, 5, -930), "highway": Vector3(700, 5, 60)}


func _ready() -> void:
	var dir := ""
	for word in OS.get_cmdline_user_args():
		if word.begins_with("dir="):
			dir = word.trim_prefix("dir=")
	var map: Node3D = load("res://world/tile_overworld.tscn").instantiate()
	map.process_mode = PROCESS_MODE_DISABLED
	add_child(map)
	var camera := Camera3D.new()
	camera.far = 4000.0
	add_child(camera)
	camera.current = true
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var screen := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(screen, true)
	await get_tree().create_timer(3.0).timeout
	var air: Environment = map.get_node(^"WorldEnvironment").environment
	for view: StringName in VIEWS:
		var v: Array = VIEWS[view]
		air.fog_depth_begin = v[1]
		air.fog_depth_end = v[2]
		air.fog_density = v[3]
		map.get_node(^"DirectionalLight3D").directional_shadow_max_distance = v[4]
		camera.rotation.x = -deg_to_rad(v[0])
		var each := {}
		for place: String in PLACES:
			camera.global_position = PLACES[place] + camera.global_basis.z * 160.0
			for i in 40:
				await get_tree().process_frame
			var spent: Array[float] = []
			for i in 40:
				await get_tree().process_frame
				spent.append(RenderingServer.viewport_get_measured_render_time_gpu(screen))
			spent.sort()
			each[place] = snappedf(spent[20], 0.01)
			if dir != "":
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_jpg("%s/live_%s_%s.jpg" % [dir, view, place], 0.9)
		print("MEASURE live overworld ", view, " ms: ", each)
	get_tree().quit()
