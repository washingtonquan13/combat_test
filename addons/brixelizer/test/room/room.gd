# Test room for Brixelizer GI next to SDFGI. Options come after "--" as key=value:
# mode=none|sdfgi|brix|ref  cams=main,tent,corridor  cell=0.2  frames=240  out=<file prefix>
# lamp=1 sun=1  only=0 (1: bounced light alone)  debug=-1  res=2  bench=0  movie=0  furnace=0  trace=0
extends Node3D

const THIN := 0.05
var o := {"mode": "brix", "cams": "main", "cell": "0.2", "frames": "240", "out": "", "lamp": "1", "sun": "1", "only": "0", "debug": "-1", "res": "2", "bench": "0", "movie": "0", "furnace": "0", "trace": "0", "gain": "1", "spec": "0", "cascades": "4", "stats": "0", "mover": "0", "conv": "", "lampseq": "0", "gi": "1", "dump": "0"}
var cams := {
	"main": [Vector3(3.1, 1.75, 2.75), Vector3(-1.6, 0.75, -1.6), 68.0],
	"tent": [Vector3(-0.9, 1.5, 0.9), Vector3(-2.6, 0.35, -1.6), 60.0],
	"corridor": [Vector3(3.4, 1.6, -3.9), Vector3(-2.5, 1.0, -3.5), 70.0],
	"base": [Vector3(0.6, 1.2, -0.6), Vector3(-0.6, 0.35, -3.0), 60.0]}
var env := Environment.new()
var cam := Camera3D.new()
var lamp := OmniLight3D.new()
var bulb: MeshInstance3D
var sun := DirectionalLight3D.new()
var prims: Array = [] # {node, half, type, albedo, xform, moving}
var materials: Array[ShaderMaterial] = []
var mover: Dictionary
var shared := {"active": false, "frame": 0, "ok": true}
var bx: Object
var ref: Reference
var size: Vector2i

func add(type: int, half: Vector3, pos: Vector3, albedo: Color, rot := Vector3.ZERO, rough := 0.8) -> Dictionary:
	var m: PrimitiveMesh
	if type == 0:
		m = BoxMesh.new(); m.size = half * 2.0
	elif type == 1:
		m = SphereMesh.new(); m.radius = half.x; m.height = half.x * 2.0; m.radial_segments = 48; m.rings = 24
	else:
		m = CapsuleMesh.new(); m.radius = half.x; m.height = 2.0 * (half.x + half.y); m.radial_segments = 32; m.rings = 8
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://room/surface.gdshader")
	mat.set_shader_parameter("albedo", albedo)
	mat.set_shader_parameter("rough", rough)
	materials.append(mat)
	var n := MeshInstance3D.new()
	n.mesh = m; n.material_override = mat; n.position = pos; n.rotation_degrees = rot
	n.gi_mode = GeometryInstance3D.GI_MODE_STATIC
	add_child(n)
	var d := {"node": n, "half": half, "type": type, "albedo": albedo, "xform": n.transform}
	prims.append(d)
	return d

