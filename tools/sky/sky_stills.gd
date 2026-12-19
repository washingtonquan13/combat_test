extends SceneTree
## Sky stills of the real sky material (world/sky/quarry_day_sky.tres or
## quarry_dusk_sky.tres), windowed (Forward+, needs RenderingDevice for LUTs):
##   godot.console.exe --path . --resolution 320x180 --position 20,20 \
##       -s res://tools/sky/sky_stills.gd -- <out.png> [--mood day|dusk]
##       [--view a|b|c|char_up|sun_near|camp] [--quarry] [--set k=v,k=v] [--yaw deg] [--pitch deg] [--bench] [--size WxH] [--variants "k=v,k=v;k=v"] (keys: see _apply) [--sun3 (dusk light, sun 3 deg up)]
##       [--tod <hour>] [--timelapse [--hours "h,h,..."] [--elevs "deg,deg,..." [--dawn]]] [--day N]
## Without --quarry only the sky is drawn (fast, for iterating on clouds).
## With --quarry the goblin quarry is loaded and the still is taken from
## QUARRY_CAM_* (a hilltop looking out over the map edge). Uniform overrides
## are in memory only. Owner doc: docs/systems/sky.md.
## With --quarry the day/night rig (SkyDriver with a profile) sets the light
## and sky: --mood day/dusk pin it at Celestial.DAY_HOUR/DUSK_HOUR, --tod pins
## any hour. Sky-only with --tod or --timelapse also runs a rig. --timelapse
## pins TIMELAPSE_HOURS in turn (same camera, aimed off the day sun) and saves
## <out>_hHHMM.png for each; --hours pins those hours instead, and --elevs
## pins the hours where the sun stands at those elevations (evening side,
## morning with --dawn) and saves <out>_e+DD.DD.png. --day N moves the clock
## N game days on first (the moon's phase).
## --video <frames> [--from <hour>] [--every <n>]: one whole day as that many frames,
## <out>_f00000.jpg on (run with --fixed-fps 30). The clouds drift in step
## with the day, as if the game had been filmed and sped up.
## --span <hours> films that much instead of 24, and --cam "hour:yaw:pitch:fov;..."
## moves the camera between those poses (world yaw in deg, hours counted on past 24).
## --drift <x> slows the clouds to that share of the day's pace.
## --moons: eight nights at --tod, the camera on the moon, <out>_moon0.png on.
## --paint k=v,k=v: the area's painting with those fields changed, this run only.

const SIZE := Vector2i(960, 540)
const FOV := 75.0
const DAY_SUN := Vector3(-0.695772, 0.615662, 0.369949)
const DUSK_ELEV := 3.0  # goblin_quarry.gd DUSK_SUN_ELEVATION_DEG (11.59 before SKY-26)
const DUSK_YAW := -115.51
# GuardFire (raid camp watchman) in goblin_quarry.tscn: the "camp" view
# frames him from 7 m, 40 deg off the dusk sun's azimuth (readability check).
const GUARD_FIRE := Vector3(64.2, 3.0565, -8.6)
# View yaw offset from the sun's azimuth and pitch (deg): c = horizon, b = up.
# char_up = character camera mode (V) looking up: 1.6 m over the camp ground
# (--quarry only; elsewhere it is just the angle).
const VIEWS := {"a": [30.0, 12.0], "c": [90.0, 4.0], "b": [60.0, 25.0], "char_up": [90.0, 45.0], "sun_near": [10.0, 38.0], "camp": [0.0, 0.0]}
const CAMP_XZ := Vector2(66.0, -18.0)
const Celestial := preload("res://world/sky/celestial.gd")
const PROFILE := preload("res://world/sky/profiles/temperate.tres")
## A day in 12 stills: night, dawn, day, dusk, night.
const TIMELAPSE_HOURS: Array[float] = [0.0, 3.0, 5.5, 6.5, 8.0, 10.0, 12.0,
		Celestial.DAY_HOUR, 15.5, Celestial.DUSK_HOUR, 18.5, 21.0]
## Frames after each timelapse pin (about 18 are unsettled after a step).
const TIMELAPSE_FRAMES := 40


func _initialize() -> void:
	_run.call_deferred()


