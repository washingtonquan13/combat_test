extends Node
## LAB ONLY: renders holy projectile casts at 30 fps, one PNG per frame, plus
## moments.tsv for siren's make_sheet.py. Use render.sh, or:
##   godot.console.exe --path . --position 1960,40 --resolution 320x180 \
##       --fixed-fps 30 res://tools/holy_lab/caster_proj/caster_proj_video.tscn -- <frame_dir> [--casts=N] [--half]

const Lab := preload("res://tools/holy_lab/caster_proj/caster_proj_lab.gd")
const ProjFX := preload("res://tools/holy_lab/caster_proj/caster_proj.gd")
const FPS := 30
## Flight 10 m at 12 m/s ~ 0.83 s, then the impact.
const MOMENTS := [
	[0.2, "0.20 flight"],
	[0.5, "0.50 flight"],
	[0.8, "0.80 flight"],
	[0.9, "0.90 impact"],
	[1.0, "1.00 impact"],
	[1.1, "1.10 impact"],
	[1.3, "1.30 impact"],
	[1.6, "1.60 tail"],
	[2.0, "2.00 tail"],
]

var _viewport: SubViewport


static func _opt(name: String, fallback: String) -> String:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--%s=" % name):
			return a.split("=", true, 1)[1]
	return fallback


func _ready() -> void:
	var user := Array(OS.get_cmdline_user_args())
	var pos := user.filter(func(x: String) -> bool: return not x.begins_with("--"))
	var out: String = pos[0] if pos.size() > 0 else "user://holy_frames"
	var casts := int(_opt("casts", "1"))
	DirAccess.make_dir_recursive_absolute(out)
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(640, 360) if user.has("--half") else Vector2i(1280, 720)
	_viewport.own_world_3d = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_viewport.msaa_3d = Viewport.MSAA_2X
	add_child(_viewport)
	preload("res://tools/render_preview.gd").attach(_viewport)
	var stage := Node3D.new()
	_viewport.add_child(stage)
	Lab.build_world(stage)
	var cam := Lab.make_camera(stage)
	cam.current = true
	var fx := ProjFX.new()
	stage.add_child(fx)
	for i in 4:
		await get_tree().process_frame
	var dt := 0.0
	for i in FPS:
		await get_tree().process_frame
		dt += get_process_delta_time()
	dt /= FPS
	if absf(dt - 1.0 / FPS) > 1e-3:
		push_error("HOLY VIDEO: run with --fixed-fps %d (frame delta is %f)" % [FPS, dt])
		get_tree().quit(1)
		return
	var n := int(round(casts * Lab.CYCLE_LEN * FPS))
	var next_cast := 0.0
	for f in n:
		var t := float(f) / FPS
		if t + 0.5 / FPS >= next_cast:
			fx.fire(Lab.ORIGIN, Lab.TARGET)
			next_cast += Lab.CYCLE_LEN
		await RenderingServer.frame_post_draw
		_viewport.get_texture().get_image().save_png("%s/f%04d.png" % [out, f])
	var lines := PackedStringArray()
	for m: Array in MOMENTS:
		var fm := int(round(float(m[0]) * FPS))
		if fm < n:
			lines.append("%d\t%s" % [fm, m[1]])
	var mf := FileAccess.open("%s/moments.tsv" % out, FileAccess.WRITE)
	mf.store_string("\n".join(lines) + "\n")
	mf.close()
	print("HOLY VIDEO: done %d frames" % n)
	get_tree().quit()