func build() -> void:
	var white := Color(0.78, 0.76, 0.72); var red := Color(0.8, 0.12, 0.08); var green := Color(0.12, 0.62, 0.14)
	add(0, Vector3(15, 0.1, 15), Vector3(0, -0.1, 0), Color(0.62, 0.58, 0.52)) # floor and ground outside
	add(0, Vector3(4.2, 0.1, 3.85), Vector3(0, 3.1, -0.65), white) # ceiling, over the corridor too
	add(0, Vector3(0.1, 1.5, 3.85), Vector3(-4.1, 1.5, -0.65), red)
	# Green wall with a doorway, z -1.0 .. 0.2, 2.1 high
	add(0, Vector3(0.1, 1.5, 1.75), Vector3(4.1, 1.5, -2.75), green)
	add(0, Vector3(0.1, 1.5, 1.5), Vector3(4.1, 1.5, 1.7), green)
	add(0, Vector3(0.1, 0.45, 0.6), Vector3(4.1, 2.55, -0.4), green)
	add(0, Vector3(4.0, 1.5, 0.1), Vector3(0, 1.5, 3.1), white) # front wall, behind the camera
	add(0, Vector3(4.0, 1.5, THIN * 0.5), Vector3(0, 1.5, -3.0 - THIN * 0.5), white) # the 5 cm wall
	add(0, Vector3(4.0, 1.5, 0.1), Vector3(0, 1.5, -4.4), white) # far side of the dark corridor
	# Tent: two 1 cm sheets leaning on each other, feet on the floor
	var s := 0.75; var a := 50.0
	for side: float in [-1.0, 1.0]:
		var c := Vector3(-2.6 + side * s * cos(deg_to_rad(a)), s * sin(deg_to_rad(a)), -1.6)
		add(0, Vector3(s, 0.005, 0.8), c, Color(0.75, 0.7, 0.55), Vector3(0, 0, -side * a))
	add(0, Vector3(0.4, 0.4, 0.4), Vector3(0.1, 0.4, -2.3), Color(0.55, 0.36, 0.2), Vector3(0, 20, 0))
	add(0, Vector3(0.3, 0.3, 0.3), Vector3(0.15, 1.1, -2.3), Color(0.55, 0.36, 0.2), Vector3(0, -12, 0))
	add(0, Vector3(0.35, 0.35, 0.35), Vector3(-3.2, 0.35, 1.0), Color(0.55, 0.36, 0.2), Vector3(0, 35, 0))
	add(1, Vector3.ONE * 0.45, Vector3(1.7, 0.45, -1.5), Color(0.5, 0.5, 0.5))
	add(2, Vector3(0.24, 0.65, 0.24), Vector3(-1.0, 0.89, -0.6), Color(0.5, 0.5, 0.5))
	if o.mover == "1" or o.movie == "1":
		mover = add(0, Vector3(0.4, 0.7, 0.4), mover_at(0.0), Color(0.85, 0.75, 0.1))
		mover.node.gi_mode = GeometryInstance3D.GI_MODE_DYNAMIC

func mover_at(t: float) -> Vector3:
	return Vector3(1.4 - 1.2 * cos(t * TAU / 10.0), 0.7, 0.5)
func lamp_at(t: float) -> Vector3:
	return Vector3(-1.2 + 2.2 * sin(t * TAU / 5.0), 2.2, -1.0 + 0.9 * cos(t * TAU / 5.0))

func sky_color(d: Vector3) -> Color:
	var c := Vector3(0.75, 0.82, 0.9).lerp(Vector3(0.25, 0.42, 0.75), sqrt(maxf(d.y, 0.0))) if d.y > 0.0 else Vector3(0.3, 0.28, 0.25)
	c *= sky_scale()
	return Color(c.x, c.y, c.z)
func sky_scale() -> float:
	return 1.0 if o.sun == "1" else 0.02

func make_cube() -> RID:
	var rd := RenderingServer.get_rendering_device()
	var tf := RDTextureFormat.new()
	tf.texture_type = RenderingDevice.TEXTURE_TYPE_CUBE; tf.width = 64; tf.height = 64; tf.array_layers = 6
	tf.format = RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
	tf.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT
	var layers: Array[PackedByteArray] = []
	for face in 6:
		var img := Image.create_empty(64, 64, false, Image.FORMAT_RGBAH)
		for y in 64: for x in 64:
			var u := (x + 0.5) / 32.0 - 1.0; var v := (y + 0.5) / 32.0 - 1.0
			var d: Vector3 = [Vector3(1, -v, -u), Vector3(-1, -v, u), Vector3(u, 1, v), Vector3(u, -1, -v), Vector3(u, -v, 1), Vector3(-u, -v, -1)][face]
			img.set_pixel(x, y, Color.WHITE if o.furnace != "0" else sky_color(d.normalized()))
		layers.append(img.get_data())
	return rd.texture_create(tf, RDTextureView.new(), layers)

