extends Node
## Both body-lab bodies playing the game's own clips, filmed to files. Not part of the game.
##   godot --position 1960,40 res://tools/body_lab/godot/body_stage.tscn -- --out=DIR [--clips=idle,run] [--check]
##   ... -- --stills=DIR [--only=male] [--views=face,eye] [--eye=brown]   painted skin and real eyes, one picture per view

const Helpers := preload("res://tools/body_lab/godot/body_helpers.gd")
const Look := preload("res://tools/body_lab/godot/body_look.gd")
const DATA := "res://reports/body_lab/godot/"
const SETS := ["locomotion", "weapon", "unarmed"]
const FPS := 30

var _view: SubViewport
var _camera: Camera3D
var _bodies: Array[Dictionary] = []


func _ready() -> void:
	var opt := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=")
		opt[kv[0]] = kv[1] if kv.size() > 1 else "1"
	_stage()
	if opt.has("stills"):
		await _stills(opt)
		get_tree().quit()
		return
	for b: String in opt.get("bodies", "male,female").split(","):   # e.g. --bodies=female_harpy
		var one := _body(b)
		if opt.has("dress"):
			var kind := b.get_slice("_", 0)
			Look.dress(one.mesh, kind, "light", "hazel" if kind == "male" else "brown")
		_bodies.append(one)
	if opt.has("check"):
		for b in _bodies:
			_check(b)
	await _film(opt)
	get_tree().quit()


func _stage() -> void:
	_view = SubViewport.new()
	_view.size = Vector2i(1280, 720)
	_view.msaa_3d = Viewport.MSAA_4X
	_view.own_world_3d = true
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_view)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.62, 0.65, 0.69)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.8, 0.87, 1.0)
	env.ambient_light_energy = 0.45
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.ssao_enabled = true
	var we := WorldEnvironment.new()
	we.environment = env
	_view.add_child(we)
	for l: Array in [[Vector3(-42, 38, 0), 1.5, true], [Vector3(-20, -140, 0), 0.6, false]]:
		var sun := DirectionalLight3D.new()
		sun.rotation_degrees = l[0]
		sun.light_energy = l[1]
		sun.shadow_enabled = l[2]
		sun.directional_shadow_max_distance = 12.0
		_view.add_child(sun)
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(30, 30)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.42, 0.44, 0.47)
	plane.material = mat
	floor_mesh.mesh = plane
	_view.add_child(floor_mesh)
	_camera = Camera3D.new()
	_camera.fov = 30
	_view.add_child(_camera)


func _body(body: String) -> Dictionary:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	const MAKE_TANGENTS := 8
	var err := doc.append_from_file(ProjectSettings.globalize_path(DATA + body + ".glb"), state, MAKE_TANGENTS)
	assert(err == OK)
	var root := doc.generate_scene(state)
	_view.add_child(root)
	var skeleton: Skeleton3D = root.find_children("*", "Skeleton3D", true, false)[0]
	var mesh: MeshInstance3D = root.find_children("*", "MeshInstance3D", true, false)[0]
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DATA + body + ".json"))
	skeleton.motion_scale = data.hips
	var helpers := Helpers.new()
	skeleton.add_child(helpers)
	helpers.setup(data, mesh)
	var player := AnimationPlayer.new()
	root.add_child(player)
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var library := AnimationLibrary.new()
	for s: String in SETS:
		var source: AnimationLibrary = load("res://assets/%s_animations.tres" % s)
		for clip in source.get_animation_list():
			if library.has_animation(clip):
				continue
			var anim: Animation = source.get_animation(clip).duplicate()
			for t in range(anim.get_track_count() - 1, -1, -1):
				var bone := anim.track_get_path(t).get_concatenated_subnames()
				if skeleton.find_bone(bone) < 0 or anim.track_get_type(t) == Animation.TYPE_SCALE_3D:
					anim.remove_track(t)
				else:
					anim.track_set_path(t, NodePath(str(root.get_path_to(skeleton)) + ":" + bone))
			library.add_animation(clip, anim)
	player.add_animation_library("", library)
	print("[stage] ", body, " bones ", skeleton.get_bone_count(), " shapes ", mesh.get_blend_shape_count())
	return {name = body, root = root, skeleton = skeleton, mesh = mesh, helpers = helpers, player = player, data = data}


