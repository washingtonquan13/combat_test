extends Node
## LAB ONLY: one run of the lab timeline; stills from the game camera
## (<ms>_game.png) and the close camera (<ms>_close.png) at TIMES, plus
## phases.tsv for make_sheet.py (one strip per phase). Use render.sh.

const Lab := preload("res://tools/water_lab/hydrosphere/construct/hydrosphere_lab.gd")
const FPS := 30
const PHASES := [
	["summon", [0.1, 0.3, 0.5, 0.7, 0.9, 1.2]],
	["idle", [1.4, 1.7, 1.95]],
	["frost", [2.067, 2.133, 2.233, 2.4, 2.633, 3.0, 3.6, 4.0]],
	["lightning", [4.067, 4.133, 4.2, 4.3, 4.433, 4.6, 5.0]],
	["water", [6.1, 6.267, 6.333, 6.433, 6.567, 6.8, 7.2, 7.9]],
	["triple", [8.1, 8.233, 8.367, 8.5, 8.7, 9.0, 9.6]],
	["dismiss", [10.6, 10.8, 10.933, 11.033, 11.133, 11.3, 11.6, 12.4, 14.5]],
]


func _ready() -> void:
	var args := Array(OS.get_cmdline_user_args()).filter(func(x: String) -> bool: return not x.begins_with("--"))
	var out: String = args[0] if args.size() > 0 else "user://hydrosphere_stills"
	DirAccess.make_dir_recursive_absolute(out)
	var vp := _viewport()
	vp.own_world_3d = true
	add_child(vp)
	preload("res://tools/render_preview.gd").attach(vp)
	var stage := Node3D.new()
	vp.add_child(stage)
	Lab.build_world(stage)
	Lab.make_game_camera(stage).current = true
	var vp2 := _viewport()
	add_child(vp2)
	vp2.world_3d = vp.find_world_3d()
	Lab.make_close_camera(vp2).current = true
	for i in 6:
		await get_tree().process_frame
	var times: Array[float] = []
	var lines := PackedStringArray()
	for ph: Array in PHASES:
		for s: float in ph[1]:
			times.append(s)
			lines.append("%04d\t%s" % [int(round(s * 1000)), ph[0]])
	var f := FileAccess.open("%s/phases.tsv" % out, FileAccess.WRITE)
	f.store_string("\n".join(lines) + "\n")
	f.close()
	var dir := Lab.Director.new()
	stage.add_child(dir)
	var last: float = times.max()
	var n := int(ceil(last * FPS)) + 1
	for fr in n:
		await RenderingServer.frame_post_draw
		var t := float(fr) / FPS
		for s: float in times:
			if absf(t - s) < 0.5 / FPS:
				var tag := "%04d" % int(round(s * 1000))
				vp.get_texture().get_image().save_png("%s/%s_game.png" % [out, tag])
				vp2.get_texture().get_image().save_png("%s/%s_close.png" % [out, tag])
	print("HYDROSPHERE STILLS: done")
	get_tree().quit()


func _viewport() -> SubViewport:
	var vp := SubViewport.new()
	vp.size = Vector2i(1280, 720)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.msaa_3d = Viewport.MSAA_2X
	return vp
