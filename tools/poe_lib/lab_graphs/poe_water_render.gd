extends SceneTree
## LAB ONLY: renders the ported PoE water material over a sloped floor.
##   godot.console.exe --path . --position 1960,40 --resolution 64x64 \
##       --script res://tools/poe_lib/lab_graphs/poe_water_render.gd -- <out_dir>

const MODES := [[0, 0, "ocean"], [1, 0, "flowing"], [2, 0, "uv"], [0, 1, "ocean_foam"], [0, 2, "ocean_normal"]]


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0] if args.size() > 0 else "user://poe_water"
	DirAccess.make_dir_recursive_absolute(out)
	var vp := SubViewport.new()
	vp.size = Vector2i(960, 540)
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	preload("res://tools/render_preview.gd").attach(vp)

	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.55, 0.65, 0.75)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.5, 0.55, 0.6)
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	vp.add_child(env)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 35, 0)
	vp.add_child(sun)

	# Sloped sandy floor with a checker so refraction has something to bend.
	var floor_mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(40, 40)
	floor_mi.mesh = pm
	floor_mi.rotation_degrees = Vector3(6, 0, 0)
	floor_mi.position = Vector3(0, -0.6, 0)
	var fm := StandardMaterial3D.new()
	var ct := NoiseTexture2D.new()
	var n := FastNoiseLite.new()
	n.frequency = 0.08
	ct.noise = n
	ct.color_ramp = Gradient.new()
	ct.color_ramp.set_color(0, Color(0.45, 0.38, 0.28))
	ct.color_ramp.set_color(1, Color(0.8, 0.72, 0.55))
	fm.albedo_texture = ct
	fm.uv1_scale = Vector3(4, 4, 1)
	floor_mi.material_override = fm
	vp.add_child(floor_mi)
	for i in 5:
		var rock := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.6 + 0.2 * i
		sm.height = sm.radius * 2.0
		rock.mesh = sm
		rock.position = Vector3(-4 + i * 2.2, -0.5, -2 + (i % 2) * 2.5)
		vp.add_child(rock)

	var water := MeshInstance3D.new()
	var wm := PlaneMesh.new()
	wm.size = Vector2(30, 30)
	wm.subdivide_width = 120
	wm.subdivide_depth = 120
	water.mesh = wm
	var mat := ShaderMaterial.new()
	mat.shader = load("res://tools/poe_lib/lab_graphs/poe_water.gdshader")
	water.material_override = mat
	vp.add_child(water)

	var cam := Camera3D.new()
	cam.position = Vector3(0, 7, 9)
	cam.rotation_degrees = Vector3(-38, 0, 0)
	vp.add_child(cam)
	cam.current = true

	for m: Array in MODES:
		mat.set_shader_parameter("lab_water_mode", m[0])
		mat.set_shader_parameter("lab_debug_view", m[1])
		for i in 8:
			await process_frame
		await RenderingServer.frame_post_draw
		vp.get_texture().get_image().save_png("%s/%s.png" % [out, m[2]])
	print("POE WATER RENDER: done")
	quit()