## Put the two poses worked out in Python on the skeleton and compare every helper bone and shape.
func _check(b: Dictionary) -> void:
	var skeleton: Skeleton3D = b.skeleton
	var bind := {}
	var skin: Skin = b.mesh.skin
	for i in skin.get_bind_count():
		var n := skin.get_bind_name(i)
		bind[n if n else StringName(skeleton.get_bone_name(skin.get_bind_bone(i)))] = skin.get_bind_pose(i)
	b.helpers.apply()
	for pose: String in b.data.check:
		var want := {}
		for bone: String in b.data.check[pose].bones:
			var v: Array = b.data.check[pose].bones[bone]
			want[bone] = Transform3D(Basis(Vector3(v[0][0], v[0][1], v[0][2]), Vector3(v[0][3], v[0][4], v[0][5]),
					Vector3(v[0][6], v[0][7], v[0][8])), Vector3(v[1][0], v[1][1], v[1][2]))
		var helper_names: Array = b.data.helpers.map(func(h: Dictionary) -> String: return h.bone)
		for i in skeleton.get_bone_count():
			var bone := skeleton.get_bone_name(i)
			if bone in helper_names:
				continue
			var up := skeleton.get_bone_parent(i)
			var at := skeleton.get_bone_global_pose(up) if up >= 0 else Transform3D.IDENTITY
			skeleton.set_bone_pose(i, at.affine_inverse() * want[bone] * (bind[bone] as Transform3D).affine_inverse())
		b.helpers.apply()
		var off := 0.0
		var which := ""
		for bone: String in want:
			var got: Transform3D = skeleton.get_bone_global_pose(skeleton.find_bone(bone)) * bind[bone]
			var near := (bind[bone] as Transform3D).affine_inverse().origin
			for d: Vector3 in [Vector3.ZERO, Vector3(0.1, 0, 0), Vector3(0, 0.1, 0), Vector3(0, 0, 0.1)]:
				var e := (got * (near + d)).distance_to(want[bone] * (near + d))
				if e > off:
					off = e
					which = bone
		var shape_off := 0.0
		for n: String in b.data.check[pose].shapes:
			var got: float = b.mesh.get_blend_shape_value(b.mesh.find_blend_shape_by_name(n))
			shape_off = maxf(shape_off, absf(got - b.data.check[pose].shapes[n]))
		print("[check] %s %s: worst bone %.3f mm (%s), worst shape amount %.4f" % [b.name, pose, off * 1000.0, which, shape_off])
	skeleton.reset_bone_poses()


func _film(opt: Dictionary) -> void:
	var out: String = opt.get("out", "")
	var clips: PackedStringArray = opt.get("clips", "idle,walk,run,Swing").split(",")
	var limit := float(opt.get("seconds", "3"))
	if opt.has("feet"):
		for clip in clips:
			_feet(clip)
		return
	for clip in clips:
		if not _bodies[0].player.has_animation(clip):
			print("[stage] no clip ", clip, " in ", _bodies[0].player.get_animation_list())
			continue
		var anim: Animation = _bodies[0].player.get_animation(clip)
		var length := maxf(minf(anim.length, limit), limit if anim.loop_mode else 0.0)
		DirAccess.make_dir_recursive_absolute(out + "/" + clip)
		for b in _bodies:
			b.player.play(clip)
		for f in int(length * FPS):
			for i in _bodies.size():
				var b := _bodies[i]
				if f:
					b.player.advance(1.0 / FPS)
				else:
					b.player.seek(0.0, true)
				var hips: Vector3 = b.skeleton.get_bone_pose_position(b.skeleton.find_bone("Hips"))
				b.root.position = Vector3(-0.65 + 1.3 * i - hips.x, 0, -hips.z)
			var turn := deg_to_rad(float(opt.get("turn", "30"))) + f / float(FPS) * float(opt.get("spin", "0"))
			_camera.position = Vector3(sin(turn), 0.16, cos(turn)) * 4.6 + Vector3(0, 0.9, 0)
			_camera.look_at(Vector3(0, 0.92, 0))
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
			_view.get_texture().get_image().save_jpg("%s/%s/%04d.jpg" % [out, clip, f], 0.92)
		print("[stage] ", clip, " ", int(length * FPS), " frames")


## How far the lowest toe and heel bones sit from where they stand at rest, over a clip.
func _feet(clip: String) -> void:
	for b in _bodies:
		var skeleton: Skeleton3D = b.skeleton
		var line := "[feet] %s %s:" % [b.name, clip]
		skeleton.reset_bone_poses()
		var bones := ["LeftToes", "RightToes", "LeftFoot", "RightFoot"]
		var rest := bones.map(func(n: String) -> float: return skeleton.get_bone_global_rest(skeleton.find_bone(n)).origin.y)
		b.player.play(clip)
		b.player.seek(0.0, true)
		var low := [9.0, 9.0, 9.0, 9.0]
		var steps := int(b.player.get_animation(clip).length * FPS)
		for f in steps:
			for i in 4:
				low[i] = minf(low[i], skeleton.get_bone_global_pose(skeleton.find_bone(bones[i])).origin.y - rest[i])
			b.player.advance(1.0 / FPS)
		for i in 4:
			line += " %s %+.1f cm" % [bones[i], low[i] * 100.0]
		print(line)


