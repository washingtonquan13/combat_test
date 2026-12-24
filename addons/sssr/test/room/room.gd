# Test hall for SSSR beside Godot's own SSR and a path-traced reference. Options after "--" as key=value; see `o`.
# mode=none|sky|ssr|sssr|ref   scene=hall|strip|plane
extends Node3D

var o := {"mode": "sssr", "scene": "hall", "cams": "main", "frames": "120", "out": "", "dump": "0", "png": "1", "fire": "1", "lamp": "1", "mover": "-1", "sdfgi": "0", "via": "radiance", "msaa": "0", "bench": "0",
	"series": "0", "event": "still", "block": "8", "at": "10", "movie": "0", "from": "0", "to": "300", "spp": "16", "rough": "0.3", "testsky": "0", "turn": "0", "half": "0", "ssrsteps": "512", "ssrq": "3", "ssrfade": "0.3", "ssrtol": "0.2", "seed": "0",
	"stab": "0.7", "hist": "32", "thick": "0.15", "maxr": "0.65", "rays": "1", "steps": "128", "occ": "4", "guided": "1", "fresh": "1", "r2": "1", "last": "0", "even": "1", "amb": "1", "edges": "1", "exact": "1", "pano": "0", "vlim": "0", "probe": "0", "vel": "0", "dn": "1", "acc": "0", "dif": "0", "fade": "0.8", "off": "", "alphafire": "0", "metalmover": "0"}
var cams := {
	"main": [Vector3(0.3, 1.7, 3.7), Vector3(-0.3, 0.45, -1.5), 66.0],
	"puddle": [Vector3(0.9, 0.55, 1.9), Vector3(-0.2, 0.18, -1.6), 58.0],
	"metal": [Vector3(-0.35, 1.25, 0.75), Vector3(-1.75, 0.85, -1.3), 52.0],
	"stone": [Vector3(1.3, 1.45, 0.4), Vector3(2.7, 0.75, -2.2), 58.0],
	"leaves": [Vector3(-1.2, 0.75, 2.9), Vector3(-3.4, 0.2, 0.2), 58.0],
	"edge": [Vector3(0.6, 1.5, 1.6), Vector3(0.0, -0.5, -0.9), 58.0], # looks down: fire, walls and lamp are out of the picture
	"strip": [Vector3(0, 1.5, 2.9), Vector3(0, 0.35, -0.6), 58.0],
	"plane": [Vector3(0, 1.0, 2.0), Vector3(0, 0.0, 0.0), 50.0]}
var env := Environment.new(); var cam := Camera3D.new(); var sky := Sky.new()
var lamp := OmniLight3D.new(); var fire := OmniLight3D.new(); var sun := DirectionalLight3D.new()
var prims: Array = []; var materials: Array[ShaderMaterial] = []; var flames: Array = []; var bulb: Dictionary; var mover: Dictionary
var shared := {}; var ref: Reference; var sr: SSSREffect.Core; var size: Vector2i; var leaf_tex: ImageTexture
const FLAME := Vector3(9.0, 3.2, 0.7); const BULB := Vector3(12.0, 9.0, 5.5); const AMBIENT := Color(0.10, 0.11, 0.13); const SKY := 0.7
const FIRE_AT := Vector3(0.25, 0.42, -1.7)

func add(type: int, half: Vector3, pos: Vector3, albedo: Color, rough := 0.85, metal := 0.0, rot := Vector3.ZERO, kind := 0, emission := Vector3.ZERO, spec := 0.5) -> Dictionary:
	var m: PrimitiveMesh
	if type == 0: m = BoxMesh.new(); m.size = half * 2.0
	elif type == 1: m = SphereMesh.new(); m.radius = half.x; m.height = half.x * 2.0; m.radial_segments = 128; m.rings = 64
	else: m = CapsuleMesh.new(); m.radius = half.x; m.height = 2.0 * (half.x + half.y); m.radial_segments = 128; m.rings = 32
	var mat := ShaderMaterial.new(); mat.shader = preload("res://room/surface.gdshader")
	for e in [["albedo", albedo], ["rough", rough], ["metal", metal], ["spec", spec], ["kind", kind], ["emission", emission], ["via_emission", float(o.via == "emission")]]: mat.set_shader_parameter(e[0], e[1])
	materials.append(mat)
	var n := MeshInstance3D.new(); n.mesh = m; n.material_override = mat; n.position = pos; n.rotation_degrees = rot
	if emission != Vector3.ZERO: n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(n)
	var d := {"node": n, "half": half, "type": type, "albedo": albedo, "xform": n.transform, "mat": Vector4(rough, metal, spec, kind), "emission": emission}
	prims.append(d); return d

