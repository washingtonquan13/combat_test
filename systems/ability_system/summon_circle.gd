class_name SummonCircle
extends Node3D
## A summoning seal projected onto the ground under it, slopes included (art in assets/vfx/summon_seals/, one
## baked sheet per seal from tools/vfx/bake_seal_rune.py). The lines burn in
## centre-out behind a white-hot edge, a sparkle ring runs out to the rim,
## the seal flares, holds, then erodes away. Particles give it height: a cast
## burst of tall streaks and sparkles under a heat-haze dome, embers and
## dark shadow cards the whole time, and on the flare a second ring, a
## shimmer ring, a wisp column and a second ember burst.
## One clock drives appear / hold / vanish. SummonCircleStep spawns it and
## waits for `flared`, which is when the summon appears.

signal flared

const SHADER := preload("res://systems/ability_system/summon_circle.gdshader")
const CAUSTIC := preload("res://assets/vfx/noise/caustic.png")
const HAZE := preload("res://systems/ability_system/summon_haze.gdshader")
const WISP := preload("res://systems/ability_system/summon_wisp.gdshader")
const SPARKLES := preload("res://assets/vfx/summon_seals/sparkle_strip.png")
## Quad size over seal size; matches the shader's `pad`.
const PAD := 1.8
## Metres above and below its origin the seal still lands on a surface.
const REACH := 0.6

## Seal file prefix in assets/vfx/summon_seals/ (mars_2, mars_7).
var seal: String = "mars_7"
var radius: float = 1.6
var tint: Color = Color(0.62, 0.22, 1.0)
## Seconds: lines burned in and flare at flare_time, then hold, then erode.
var flare_time: float = 0.45
## The glow outlasts the flare by this long, the last `fade_time` of it
## eroding away. The dark carve stays until `carve_time`, then closes.
var hold_time: float = 0.4
var fade_time: float = 0.6
var carve_time: float = 4.0
const CARVE_CLOSE := 0.25
## Camera kick at the flare: metres and seconds.
const SHAKE := 0.035
const SHAKE_TIME := 0.15

var _mat: ShaderMaterial
var _haze: ShaderMaterial
var _shimmer: ShaderMaterial
var _column: ShaderMaterial
var _blur: ShaderMaterial
var _t := 0.0
var _flared := false


func _ready() -> void:
	# A box the shader projects through; see the shader for how it lands.
	var mesh := BoxMesh.new()
	mesh.size = Vector3(radius * 2.0 * PAD, REACH * 2.0, radius * 2.0 * PAD)
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	_mat.set_shader_parameter("rune", load("res://assets/vfx/summon_seals/%s_rune.png" % seal))
	_mat.set_shader_parameter("caustic", CAUSTIC)
	_mat.set_shader_parameter("pad", PAD)
	_mat.set_shader_parameter("half_size", radius * PAD)
	_mat.set_shader_parameter("reach", REACH)
	_mat.set_shader_parameter("base_colour", Vector3(tint.r, tint.g, tint.b) * 1.5)
	_mat.set_shader_parameter("lead_colour", Vector3(tint.r, tint.g, tint.b).lerp(Vector3.ONE, 0.15) * 14.0)
	_mat.set_shader_parameter("draw", 0.0)
	var quad := MeshInstance3D.new()
	quad.mesh = mesh
	quad.material_override = _mat
	quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(quad)
	_add_particles()
	_add_volumes()
	var light := OmniLight3D.new()
	light.name = "Glow"
	light.light_color = tint
	light.omni_range = radius * 3.0
	light.light_energy = 0.0
	light.position.y = 0.4
	add_child(light)


