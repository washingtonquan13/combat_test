extends Node
## RETIRED for iteration (12-16): siren_orb_video.gd + render.sh make the sheet
## from the same frames in one run. Kept for the two-camera layout.
## LAB ONLY: runs two Siren casts (siren_orb_lab.gd's schedule) in a
## SubViewport, freezes time at the key moments and saves a still from the
## game camera and the close camera:
##   godot.console.exe --path . --position 1960,40 --resolution 320x180 \
##       --fixed-fps 60 res://tools/water_lab/siren_orb/siren_orb_stills.tscn -- <out_dir> [--end02] [--poe-ref]
## make_sheet.py then lays them out as sheet.png.

const Lab := preload("res://tools/water_lab/siren_orb/siren_orb_lab.gd")
const SirenOrb := preload("res://tools/water_lab/siren_orb/siren_orb.gd")
const CASTS := 2
## [time s from the first cast's start, file tag, label].
const MOMENTS := [
	[0.5, "a_t0500", "0.50 start"],
	[1.5, "b_t1500", "1.50 start"],
	[2.0, "c_t2000", "2.00 track on"],
	[2.5, "d_t2500", "2.50 idle"],
	[3.0, "e_t3000", "3.00 slam/end"],
	[3.2, "f_t3200", "3.20 end"],
	[3.475, "g_t3475", "3.475 contact"],
	[3.6, "h_t3600", "3.60 AoE"],
	[3.8, "i_t3800", "3.80 AoE"],
	[4.2, "j_t4200", "4.20 AoE"],
	[4.6, "k_t4600", "4.60 AoE"],
	[6.5, "l_c2_t1000", "cast 2 1.00"],   # CYCLE_LEN 5.5 + 1.0
]

var _viewport: SubViewport
var _camera: Camera3D
var _orb: Node3D
var _out: String
var _events: Array
var _t := 0.0
var _next := 0


func _ready() -> void:
	var args := Array(OS.get_cmdline_user_args()).filter(func(x: String) -> bool: return not x.begins_with("--"))
	_out = args[0] if args.size() > 0 else "res://reports/water_orbs/siren_orb"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out))
	_events = Lab.timeline(CASTS)
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(1280, 720)
	_viewport.own_world_3d = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_viewport.msaa_3d = Viewport.MSAA_2X
	add_child(_viewport)
	preload("res://tools/render_preview.gd").attach(_viewport)
	var stage := Node3D.new()
	_viewport.add_child(stage)
	Lab.build_world(stage)
	_camera = Lab.make_camera(stage)
	Lab.look(_camera, "game", Vector3.ZERO)
	_orb = SirenOrb.new()
	stage.add_child(_orb)
	await _frames(4)
	# Pass 0 runs the casts off the record so every shader is compiled.
	var lines := PackedStringArray()
	for pass_i in 2:
		_t = 0.0
		_next = 0
		for m: Array in MOMENTS:
			await _until(m[0])
			if pass_i == 1:
				for view: String in ["game", "close"]:
					await _shoot("%s_%s" % [m[1], view], view)
				lines.append("%s\t%s" % [m[1], m[2]])
		await _until(CASTS * Lab.CYCLE_LEN)
		_orb.stop()
		await _frames(30)
	var f := FileAccess.open("%s/moments.tsv" % _out, FileAccess.WRITE)
	f.store_string("\n".join(lines) + "\n")
	f.close()
	print("SIREN STILLS: done")
	get_tree().quit()


## Frames run (each 1/60 s under --fixed-fps) until the run is t old, firing
## the schedule as it passes; events due by t (within half a frame) fire
## before the still, so the 3.475 still is the contact frame.
func _until(t: float) -> void:
	while _t + 0.5 / 60.0 < t:
		_fire(_t)
		await get_tree().process_frame
		Lab.track(_orb, 1.0 / 60.0)
		_t += 1.0 / 60.0
	_fire(t)


func _fire(t: float) -> void:
	while _next < _events.size() and t + 0.5 / 60.0 >= _events[_next][0]:
		Lab.run_action(_orb, _events[_next][1])
		_next += 1


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _shoot(name: String, view: String) -> void:
	Engine.time_scale = 0.0
	Lab.look(_camera, view, Vector3.ZERO)
	for i in 3:
		await RenderingServer.frame_post_draw
	_viewport.get_texture().get_image().save_png("%s/%s.png" % [_out, name])
	print("SIREN STILLS: ", name)
	Engine.time_scale = 1.0
