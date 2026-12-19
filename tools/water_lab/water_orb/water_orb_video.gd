extends Node
## LAB ONLY: renders water orb casts at 30 fps from the game camera, one PNG
## per frame, plus moments.tsv for make_sheet.py. Use render.sh.

const BoltLab := preload("res://tools/water_lab/water_bolt/water_bolt_lab.gd")
const Lab := preload("res://tools/water_lab/water_orb/water_orb_lab.gd")
const FPS := 30
const MOMENTS := [
	[0.5, "0.50 form"],
	[0.8, "0.80 form"],
	[1.2, "1.20 rise"],
	[1.267, "1.27 stall"],
	[1.433, "1.43 slam"],
	[1.533, "1.53 hit"],
	[1.7, "1.70 crown"],
	[2.1, "2.10 wave"],
	[3.0, "3.00 falling"],
	[4.5, "4.50 wet"],
]


func _ready() -> void:
	var user := Array(OS.get_cmdline_user_args())
	var pos := user.filter(func(x: String) -> bool: return not x.begins_with("--"))
	var out: String = pos[0] if pos.size() > 0 else "user://water_orb_frames"
	DirAccess.make_dir_recursive_absolute(out)
	var vp := SubViewport.new()
	vp.size = Vector2i(640, 360) if user.has("--half") else Vector2i(1280, 720)
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.msaa_3d = Viewport.MSAA_2X
	add_child(vp)
	preload("res://tools/render_preview.gd").attach(vp)
	var stage := Node3D.new()
	vp.add_child(stage)
	BoltLab.build_world(stage)
	var cam := Lab.make_impact_camera(stage) if user.has("--close") else BoltLab.make_camera(stage)
	cam.current = true
	for i in 4:
		await get_tree().process_frame
	var dt := 0.0
	for i in FPS:
		await get_tree().process_frame
		dt += get_process_delta_time()
	dt /= FPS
	if absf(dt - 1.0 / FPS) > 1e-3:
		push_error("WATER ORB VIDEO: run with --fixed-fps %d (frame delta is %f)" % [FPS, dt])
		get_tree().quit(1)
		return
	var n := int(round(Lab.CYCLE_LEN * FPS))
	Lab.cast_one(stage)
	for f in n:
		await RenderingServer.frame_post_draw
		vp.get_texture().get_image().save_png("%s/f%04d.png" % [out, f])
	var lines := PackedStringArray()
	for m: Array in MOMENTS:
		var fm := int(round(float(m[0]) * FPS))
		if fm < n:
			lines.append("%d\t%s" % [fm, m[1]])
	var mf := FileAccess.open("%s/moments.tsv" % out, FileAccess.WRITE)
	mf.store_string("\n".join(lines) + "\n")
	mf.close()
	print("WATER ORB VIDEO: done %d frames" % n)
	get_tree().quit()