func hall() -> void:
	var stone := Color(0.52, 0.49, 0.45); var dark := Color(0.16, 0.16, 0.18)
	add(0, Vector3(5, 0.1, 4.5), Vector3(0, -0.1, 0.2), Color(0.46, 0.43, 0.39), 0.72, 0.0, Vector3.ZERO, 1) # floor with puddles
	add(0, Vector3(5, 1.7, 0.1), Vector3(0, 1.7, -4.1), stone, 0.9)
	add(0, Vector3(0.1, 1.7, 4.5), Vector3(5.1, 1.7, 0.2), Color(0.45, 0.3, 0.24), 0.9)
	add(0, Vector3(5, 1.7, 0.1), Vector3(0, 1.7, 4.8), Color(0.3, 0.38, 0.5), 0.9) # behind the camera, bluish
	# left wall with a wide opening to the sky
	add(0, Vector3(0.1, 0.4, 4.5), Vector3(-5.1, 0.4, 0.2), stone, 0.9); add(0, Vector3(0.1, 0.3, 4.5), Vector3(-5.1, 3.1, 0.2), stone, 0.9)
	for z: float in [-3.6, 0.3, 4.0]: add(0, Vector3(0.12, 1.0, 0.5 if z != 0.3 else 0.18), Vector3(-5.1, 1.8, z), stone, 0.9)
	add(0, Vector3(3.6, 0.1, 4.5), Vector3(-1.4, 3.5, 0.2), Color(0.35, 0.3, 0.25), 0.9) # roof, open to the right
	add(0, Vector3(0.16, 1.7, 0.16), Vector3(-2.9, 1.7, -3.0), Color(0.7, 0.12, 0.08), 0.6); add(0, Vector3(0.16, 1.7, 0.16), Vector3(3.9, 1.7, -0.6), Color(0.1, 0.45, 0.16), 0.6)
	add(0, Vector3(0.7, 0.4, 0.45), Vector3(2.7, 0.4, -2.3), dark, 0.12) # polished stone
	add(0, Vector3(0.16, 0.16, 0.16), Vector3(2.45, 0.96, -2.4), Color(0.85, 0.6, 0.1), 0.6, 0.0, Vector3(0, 25, 0)); add(1, Vector3.ONE * 0.17, Vector3(2.95, 0.97, -2.25), Color(0.1, 0.4, 0.75), 0.5)
	add(0, Vector3(0.42, 0.28, 0.36), Vector3(-1.8, 0.28, -1.4), Color(0.4, 0.26, 0.15), 0.8) # chest under the armour
	add(2, Vector3(0.33, 0.22, 0.33), Vector3(-1.8, 1.11, -1.4), Color(0.78, 0.76, 0.73), 0.24, 1.0) # armour-like curved plate
	add(0, Vector3(0.055, 0.62, 0.008), Vector3(-1.05, 0.62, -1.05), Color(0.82, 0.83, 0.85), 0.22, 1.0, Vector3(-14, 14, -8), 2) # brushed blade
	for i in 4: add(2, Vector3(0.05, 0.2, 0.05), FIRE_AT + Vector3(0, -0.36, 0), Color(0.18, 0.11, 0.07), 0.9, 0.0, Vector3(82, i * 47, 0))
	for f in [[Vector3(0, -0.14, 0), 0.13], [Vector3(0.09, -0.02, 0.05), 0.08], [Vector3(-0.07, 0.06, -0.02), 0.09], [Vector3(0.02, 0.2, 0.0), 0.05]]: flames.append(add(2, Vector3(f[1], f[1] * 0.8, f[1]), FIRE_AT + f[0], Color.BLACK, 1.0, 0.0, Vector3.ZERO, 0, FLAME, 0.0))
	bulb = add(1, Vector3.ONE * 0.1, Vector3(-3.2, 2.35, -2.0), Color.BLACK, 1.0, 0.0, Vector3.ZERO, 0, BULB, 0.0)
	mover = add(0, Vector3(0.22, 0.3, 0.22), mover_at(0.0), Color(0.05, 0.3, 0.9), 0.35 if o.metalmover == "0" else 0.15, float(o.metalmover))
	plant()