func make_noise() -> Array:
	var rd := RenderingServer.get_rendering_device()
	var data := FileAccess.get_file_as_bytes("res://room/blue_noise.bin") # 16 frames, 128x128 RG8
	var a := []
	for i in 16:
		var tf := RDTextureFormat.new()
		tf.width = 128; tf.height = 128; tf.format = RenderingDevice.DATA_FORMAT_R8G8_UNORM
		tf.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT
		a.append(rd.texture_create(tf, RDTextureView.new(), [data.slice(i * 32768, (i + 1) * 32768)]))
	return a

func as_texture(rid: RID) -> Texture2DRD:
	var t := Texture2DRD.new()
	t.texture_rd_rid = rid
	return t

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		if kv.size() == 2: o[kv[0]] = kv[1]
	size = get_window().size
	print("size ", size, " options ", o)
	if o.furnace == "2":
		add(0, Vector3(6, 0.1, 6), Vector3(0, -0.1, 0), Color(0.5, 0.5, 0.5))
	elif o.furnace == "1":
		add(1, Vector3.ONE * 0.45, Vector3(1.7, 0.45, -1.5), Color(0.5, 0.5, 0.5))
	else:
		build()
	var sky := Sky.new(); var sm := ShaderMaterial.new()
	sm.shader = preload("res://room/sky.gdshader"); sm.set_shader_parameter("scale", sky_scale())
	sky.sky_material = sm; sky.process_mode = Sky.PROCESS_MODE_QUALITY
	env.background_mode = Environment.BG_SKY; env.sky = sky
	# No ambient light and no sky reflections in any mode: everything that is not direct light is bounced light.
	env.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR if o.debug != "-1" else Environment.TONE_MAPPER_FILMIC
	env.tonemap_white = 4.0
	var we := WorldEnvironment.new(); we.environment = env
	add_child(we)
	lamp.light_color = Color(1.0, 0.72, 0.42); lamp.light_energy = 2.6; lamp.omni_range = 12.0; lamp.omni_attenuation = 2.0
	lamp.shadow_enabled = true; lamp.position = lamp_at(0.0) if o.movie == "1" else Vector3(-0.9, 2.3, -1.2); lamp.light_specular = 1.0
	lamp.shadow_bias = 0.03; lamp.visible = o.lamp == "1"
	add_child(lamp)
	var sm2 := SphereMesh.new(); sm2.radius = 0.06; sm2.height = 0.12
	bulb = MeshInstance3D.new(); bulb.mesh = sm2; bulb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; bulb.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	var bm := StandardMaterial3D.new(); bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; bm.albedo_color = Color(1.0, 0.85, 0.6)
	bulb.material_override = bm; bulb.visible = lamp.visible and o.only != "1"; bulb.position = lamp.position
	add_child(bulb)
	sun.light_energy = 3.0; sun.light_color = Color(1.0, 0.95, 0.88); sun.shadow_enabled = true; sun.visible = o.sun == "1"
	sun.directional_shadow_max_distance = 25.0; sun.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	add_child(sun)
	sun.look_at_from_position(Vector3(5, 4.2, 1.2), Vector3.ZERO)
	for m in materials: m.set_shader_parameter("gi_gain", float(o.gain))
	if o.spec == "1": materials[0].set_shader_parameter("spec", 0.5); materials[0].set_shader_parameter("rough", 0.25)
	add_child(cam); cam.near = 0.05; cam.far = 60.0; cam.current = true
	if o.mode == "sdfgi":
		env.sdfgi_enabled = true; env.sdfgi_min_cell_size = float(o.cell); env.sdfgi_use_occlusion = true
		env.sdfgi_read_sky_light = true
		if o.conv != "": RenderingServer.environment_set_sdfgi_frames_to_converge(int(o.conv))
	elif o.mode == "brix": setup_brix()
	elif o.mode == "ref": setup_ref()
	if o.dump == "1" and not bx and not ref:
		shared.active = true
		var c := Compositor.new(); c.compositor_effects = [GIEffect.new(GIEffect.Job.KEEP_PICTURE, shared)]
		cam.compositor = c
	run()

