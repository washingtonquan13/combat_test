extends Node
## LAB ONLY: runs one sorcerer beam cast in a SubViewport, freezes time at
## the key moments and saves a still from each camera:
##   godot.console.exe --path . --position 1960,40 --resolution 320x180 \
##       --fixed-fps 60 res://tools/holy_lab/sorcerer_beam/sorcerer_beam_stills.tscn -- <out_dir>

const Lab := preload("res://tools/holy_lab/sorcerer_beam/sorcerer_beam_lab.gd")
const Beam := preload("res://tools/holy_lab/sorcerer_beam/sorcerer_beam.gd")
## [time s from the cast's start, file tag, label].
const MOMENTS := [
	[0.3, "a_t0300", "0.30 charge"],
	[0.9, "b_t0900", "0.90 beam start"],
	[1.6, "c_t1600", "1.60 idle"],
	[3.0, "d_t3000", "3.00 idle"],
	[3.9, "e_t3900", "3.90 stopped"],
]

var _viewport: SubViewport
var _camera: Camera3D
var _beam: Node3D
var _out: String
var _events: Array
var _t := 0.0
var _next := 0


func _ready() -> void:
	var args := Array(OS.get_cmdline_user_args()).filter(func(x: String) -> bool: return not x.begins_with("--"))
	_out = args[0] if args.size() > 0 else "user://sorcerer_beam_stills"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out))
	_events = Lab.timeline(1)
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
	Lab.look(_camera, "game")
	_beam = Beam.new()
	stage.add_child(_beam)
	await _frames(4)
	var lines := PackedStringArray()
	for m: Array in MOMENTS:
		await _until(m[0])
		for view: String in ["game", "close", "hit"]:
			await _shoot("%s_%s" % [m[1], view], view)
		lines.append("%s\t%s" % [m[1], m[2]])
	var f := FileAccess.open("%s/moments.tsv" % _out, FileAccess.WRITE)
	f.store_string("\n".join(lines) + "\n")
	f.close()
	print("HOLY BEAM STILLS: done")
	get_tree().quit()


func _until(t: float) -> void:
	while _t + 0.5 / 60.0 < t:
		_fire(_t)
		await get_tree().process_frame
		_t += 1.0 / 60.0
	_fire(t)


func _fire(t: float) -> void:
	while _next < _events.size() and t + 0.5 / 60.0 >= _events[_next][0]:
		Lab.run_action(_beam, _events[_next][1])
		_next += 1


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _shoot(name: String, view: String) -> void:
	Engine.time_scale = 0.0
	Lab.look(_camera, view)
	for i in 3:
		await RenderingServer.frame_post_draw
	_viewport.get_texture().get_image().save_png("%s/%s.png" % [_out, name])
	print("HOLY BEAM STILLS: ", name)
	Engine.time_scale = 1.0