func _process(delta: float) -> void:
	_t += delta
	var fade_start := flare_time + hold_time
	var end_time := fade_start + fade_time
	var draw := clampf(_t / flare_time, 0.0, 1.0)
	var flare := exp(-(_t - flare_time) * 4.0) if _t > flare_time else 0.0
	var fade := clampf((_t - fade_start) / fade_time, 0.0, 1.0)
	# After the flare (tf seconds since it): end ring, shimmer, wisp column,
	# second shock ring. Before it tf is negative and they are all off.
	var tf := _t - flare_time
	var on := 1.0 if tf >= 0.0 else 0.0
	# Cast ring: 1.5 s, out past the rim; full, a quarter by 20%, then gone.
	var u := clampf(_t / 1.5, 0.0, 1.0)
	var ring_a := lerpf(1.0, 0.25, u / 0.2) if u < 0.2 else lerpf(0.25, 0.0, (u - 0.2) / 0.8)
	# End ring: 0.65 s, pops to most of its size in the first 15%.
	var v := clampf(tf / 0.65, 0.0, 1.0)
	var ring_b := lerpf(0.0, 0.75, v / 0.15) if v < 0.15 else lerpf(0.75, 1.06, (v - 0.15) / 0.85)
	_mat.set_shader_parameter("rings", PackedVector2Array([
		Vector2(lerpf(0.62, 1.26, u), ring_a * 3.0), Vector2(ring_b, (1.0 - v) * on)]))
	# Black shock rings, 2 s each.
	var s0 := clampf(_t / 2.0, 0.0, 1.0)
	var s1 := clampf(tf / 2.0, 0.0, 1.0)
	_mat.set_shader_parameter("shocks", PackedVector2Array([
		Vector2(lerpf(0.62, 1.25, s0), 1.0 - s0), Vector2(lerpf(0.82, 1.67, s1), (1.0 - s1) * on)]))
	# Charge glow: re-rolled 20 times a second while the lines burn in.
	var tick := floorf(_t * 20.0)
	_mat.set_shader_parameter("charge", (0.5 + 0.5 * fposmod(sin(tick * 12.9898) * 43758.5453, 1.0)) * (1.0 - draw) * (1.0 if _t > 0.0 else 0.0))
	_mat.set_shader_parameter("draw", draw)
	# Lines: steady while charging, eight times as bright just after the
	# flare, then down to nothing; only the dark carve is left.
	_mat.set_shader_parameter("heat", 1.0 + 7.0 * exp(-maxf(tf, 0.0) * 10.0) * smoothstep(0.0, 0.04, tf))
	# Carve: opens with the lines, closes fast at the end of its life.
	_mat.set_shader_parameter("carve", draw * (1.0 - smoothstep(carve_time, carve_time + CARVE_CLOSE, _t)))
	_mat.set_shader_parameter("fade", fade)
	# Haze dome: 1 s, swells from a quarter to past the rim, thinning out.
	var h := clampf(_t / 1.0, 0.0, 1.0)
	($Haze as Node3D).scale = Vector3.ONE * radius * lerpf(0.08, 1.15, h)
	_haze.set_shader_parameter("strength", 0.03 * (1.0 - h))
	# Shimmer ring: 0.4 s.
	var sh := clampf(tf / 0.4, 0.0, 1.0)
	($Shimmer as Node3D).scale = Vector3.ONE * radius * lerpf(0.3, 1.5, sh)
	_shimmer.set_shader_parameter("strength", 0.035 * (1.0 - sh) * on)
	# Wisp column: 1.5 s, grows to three times its height.
	var c := clampf(tf / 1.5, 0.0, 1.0)
	var tall := radius * lerpf(0.45, 1.36, c)
	($Column as Node3D).scale.y = tall
	($Column as Node3D).position.y = tall * 0.5
	_column.set_shader_parameter("energy", smoothstep(0.0, 0.1, c) * (1.0 - c) * on)
	# Blur column: 0.5 s, growing upward.
	var b := clampf(tf / 0.5, 0.0, 1.0)
	var blur_tall := radius * lerpf(0.5, 1.6, b)
	($Blur as Node3D).scale.y = blur_tall
	($Blur as Node3D).position.y = blur_tall * 0.5
	_blur.set_shader_parameter("blur", 3.5 * (1.0 - b) * on)
	_shake(tf)
	($Embers as GPUParticles3D).emitting = _t < fade_start
	($Shadows as GPUParticles3D).emitting = _t < fade_start
	var flicker := 0.85 + 0.15 * sin(_t * 23.0) * sin(_t * 9.7 + 1.3)
	($Glow as OmniLight3D).light_energy = (1.2 + 9.0 * flare) * draw * (1.0 - fade) * flicker
	if not _flared and _t >= flare_time:
		_flared = true
		($FlareBurst as GPUParticles3D).restart()
		flared.emit()
	if _t >= maxf(end_time + 1.2, carve_time + CARVE_CLOSE):
		_shake(SHAKE_TIME)  # leave the camera where it was
		queue_free()