func mover_at(t: float) -> Vector3: return Vector3(1.5 - 1.6 * cos(t * TAU / 4.0) * 0.8 - 0.6, 0.38, -0.35)
func flicker(t: float) -> float: return clampf(0.75 + 0.22 * sin(t * 11.0) + 0.16 * sin(t * 23.7 + 1.0) + 0.12 * sin(t * 41.3 + 2.0), 0.15, 1.3)

func strip() -> void:
	add(0, Vector3(6, 0.1, 6), Vector3(0, -0.13, 0), Color(0.25, 0.25, 0.25), 0.9)
	for i in 9: add(0, Vector3(0.19, 0.03, 0.75), Vector3((i - 4) * 0.4, 0.0, 0.6), Color(0.9, 0.9, 0.9), i * 0.1, 1.0)
	add(0, Vector3(3, 1.5, 0.1), Vector3(0, 1.4, -1.6), Color(0.35, 0.33, 0.3), 0.9)
	for i in 9: add(0, Vector3(0.05, 0.35, 0.05), Vector3((i - 4) * 0.4, 0.35, -0.6), [Color(0.9, 0.15, 0.1), Color(0.1, 0.7, 0.2), Color(0.1, 0.3, 0.95)][i % 3], 0.7, 0.0, Vector3.ZERO, 0, Vector3(0, 0, 0))
	for i in 3: add(1, Vector3.ONE * 0.07, Vector3((i - 1) * 1.2, 0.95, -0.7), Color.BLACK, 1.0, 0.0, Vector3.ZERO, 0, Vector3(6, 4.2, 2.4), 0.0)

func leaf_image() -> Image: # left half: leaves on a twig, right half: grass blades
	var img := Image.create_empty(512, 256, false, Image.FORMAT_R8); var rng := RandomNumberGenerator.new(); rng.seed = 5; var lv := []
	for i in 26: lv.append([Vector2(rng.randf_range(0.14, 0.86), rng.randf_range(0.14, 0.86)), rng.randf() * PI, rng.randf_range(0.07, 0.11)])
	for y in 256: for x in 256:
		var q := Vector2(x + 0.5, y + 0.5) / 256.0; var on := false
		for l in lv:
			var e: Vector2 = (q - l[0]).rotated(-l[1]) / l[2]
			if e.x * e.x + e.y * e.y * 6.0 < 1.0: on = true; break
		img.set_pixel(x, y, Color(float(on), 0, 0)); on = false; var up := 1.0 - q.y
		for i in 9:
			var h := 0.65 + 0.3 * fposmod(i * 0.618, 1.0); var c := (i + 0.7) / 10.0 + 0.12 * sin(i * 2.4) * up * up
			if up < h and absf(q.x - c) < 0.022 * (1.0 - up / h) + 0.004: on = true; break
		img.set_pixel(x + 256, y, Color(float(on), 0, 0))
	return img

func card(st: SurfaceTool, x: Transform3D, half: Vector2, grass: bool, colour: Color) -> void:
	for c: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		st.set_normal(x.basis.z); st.set_uv(Vector2((c.x * 0.5 + 0.5) * 0.5 + (0.5 if grass else 0.0), 0.5 - c.y * 0.5)); st.add_vertex(x * Vector3(c.x * half.x, c.y * half.y, 0.0))
	prims.append({"half": Vector3(half.x, half.y, float(grass)), "type": 4, "albedo": colour, "xform": x, "mat": Vector4(0.9, 0, 0, 0), "emission": Vector3.ZERO})

