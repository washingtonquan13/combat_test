# Test room for Emberlight next to SDFGI, Brixelizer and a path-traced reference. Options after "--" as key=value; see `o`.
# mode=none|sdfgi|brix|emberlight|ref  furnace=3: inside of a grey sphere, whose bounced light is known exactly
extends Node3D

const THIN := 0.05
var o := {"mode": "brix", "cams": "main", "cell": "0.2", "frames": "240", "out": "", "lamp": "1", "sun": "1", "only": "0", "debug": "-1", "res": "2", "bench": "0", "movie": "0", "furnace": "0", "trace": "0", "gain": "1", "spec": "0", "cascades": "4", "stats": "0", "mover": "0", "conv": "", "lampseq": "0", "gi": "1", "dump": "0", "fill": "1", "thick": "0.15", "levels": "4", "interval": "16", "spacing": "0", "steps": "8", "stride": "0.5", "albedo": "0.5", "series": "", "from": "0", "to": "480", "spp": "48", "turn": "0", "event": "off", "time": "-1", "seen": "0", "foliage": "0", "overlap": "1", "sh": "", "look": "0", "bounce": "0.5", "scene": "room", "occ": "1", "ys": "2", "fx": "", "fresh": "0.1", "slack": "0.02", "segs": "", "rest": "1500", "raw": "0", "hold": "0", "door": "0"}
var cams := {
	"main": [Vector3(3.1, 1.75, 2.75), Vector3(-1.6, 0.75, -1.6), 68.0],
	"tent": [Vector3(-0.9, 1.5, 0.9), Vector3(-2.6, 0.35, -1.6), 60.0],
	"corridor": [Vector3(3.4, 1.6, -3.9), Vector3(-2.5, 1.0, -3.5), 70.0],
	"leaves": [Vector3(0.9, 1.35, -0.7), Vector3(-1.1, 0.45, 1.8), 58.0],
	"yard": [Vector3(5.6, 2.3, 5.8), Vector3(-0.4, 0.5, -0.6), 58.0],
	"yardtop": [Vector3(4.5, 8.5, 7.5), Vector3(0.0, 0.0, -0.3), 50.0],
	"yardtent": [Vector3(1.7, 1.2, 1.9), Vector3(-2.2, 0.5, -0.9), 58.0],
	"yardaway": [Vector3(1.6, 1.6, -1.2), Vector3(3.4, 0.6, 3.2), 62.0],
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
var ember: EmberlightEffect.Core
var old: EmberlightStage1.Core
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
	if o.door == "0": add(0, Vector3(4.0, 1.5, THIN * 0.5), Vector3(0, 1.5, -3.0 - THIN * 0.5), white) # the 5 cm wall
	else: # with a doorway, x 1.0 .. 2.2, 2.1 high
		add(0, Vector3(2.5, 1.5, THIN * 0.5), Vector3(-1.5, 1.5, -3.0 - THIN * 0.5), white); add(0, Vector3(0.9, 1.5, THIN * 0.5), Vector3(3.1, 1.5, -3.0 - THIN * 0.5), white)
		add(0, Vector3(0.6, 0.45, THIN * 0.5), Vector3(1.6, 2.55, -3.0 - THIN * 0.5), white)
		mover = add(0, Vector3(0.68, 1.09, 0.03), door_at(o.event != "open"), Color(0.55, 0.36, 0.2)); mover.node.gi_mode = GeometryInstance3D.GI_MODE_DYNAMIC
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
	if o.mover == "1" or o.movie == "1" or o.time != "-1":
		mover = add(0, Vector3(0.4, 0.7, 0.4), mover_at(0.0), Color(0.85, 0.75, 0.1))
		mover.node.gi_mode = GeometryInstance3D.GI_MODE_DYNAMIC

# The second place: a yard at dusk with a campfire, a tent, rocks, a wall, tree trunks, bushes and grass.
const FIRE := Vector3(0.6, 0.42, 0.4)
func build_yard() -> void:
	var rng := RandomNumberGenerator.new(); rng.seed = 3
	add(0, Vector3(30, 0.1, 30), Vector3(0, -0.1, 0), Color(0.42, 0.37, 0.28)) # ground
	var stone := Color(0.47, 0.46, 0.44)
	for i in 9: # ring of stones around the fire
		var a := i * TAU / 9.0
		add(1, Vector3.ONE * rng.randf_range(0.09, 0.13), Vector3(FIRE.x + 0.5 * cos(a), 0.05, FIRE.z + 0.5 * sin(a)), stone)
	for i in 3: add(2, Vector3(0.05, 0.22, 0.05), Vector3(FIRE.x, 0.08, FIRE.z), Color(0.25, 0.16, 0.1), Vector3(80, i * 60.0, 0))
	for k: Array in [[Vector3(3.3, 0.45, -1.7), 0.75], [Vector3(4.2, 0.2, -1.0), 0.45], [Vector3(-4.6, 0.5, 2.3), 0.9], [Vector3(2.6, 0.15, 2.9), 0.35]]: add(1, Vector3.ONE * k[1], k[0], stone)
	add(0, Vector3(0.7, 0.45, 0.5), Vector3(3.9, 0.3, 2.6), stone, Vector3(12, 35, -8)); add(0, Vector3(0.4, 0.6, 0.45), Vector3(-0.9, 0.35, -3.0), stone, Vector3(-10, 60, 14))
	add(0, Vector3(3.5, 0.8, 0.2), Vector3(-1.0, 0.8, -4.6), Color(0.55, 0.5, 0.42)) # low wall
	var s := 1.1; var t := 52.0
	for side: float in [-1.0, 1.0]: # tent of 1 cm cloth, open toward the fire side
		add(0, Vector3(s, 0.005, 1.1), Vector3(-2.5 + side * s * cos(deg_to_rad(t)), s * sin(deg_to_rad(t)), -1.0), Color(0.72, 0.62, 0.42), Vector3(0, 0, -side * t))
	for q: Vector3 in [Vector3(-5.2, 1.7, -2.6), Vector3(5.6, 1.7, -3.6), Vector3(6.2, 1.7, 3.0), Vector3(-3.4, 1.7, 5.2)]: add(2, Vector3(0.17, 1.7, 0.17), q, Color(0.32, 0.23, 0.16)) # trunks
	add(0, Vector3(0.75, 0.14, 0.16), Vector3(0.3, 0.14, 1.75), Color(0.4, 0.27, 0.16), Vector3(0, 12, 0)) # log to sit on
	if o.mover == "1" or o.movie != "0": mover = add(2, Vector3(0.24, 0.62, 0.24), walk_at(0.0), Color(0.6, 0.25, 0.2)); mover.node.gi_mode = GeometryInstance3D.GI_MODE_DYNAMIC
func walk_at(t: float) -> Vector3:
	return Vector3(-1.6 + 0.65 * t, 0.86, 1.1 + 0.9 * sin(t * 0.7))

# A bush and a strip of grass: flat cards with holes, bent by wind in the vertex shader (wind 0 = flat, so the reference can match it).
var foliage: Array[ShaderMaterial] = []
var leaf_tex: ImageTexture
func leaf_image() -> Image: # left half: leaves on a twig, right half: grass blades
	var img := Image.create_empty(512, 256, false, Image.FORMAT_R8)
	var rng := RandomNumberGenerator.new(); rng.seed = 5
	var lv := []
	for i in 26: lv.append([Vector2(rng.randf_range(0.14, 0.86), rng.randf_range(0.14, 0.86)), rng.randf() * PI, rng.randf_range(0.07, 0.11)])
	for y in 256: for x in 256:
		var q := Vector2(x + 0.5, y + 0.5) / 256.0; var on := false
		for l in lv:
			var e: Vector2 = (q - l[0]).rotated(-l[1]) / l[2]
			if e.x * e.x + e.y * e.y * 6.0 < 1.0: on = true; break
		img.set_pixel(x, y, Color(float(on), 0, 0))
		on = false; var up := 1.0 - q.y
		for i in 9:
			var h := 0.65 + 0.3 * fposmod(i * 0.618, 1.0); var c := (i + 0.7) / 10.0 + 0.12 * sin(i * 2.4) * up * up
			if up < h and absf(q.x - c) < 0.022 * (1.0 - up / h) + 0.004: on = true; break
		img.set_pixel(x + 256, y, Color(float(on), 0, 0))
	return img

func card(st: SurfaceTool, x: Transform3D, half: Vector2, grass: bool, colour: Color) -> void:
	for c: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		st.set_normal(-x.basis.z); st.set_uv(Vector2((c.x * 0.5 + 0.5) * 0.5 + (0.5 if grass else 0.0), 0.5 - c.y * 0.5))
		var v := x * Vector3(c.x * half.x, c.y * half.y, 0.0)
		st.set_uv2(Vector2(clampf(v.y, 0.0, 1.0), 0.0)); st.add_vertex(v)
	if o.mode == "ref": prims.append({"half": Vector3(half.x, half.y, float(grass)), "type": 4, "albedo": colour, "xform": x})

func plant() -> void:
	var img := leaf_image(); var rng := RandomNumberGenerator.new(); rng.seed = 11
	var mips := img.duplicate(); mips.generate_mipmaps(); leaf_tex = ImageTexture.create_from_image(mips)
	for kind in 2:
		var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var colour := Color(0.36, 0.55, 0.2) if kind == 0 else Color(0.45, 0.58, 0.22)
		for i in ((56 if kind == 0 else 90) if o.scene == "room" else (72 if kind == 0 else 170)):
			if o.scene == "yard":
				if kind == 0: # two bushes
					var d := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized() * pow(rng.randf(), 0.5); var at := Vector3(2.2, 0.55, -2.7) if i % 2 == 0 else Vector3(-0.6, 0.5, 3.2)
					card(st, Transform3D(Basis.from_euler(Vector3(rng.randf_range(-0.7, 0.7), rng.randf() * TAU, rng.randf() * TAU)), at + d * Vector3(0.55, 0.42, 0.55)), Vector2(0.24, 0.24), false, colour)
				else: # grass in patches around the fire
					var a := rng.randf() * TAU; var r := rng.randf_range(1.0, 3.6); var h := rng.randf_range(0.16, 0.26)
					card(st, Transform3D(Basis.from_euler(Vector3(0, rng.randf() * TAU, 0)), Vector3(FIRE.x + r * cos(a) + 0.4, h, FIRE.z + r * sin(a) + 0.6)), Vector2(h, h), true, colour)
			elif kind == 0:
				var d := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized() * pow(rng.randf(), 0.5)
				card(st, Transform3D(Basis.from_euler(Vector3(rng.randf_range(-0.7, 0.7), rng.randf() * TAU, rng.randf() * TAU)), Vector3(-1.9, 0.62, 1.7) + d * Vector3(0.5, 0.42, 0.5)), Vector2(0.21, 0.21), false, colour)
			else:
				card(st, Transform3D(Basis.from_euler(Vector3(0, rng.randf() * TAU, 0)), Vector3(rng.randf_range(-1.1, 0.7), 0.17, rng.randf_range(1.1, 1.9))), Vector2(0.17, 0.17), true, colour)
		var m := ShaderMaterial.new(); m.shader = preload("res://room/foliage.gdshader")
		m.set_shader_parameter("albedo", colour); m.set_shader_parameter("leaves", leaf_tex); materials.append(m); foliage.append(m)
		st.index()
		var n := MeshInstance3D.new(); n.mesh = st.commit(); n.material_override = m; n.gi_mode = GeometryInstance3D.GI_MODE_STATIC; add_child(n)

func wind(t: float) -> void:
	for m in foliage: m.set_shader_parameter("wind_t", t)

func door_at(open: bool) -> Vector3: return Vector3(0.2 if open else 1.6, 1.09, -3.085)
func mover_at(t: float) -> Vector3:
	return Vector3(1.4 - 1.2 * cos(t * TAU / 10.0), 0.7, 0.5)
func lamp_at(t: float) -> Vector3:
	return Vector3(-1.2 + 2.2 * sin(t * TAU / 5.0), 2.2, -1.0 + 0.9 * cos(t * TAU / 5.0))

func sky_color(d: Vector3) -> Color:
	var c := Vector3(0.75, 0.82, 0.9).lerp(Vector3(0.25, 0.42, 0.75), sqrt(maxf(d.y, 0.0))) if d.y > 0.0 else Vector3(0.3, 0.28, 0.25)
	c *= sky_scale()
	return Color(c.x, c.y, c.z)
func sky_scale() -> float:
	if o.scene == "yard": return 0.12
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
			img.set_pixel(x, y, Color.BLACK if o.furnace == "3" else Color.WHITE if o.furnace != "0" else sky_color(d.normalized()))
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
	elif o.furnace == "3": # Camera and lamp inside a hollow sphere, lamp in the middle
		var sd := add(1, Vector3.ONE * 3.0, Vector3.ZERO, Color(1, 1, 1)); sd.type = 3
		var g := float(o.albedo); sd.albedo = Color(g, g, g).linear_to_srgb(); materials[0].set_shader_parameter("albedo", sd.albedo)
		sd.node.mesh.radial_segments = 256; sd.node.mesh.rings = 128; sd.node.mesh.flip_faces = true
		cams["main"] = [Vector3(0.0, 0.0, 2.0), Vector3(0.6, 0.3, -1.0), 70.0]
	elif o.furnace == "1":
		add(1, Vector3.ONE * 0.45, Vector3(1.7, 0.45, -1.5), Color(0.5, 0.5, 0.5))
	elif o.scene == "yard":
		build_yard(); plant()
	else:
		build()
		if o.foliage == "1": plant()
	var sky := Sky.new(); var sm := ShaderMaterial.new()
	sm.shader = preload("res://room/sky.gdshader"); sm.set_shader_parameter("scale", sky_scale())
	sky.sky_material = sm; sky.process_mode = Sky.PROCESS_MODE_QUALITY
	env.background_mode = Environment.BG_SKY; env.sky = sky
	# No ambient light and no sky reflections in any mode: everything that is not direct light is bounced light.
	env.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR if o.debug != "-1" else Environment.TONE_MAPPER_FILMIC
	env.tonemap_white = 4.0
	if "ssao" in o.fx: env.ssao_enabled = true; env.ssao_light_affect = 0.0 # side effects of a game's other settings
	if "ssil" in o.fx: env.ssil_enabled = true
	if "fog" in o.fx: env.fog_enabled = true; env.fog_density = 0.03; env.fog_light_color = Color(0.5, 0.5, 0.55); env.fog_sky_affect = 0.0
	var we := WorldEnvironment.new(); we.environment = env
	add_child(we)
	lamp.light_color = Color(1.0, 0.72, 0.42); lamp.light_energy = 2.6; lamp.omni_range = 12.0; lamp.omni_attenuation = 2.0
	lamp.shadow_enabled = true; lamp.position = lamp_at(0.0) if o.movie == "1" else Vector3(-0.9, 2.3, -1.2); lamp.light_specular = 1.0
	if o.foliage == "1": lamp.position = Vector3(-0.6, 2.2, 0.5)
	if o.scene == "yard": lamp.position = FIRE; lamp.light_color = Color(1.0, 0.52, 0.2); lamp.light_energy = 3.0; lamp.omni_range = 14.0
	if o.furnace == "3": lamp.position = Vector3.ZERO; lamp.shadow_enabled = false
	lamp.shadow_bias = 0.03; lamp.visible = o.lamp == "1"
	add_child(lamp)
	var sm2 := SphereMesh.new(); sm2.radius = 0.06; sm2.height = 0.12
	bulb = MeshInstance3D.new(); bulb.mesh = sm2; bulb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; bulb.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	var bm := StandardMaterial3D.new(); bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; bm.albedo_color = Color(1.0, 0.85, 0.6)
	bulb.material_override = bm; bulb.visible = lamp.visible and o.scene == "room" and o.only != "1"; bulb.position = lamp.position
	add_child(bulb)
	sun.light_energy = 3.0; sun.light_color = Color(1.0, 0.95, 0.88); sun.shadow_enabled = true; sun.visible = o.sun == "1"
	sun.directional_shadow_max_distance = 25.0; sun.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	add_child(sun)
	sun.look_at_from_position(Vector3(5, 4.2, 1.2), Vector3.ZERO)
	if o.scene == "yard": sun.light_energy = 0.35; sun.light_color = Color(1.0, 0.62, 0.38); sun.look_at_from_position(Vector3(-6, 2.2, -5), Vector3.ZERO); sun.directional_shadow_max_distance = 30.0
	for m in materials: m.set_shader_parameter("gi_gain", float(o.gain))
	if o.spec == "1": materials[0].set_shader_parameter("spec", 0.5); materials[0].set_shader_parameter("rough", 0.25)
	add_child(cam); cam.near = 0.05; cam.far = 60.0; cam.current = true
	if o.mode == "sdfgi":
		env.sdfgi_enabled = true; env.sdfgi_min_cell_size = float(o.cell); env.sdfgi_use_occlusion = o.occ == "1"; env.sdfgi_y_scale = int(o.ys)
		env.sdfgi_read_sky_light = true; env.sdfgi_bounce_feedback = float(o.bounce)
		if o.conv != "": RenderingServer.environment_set_sdfgi_frames_to_converge(int(o.conv))
	elif o.mode == "brix": setup_brix()
	if o.mode == "emberlight": setup_emberlight()
	if o.mode == "stage1": setup_stage1()
	if o.mode == "ref": setup_ref()
	if (o.dump == "1" or o.series != "") and not bx and not ref and not ember and not old:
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
		var a: Array = p.node.mesh.surface_get_arrays(0)
		ids.append(bx.add_mesh(a[Mesh.ARRAY_VERTEX], a[Mesh.ARRAY_INDEX]))
	var ok: bool = bx.setup({"shader_dir": "res://addons/brixelizer/shaders" + o.sh, "width": size.x, "height": size.y, "voxel_size": float(o.cell), "cascades": int(o.cascades), "resolution": int(o.res), "stats": o.stats == "1", "gi": o.gi == "1", "specular": o.spec == "1"})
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

func setup_emberlight() -> void:
	ember = EmberlightEffect.Core.new()
	ember.levels = int(o.levels); ember.interval = float(o.interval); ember.probe_spacing = float(o.spacing); ember.thickness = float(o.thick)
	ember.max_steps = float(o.steps); ember.stride = float(o.stride); ember.overlap = float(o.overlap); ember.fresh = float(o.fresh); ember.slack = float(o.slack)
	ember.sky = make_cube()
	for m in materials: m.set_shader_parameter("gi_diffuse", ember.output); m.set_shader_parameter("ember", 1.0)
	shared.active = true
	var c := Compositor.new(); c.compositor_effects = EmberlightEffect.pair(ember)
	c.compositor_effects = c.compositor_effects + ([GIEffect.new(GIEffect.Job.KEEP_PICTURE, shared)] as Array[CompositorEffect])
	cam.compositor = c

func setup_stage1() -> void:
	old = EmberlightStage1.Core.new(); old.sky = make_cube()
	for m in materials: m.set_shader_parameter("gi_diffuse", old.output); m.set_shader_parameter("gi_on", 1.0)
	shared.active = true
	var c := Compositor.new(); c.compositor_effects = EmberlightStage1.pair(old) + ([GIEffect.new(GIEffect.Job.KEEP_PICTURE, shared)] as Array[CompositorEffect])
	cam.compositor = c

func setup_ref() -> void:
	ref = Reference.new(prims, size, leaf_tex); ref.on_screen = o.seen == "1"
	ref.lamp_range = lamp.omni_range; ref_lamp()
	var sc := sun.light_color.srgb_to_linear() * sun.light_energy
	ref.sun_color = Vector3(sc.r, sc.g, sc.b) * float(sun.visible)
	ref.sun_dir = sun.global_basis.z; ref.sky_scale = sky_scale()
	shared.reference = ref; shared.active = true
	for m in materials: m.set_shader_parameter("gi_diffuse", as_texture(ref.out))
	use_effects()

func ref_lamp() -> void:
	ref.lamp = lamp.position
	var lc := lamp.light_color.srgb_to_linear() * lamp.light_energy
	ref.lamp_color = Vector3(lc.r, lc.g, lc.b) * float(lamp.visible)
	if mover: mover.xform = mover.node.transform; ref.move(prims)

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
	if o.only == "1" and (bx or ref or ember): # The bounced light alone, drawn over the picture
		var r := ColorRect.new(); r.set_anchors_preset(Control.PRESET_FULL_RECT)
		var cs := Shader.new()
		cs.code = "shader_type canvas_item; uniform sampler2D t : filter_nearest; void fragment() { COLOR = vec4(pow(texture(t, UV).rgb, vec3(1.0 / 2.2)), 1.0); }"
		var cm := ShaderMaterial.new(); cm.shader = cs; cm.set_shader_parameter("t", materials[0].get_shader_parameter("gi_diffuse"))
		r.material = cm; add_child(r)
	for c: String in o.cams.split(","):
		var k: Array = cams[c]
		cam.fov = k[2]; cam.look_at_from_position(k[0], k[1])
		if o.turn != "0": cam.rotate_y(deg_to_rad(float(o.turn)))
		var stand := cam.transform
		for f in int(o.look) * 120: # Brixelizer GI only knows what the camera has seen: let it look around first
			cam.basis = Basis(Vector3.UP, TAU * f / 120.0) * Basis(Vector3.RIGHT, deg_to_rad([0.0, 45.0, -45.0][(f / 120) % 3])); await get_tree().process_frame
		cam.transform = stand
		if ref: ref.reset()
		if o.movie in ["1", "3"] and o.time == "-1":
			await movie(); break
		if o.movie == "4": await demo(); break
		if o.movie == "2":
			await leaf_movie(); break
		if o.time != "-1": stage(float(o.time)) # one moment of the film
		await frames(int(o.frames))
		if o.out != "": await shoot("%s_%s.png" % [o.out, c])
		if o.dump == "2" and (bx or ref or ember): # Raw bounced light, RGBA16F
			var f := FileAccess.open("%s_%s.rgba16f" % [o.out, c], FileAccess.WRITE)
			f.store_buffer(RenderingServer.get_rendering_device().texture_get_data(bx.get_texture("diffuse") if bx else (ember.out if ember else ref.out), 0))
		if o.dump == "1": # The lit picture before tone mapping
			shared.grab = "%s_%s_lit.rgba16f" % [o.out, c]
			await frames(3)
		if o.series != "": await series()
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
	if ember: cam.compositor = null; await frames(3); RenderingServer.call_on_render_thread(ember.free_all); await frames(2)
	if old: cam.compositor = null; await frames(3); RenderingServer.call_on_render_thread(old.free_all); await frames(2)
	print("DONE")
	get_tree().quit()

const HEARTH := Vector3(0.9, 0.45, -2.2)
func flicker(t: float) -> float:
	return clampf(0.75 + 0.22 * sin(t * 11.0) + 0.16 * sin(t * 23.7 + 1.0) + 0.12 * sin(t * 41.3 + 2.0), 0.15, 1.3)
# The film: 0-4 s lamp and box move; lamp off at 4.5, on at 6.5; 8-11 s a flickering fire low at the back wall; 11-16 s the camera turns away from the lamp and back.
func stage(t: float) -> void:
	if o.movie == "3": preview(t); return
	if o.scene == "yard": yard_stage(t); return
	var fire := t >= 8.0 and t < 11.0
	lamp.position = HEARTH if fire else lamp_at(minf(t, 4.0))
	lamp.light_color = Color(1.0, 0.5, 0.18) if fire else Color(1.0, 0.72, 0.42)
	lamp.light_energy = 2.2 * flicker(t) if fire else 2.6
	lamp.visible = not (t >= 4.5 and t < 6.5); bulb.visible = lamp.visible; bulb.position = lamp.position
	mover.node.position = mover_at(minf(t, 8.0))
	if bx: bx.set_dynamic([mover.id, mover.node.transform])
	if t >= 11.0:
		var a := sin(clampf((t - 11.0) / 5.0, 0.0, 1.0) * PI) # turned furthest at 13.5 s
		cam.look_at_from_position(cams.main[0], cams.main[1]); cam.rotate_y(deg_to_rad(-75.0 * a))
	if ref: ref_lamp()

# Preview, 24 s: 0-5 camera glides; 5.5 lamp off, 7.5 on; 9.5-13.5 the box moves; 14-15.5 camera turns away from the lamp; 16.5 off, 18.5 on; 20 cut to the dark corridor.
func preview(t: float) -> void:
	lamp.visible = not ((t >= 5.5 and t < 7.5) or (t >= 16.5 and t < 18.5)); bulb.visible = lamp.visible
	mover.node.position = mover_at(clampf(t - 9.5, 0.0, 4.0) * 1.25)
	if bx: bx.set_dynamic([mover.id, mover.node.transform])
	var a := sin(minf(t, 5.0) / 5.0 * TAU); var m: Array = cams.main; var c: Array = cams.corridor
	if t < 20.0:
		cam.fov = m[2]; cam.look_at_from_position(m[0] + Vector3(-0.7 * a, 0.1 * a, 0.0), m[1]); cam.rotate_y(deg_to_rad(-75.0 * smoothstep(14.0, 15.5, t)))
	else:
		cam.fov = c[2]; cam.look_at_from_position(c[0] + Vector3(-(t - 20.0) * 0.4, 0, 0), c[1])

# The yard: 0-5 s somebody walks past the flickering fire; 5-8.5 s the camera comes down toward the tent; 8.5-12 s it turns away from the fire.
func yard_stage(t: float) -> void:
	lamp.light_energy = 3.0 * flicker(t); mover.node.position = walk_at(minf(t, 5.5))
	var a := smoothstep(5.0, 8.5, t); var b := smoothstep(8.5, 12.0, t)
	var y: Array = cams.yard; var w: Array = cams.yardtent
	cam.fov = lerpf(y[2], w[2], a); cam.look_at_from_position(y[0].lerp(w[0], a), y[1].lerp(w[1], a)); cam.rotate_y(deg_to_rad(-130.0 * b))
	if ref: ref_lamp()

# The comparison film: short pieces, each begun with every method at rest (look around, then rest= frames standing still).
const DEMO := {"fly": 3.0, "offglide": 6.0, "glide": 5.0, "off": 4.0, "on": 4.0, "offback": 3.5, "onback": 3.5, "box": 5.0, "corridor": 3.0, "yard": 6.0}
func fly(t: float) -> void: # 12 m/s across the yard and back
	t = clampf(t, 0.0, 3.0); var k := t / 1.5 if t < 1.5 else 2.0 - t / 1.5
	cam.fov = 62.0; cam.position = Vector3(-9.0 + 18.0 * k, 2.0, 7.0 if t < 1.5 else 7.0 - (t - 1.5) * 2.0); cam.basis = Basis(Vector3.UP, 0.25 * sin(t * 2.0)) * Basis(Vector3.RIGHT, -0.18)
	lamp.light_energy = 3.0
func act(seg: String, t: float) -> void:
	if seg == "fly":
		fly(t)
		if ref: ref_lamp()
		return
	var m: Array = cams.yard if seg == "yard" else cams[seg] if seg == "corridor" else cams.main
	cam.fov = m[2]; cam.look_at_from_position(m[0], m[1])
	if seg == "yard":
		lamp.light_energy = 3.0 * flicker(maxf(t, 0.0)); var w: Array = cams.yardtent; var k := smoothstep(0.5, 5.5, t)
		cam.fov = lerpf(m[2], w[2], k); cam.look_at_from_position(m[0].lerp(w[0], k), m[1].lerp(w[1], k)); mover.node.position = walk_at(clampf(t, 0.0, 6.0))
	else:
		if seg == "offglide": var a := sin(clampf(t / 6.0, 0.0, 1.0) * TAU); cam.look_at_from_position(m[0] + Vector3(-0.7 * a, 0.1 * a, 0.0), m[1])
		if seg == "glide": var a := sin(clampf(t / 5.0, 0.0, 1.0) * TAU); cam.look_at_from_position(m[0] + Vector3(-0.7 * a, 0.1 * a, 0.0), m[1])
		if seg.ends_with("back"): cam.rotate_y(deg_to_rad(-75.0))
		if seg == "corridor": cam.look_at_from_position(m[0] + Vector3(-0.5 * maxf(t, 0.0), 0, 0), m[1])
		lamp.visible = not ((seg.begins_with("off") and t >= 0.5) or (seg.begins_with("on") and t < 0.5)); bulb.visible = lamp.visible
		mover.node.position = mover_at(clampf(t - 0.5, 0.0, 3.0) * 5.0 / 3.0 if seg == "box" else 0.0)
	if bx and mover: bx.set_dynamic([mover.id, mover.node.transform])
	if ref: ref_lamp()
func demo() -> void:
	for seg in o.segs.split(","):
		act(seg, 0.0); var stand := cam.transform
		if not ref:
			for f in 360: # one turn level, one up, one down
				cam.basis = Basis(Vector3.UP, TAU * f / 120.0) * Basis(Vector3.RIGHT, deg_to_rad([0.0, 45.0, -45.0][f / 120])); await get_tree().process_frame
			cam.transform = stand; await frames(int(o.rest))
		for f in range(int(o.from), mini(int(o.to), int(DEMO[seg] * 30.0))):
			if ref: act(seg, (f * 2 + 1) / 60.0); ref.reset(); await frames(int(o.spp))
			else:
				for k in 2:
					act(seg, (f * 2 + k) / 60.0)
					if k == 0: await get_tree().process_frame
			await RenderingServer.frame_post_draw
			if o.hold != "0": await frames(int(o.hold)) # stand still at every picture: what it looks like without any motion
			if o.raw == "1":
				var file := FileAccess.open("%s_%s_%04d.rgba16f" % [o.out, seg, f], FileAccess.WRITE); file.store_buffer(RenderingServer.get_rendering_device().texture_get_data(ember.out if ember else ref.out, 0)); continue
			get_viewport().get_texture().get_image().save_jpg("%s_%s_%04d.jpg" % [o.out, seg, f], 0.95)

func leaf_movie() -> void: # 4 s of wind
	await frames(int(o.frames))
	for f in 120:
		for s in 2:
			wind(1.0 + (f * 2 + s) / 60.0)
			if s == 0: await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_jpg("%s_%04d.jpg" % [o.out, f], 0.95)

func movie() -> void:
	var lead := float(o.from) / 30.0
	stage(lead)
	await frames(int(o.frames))
	for f in range(int(o.from), int(o.to)):
		if ref:
			stage((f * 2 + 1) / 60.0); ref.reset(); await frames(int(o.spp))
		else:
			for s in 2: # The game runs at 60, the film keeps every second picture.
				stage((f * 2 + s) / 60.0)
				if s == 0: await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_jpg("%s_%04d.jpg" % [o.out, f], 0.95)

# Small linear pictures, one per 60 Hz frame, around a change of light: event=off|on|fire|still|pan
func series() -> void:
	if o.event in ["pan", "still", "wind"]: shared.block = 2
	if o.event == "wind": wind(1.0); await frames(30)
	if o.event == "on": lamp.visible = false; bulb.visible = false; await frames(int(o.frames))
	for f in int(o.series):
		if o.event == "off" and f == 5: lamp.visible = false; bulb.visible = false
		if o.event == "on" and f == 5: lamp.visible = true; bulb.visible = true
		if o.event in ["shut", "open"] and f == 5: mover.node.position = door_at(o.event == "open")
		if o.event == "box" and f == 5:
			mover.node.position = mover_at(2.0)
			if bx: bx.set_dynamic([mover.id, mover.node.transform])
		if o.event == "fire": lamp.light_energy = 2.6 * flicker(f / 60.0)
		if o.event == "pan": cam.rotate_y(deg_to_rad(0.05))
		if o.event == "wind": wind(1.0 + f / 60.0)
		if ref: ref_lamp(); ref.reset(); await frames(int(o.spp))
		shared.small = "%s_%04d.f16" % [o.out, f]
		await get_tree().process_frame
	await frames(3)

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
			if (last.begins_with("bx_") or last.begins_with("el_")) and not last.ends_with("_end"):
				if not parts.has(last): parts[last] = []
				parts[last].append((tm - last_t) / 1e6)
			last = nm; last_t = tm
	total.sort()
	var s := "BENCH %s mode=%s cell=%s res=%s gpu median %.2f ms p95 %.2f" % [c, o.mode, o.cell, o.res, total[120], total[228]]
	for n in parts:
		var v: Array = parts[n]; v.sort()
		s += "  %s median %.2f max %.2f" % [n, v[v.size() / 2], v[-1]]
	print(s, "  video memory %.0f MB (textures %.0f, buffers %.0f)" % [Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0, Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED) / 1048576.0])
