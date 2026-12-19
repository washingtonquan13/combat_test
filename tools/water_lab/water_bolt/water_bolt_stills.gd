extends Node
## LAB ONLY: one cast, saves stills at fixed times from the game camera
## (<ms>_game.png) and a close camera on the impact (<ms>_close.png):
##   godot.console.exe --path . --position 1960,40 --resolution 320x180 \
##       --fixed-fps 30 res://tools/water_lab/water_bolt/water_bolt_stills.tscn -- <out_dir>
## Hit lands at ~1.20 s (form 0.62 s + 8.1 m at 14 m/s). The close camera
## frames the caster until CASTER_CAM_UNTIL, then the impact.

const Lab := preload("res://tools/water_lab/water_bolt/water_bolt_lab.gd")
const WaterBolt := preload("res://tools/water_lab/water_bolt/water_bolt.gd")
const FPS := 30
const TIMES := [0.15, 0.3, 0.43, 0.52, 0.6, 0.66, 0.7, 0.78, 0.95, 1.5, 3.0]
const CASTER_CAM_UNTIL := 0.56   # close camera frames the caster for the FORM


func _ready() -> void:
	var args := Array(OS.get_cmdline_user_args()).filter(func(x: String) -> bool: return not x.begins_with("--"))
	var out: String = args[0] if args.size() > 0 else "user://water_bolt_stills"
	DirAccess.make_dir_recursive_absolute(out)
	var vp := _viewport()
	vp.own_world_3d = true
	add_child(vp)
	preload("res://tools/render_preview.gd").attach(vp)
	var stage := Node3D.new()
	vp.add_child(stage)
	Lab.build_world(stage)
	Lab.make_camera(stage).current = true
	var vp2 := _viewport()
	add_child(vp2)
	vp2.world_3d = vp.find_world_3d()
	var close := Lab.make_close_camera(vp2)
	close.current = true
	var impact_xf := close.global_transform
	close.look_at_from_position(Lab.ORIGIN + Vector3(1.6, 1.0, 2.2), Lab.ORIGIN + Vector3(0.5, -0.1, 0.0))
	for i in 6:
		await get_tree().process_frame
	WaterBolt.cast(stage, Lab.ORIGIN, Lab.TARGET, Lab.NORMAL)
	var n := int(ceil(float(TIMES.back()) * FPS)) + 1
	for f in n:
		await RenderingServer.frame_post_draw
		var t := float(f) / FPS
		for s: float in TIMES:
			if absf(t - s) < 0.5 / FPS:
				var tag := "%04d" % int(round(s * 1000))
				vp.get_texture().get_image().save_png("%s/%s_game.png" % [out, tag])
				vp2.get_texture().get_image().save_png("%s/%s_close.png" % [out, tag])
		if t + 0.5 / FPS >= CASTER_CAM_UNTIL:
			close.global_transform = impact_xf
	print("WATER BOLT STILLS: done")
	get_tree().quit()


func _viewport() -> SubViewport:
	var vp := SubViewport.new()
	vp.size = Vector2i(1280, 720)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.msaa_3d = Viewport.MSAA_2X
	return vp
