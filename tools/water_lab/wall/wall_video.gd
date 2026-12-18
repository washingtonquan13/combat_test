extends "res://tools/water_lab/wall/wall_stills.gd"
## LAB ONLY: the Wall of Water timeline in real time at 30 fps, game camera
## over close camera in one frame (f####.png), plus moments.tsv. Staging is
## shared with wall_stills.gd. Use render.sh video <out>.

# [time s, label, callable name]; gaps between events let each phase read.
const VIDEO_EVENTS := [
	[0.3, "rise", "_spawn"], [3.3, "freeze", "_freeze"], [5.3, "break", "_break"],
	[7.8, "electrify", "_electrify"], [10.3, "collapse", "_collapse"],
]
const VIDEO_LENGTH := 14.0


func _ready() -> void:
	var out := _out_dir()
	var size := Vector2i(1280, 720)
	var views := await _setup()
	var vp: SubViewport = views[0]
	var vp2: SubViewport = views[1]
	var dt := 0.0
	for i in FPS:
		await get_tree().process_frame
		dt += get_process_delta_time()
	dt /= FPS
	if absf(dt - 1.0 / FPS) > 1e-3:
		push_error("WALL VIDEO: run with --fixed-fps %d (frame delta is %f)" % [FPS, dt])
		get_tree().quit(1)
		return
	var pending: Array = VIDEO_EVENTS.duplicate()
	var t := 0.0
	var n := int(round(VIDEO_LENGTH * FPS))
	for f in n:
		while not pending.is_empty() and t >= pending[0][0] - 0.001:
			(Callable(self, pending.pop_front()[2])).call()
		await RenderingServer.frame_post_draw
		t += get_process_delta_time()
		var a := vp.get_texture().get_image()
		var b := vp2.get_texture().get_image()
		var img := Image.create(size.x, size.y * 2, false, a.get_format())
		img.blit_rect(a, Rect2i(Vector2i.ZERO, size), Vector2i.ZERO)
		img.blit_rect(b, Rect2i(Vector2i.ZERO, size), Vector2i(0, size.y))
		img.save_png("%s/f%04d.png" % [out, f])
	var lines := PackedStringArray()
	for e: Array in VIDEO_EVENTS:
		for off: float in [0.4, 1.4]:
			lines.append("%d\t%.1f %s" % [int(round((float(e[0]) + off) * FPS)), float(e[0]) + off, e[1]])
	var mf := FileAccess.open("%s/moments.tsv" % out, FileAccess.WRITE)
	mf.store_string("\n".join(lines) + "\n")
	mf.close()
	print("WALL VIDEO: done %d frames" % n)
	get_tree().quit()