func plant() -> void:
	var rng := RandomNumberGenerator.new(); rng.seed = 11; var img := leaf_image(); img.generate_mipmaps(); leaf_tex = ImageTexture.create_from_image(img)
	for kind in 2:
		var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES); var colour := Color(0.36, 0.6, 0.18) if kind == 0 else Color(0.5, 0.64, 0.22)
		for i in (26 if kind == 0 else 40):
			if kind == 0:
				var d := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized() * pow(rng.randf(), 0.5)
				card(st, Transform3D(Basis.from_euler(Vector3(rng.randf_range(-0.7, 0.7), rng.randf() * TAU, rng.randf() * TAU)), Vector3(-3.9, 0.5, -0.4) + d * Vector3(0.4, 0.33, 0.4)), Vector2(0.21, 0.21), false, colour)
			else: card(st, Transform3D(Basis.from_euler(Vector3(0, rng.randf() * TAU, 0)), Vector3(rng.randf_range(-3.4, -2.2), 0.17, rng.randf_range(-0.6, 0.3))), Vector2(0.17, 0.17), true, colour)
		var m := ShaderMaterial.new(); m.shader = preload("res://room/foliage.gdshader"); m.set_shader_parameter("albedo", colour); m.set_shader_parameter("leaves", leaf_tex)
		st.index(); var n := MeshInstance3D.new(); n.mesh = st.commit(); n.material_override = m; add_child(n)

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		if kv.size() == 2: assert(o.has(kv[0]), kv[0]); o[kv[0]] = kv[1]
	size = get_window().size
	for l in [lamp, fire, sun]: add_child(l)
	if o.scene == "hall": hall()
	elif o.scene == "strip": strip()
	else: add(0, Vector3(40, 0.1, 40), Vector3(0, -0.1, 0), Color.WHITE, float(o.rough), 1.0)
	var sm := ShaderMaterial.new(); sm.shader = Shader.new()
	sm.shader.code = FileAccess.get_file_as_string("res://room/sky.gdshader") if o.testsky == "0" else "shader_type sky; void sky() { COLOR = vec3(1.0, 1.0 + 0.8 * EYEDIR.y, 1.0 + 0.8 * EYEDIR.x); }"
	if o.testsky == "0": sm.set_shader_parameter("scale", SKY)
	sky.sky_material = sm; sky.process_mode = Sky.PROCESS_MODE_QUALITY
	env.background_mode = Environment.BG_SKY; env.sky = sky; env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; env.ambient_light_color = AMBIENT.linear_to_srgb(); env.ambient_light_energy = float(o.amb); env.ambient_light_sky_contribution = 0.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY; env.tonemap_mode = Environment.TONE_MAPPER_FILMIC; env.tonemap_white = 4.0
	var we := WorldEnvironment.new(); we.environment = env; add_child(we)
	lamp.light_color = Color(1.0, 0.8, 0.55); lamp.light_energy = 2.4; lamp.omni_range = 12.0; lamp.omni_attenuation = 2.0; lamp.position = Vector3(-3.2, 2.35, -2.0) if o.scene == "hall" else Vector3(0.0, 2.4, 1.0)
	fire.light_color = Color(1.0, 0.5, 0.18); fire.light_energy = 1.6; fire.omni_range = 9.0; fire.omni_attenuation = 2.0; fire.position = FIRE_AT + Vector3(0, 0.12, 0); fire.visible = o.scene == "hall"
	for l in [lamp, fire]: l.shadow_enabled = true; l.shadow_bias = 0.03; l.light_specular = 0.0 # their glow in shiny things comes from the visible flame and bulb
	sun.light_energy = 2.2; sun.light_color = Color(1.0, 0.95, 0.88); sun.shadow_enabled = true; sun.directional_shadow_max_distance = 25.0; sun.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	sun.look_at_from_position(Vector3(-5, 3.4, 1.6), Vector3.ZERO); sun.visible = o.scene == "hall"
	if o.scene == "plane": lamp.visible = false
	add_child(cam); cam.near = 0.05; cam.far = 60.0; cam.current = true
	get_viewport().msaa_3d = int(o.msaa)
	if o.sdfgi == "1":
		env.sdfgi_enabled = true; env.sdfgi_min_cell_size = 0.1; env.sdfgi_use_occlusion = true; env.sdfgi_read_sky_light = true
	var fx: Array[CompositorEffect] = []
	match o.mode:
		"sky", "ssr": for m in materials: m.set_shader_parameter("sky_refl", 1.0)
		"sssr":
			sr = SSSREffect.Core.new(); sr.stability = float(o.stab); sr.history = float(o.hist); sr.thickness = float(o.thick); sr.max_roughness = float(o.maxr); sr.rays_per_quad = int(o.rays); sr.max_steps = int(o.steps); sr.min_occupancy = int(o.occ)
			sr.guided = o.guided == "1"; sr.fresh_average = o.fresh == "1"; sr.variance_limit = float(o.vlim); sr.fix_edges = o.edges == "1"; sr.exact_hits = o.exact == "1"; sr.even_blur = o.even == "1"; sr.better_noise = o.r2 == "1"; sr.last_motion = o.vel == "1"; sr.denoise = o.dn == "1"; sr.accumulate = int(o.acc); sr.diffuse = o.dif == "1"; sr.fade = float(o.fade)
			fx.append_array(SSSREffect.pair(sr))
			for m in materials: m.set_shader_parameter("sssr_tex", sr.output); m.set_shader_parameter("sssr_on", 1.0); m.set_shader_parameter("sky_refl", 1.0); m.set_shader_parameter("irr_on", float(o.dif))
		"ref":
			ref = Reference.new(prims, size, leaf_tex); ref.seed = int(o.seed); ref.diffuse = o.dif == "1"; shared.reference = ref; ref_lights(); fx.append(GrabEffect.new(true, shared))
			var t := Texture2DRD.new(); t.texture_rd_rid = ref.out
			for m in materials: m.set_shader_parameter("sssr_tex", t); m.set_shader_parameter("sssr_on", 1.0); m.set_shader_parameter("irr_on", float(o.dif))
	if o.mode == "ssr": env.ssr_enabled = true; env.ssr_max_steps = int(o.ssrsteps); env.ssr_fade_out = float(o.ssrfade); env.ssr_depth_tolerance = float(o.ssrtol); if o.ssrq != "": RenderingServer.environment_set_ssr_roughness_quality(int(o.ssrq))
	if o.fire == "0": set_fire(0.0)
	if o.lamp == "0": set_lamp(false)
	if o.off == "fires" : set_fire(0.0); set_lamp(false)
	if o.alphafire == "1": # flames drawn as see-through things, as real fire effects are
		for f in flames:
			var sm3 := Shader.new(); sm3.code = "shader_type spatial; render_mode unshaded, blend_add; uniform vec3 emission; void fragment() { ALBEDO = emission; ALPHA = 1.0; }"
			var am := ShaderMaterial.new(); am.shader = sm3; am.set_shader_parameter("emission", FLAME); f.node.material_override = am
	if o.probe == "1":
		var p := ReflectionProbe.new(); p.size = Vector3(10.4, 4, 9.6); p.position = Vector3(0, 1.7, 0.2); p.origin_offset = Vector3(0, -0.2, 0); p.box_projection = true; p.enable_shadows = true; p.max_distance = 30; p.interior = true; p.ambient_mode = ReflectionProbe.AMBIENT_COLOR; p.ambient_color = AMBIENT.linear_to_srgb(); add_child(p)
	fx.append(GrabEffect.new(false, shared))
	var c := Compositor.new(); c.compositor_effects = fx; cam.compositor = c
	run()