## Kicks the view at the flare by offsetting the current camera's frame
## (h_offset / v_offset), which leaves whatever is steering it alone.
func _shake(tf: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or tf < 0.0 or tf > SHAKE_TIME + 0.1:
		return
	var k := SHAKE * maxf(0.0, 1.0 - tf / SHAKE_TIME)
	cam.h_offset = k * sin(tf * 190.0)
	cam.v_offset = k * sin(tf * 233.0 + 1.0)


## The particle half of the effect. Five emitters, all tinted from `tint`:
## Streaks and Sparkles fire once in the first ~0.18 s and live 1 s; Embers
## and the dark Shadows run until the seal starts to erode; FlareBurst fires
## when the seal flares.
func _add_particles() -> void:
	var hot := Color(tint.r, tint.g, tint.b).lerp(Color.WHITE, 0.25)
	var dot := _soft_dot()
	# Tall soft streaks shooting up off the lines.
	var pm := _ring_material(radius * 0.25, radius, 1.6, 4.2, 3.0)
	pm.color = hot
	pm.color_ramp = _ramp([Color(1, 1, 1, 0), Color(1, 1, 1, 1), Color(1, 1, 1, 0)], [0.0, 0.12, 1.0])
	pm.scale_min = 0.5
	pm.scale_max = 1.3
	var streaks := _emitter("Streaks", 21, 1.0, Vector2(0.03, 0.8), 3.0, dot, pm, BaseMaterial3D.BILLBOARD_FIXED_Y)
	streaks.one_shot = true
	streaks.explosiveness = 0.82
	# Small glints that pop up and hang.
	pm = _ring_material(0.0, radius, 0.8, 3.0, 4.0)
	pm.color = hot
	pm.color_ramp = _ramp([Color(1, 1, 1, 1), Color(1, 1, 1, 0.9), Color(1, 1, 1, 0)], [0.0, 0.5, 1.0])
	pm.scale_min = 0.4
	pm.scale_max = 1.4
	var sparkles := _emitter("Sparkles", 19, 1.0, Vector2(0.12, 0.12), 4.0, SPARKLES, pm, BaseMaterial3D.BILLBOARD_PARTICLES)
	var twinkle := (sparkles.draw_pass_1 as QuadMesh).material as StandardMaterial3D
	twinkle.particles_anim_h_frames = 4
	twinkle.particles_anim_v_frames = 1
	twinkle.particles_anim_loop = true
	pm.anim_speed_min = 2.0
	pm.anim_speed_max = 5.0
	pm.anim_offset_min = 0.0
	pm.anim_offset_max = 1.0
	sparkles.one_shot = true
	sparkles.explosiveness = 0.85
	# Embers: lift, drift, stretch along their motion; born 8x bright.
	pm = _ring_material(radius * 0.2, radius, 0.5, 1.8, 0.6)
	pm.gravity = Vector3(0, 0.5, 0)
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.6
	pm.turbulence_noise_scale = 2.0
	pm.color = hot
	var born_hot := [Color(8, 8, 8, 1), Color(1.5, 1.5, 1.5, 1), Color(1, 1, 1, 0)]
	pm.color_ramp = _ramp(born_hot, [0.0, 0.2, 1.0])
	pm.scale_min = 0.5
	pm.scale_max = 1.3
	var embers := _emitter("Embers", 128, 1.4, Vector2(0.022, 0.11), 1.6, dot, pm, BaseMaterial3D.BILLBOARD_DISABLED)
	embers.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD_Y_TO_VELOCITY
	# The second ember burst, thrown up and out when the seal flares.
	pm = _ring_material(radius * 0.6, radius, 1.5, 4.5, 2.2)
	pm.spread = 40.0
	pm.gravity = Vector3(0, -2.0, 0)
	pm.color = hot
	pm.color_ramp = _ramp(born_hot, [0.0, 0.2, 1.0])
	pm.scale_min = 0.5
	pm.scale_max = 1.4
	var burst := _emitter("FlareBurst", 72, 1.1, Vector2(0.024, 0.16), 2.0, dot, pm, BaseMaterial3D.BILLBOARD_DISABLED)
	burst.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD_Y_TO_VELOCITY
	burst.one_shot = true
	burst.explosiveness = 0.95
	burst.emitting = false
	# Shadows: tall dark cards behind the embers, eaten by caustic noise and
	# faded at the ground. Every glow gets a dark partner; this is theirs.
	pm = _ring_material(radius * 0.25, radius * 0.95, 0.15, 0.5, 0.0)
	pm.color_ramp = _ramp([Color(1, 1, 1, 0), Color(1, 1, 1, 1), Color(1, 1, 1, 0)], [0.0, 0.3, 1.0])
	pm.scale_min = 0.7
	pm.scale_max = 1.3
	var shadows := _emitter("Shadows", 32, 1.6, Vector2(0.55, 1.7), 1.0, dot, pm, BaseMaterial3D.BILLBOARD_FIXED_Y)
	var sm := ShaderMaterial.new()
	sm.shader = WISP
	sm.set_shader_parameter("caustic", CAUSTIC)
	sm.set_shader_parameter("card", true)
	sm.set_shader_parameter("dark", 0.7)
	sm.set_shader_parameter("glow_colour", Vector3(tint.r, tint.g, tint.b) * 0.05)
	sm.set_shader_parameter("tile", Vector2(0.6, 1.2))
	(shadows.draw_pass_1 as QuadMesh).material = sm
	shadows.sorting_offset = -1.0


## The mesh layers that are not particles: the haze dome at cast, and the
## shimmer ring and wisp column thrown up when the seal flares. _process
## drives their size and strength.
func _add_volumes() -> void:
	var ball := SphereMesh.new()
	ball.radius = 1.0
	ball.height = 2.0
	_haze = ShaderMaterial.new()
	_haze.shader = HAZE
	_haze.set_shader_parameter("caustic", CAUSTIC)
	_add_mesh("Haze", ball, _haze)
	var flat := PlaneMesh.new()
	flat.size = Vector2(2.0, 2.0)
	_shimmer = ShaderMaterial.new()
	_shimmer.shader = HAZE
	_shimmer.set_shader_parameter("caustic", CAUSTIC)
	_shimmer.set_shader_parameter("ring", true)
	_add_mesh("Shimmer", flat, _shimmer).position.y = 0.15
	var tube := CylinderMesh.new()
	tube.top_radius = radius * 0.9
	tube.bottom_radius = radius * 0.9
	tube.height = 1.0
	tube.cap_top = false
	tube.cap_bottom = false
	_column = ShaderMaterial.new()
	_column.shader = WISP
	_column.set_shader_parameter("caustic", CAUSTIC)
	_column.set_shader_parameter("glow_colour", Vector3(tint.r, tint.g, tint.b).lerp(Vector3.ONE, 0.2) * 2.5)
	_column.set_shader_parameter("dark", 0.25)
	_column.set_shader_parameter("energy", 0.0)
	_column.set_shader_parameter("tile", Vector2(4.0, 1.0))
	_column.set_shader_parameter("v_span", 0.5)
	_add_mesh("Column", tube, _column)
	_blur = ShaderMaterial.new()
	_blur.shader = HAZE
	_blur.set_shader_parameter("caustic", CAUSTIC)
	_blur.set_shader_parameter("column", true)
	_blur.render_priority = -10  # under the seal and sparks: it blurs the scene, not them
	_add_mesh("Blur", tube, _blur)


func _add_mesh(node_name: String, mesh: Mesh, material: Material) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.name = node_name
	m.mesh = mesh
	m.material_override = material
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(m)
	return m


## Emits upward from a flat ring on the seal.
func _ring_material(inner: float, outer: float, v_min: float, v_max: float, damping: float) -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	pm.emission_ring_axis = Vector3.UP
	pm.emission_ring_radius = outer
	pm.emission_ring_inner_radius = inner
	pm.emission_ring_height = 0.0
	pm.direction = Vector3.UP
	pm.spread = 8.0
	pm.initial_velocity_min = v_min
	pm.initial_velocity_max = v_max
	pm.damping_min = damping
	pm.damping_max = damping
	pm.gravity = Vector3.ZERO
	return pm


func _emitter(node_name: String, amount: int, life: float, size: Vector2, energy: float, tex: Texture2D, pm: ParticleProcessMaterial, billboard: BaseMaterial3D.BillboardMode) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = node_name
	p.amount = amount
	p.lifetime = life
	p.process_material = pm
	var quad := QuadMesh.new()
	quad.size = size
	if billboard == BaseMaterial3D.BILLBOARD_FIXED_Y:
		quad.center_offset = Vector3(0, size.y * 0.5, 0)  # stands on its foot
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = billboard
	m.billboard_keep_scale = true
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_texture = tex
	m.albedo_color = Color(energy, energy, energy)
	quad.material = m
	p.draw_pass_1 = quad
	p.position.y = 0.05
	add_child(p)
	return p


func _ramp(colours: Array, offsets: Array) -> GradientTexture1D:
	var g := Gradient.new()
	g.colors = PackedColorArray(colours)
	g.offsets = PackedFloat32Array(offsets)
	var t := GradientTexture1D.new()
	t.use_hdr = true
	t.gradient = g
	return t


## A soft round blob: hot core, wide falloff. Stretched on a tall quad it is
## a streak.
func _soft_dot() -> GradientTexture2D:
	var g := Gradient.new()
	g.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0.3), Color(1, 1, 1, 0)])
	g.offsets = PackedFloat32Array([0.0, 0.3, 1.0])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(0.5, 0.0)
	t.width = 48
	t.height = 48
	return t
