extends Node
## LAB ONLY: one run of the lab timeline at 30 fps, game camera on top and
## close camera below in one frame (f####.png), plus moments.tsv. Use render.sh.

const Lab := preload("res://tools/water_lab/hydrosphere/construct/hydrosphere_lab.gd")
const FPS := 30
const LENGTH := 15.0
const MOMENTS := [
	[0.5, "0.5 summon"], [1.7, "1.7 idle"], [2.233, "2.2 frost"], [2.633, "2.6 frost"],
	[4.133, "4.1 lightning"], [4.3, "4.3 lightning"], [6.433, "6.4 water"], [6.8, "6.8 water"],
	[8.367, "8.4 triple"], [9.0, "9.0 triple"], [11.033, "11.0 splash"], [12.4, "12.4 puddle"],
]


func _ready() -> void:
	var user := Array(OS.get_cmdline_user_args())
	var pos := user.filter(func(x: String) -> bool: return not x.begins_with("--"))
	var out: String = pos[0] if pos.size() > 0 else "user://hydrosphere_frames"
	DirAccess.make_dir_recursive_absolute(out)
	var size := Vector2i(640, 360) if user.has("--half") else Vector2i(1280, 720)
	var vp := _viewport(size)
	vp.own_world_3d = true
	add_child(vp)
	preload("res://tools/render_preview.gd").attach(vp)
	var stage := Node3D.new()
	vp.add_child(stage)
	Lab.build_world(stage)
	Lab.make_game_camera(stage).current = true
	var vp2 := _viewport(size)
	add_child(vp2)
	vp2.world_3d = vp.find_world_3d()
	Lab.make_close_camera(vp2).current = true
	for i in 4:
		await get_tree().process_frame
	var dt := 0.0
	for i in FPS:
		await get_tree().process_frame
		dt += get_process_delta_time()
	dt /= FPS
	if absf(dt - 1.0 / FPS) > 1e-3:
		push_error("HYDROSPHERE VIDEO: run with --fixed-fps %d (frame delta is %f)" % [FPS, dt])
		get_tree().quit(1)
		return
	stage.add_child(Lab.Director.new())
	var n := int(round(LENGTH * FPS))
	for f in n:
		await RenderingServer.frame_post_draw
		var a := vp.get_texture().get_image()
		var b := vp2.get_texture().get_image()
		var img := Image.create(size.x, size.y * 2, false, a.get_format())
		img.blit_rect(a, Rect2i(Vector2i.ZERO, size), Vector2i.ZERO)
		img.blit_rect(b, Rect2i(Vector2i.ZERO, size), Vector2i(0, size.y))
		img.save_png("%s/f%04d.png" % [out, f])
	var lines := PackedStringArray()
	for m: Array in MOMENTS:
		lines.append("%d\t%s" % [int(round(float(m[0]) * FPS)), m[1]])
	var mf := FileAccess.open("%s/moments.tsv" % out, FileAccess.WRITE)
	mf.store_string("\n".join(lines) + "\n")
	mf.close()
	print("HYDROSPHERE VIDEO: done %d frames" % n)
	get_tree().quit()


func _viewport(size: Vector2i) -> SubViewport:
	var vp := SubViewport.new()
	vp.size = size
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.msaa_3d = Viewport.MSAA_2X
	return vp
