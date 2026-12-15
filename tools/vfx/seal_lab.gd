extends Node3D
## LAB ONLY: shows the summoning seal on bare ground, recast every 3.5 s.
##   godot.console.exe --path . --position 1960,40 --resolution 1280x720 \
##       res://tools/vfx/seal_lab.tscn -- <out_dir> [--hold] [--day]
## Without --hold it saves stills at set moments of one cast and quits.

const SHOTS := {"burn": 0.25, "flare": 0.5, "hold": 1.1, "carve": 3.0}


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var day := args.has("--day")
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.45, 0.55, 0.7) if day else Color(0.03, 0.035, 0.06)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.65, 0.75) if day else Color(0.12, 0.14, 0.22)
	env.ambient_light_energy = 0.75
	env.tonemap_mode = 4
	env.tonemap_white = 6.0
	env.glow_enabled = true
	env.glow_intensity = 0.5
	env.glow_bloom = 0.03
	env.glow_hdr_threshold = 1.1
	var world := WorldEnvironment.new()
	world.environment = env
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, 35, 0)
	sun.light_energy = 1.1 if day else 0.12
	add_child(sun)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(40, 40)
	var dirt := StandardMaterial3D.new()
	dirt.albedo_color = Color(0.3, 0.27, 0.22)
	dirt.roughness = 0.95
	plane.material = dirt
	ground.mesh = plane
	add_child(ground)
	# Uneven ground: a low mound under half the seal and a ramp across it.
	var mound := MeshInstance3D.new()
	var ball := SphereMesh.new()
	ball.radius = 3.0
	ball.height = 6.0
	mound.mesh = ball
	mound.material_override = dirt
	mound.position = Vector3(1.2, -2.6, 0.4)
	add_child(mound)
	var ramp := MeshInstance3D.new()
	var slab := BoxMesh.new()
	slab.size = Vector3(1.4, 0.3, 4.0)
	ramp.mesh = slab
	ramp.material_override = dirt
	ramp.position = Vector3(-1.2, 0.05, 0.0)
	ramp.rotation_degrees = Vector3(0, 20, 12)
	add_child(ramp)
	var body := MeshInstance3D.new()
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.28
	capsule.height = 1.8
	body.mesh = capsule
	body.position = Vector3(-2.3, 0.9, 0.3)
	add_child(body)
	var cam := Camera3D.new()
	add_child(cam)
	cam.position = Vector3(0, 4.6, 4.6)
	cam.look_at(Vector3.ZERO)
	cam.fov = 45
	if args.has("--hold"):
		while true:
			add_child(SummonCircle.new())
			await get_tree().create_timer(3.5).timeout
	var out: String = args[0] if args.size() > 0 else "res://reports/seal_rune/r1"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out))
	await get_tree().create_timer(0.5).timeout
	add_child(SummonCircle.new())
	var at := 0.0
	for shot: String in SHOTS:
		await get_tree().create_timer(SHOTS[shot] - at).timeout
		at = SHOTS[shot]
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, shot])
	print("LAB RESULT: done")
	get_tree().quit()