# The hall seen all round from its middle, used where a ray leaves the picture (instead of the sky).
func room_panorama() -> Image:
	var vp := SubViewport.new(); vp.size = Vector2i(256, 256); vp.use_hdr_2d = true; vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS; add_child(vp)
	var c := Camera3D.new(); c.fov = 90; c.near = 0.05; var e: Environment = env.duplicate(); e.tonemap_mode = Environment.TONE_MAPPER_LINEAR; c.environment = e; vp.add_child(c); c.current = true
	var bs: Array[Basis] = []; var faces: Array[Image] = []
	for d in [Vector3(0, 0, -1), Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0, -1, 0)]:
		c.look_at_from_position(Vector3(0.2, 1.5, 0.9), Vector3(0.2, 1.5, 0.9) + d, Vector3.UP if absf(d.y) < 0.5 else Vector3.FORWARD); bs.append(c.basis); await frames(4); await RenderingServer.frame_post_draw; faces.append(vp.get_texture().get_image())
	var img := Image.create_empty(512, 256, false, Image.FORMAT_RGBAH)
	for y in 256: for x in 512:
		var ph := (x + 0.5) / 512.0 * TAU; var th := (y + 0.5) / 256.0 * PI; var d := Vector3(-sin(ph) * sin(th), cos(th), -cos(ph) * sin(th))
		for f in 6:
			var l := d * bs[f]
			if -l.z >= maxf(absf(l.x), absf(l.y)) - 1e-6: img.set_pixel(x, y, faces[f].get_pixel(clampi(int((l.x / -l.z * 0.5 + 0.5) * 256.0), 0, 255), clampi(int((0.5 + l.y / l.z * 0.5) * 256.0), 0, 255))); break
	if o.out != "": pass
	vp.queue_free(); return img

