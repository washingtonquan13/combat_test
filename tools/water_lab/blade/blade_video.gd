extends "res://tools/water_lab/blade/blade_stills.gd"
## LAB ONLY: the Water Blade timeline in real time at 30 fps from a close
## camera only (blade, hand and upper body), f####.png plus moments.tsv.
## Staging is shared with blade_stills.gd. Use render.sh video <out>.

# [time s, label, callable name]
const VIDEO_EVENTS := [
	[0.3, "summon", "_summon"], [4.6, "swing", "_swing"],
	[6.1, "idle", "_stance"], [7.6, "dismiss", "_dismiss"],
]
const VIDEO_LENGTH := 9.6

var _max_tip := 0.0
# [time s, label] for the contact sheet
const MOMENTS := [
	[0.45, "summon"], [0.75, "summon"], [1.4, "summon"], [3.0, "idle"],
	[4.8, "swing"], [5.1, "swing"], [5.5, "swing"], [6.9, "idle 2"],
	[7.8, "dismiss"], [8.3, "dismiss"],
]


func _ready() -> void:
	var out := _out_dir()
	var views := await _setup()
	var vp2: SubViewport = views[1]
	(views[0] as SubViewport).render_target_update_mode = SubViewport.UPDATE_DISABLED
	# wide enough that the whole swing (tip included) stays in frame
	_close.fov = 56.0
	_close.look_at_from_position(G + Vector3(-1.0, 1.55, 1.75), G + Vector3(-0.05, 1.0, 0.0))
	var dt := 0.0
	for i in FPS:
		await get_tree().process_frame
		dt += get_process_delta_time()
	dt /= FPS
	if absf(dt - 1.0 / FPS) > 1e-3:
		push_error("BLADE VIDEO: run with --fixed-fps %d (frame delta is %f)" % [FPS, dt])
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
		vp2.get_texture().get_image().save_png("%s/f%04d.png" % [out, f])
		if is_instance_valid(_held) and "_tip_speed" in _held:
			_max_tip = maxf(_max_tip, _held._tip_speed)
	var lines := PackedStringArray()
	for m: Array in MOMENTS:
		lines.append("%d\t%.2f %s" % [int(round(float(m[0]) * FPS)), float(m[0]), m[1]])
	var mf := FileAccess.open("%s/moments.tsv" % out, FileAccess.WRITE)
	mf.store_string("\n".join(lines) + "\n")
	mf.close()
	print("BLADE VIDEO: done %d frames, max tip speed %.1f m/s" % [n, _max_tip])
	get_tree().quit()