func use_effects() -> void:
	var c := Compositor.new()
	c.compositor_effects = [GIEffect.new(GIEffect.Job.BEFORE_LIGHTING, shared), GIEffect.new(GIEffect.Job.KEEP_PICTURE, shared)]
	cam.compositor = c
	for m in materials: m.set_shader_parameter("gi_on", 1.0)

func setup_brix() -> void:
	bx = ClassDB.instantiate("BrixelizerGI")
	var ids := []
	for p in prims:
		var a: Array = p.node.mesh.get_mesh_arrays()
		ids.append(bx.add_mesh(a[Mesh.ARRAY_VERTEX], a[Mesh.ARRAY_INDEX]))
	var ok: bool = bx.setup({"shader_dir": "res://addons/brixelizer/shaders", "width": size.x, "height": size.y, "voxel_size": float(o.cell), "cascades": int(o.cascades), "resolution": int(o.res), "stats": o.stats == "1", "gi": o.gi == "1", "specular": o.spec == "1"})
	print("setup ", ok)
	if not ok: get_tree().quit(1); return
	for i in prims.size():
		prims[i].id = ids[i]
		if prims[i] != mover: bx.add_static(ids[i], prims[i].node.transform)
	if mover: bx.set_dynamic([mover.id, mover.node.transform])
	bx.set_params({"debug": int(o.debug), "center": Vector3(0, 1.4, -0.6), "gi_from_frame": 24})
	bx.trace(int(o.trace))
	shared.bx = bx; shared.env = make_cube(); shared.noise = make_noise(); shared.active = true
	for m in materials:
		m.set_shader_parameter("gi_diffuse", as_texture(bx.get_texture("diffuse")))
		if o.spec == "1":
			m.set_shader_parameter("gi_specular", as_texture(bx.get_texture("specular"))); m.set_shader_parameter("gi_spec_gain", 1.0)
	use_effects()

func setup_ref() -> void:
	ref = Reference.new(prims, size)
	ref.lamp = lamp.position; ref.lamp_range = lamp.omni_range
	var lc := lamp.light_color.srgb_to_linear() * lamp.light_energy; var sc := sun.light_color.srgb_to_linear() * sun.light_energy
	ref.lamp_color = Vector3(lc.r, lc.g, lc.b) * float(lamp.visible); ref.sun_color = Vector3(sc.r, sc.g, sc.b) * float(sun.visible)
	ref.sun_dir = sun.global_basis.z; ref.sky_scale = sky_scale()
	shared.reference = ref; shared.active = true
	for m in materials: m.set_shader_parameter("gi_diffuse", as_texture(ref.out))
	use_effects()

func frames(n: int) -> void:
	for i in n: await get_tree().process_frame

func shoot(path: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)