func ref_lights() -> void:
	var lc := lamp.light_color.srgb_to_linear() * lamp.light_energy * float(lamp.visible); var fc := fire.light_color.srgb_to_linear() * fire.light_energy * float(fire.visible); var sc := sun.light_color.srgb_to_linear() * sun.light_energy * float(sun.visible)
	var z := sun.global_basis.z; var a := lamp.position; var b := fire.position
	ref.lights = PackedFloat32Array([a.x, a.y, a.z, lamp.omni_range, b.x, b.y, b.z, fire.omni_range, lc.r, lc.g, lc.b, 0, fc.r, fc.g, fc.b, 0, z.x, z.y, z.z, 0, sc.r, sc.g, sc.b, 0, AMBIENT.r, AMBIENT.g, AMBIENT.b, SKY if o.testsky == "0" else -1.0])
	if mover: mover.xform = mover.node.transform
	ref.set_prims(prims)

func set_fire(k: float) -> void:
	fire.visible = k > 0.0; fire.light_energy = 1.6 * k
	for f in flames:
		f.emission = FLAME * k + Vector3.ONE * 1e-6; f.node.material_override.set_shader_parameter("emission", FLAME * k)
func set_lamp(on: bool) -> void:
	lamp.visible = on
	if bulb: bulb.emission = BULB * float(on) + Vector3.ONE * 1e-6; bulb.node.material_override.set_shader_parameter("emission", BULB * float(on))
func frames(n: int) -> void: for i in n: await get_tree().process_frame

func aim(c: String) -> void:
	var k: Array = cams[c]; cam.fov = k[2]; cam.look_at_from_position(k[0], k[1]); cam.rotate_y(deg_to_rad(float(o.turn)))

func run() -> void:
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	if o.mover != "-1": mover.node.position = mover_at(float(o.mover)); if ref: ref_lights()
	for c: String in o.cams.split(","):
		aim(c); if ref: ref.samples = 0
		await frames(2)
		if sr and c == o.cams.split(",")[0]: sr.set_sky(await room_panorama() if o.pano == "1" else RenderingServer.sky_bake_panorama(sky.get_rid(), 1.0, false, Vector2i(512, 256)))
		if o.movie == "1": await movie(); break
		await frames(int(o.frames)); var path := "%s_%s" % [o.out, c]
		if o.png == "1" and o.out != "": await RenderingServer.frame_post_draw; get_viewport().get_texture().get_image().save_png(path + ".png")
		if o.dump == "1": shared.grab = path + ".f16"; await frames(3)
		if o.dump == "2": await frames(2); FileAccess.open(path + ".f32", FileAccess.WRITE).store_buffer(RenderingServer.get_rendering_device().texture_get_data(ref.accum, 0))
		if o.dump == "3": await frames(2); FileAccess.open(path + ".f16", FileAccess.WRITE).store_buffer(RenderingServer.get_rendering_device().texture_get_data(sr.tex.out, 0))
		if int(o.series) > 0: await series(path)
		if o.bench == "1": await bench(c)
	if sr: cam.compositor = null; await frames(3); RenderingServer.call_on_render_thread(sr.free_all); await frames(2)
	print("DONE"); get_tree().quit()

