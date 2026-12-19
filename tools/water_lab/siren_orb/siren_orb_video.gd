extends Node
## LAB ONLY: renders Siren casts (siren_orb_lab.gd's schedule) at 30 fps, one
## PNG per frame, plus moments.tsv naming the frames make_sheet.py lays out.
## One run serves both the video and the sheet. Use render.sh, or:
##   godot.console.exe --path . --position 1960,40 --resolution 320x180 \
##       --fixed-fps 30 res://tools/water_lab/siren_orb/siren_orb_video.tscn -- <frame_dir> \
##       [--casts=N] [--from=S] [--to=S] [--half] [--warm] [--view=close|game] [--end02] [--poe-ref]
##
## Iteration defaults are cheap: 1 cast, no warm-up pass. Godot 4.4 draws with
## ubershaders until pipelines compile, so a cold first frame is still correct;
## --warm runs one off-record cycle first anyway. Before --from the casts run
## but frames are not saved (saving is the cost, not drawing). --half renders
## 640x360.

const Lab := preload("res://tools/water_lab/siren_orb/siren_orb_lab.gd")
const SirenOrb := preload("res://tools/water_lab/siren_orb/siren_orb.gd")
const FPS := 30
## [time s from the first cast's start, label]: the sheet's columns.
const MOMENTS := [
	[0.5, "0.50 start"],
	[1.0, "1.00 start"],
	[1.5, "1.50 start"],
	[2.0, "2.00 track on"],
	[2.5, "2.50 idle"],
	[3.0, "3.00 slam"],
	[3.2, "3.20 end"],
	[3.475, "3.475 contact"],
	[3.6, "3.60 AoE"],
	[3.8, "3.80 AoE"],
	[4.2, "4.20 AoE"],
	[4.6, "4.60 AoE"],
	[6.5, "cast 2 1.00"],
]

var _viewport: SubViewport
var _camera: Camera3D
var _orb: Node3D


static func _opt(name: String, fallback: String) -> String:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--%s=" % name):
			return a.split("=", true, 1)[1]
	return fallback


func _ready() -> void:
	var user := Array(OS.get_cmdline_user_args())
	var pos := user.filter(func(x: String) -> bool: return not x.begins_with("--"))
	var out: String = pos[0] if pos.size() > 0 else "user://siren_frames"
	var casts := int(_opt("casts", "1"))
	var view := _opt("view", "close")
	var t_from := float(_opt("from", "0"))
	var t_to := minf(float(_opt("to", "1e9")), casts * Lab.CYCLE_LEN)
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
	_camera = Lab.make_camera(stage)
	_orb = SirenOrb.new()
	stage.add_child(_orb)
	Lab.look(_camera, view, Vector3.ZERO)
	for i in 4:
		await get_tree().process_frame
	# The particles step on engine time: anything but 1/FPS per frame plays the
	# effect at the wrong speed (the 12-16 bug). Refuse rather than mislead.
	# One frame's delta can carry jitter-fix rounding; 30 frames must sum to 1 s.
	var dt := 0.0
	for i in FPS:
		await get_tree().process_frame
		dt += get_process_delta_time()
	dt /= FPS
	if absf(dt - 1.0 / FPS) > 1e-3:
		push_error("SIREN VIDEO: run with --fixed-fps %d (frame delta is %f)" % [FPS, dt])
		get_tree().quit(1)
		return
	if user.has("--warm"):
		await _run(Lab.timeline(1), int(round(Lab.CYCLE_LEN * FPS)), view, "", 1e9)
		# A fresh orb: emitter seeds count up per orb, so reusing the warm one
		# would change every particle draw, not just the pipeline state.
		var parent := _orb.get_parent()
		_orb.queue_free()
		for i in 30:
			await get_tree().process_frame
		_orb = SirenOrb.new()
		parent.add_child(_orb)
	var n := int(round(t_to * FPS))
	var saved := await _run(Lab.timeline(casts), n, view, out, t_from)
	var lines := PackedStringArray()
	for m: Array in MOMENTS:
		var f := int(round(float(m[0]) * FPS))
		if f < n and float(m[0]) >= t_from - 0.5 / FPS:
			lines.append("%d\t%s" % [f, m[1]])
	var mf := FileAccess.open("%s/moments.tsv" % out, FileAccess.WRITE)
	mf.store_string("\n".join(lines) + "\n")
	mf.close()
	print("SIREN VIDEO: done %d frames saved of %d" % [saved, n])
	get_tree().quit()


## Plays `events` for n frames; saves frame f as f%04d.png when out is set and
## f/FPS >= t_from. Returns the number saved.
func _run(events: Array, n: int, view: String, out: String, t_from: float) -> int:
	var next := 0
	var saved := 0
	for f in n:
		var t := float(f) / FPS
		while next < events.size() and t + 0.5 / FPS >= events[next][0]:
			Lab.run_action(_orb, events[next][1])
			next += 1
		Lab.track(_orb, 1.0 / FPS)
		Lab.look(_camera, view, Lab.shake_jitter(_orb))
		await RenderingServer.frame_post_draw
		if out != "" and t >= t_from - 0.5 / FPS:
			_viewport.get_texture().get_image().save_png("%s/f%04d.png" % [out, f])
			saved += 1
	return saved