## Close and far pictures of each body standing in the first frame of the idle clip.
func _stills(opt: Dictionary) -> void:
	_view.size = Vector2i(1100, 1100)
	_view.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
	_soft_light(opt)
	Look.bumps = opt.get("off", "") != "bumps"
	Look.creases = float(opt.get("crease", "0.9"))
	Look.bleed = float(opt.get("bleed", "0.18"))
	DirAccess.make_dir_recursive_absolute(opt.stills)
	for body: String in opt.get("only", "male,female").split(","):
		var b := _body(body)
		var kind := body.get_slice("_", 0)            # female_harpy dresses and wears the brows of the female
		Look.dress(b.mesh, kind, "light", opt.get("eye", "hazel" if kind == "male" else "brown"))
		Look.add_hair(b.skeleton, kind, Color(0.17, 0.10, 0.062) if kind == "male" else Color(0.15, 0.085, 0.055))
		b.player.play("idle")
		b.player.seek(0.0, true)
		var skeleton: Skeleton3D = b.skeleton
		var hips: Vector3 = skeleton.get_bone_pose_position(skeleton.find_bone("Hips"))
		b.root.position = Vector3(-hips.x, 0, -hips.z)
		await get_tree().process_frame
		var head_bone := skeleton.find_bone("Head")
		var head: Transform3D = b.root.transform * skeleton.get_bone_global_pose(head_bone) * skeleton.get_bone_global_rest(head_bone).affine_inverse()
		var eye := Look.eye_middle(b.mesh)
		var level := Vector3(0, eye.y, eye.z)
		var palm: Vector3 = b.root.transform * skeleton.get_bone_global_pose(skeleton.find_bone("LeftMiddleProximal")).origin
		var top: float = eye.y + 0.13
		# where to look, from which side, how tall the picture is in metres
		var views := {
			full = [Vector3(0, top * 0.5, 0), Vector3(0.35, 0.05, 1), top * 1.1],
			back = [Vector3(0, top * 0.5, 0), Vector3(-0.35, 0.05, -1), top * 1.1],
			bust = [head * (level - Vector3(0, 0.12, 0.05)), head.basis * Vector3(0.45, 0.05, 1), 0.62],
			face = [head * (level - Vector3(0, 0.03, 0.04)), head.basis * Vector3(0, 0.03, 1), 0.32],
			face34 = [head * (level - Vector3(0, 0.03, 0.05)), head.basis * Vector3(0.7, 0.05, 1), 0.32],
			eye = [head * eye, head.basis * Vector3(0.1, 0.03, 1), 0.055],
			eyeside = [head * eye, head.basis * Vector3(0.9, 0.25, 1), 0.045],
			hand = [palm, Vector3(1, 0.1, 0.5), 0.26],
		}
		for v: String in opt.get("views", "full,back,bust,face,face34,eye,eyeside,hand").split(","):
			var aim: Vector3 = views[v][0]
			_camera.fov = 22
			_camera.near = 0.02
			_camera.position = aim + (views[v][1] as Vector3).normalized() * (views[v][2] * 0.5 / tan(deg_to_rad(11.0)))
			_camera.look_at(aim)
			for i in 6:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			_view.get_texture().get_image().save_png("%s/%s_%s.png" % [opt.stills, body, v])
		print("[stills] ", body)
		b.root.free()


## A pale sky to light the skin softly and give the eyes something to reflect, with one warm main light.
func _soft_light(opt: Dictionary) -> void:
	var env: Environment = (_view.find_children("*", "WorldEnvironment", true, false)[0] as WorldEnvironment).environment
	var paint := ProceduralSkyMaterial.new()
	paint.sky_top_color = Color(0.60, 0.63, 0.68)
	paint.sky_horizon_color = Color(0.76, 0.765, 0.77)
	paint.ground_bottom_color = Color(0.16, 0.15, 0.14)
	paint.ground_horizon_color = paint.sky_horizon_color   # no hard horizon line reflected across the eyes
	paint.sky_curve = 0.6
	paint.ground_curve = 0.6
	paint.energy_multiplier = float(opt.get("sky", "0.5"))   # dims reflections too; the fill setting alone leaves shaded skin shining
	env.sky = Sky.new()
	env.sky.sky_material = paint
	RenderingServer.sub_surface_scattering_set_quality(RenderingServer.SUB_SURFACE_SCATTERING_QUALITY_HIGH)
	RenderingServer.directional_shadow_atlas_set_size(8192, false)
	RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_ULTRA)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.ambient_light_energy = float(opt.get("fill", "0.5"))
	env.tonemap_exposure = 0.85
	var off: String = opt.get("off", "")                        # switch one effect off, to find where a flaw comes from
	if off == "ao":
		env.ssao_enabled = false
	if off == "sss":
		RenderingServer.sub_surface_scattering_set_quality(RenderingServer.SUB_SURFACE_SCATTERING_QUALITY_DISABLED)
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.12
	env.adjustment_saturation = 1.15
	for sun: DirectionalLight3D in _view.find_children("*", "DirectionalLight3D", true, false):
		sun.light_angular_distance = float(opt.get("sunsize", "0"))
		sun.directional_shadow_max_distance = 6.0
		if sun.shadow_enabled:
			sun.rotation_degrees.y = float(opt.get("key", "66"))     # main light from the side: shows the shape of a face
			sun.light_color = Color(1.0, 0.95, 0.88)
			sun.shadow_blur = 3.0   # the size-based soft shadow (light_angular_distance) speckles shaded skin, so blur it plainly
			sun.shadow_bias = float(opt.get("bias", "0.04"))
			sun.shadow_normal_bias = float(opt.get("nbias", "1.2"))
		else:
			sun.light_specular = 0.15   # the second light has no shadow, so its shine would streak the shaded side of the nose