# One linear picture per frame. event: still | fireoff | fireon | lampoff | flicker | move | stop | slide
func series(path: String) -> void:
	shared.block = int(o.block); var at := int(o.at)
	if o.event == "fireon": set_fire(0.0); await frames(120)
	if o.event in ["move", "stop"]: for f in 60: mover.node.position = mover_at(f / 60.0); await get_tree().process_frame
	for f in int(o.series):
		if f == at:
			if o.event == "fireoff": set_fire(0.0)
			if o.event == "fireon": set_fire(1.0)
			if o.event == "lampoff": set_lamp(false)
		if o.event == "flicker": set_fire(flicker(f / 60.0))
		if o.event == "move" or (o.event == "stop" and f < at): mover.node.position = mover_at(1.0 + f / 60.0)
		if o.event == "slide": cam.position.x += 0.01
		if o.last == "0" or f == int(o.series) - 1: shared.grab = "%s_%04d.f16" % [path, f]
		await get_tree().process_frame
	await frames(3)

# The film, 60 steps a second: 0-4 s thing moves and fire flickers; 4-5.5 s fire out; 6-10 s the camera slides and turns.
func stage(t: float) -> void:
	mover.node.position = mover_at(minf(t, 8.0)); set_fire(flicker(t) if t < 4.0 or t >= 5.5 else 0.0)
	aim(o.cams.split(",")[0]); if t > 6.0: var k := sin((t - 6.0) / 4.0 * PI); cam.position.x += 0.9 * k; cam.rotate_y(deg_to_rad(16.0 * k))
	if ref: ref_lights()
func movie() -> void:
	stage(float(o.from) / 30.0); await frames(int(o.frames))
	for f in range(int(o.from), int(o.to)):
		if ref: stage((f * 2 + 1) / 60.0); ref.samples = 0; ref.seed = f; await frames(int(o.spp))
		else:
			for s in 2: stage((f * 2 + s) / 60.0); if s == 0: await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_jpg("%s_%04d.jpg" % [o.out, f], 0.93)

func bench(c: String) -> void:
	var vp := get_viewport().get_viewport_rid(); var rd := RenderingServer.get_rendering_device(); var total := []; var parts := {}
	for f in 240:
		await get_tree().process_frame
		total.append(RenderingServer.viewport_get_measured_render_time_gpu(vp)); var last := ""; var last_t := 0
		for i in rd.get_captured_timestamps_count():
			var nm := rd.get_captured_timestamp_name(i); var tm := rd.get_captured_timestamp_gpu_time(i)
			if (last.begins_with("sr_") and not last.ends_with("_end")) or last.contains("Screen-Space Reflections"):
				if not parts.has(last): parts[last] = []
				parts[last].append((tm - last_t) / 1e6)
			last = nm; last_t = tm
	total.sort(); var s := "BENCH %s %s gpu median %.2f p95 %.2f" % [c, o.mode, total[120], total[228]]; var sum := 0.0
	for n in parts: var v: Array = parts[n]; v.sort(); sum += v[v.size() / 2]; s += " | %s %.2f" % [n.trim_prefix("sr_"), v[v.size() / 2]]
	print(s, " | sum %.2f | video memory %.0f MB" % [sum, Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0])
	if sr: print("rays, tiles: ", rd.buffer_get_data(sr.bufs.counter).to_int32_array(), " of ", size.x * size.y)
