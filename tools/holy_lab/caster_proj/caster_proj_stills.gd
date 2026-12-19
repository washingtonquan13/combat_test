extends Node
## LAB ONLY: one cast, saves stills at fixed times (no video):
##   godot.console.exe --path . --position 1960,40 --resolution 320x180 \
##       --fixed-fps 30 res://tools/holy_lab/caster_proj/caster_proj_stills.tscn -- <out_dir>

const Lab := preload("res://tools/holy_lab/caster_proj/caster_proj_lab.gd")
const ProjFX := preload("res://tools/holy_lab/caster_proj/caster_proj.gd")
const FPS := 30
const TIMES := [0.3, 0.7, 0.9, 1.0, 1.15, 1.4, 1.8]


func _ready() -> void:
	var args := Array(OS.get_cmdline_user_args()).filter(func(x: String) -> bool: return not x.begins_with("--"))
	var out: String = args[0] if args.size() > 0 else "user://holy_stills"
	DirAccess.make_dir_recursive_absolute(out)
	var vp := SubViewport.new()
	vp.size = Vector2i(1280, 720)
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.msaa_3d = Viewport.MSAA_2X
	add_child(vp)
	preload("res://tools/render_preview.gd").attach(vp)
	var stage := Node3D.new()
	vp.add_child(stage)
	Lab.build_world(stage)
	Lab.make_camera(stage).current = true
	var fx := ProjFX.new()
	stage.add_child(fx)
	for i in 4:
		await get_tree().process_frame
	fx.fire(Lab.ORIGIN, Lab.TARGET)
	var n := int(ceil(float(TIMES.back()) * FPS)) + 1
	for f in n:
		await RenderingServer.frame_post_draw
		var t := float(f) / FPS
		for s: float in TIMES:
			if absf(t - s) < 0.5 / FPS:
				vp.get_texture().get_image().save_png("%s/t%04d.png" % [out, int(round(s * 1000))])
	print("HOLY STILLS: done")
	get_tree().quit()