func _arg(name: String) -> String:
	var args := OS.get_cmdline_user_args()
	var i := args.find(name)
	return args[i + 1] if i >= 0 and i + 1 < args.size() else ""


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out := args[0] if args.size() > 0 else "res://reports/sky/sky_still.png"
	var mood := _arg("--mood") if _arg("--mood") != "" else "day"
	var view := _arg("--view") if _arg("--view") != "" else "c"
	var quarry := args.has("--quarry")
	var day := mood == "day"
	var timelapse := args.has("--timelapse")
	var tod := float(_arg("--tod")) if _arg("--tod") != "" else -1.0
	if tod < 0.0 and quarry:
		tod = Celestial.DAY_HOUR if day else Celestial.DUSK_HOUR
	var driver: SkyDriver
	root.size = Vector2i(320, 180)
	# --day N: the clock's day (moon phase N / 8; a pin keeps the day).
	var clock := root.get_node_or_null(^"GameClock")
	if clock and _arg("--day") != "":
		clock.seconds = float(_arg("--day")) * Celestial.DAY_SECONDS + clock.seconds

	var to_sun := DAY_SUN.normalized()
	if not day:
		var e := deg_to_rad(3.0 if args.has("--sun3") else DUSK_ELEV)
		var y := deg_to_rad(DUSK_YAW)
		to_sun = Vector3(sin(y) * cos(e), sin(e), cos(y) * cos(e))

	var sv := SubViewport.new()
	sv.size = SIZE if not args.has("--bench") else Vector2i(1920, 1080)
	if _arg("--size") != "":
		var wh := _arg("--size").split("x")
		sv.size = Vector2i(int(wh[0]), int(wh[1]))
	sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var mat: ShaderMaterial
	var cam_pos := Vector3(0, 25, 0)
	if quarry:
		var scene: Node = (load("res://world/goblin_quarry.tscn") as PackedScene).instantiate()
		root.add_child(scene)
		# Pinned before the first frame, so nothing renders at the clock's
		# own hour first.
		driver = scene.get_node("SkyDriver") as SkyDriver
		driver.pinned_hour = tod
		# --no-painting: a clear sky, without the area's painted clouds.
		if args.has("--no-painting"):
			driver.painting = null
		if _arg("--paint") != "":
			driver.painting = _changed_painting(driver.painting)
		driver.snap()
		for i in 10:
			await process_frame
		var we := scene.get_node("WorldEnvironment") as WorldEnvironment
		if not day:
			# The dusk still used to swap here and wait 5 frames; kept so
			# frame-timed things (grass wind) match the older stills.
			for i in 5:
				await process_frame
		mat = we.environment.sky.sky_material
		cam_pos = _hilltop(scene) if view != "char_up" else _camp_ground(scene)
		root.add_child(sv)
		preload("res://tools/render_preview.gd").attach(sv)
	else:
		sv.own_world_3d = true
		root.add_child(sv)
		preload("res://tools/render_preview.gd").attach(sv)
		var env: Environment = load("res://world/goblin_quarry/%s.tres"
				% ("quarry_environment" if day else "dusk_environment")).duplicate()
		env.volumetric_fog_enabled = false
		env.fog_enabled = false
		var sky := Sky.new()
		mat = (env.sky.sky_material as ShaderMaterial).duplicate()
		sky.sky_material = mat
		sky.radiance_size = Sky.RADIANCE_SIZE_64
		env.sky = sky
		var we := WorldEnvironment.new()
		we.environment = env
		sv.add_child(we)
		var sun := DirectionalLight3D.new()
		sun.basis = Basis.looking_at(-to_sun, Vector3.UP)
		sun.light_color = Color(1, 0.93, 0.8) if day else Color(1.0, 0.5, 0.28)  # goblin_quarry.gd DUSK_SUN_COLOR
		sun.light_energy = 2.3 if day else 2.5  # DUSK_SUN_ENERGY
		sv.add_child(sun)
		if tod >= 0.0 or timelapse:
			driver = SkyDriver.new()
			driver.world_environment = we
			driver.sun = sun
			driver.profile = PROFILE
			driver.pinned_hour = tod if tod >= 0.0 else Celestial.DAY_HOUR
			sv.add_child(driver)
			mat = we.environment.sky.sky_material
		else:
			var luts: Node = load("res://world/sky/sky_atmosphere_luts.gd").new()
			luts.sky_material = mat
			luts.sun = sun
			root.add_child(luts)
	if driver and (_arg("--set") != "" or _arg("--variants") != ""):
		# Overrides would be undone by the rig's next frame or step: keep the
		# pinned values and leave the rig only the cloud clock.
		driver.profile = null
	for kv in _arg("--set").split(",", false):
		_apply(kv, mat)

	var cam := Camera3D.new()
	cam.fov = float(_arg("--fov")) if _arg("--fov") != "" else FOV
	cam.far = 4000.0
	sv.add_child(cam)
	cam.position = cam_pos
	var camp_view := quarry and view == "camp"
	if camp_view:
		var target := GUARD_FIRE + Vector3(0, 0.9, 0)
		var off := Vector3(sin(deg_to_rad(DUSK_YAW + 40.0)), 0, cos(deg_to_rad(DUSK_YAW + 40.0))) * 7.0
		cam.position = _ground(root, GUARD_FIRE + off) + Vector3(0, 1.7, 0)
	var sun_yaw := atan2(to_sun.x, to_sun.z)
	var v: Array = VIEWS[view].duplicate()
	if _arg("--yaw") != "":
		v[0] = float(_arg("--yaw"))
	if _arg("--pitch") != "":
		v[1] = float(_arg("--pitch"))
	var yy := sun_yaw + deg_to_rad(v[0])
	var p := deg_to_rad(v[1])
	cam.basis = Basis.looking_at(Vector3(sin(yy) * cos(p), sin(p), cos(yy) * cos(p)), Vector3.UP)
	if camp_view:
		cam.look_at(GUARD_FIRE + Vector3(0, 0.9, 0), Vector3.UP)
	cam.current = true
	for i in (90 if quarry else 8):
		await process_frame
	await RenderingServer.frame_post_draw
	if args.has("--bench"):
		await _bench(sv)
		quit()
		return
	var path := ProjectSettings.globalize_path(out) if out.begins_with("res://") else out
	if args.has("--moons") and driver:
		await _moons(sv, driver, cam, tod, path)
		quit()
		return
	if _arg("--video") != "" and driver:
		await _video(sv, driver, cam, int(_arg("--video")), path)
		quit()
		return
	if timelapse and driver:
		for shot: Array in _timelapse_shots():
			driver.pinned_hour = shot[1]
			driver.snap()
			for f in TIMELAPSE_FRAMES:
				await process_frame
			await RenderingServer.frame_post_draw
			var hp := path.get_basename() + "_%s.png" % shot[0]
			sv.get_texture().get_image().save_png(hp)
			print("saved ", hp)
		quit()
		return
	sv.get_texture().get_image().save_png(path)
	print("saved ", path)
	# --variants "k=v,k=v;k=v": one more still per entry, same camera and
	# frame count, saved as <out>_v1.png, _v2.png ... (sky-only A/B).
	var variants := _arg("--variants").split(";", false)
	for i in variants.size():
		for kv in variants[i].split(",", false):
			_apply(kv, mat)
		for f in (30 if quarry else 8):
			await process_frame
		await RenderingServer.frame_post_draw
		var vp := path.get_basename() + "_v%d.png" % (i + 1)
		sv.get_texture().get_image().save_png(vp)
		print("saved ", vp)
	quit()


