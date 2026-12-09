extends SceneTree

# Stills of every unarmed punch and kick (the "Unarmed" library,
# tools/locomotion/land_unarmed.gd) on the default human, to judge them
# without playing: wind-up, impact, recovery and the last frame, from the
# side and three-quarter front. A ring marks the start spot (the model's
# origin), so travel and a foot off its mark show.
#
#   godot --path . -s res://tools/unarmed_snap.gd -- --out reports/unarmed
#       [--model res://scenes/character_models/cc_male_model.tscn] [--clips A,B]
#
# Needs a window (Forward+): headless Godot draws nothing. Also prints each
# clip's feet: how far each foot strays from where it stood while it is down.

const ENV := "res://world/goblin_quarry/quarry_environment.tres"
const OUTFIT := "res://assets/wearables/navy_bomber/navy_bomber.tres"
# name, camera offset from the model's origin (+z its front), look-at height, fov
const VIEWS := [
	["side", Vector3(3.6, 1.0, 0.6), 0.9, 34.0],
	["front34", Vector3(2.2, 1.2, 3.0), 0.9, 34.0],
]


func _initialize() -> void:
	_run.call_deferred()


func _arg(name: String, fallback := "") -> String:
	var args := OS.get_cmdline_user_args()
	var i := args.find(name)
	return args[i + 1] if i >= 0 and i + 1 < args.size() else fallback


func _run() -> void:
	var out := _arg("--out", "user://")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://").path_join(out) if not out.is_absolute_path() else out)
	root.size = Vector2i(900, 900)
	var world := Node3D.new()
	root.add_child(world)
	var env := WorldEnvironment.new()
	env.environment = load(ENV)
	world.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.basis = Basis.from_euler(Vector3(deg_to_rad(-40.0), deg_to_rad(35.0), 0.0))
	sun.light_energy = 2.0
	sun.shadow_enabled = true
	world.add_child(sun)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(20, 20)
	ground.mesh = plane
	var ground_mat := StandardMaterial3D.new()
	ground_mat.albedo_color = Color(0.32, 0.29, 0.24)
	ground.material_override = ground_mat
	world.add_child(ground)
	# The start spot, and a line out along the model's front (+Z).
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.28
	torus.outer_radius = 0.3
	ring.mesh = torus
	ring.position.y = 0.005
	var mark := StandardMaterial3D.new()
	mark.albedo_color = Color(0.9, 0.85, 0.2)
	mark.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring.material_override = mark
	world.add_child(ring)
	var line := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.02, 0.004, 1.0)
	line.mesh = box
	line.position = Vector3(0.0, 0.004, 0.8)
	line.material_override = mark
	world.add_child(line)

	var model: Node3D = (load(_arg("--model", "res://scenes/character_models/cc_male_model.tscn")) as PackedScene).instantiate()
	world.add_child(model)
	if model.has_node("HighlightMesh"):
		(model.get_node("HighlightMesh") as Node3D).visible = false
	var outfit: Array[Wearable] = [load(OUTFIT) as Wearable]
	for child in model.get_children():
		if child is CCLook:
			child.wear(outfit)
	var player := model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	var skeleton := model.find_child("GeneralSkeleton", true, false) as Skeleton3D
	var cam := Camera3D.new()
	world.add_child(cam)
	cam.make_current()

	var names: PackedStringArray = []
	if _arg("--clips") != "":
		names = _arg("--clips").split(",")
	else:
		for n in player.get_animation_library(&"Unarmed").get_animation_list():
			names.append(String(n))
	for clip_name in names:
		var full := "Unarmed/" + clip_name
		var anim := player.get_animation(full)
		var impact := _impact_time(anim)
		_report_feet(player, skeleton, full, anim, impact)
		var times := {"1windup": impact * 0.55, "2impact": impact,
			"3recovery": impact + (anim.length - impact) * 0.45, "4end": anim.length}
		for view: Array in VIEWS:
			cam.fov = view[3]
			cam.look_at_from_position(view[1], Vector3(0.0, view[2], 0.3))
			for stage: String in times:
				player.play(full)
				player.seek(times[stage], true)
				player.pause()
				for i in 10:
					await process_frame
				await RenderingServer.frame_post_draw
				var path := out.path_join("%s_%s_%s.png" % [clip_name, view[0], stage])
				root.get_texture().get_image().save_png(path)
		print("saved %s (%.2f s, impact %.2f s)" % [clip_name, anim.length, impact])
	quit(0)


func _impact_time(anim: Animation) -> float:
	for t in anim.get_track_count():
		if anim.track_get_type(t) == Animation.TYPE_METHOD:
			for k in anim.track_get_key_count(t):
				if anim.method_track_get_name(t, k) == &"impact":
					return anim.track_get_key_time(t, k)
	return anim.length * 0.5


# Per foot: where it stands at the start, the most it strays sideways while
# it is down (ankle under 12 cm), and where it ends.
func _report_feet(player: AnimationPlayer, skeleton: Skeleton3D, full: String, anim: Animation, impact: float) -> void:
	var said := "  %s:" % full
	player.play(full)
	for foot in ["LeftFoot", "RightFoot"]:
		var bone := skeleton.find_bone(foot)
		var start := Vector3.ZERO
		var stray := 0.0
		var lifted := 0.0
		var f := 0
		while f / 30.0 <= anim.length + 0.001:
			player.seek(minf(f / 30.0, anim.length), true)
			var at: Vector3 = skeleton.global_transform * skeleton.get_bone_global_pose(bone).origin
			if f == 0:
				start = at
			lifted = maxf(lifted, at.y - start.y)
			if at.y < start.y + 0.04:
				stray = maxf(stray, Vector2(at.x - start.x, at.z - start.z).length())
			f += 1
		player.seek(anim.length, true)
		var end: Vector3 = skeleton.global_transform * skeleton.get_bone_global_pose(bone).origin
		said += " %s start (%+.2f, %+.2f) lift %.2f m, strays %d mm while down, ends %d mm off;" % [foot, start.x,
			start.z, lifted, roundi(stray * 1000), roundi(Vector2(end.x - start.x, end.z - start.z).length() * 1000)]
	player.seek(anim.length, true)
	var hips: Vector3 = skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone("Hips")).origin
	print(said + " hips end (%+.2f, %+.2f)" % [hips.x, hips.z])
