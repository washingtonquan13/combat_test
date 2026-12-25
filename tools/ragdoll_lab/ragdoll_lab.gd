extends Node3D
## LAB: four places to die, today's limp fall (top row) beside the active one (bottom). Args: CLIP.json OUTDIR
const PLACES := ["flat", "ledge", "wall", "crate"]
var dolls := []
func _box(size: Vector3, at: Vector3, yaw: float, c: Color) -> void:
	var b := StaticBody3D.new(); b.collision_layer = 1; var s := CollisionShape3D.new(); s.shape = BoxShape3D.new(); s.shape.size = size; b.add_child(s)
	var m := MeshInstance3D.new(); m.mesh = BoxMesh.new(); m.mesh.size = size; var k := StandardMaterial3D.new(); k.albedo_color = c; m.material_override = k; b.add_child(m)
	add_child(b); b.global_transform = Transform3D(Basis(Vector3.UP, yaw), at)
func _ready() -> void:
	var clip: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(OS.get_cmdline_user_args()[0])); var out := OS.get_cmdline_user_args()[1]
	var env := WorldEnvironment.new(); env.environment = Environment.new(); var e := env.environment
	e.background_mode = Environment.BG_COLOR; e.background_color = Color(0.4, 0.42, 0.46); e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; e.ambient_light_color = Color.WHITE; e.ambient_light_energy = 0.6; e.tonemap_mode = Environment.TONE_MAPPER_AGX; add_child(env)
	var sun := DirectionalLight3D.new(); sun.rotation_degrees = Vector3(-50, 30, 0); sun.light_energy = 1.6; sun.shadow_enabled = true; sun.directional_shadow_max_distance = 80; add_child(sun)
	get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	var back := Vector3(0.59, 0, -0.81).normalized(); var yaw := atan2(back.x, back.z); var g := Color(0.3, 0.3, 0.32); var o := Color(0.5, 0.42, 0.34)
	for r in 2:
		for c in 4:
			var at := Vector3(0.82, 0, -0.58) * 16.0 * (c + r * 4)
			if PLACES[c] == "ledge":
				_box(Vector3(6, 0.4, 5), at + back * (0.5 - 2.5) + Vector3.UP * -0.2, yaw, o); _box(Vector3(12, 0.4, 12), at + Vector3.UP * -2.3, 0, g)
			else: _box(Vector3(12, 0.4, 12), at + Vector3.UP * -0.2, 0, g)
			if PLACES[c] == "wall": _box(Vector3(4, 2.2, 0.3), at + back * 0.75 + Vector3.UP * 1.1, yaw, o)
			if PLACES[c] == "crate": _box(Vector3(1.6, 0.45, 0.6), at + back * 0.8 + Vector3.UP * 0.225, yaw, o)
			var m: Node3D = (load("res://scenes/character_models/vitruvian_m3_model.tscn") as PackedScene).instantiate(); add_child(m); m.position = at
			for h in m.find_children("HighlightMesh", "", true, false): h.visible = false
			var d := preload("res://tools/ragdoll_lab/active_ragdoll.gd").new(); add_child(d); d.name = "%s_%s" % [PLACES[c], "limp" if r == 0 else "active"]
			d.begin(m, load("res://data/ragdolls/humanoid.tres"), clip, at, back * 1.2, r == 0); dolls.append(d)
			var v := SubViewportContainer.new(); v.position = Vector2(c * 480, r * 540); add_child(v); var sv := SubViewport.new(); sv.size = Vector2i(480, 540); sv.world_3d = get_world_3d(); sv.msaa_3d = Viewport.MSAA_4X; v.add_child(sv)
			var cam := Camera3D.new(); sv.add_child(cam); cam.fov = 34; var low := -0.55 if PLACES[c] == "ledge" else 0.0
			cam.look_at_from_position(at + Vector3(3.6, 1.7 + low, 3.9), at + Vector3(0.45, 0.72 + low, -0.55))
			if PLACES[c] == "ledge": cam.look_at_from_position(at + Vector3(0.81, 0, 0.59) * 6.6 + back * 1.2 + Vector3.UP * 0.6, at + back * 0.55 + Vector3.UP * -0.35)
	for f in 190:
		await get_tree().process_frame; await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_jpg("%s/%04d.jpg" % [out, f], 0.92)
	for d in dolls:
		var speed := 0.0; var stretch := 0.0
		for p in d.parts: speed = maxf(speed, p.rigid.linear_velocity.length())
		print("DOLL ", d.name, " | ", d.why, " | hips now ", d.parts[0].rigid.global_position.snapped(Vector3.ONE * 0.01), " fastest part %.2f m/s" % speed)
	print("DONE"); get_tree().quit()