func _video(sv: SubViewport, driver: SkyDriver, cam: Camera3D, frames: int, path: String) -> void:
	var clock := root.get_node(^"GameClock")
	var from := float(_arg("--from")) if _arg("--from") != "" else 5.0
	var start: float = (floorf(clock.seconds / Celestial.DAY_SECONDS) + from / 24.0) * Celestial.DAY_SECONDS
	var span := float(_arg("--span")) if _arg("--span") != "" else 24.0
	var per_frame: float = Celestial.DAY_SECONDS * span / 24.0 / frames
	var poses := []
	for pose in _arg("--cam").split(";", false):
		poses.append(pose.split_floats(":"))
	var every := int(_arg("--every")) if _arg("--every") != "" else 1
	# The sky changes every frame here, so an incremental cubemap would never
	# finish and the ambient light would lag: redraw it whole each frame.
	driver.world_environment.environment.sky.process_mode = Sky.PROCESS_MODE_REALTIME
	var drift := float(_arg("--drift")) if _arg("--drift") != "" else 1.0
	driver.cloud_clock_rate *= per_frame * 30.0 * every * drift
	driver.pinned_hour = -1.0
	clock.set_process(false)
	for f in range(-10, frames, every):
		clock.seconds = start + maxi(f, 0) * per_frame
		if not poses.is_empty():
			_pose(cam, poses, from + maxf(f, 0.0) / frames * span)
		driver.snap()
		await process_frame
		await RenderingServer.frame_post_draw
		if f >= 0:
			sv.get_texture().get_image().save_jpg(path.get_basename() + "_f%05d.jpg" % f, 0.95)
	print("saved ", frames, " frames")