func run() -> void:
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	if bx and o.debug != "-1":
		var r := TextureRect.new(); r.texture = as_texture(bx.get_texture("debug")); r.set_anchors_preset(Control.PRESET_FULL_RECT)
		add_child(r)
	if o.only == "1" and (bx or ref): # The bounced light alone, drawn over the picture
		var r := ColorRect.new(); r.set_anchors_preset(Control.PRESET_FULL_RECT)
		var cs := Shader.new()
		cs.code = "shader_type canvas_item; uniform sampler2D t : filter_nearest; void fragment() { COLOR = vec4(pow(texture(t, UV).rgb, vec3(1.0 / 2.2)), 1.0); }"
		var cm := ShaderMaterial.new(); cm.shader = cs; cm.set_shader_parameter("t", materials[0].get_shader_parameter("gi_diffuse"))
		r.material = cm; add_child(r)
	for c: String in o.cams.split(","):
		var k: Array = cams[c]
		cam.fov = k[2]; cam.look_at_from_position(k[0], k[1])
		if ref: ref.reset()
		if o.movie == "1":
			await movie(); break
		await frames(int(o.frames))
		if o.out != "": await shoot("%s_%s.png" % [o.out, c])
		if o.dump == "1" and (bx or ref): # Raw bounced light, RGBA16F
			var f := FileAccess.open("%s_%s.rgba16f" % [o.out, c], FileAccess.WRITE)
			f.store_buffer(RenderingServer.get_rendering_device().texture_get_data(bx.get_texture("diffuse") if bx else ref.out, 0))
		if o.dump == "1": # The lit picture before tone mapping
			shared.grab = "%s_%s_lit.rgba16f" % [o.out, c]
			await frames(3)
		if o.bench == "1": await bench(c)
		if o.lampseq == "1": # Lamp switched off: how fast does its light leave the room?
			lamp.visible = false; bulb.visible = false
			for n in [1, 5, 10, 30, 60, 120]:
				await frames(n - (0 if n == 1 else [1, 5, 10, 30, 60, 120][[1, 5, 10, 30, 60, 120].find(n) - 1]))
				await shoot("%s_off%03d.png" % [o.out, n])
		if o.lampseq == "2" and bx: # Mean of the raw bounced light over time after the lamp goes out
			var line := ""
			for n in int(o.get("n", "41")):
				if n == 1: lamp.visible = false; bulb.visible = false
				var d := RenderingServer.get_rendering_device().texture_get_data(bx.get_texture("diffuse"), 0)
				var sum := 0.0; var cnt := 0
				for i in range(0, d.size(), 8 * 9973): sum += d.decode_half(i); cnt += 1
				line += " %.4f" % (sum / cnt)
				await frames(20)
			print("RAW gain ", o.gain, line)
		if bx: print(c, " ", bx.get_stats())
	if bx: shared.active = false; await frames(2)
	print("DONE")
	get_tree().quit()

func movie() -> void:
	await frames(int(o.frames))
	for f in 300:
		var t := f / 30.0
		for s in 2: # The game runs at 60, the film keeps every second picture.
			var ts := t + s / 60.0
			lamp.position = lamp_at(ts); bulb.position = lamp.position
			lamp.visible = ts < 6.5; bulb.visible = lamp.visible # off for the last 3.5 s
			mover.node.position = mover_at(ts)
			if bx: bx.set_dynamic([mover.id, mover.node.transform])
			if s == 0: await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_jpg("%s_%04d.jpg" % [o.out, f], 0.95)

func bench(c: String) -> void:
	var vp := get_viewport().get_viewport_rid(); var rd := RenderingServer.get_rendering_device()
	var total := []; var parts := {}
	for f in 240:
		if mover:
			mover.node.position = mover_at(f / 60.0)
			if bx: bx.set_dynamic([mover.id, mover.node.transform])
		await get_tree().process_frame
		total.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
		var last := ""; var last_t := 0
		for i in rd.get_captured_timestamps_count():
			var nm := rd.get_captured_timestamp_name(i); var tm := rd.get_captured_timestamp_gpu_time(i)
			if last.begins_with("bx_") and last != "bx_end":
				if not parts.has(last): parts[last] = []
				parts[last].append((tm - last_t) / 1e6)
			last = nm; last_t = tm
	total.sort()
	var s := "BENCH %s mode=%s cell=%s res=%s gpu median %.2f ms p95 %.2f" % [c, o.mode, o.cell, o.res, total[120], total[228]]
	for n in parts:
		var v: Array = parts[n]; v.sort()
		s += "  %s median %.2f max %.2f" % [n, v[v.size() / 2], v[-1]]
	print(s, "  video memory %.0f MB (textures %.0f, buffers %.0f)" % [Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0, Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED) / 1048576.0])