## The camera at hour on the --cam path, straight between poses.
func _pose(cam: Camera3D, poses: Array, hour: float) -> void:
	var i := 0
	while i < poses.size() - 2 and hour > poses[i + 1][0]:
		i += 1
	var a: PackedFloat64Array = poses[i]
	var b: PackedFloat64Array = poses[mini(i + 1, poses.size() - 1)]
	var t := clampf(inverse_lerp(a[0], b[0], hour), 0.0, 1.0) if b[0] > a[0] else 0.0
	var yaw := deg_to_rad(lerpf(a[1], b[1], t))
	var pitch := deg_to_rad(lerpf(a[2], b[2], t))
	cam.fov = lerpf(a[3], b[3], t)
	cam.basis = Basis.looking_at(Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)))


func _moons(sv: SubViewport, driver: SkyDriver, cam: Camera3D, tod: float, path: String) -> void:
	var clock := root.get_node(^"GameClock")
	clock.set_process(false)
	driver.pinned_hour = -1.0
	for night in 8:
		clock.seconds = (night + tod / 24.0) * Celestial.DAY_SECONDS
		driver.snap()
		cam.basis = Basis.looking_at(Celestial.moon_dir(tod / 24.0, clock.moon_phase()))
		for i in TIMELAPSE_FRAMES:
			await process_frame
		await RenderingServer.frame_post_draw
		sv.get_texture().get_image().save_png(path.get_basename() + "_moon%d.png" % night)


func _changed_painting(painting: SkyPainting) -> SkyPainting:
	var changed: SkyPainting = painting.duplicate()
	for kv in _arg("--paint").split(",", false):
		var v := kv.get_slice("=", 1).split_floats(":")
		changed.set(kv.get_slice("=", 0), Vector2(v[0], v[1]) if v.size() == 2 else v[0])
	return changed


## [file suffix, hour] pairs for --timelapse: TIMELAPSE_HOURS, or --hours
## "h,h,...", or --elevs "deg,deg,..." (sun elevations on the evening side,
## or the morning side with --dawn; suffix e<deg>).
func _timelapse_shots() -> Array:
	var shots := []
	if _arg("--elevs") != "":
		var sin_noon := sin(deg_to_rad(90.0 - Celestial.elevation_deg(Celestial.DEFAULT_POLE)))
		for s in _arg("--elevs").split(",", false):
			var e := float(s)
			var ha := acos(clampf(sin(deg_to_rad(e)) / sin_noon, -1.0, 1.0))
			if OS.get_cmdline_user_args().has("--dawn"):
				ha = -ha
			shots.append(["e%+06.2f" % e, (ha / TAU + 0.5) * 24.0])
		return shots
	var hours: Array = TIMELAPSE_HOURS
	if _arg("--hours") != "":
		hours = Array(_arg("--hours").split(",", false)).map(func(s: String) -> float: return float(s))
	for h: float in hours:
		shots.append(["h%02d%02d" % [int(h), int(fmod(h, 1.0) * 60.0)], h])
	return shots


## One "key=value" override. Plain keys are sky shader parameters; also
## sun_elev (deg, dusk yaw), sun_energy, sun_color (r:g:b), sun_fog,
## env.<property> (float) on the scene's Environment; r:g:b sets a vec3 uniform;
## sun_sky_mode (0/1/2); global.<name>=v or x:y:z sets a shader global.
func _apply(kv: String, mat: ShaderMaterial) -> void:
	var pair := kv.split("=")
	var k := pair[0]
	var sun := root.find_children("*", "DirectionalLight3D", true, false)[0] as DirectionalLight3D
	if k == "wind_sheet":  # a tools/sky/paint_sheet.py PNG, read from disk
		var img := Image.load_from_file(ProjectSettings.globalize_path(pair[1]))
		img.generate_mipmaps()
		mat.set_shader_parameter(k, ImageTexture.create_from_image(img))
	elif k == "paint_depth":
		var xy := pair[1].split(":")
		mat.set_shader_parameter(k, Vector2(float(xy[0]), float(xy[1])))
	elif k == "sun_elev":
		var e := deg_to_rad(float(pair[1]))
		var y := deg_to_rad(DUSK_YAW)
		sun.basis = Basis.looking_at(-Vector3(sin(y) * cos(e), sin(e), cos(y) * cos(e)))
	elif k == "sun_energy":
		sun.light_energy = float(pair[1])
	elif k == "sun_fog":
		sun.light_volumetric_fog_energy = float(pair[1])
	elif k == "sun_sky_mode":  # DirectionalLight3D.SkyMode: 0 both, 1 light only, 2 sky only
		sun.sky_mode = int(pair[1]) as DirectionalLight3D.SkyMode
	elif k == "sun_color":
		var c := pair[1].split(":")
		sun.light_color = Color(float(c[0]), float(c[1]), float(c[2]))
	elif k.begins_with("global."):  # a shader global: global.sky_moon_dir=x:y:z
		var g := pair[1].split(":")
		var gv: Variant = float(g[0]) if g.size() == 1 \
				else Vector3(float(g[0]), float(g[1]), float(g[2]))
		RenderingServer.global_shader_parameter_set(StringName(k.substr(7)), gv)
	elif k.begins_with("env."):
		var we := root.find_children("*", "WorldEnvironment", true, false)[0] as WorldEnvironment
		we.environment.set(k.substr(4), float(pair[1]))
	elif pair[1].contains(":"):
		var v := pair[1].split(":")
		mat.set_shader_parameter(k, Vector3(float(v[0]), float(v[1]), float(v[2])))
	else:
		mat.set_shader_parameter(k, float(pair[1]))


func _ground(scene: Node, at: Vector3) -> Vector3:
	var t := scene.find_child("*Terrain3D*", true, false)
	var h := at.y
	if t != null and t.get("data") != null:
		var th: float = t.data.get_surface_height(Vector3(at.x, 0, at.z))
		if not is_nan(th):
			h = th
	return Vector3(at.x, h, at.z)


## --bench: median GPU ms of 400 frames with the sky, then with a colour
## background (the sky's own cost is the difference).
func _bench(sv: SubViewport) -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var rid := sv.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid, true)
	var env := (root.find_children("*", "WorldEnvironment", true, false)[0] as WorldEnvironment).environment
	var res := []
	for pass_i in 2:
		if pass_i == 1:
			env.background_mode = Environment.BG_COLOR
			env.background_color = Color(0.4, 0.55, 0.7)
		for i in 120:
			await process_frame
		var ms := []
		for i in 400:
			await process_frame
			ms.append(RenderingServer.viewport_get_measured_render_time_gpu(rid))
		ms.sort()
		res.append(ms[200])
	print("bench: sky %.2f ms, no sky %.2f ms, sky cost %.2f ms" % [res[0], res[1], res[0] - res[1]])


## The camp ground, 1.6 m up (eye height).
func _camp_ground(scene: Node) -> Vector3:
	var t := scene.find_child("*Terrain3D*", true, false)
	var h := 0.0
	if t != null and t.get("data") != null:
		h = t.data.get_surface_height(Vector3(CAMP_XZ.x, 0, CAMP_XZ.y))
	return Vector3(CAMP_XZ.x, h + 1.6, CAMP_XZ.y)


## Highest terrain point near the map's sunward-perpendicular edge, 1.7 m up.
func _hilltop(scene: Node) -> Vector3:
	var t := scene.find_child("*Terrain3D*", true, false)
	if t != null and t.get("data") != null:
		var best := Vector3(0, -INF, 0)
		for x in range(40, 120, 4):
			for z in range(-10, 60, 4):
				var h: float = t.data.get_surface_height(Vector3(x, 0, z))
				if not is_nan(h) and h > best.y:
					best = Vector3(x, h, z)
		return best + Vector3(0, 1.7, 0)
	return Vector3(80, 14, 30)
