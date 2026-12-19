extends Node3D
## The Hydrosphere water construct's LOOK (no gameplay here: the ability's
## rules live in HydrosphereConstruct, which owns one of these and drives it).
## Original effect; tuned in tools/water_lab/hydrosphere/construct (the lab).
## A globe of water gathers over a ground point and hovers there, churning,
## until dismissed. Every time it is hit by an elemental ability it flinches
## and answers with a wave out to the wave ability's radius (WAVE_R if
## none is given):
##   hit_frost(dir)      cold rime on the skin, then a FROST WAVE: bright icy
##                       shock line + hoarfrost over the ground, a cold shock
##                       band at globe height, rolling cold mist, glitter
##   hit_lightning(dir)  charge crawls through the water, a flash, then a
##                       LIGHTNING WAVE: a ring of arcs crawling out over the
##                       ground and a spherical electric shell
##   hit_water(dir)      the globe gulps the water in (swells ~10%), contracts
##                       and fires a WATER PULSE: a low surging ring wave with
##                       spray off its crest, a refracting shell
## `dir` is the world direction from the globe toward where the hit came
## from (ZERO = random side). Hits may overlap; the globe never pops.
##
## No ground water is drawn here. The puddle under the globe, the bigger
## one its collapse splashes out (PUDDLE_R, PUDDLE_R * SPLASH_GROW) and
## the water the pulse leaves are the real Water surface, laid by
## HydrosphereConstruct and the water_pulse ability through
## SurfaceManager, so frost freezes them and lightning charges them.
## `splashed` tells the construct when the collapse lands. Only the
## rings the drips throw up in that puddle are drawn here
## (hc_drip_rings.gdshader), fading once the collapse stops the drips.
##
##   var h := Hydrosphere.summon(parent, ground_pos)
##   h.hit_frost(dir); h.hit_lightning(dir); h.hit_water(dir); h.dismiss()
##
## Everything runs on accumulated delta (_t); particles at fixed_fps 60.
## Lightning arcs use the project's lightning_arcs.gd (and electric_crawl.gd
## on the puddle); the water look is copied from tools/water_lab/water_bolt.

const DIR := "res://scenes/vfx/hydrosphere/"
const Arcs := preload("res://scenes/vfx/lightning/lightning_arcs.gd")
const Crawl := preload("res://scenes/vfx/lightning/electric_crawl.gd")
const FLIPBOOK: Texture2D = preload("res://assets/vfx/lightning/lightning_flipbook.png")
const GLOBE_SHADER := preload("res://scenes/vfx/hydrosphere/hc_globe.gdshader")
const DROP_SHADER := preload("res://scenes/vfx/hydrosphere/hc_drop.gdshader")
const SHEET_SHADER := preload("res://scenes/vfx/hydrosphere/hc_sheet.gdshader")
const CONVERGE_SHADER := preload("res://scenes/vfx/hydrosphere/hc_converge.gdshader")
const GROUND_SHADER := preload("res://scenes/vfx/hydrosphere/hc_ground.gdshader")
const DRIP_RINGS_SHADER := preload("res://scenes/vfx/hydrosphere/hc_drip_rings.gdshader")
const SPRITE_SHADER := preload("res://scenes/vfx/hydrosphere/hc_sprite.gdshader")
const SHELL_SPARK_SHADER := preload("res://scenes/vfx/hydrosphere/hc_shell_spark.gdshader")
const SHELL_WATER_SHADER := preload("res://scenes/vfx/hydrosphere/hc_shell_water.gdshader")
const ARC_INNER_SHADER := preload("res://scenes/vfx/hydrosphere/hc_arc_inner.gdshader")
const FOGWALL_SHADER := preload("res://scenes/vfx/hydrosphere/hc_fogwall.gdshader")
const SURGE_SHADER := preload("res://scenes/vfx/hydrosphere/hc_surge.gdshader")
const CAUSTIC_SHADER := preload("res://scenes/vfx/hydrosphere/hc_caustic.gdshader")
const ARC_GLOW := Color(0.62, 0.48, 1.0)
const ARC_CORE := Color(0.95, 0.92, 1.0)

const RADIUS := 1.1
const HOVER := 1.45          # globe centre above the ground
const SUMMON_TIME := 0.8
const WAVE_R := 5.0
const PUDDLE_R := 1.25       # the real puddle under the globe (HydrosphereConstruct)
## The layer ground-hugging VFX quads (caustic, wave discs, surge band)
## sit on: Unit.RENDER_LAYER, which surface decals leave out. On the
## floor's layers a surface's decal paints the quad too, and an additive
## quad painted with white ice adds a bright square over it.
const DECAL_FREE_LAYERS := 1 << (Unit.RENDER_LAYER - 1)
const SPLASH_GROW := 2.3     # the collapse splashes it out this much wider
const BOB := 0.06
const DISMISS_SAG := 0.45    # loses cohesion: lifts a little and droops into a drop
const DISMISS_LIFT := 0.7    # rise before it lets go, so the fall has height to read
const DISMISS_FALL_A := 24.0 # m/s^2 once it lets go (faster than g: it is thrown down)
const DISMISS_Y_HIT := RADIUS * 1.2  # centre height when the stretched bottom touches
const DISMISS_LINGER := 5.0  # puddle drains after the splash

static var _drop_mesh: SphereMesh
static var _stream_mesh: SphereMesh
static var _crown_mesh: ArrayMesh
static var _band_mesh: ArrayMesh
static var _puff_mesh: QuadMesh
static var _cold_puff_mesh: QuadMesh
static var _glitter_mesh: QuadMesh

var _t := 0.0
var _ground: Vector3
var _seed := 0.0
var _globe: MeshInstance3D
var _globe_mat: ShaderMaterial
var _inner_arcs: Arcs
var _inner_until := -1.0
var _inner_next := 0.0
var _light: OmniLight3D
var _converge: GPUParticles3D
var _rise: GPUParticles3D
var _drips: GPUParticles3D
## The drips' rings in the real puddle under the globe.
var _rings: MeshInstance3D
var _rings_mat: ShaderMaterial
var _caustic: MeshInstance3D
var _caustic_mat: ShaderMaterial
var _crawl: Node3D
var _crawl_strength := 0.0
var _hits: Array = []            # [Vector4(dir*amp, age)] for the shader
var _sq := 0.0                   # squash spring along _sq_axis
var _sq_v := 0.0
var _sq_axis := Vector3.RIGHT
var _ice_t := -99.0              # time of the last frost hit
var _charge_t := -99.0
var _gulps: Array[float] = []    # times of water hits
var _globe_pos := Vector3.ZERO
var _dismiss_t := -1.0
var _splashed := false
var _flash_e := 0.0

## 0 = lumpy, wobbling water; 1 = a smooth, perfect sphere. Hit ripples still show.
@export_range(0.0, 1.0, 0.01) var perfectness := 0.0:
	set(v):
		perfectness = clampf(v, 0.0, 1.0)
		if _globe_mat:
			_globe_mat.set_shader_parameter("perfectness", perfectness)


## Places the construct over ground_pos and starts the summon.
static func summon(parent: Node, ground_pos: Vector3) -> Node3D:
	var h: Node3D = load(DIR + "hydrosphere.gd").new()
	parent.add_child(h)
	h._setup(ground_pos)
	return h


## The collapse's water hits the ground (the splash).
signal splashed


func hit_frost(from_dir := Vector3.ZERO, reach := WAVE_R) -> void:
	if _dismiss_t >= 0.0:
		return
	var d := _hit_dir(from_dir)
	_flinch(d, 0.22, 1.0)
	_ice_t = _t
	var w := FrostWave.new()
	w.reach = reach
	add_child(w)
	w.setup(self, d)


func hit_lightning(from_dir := Vector3.ZERO, reach := WAVE_R) -> void:
	if _dismiss_t >= 0.0:
		return
	var d := _hit_dir(from_dir)
	_flinch(d, 0.14, 0.7)
	_charge_t = _t
	_inner_until = _t + 0.6
	_inner_next = _t
	_crawl_strength = 1.0
	var w := SparkWave.new()
	w.reach = reach
	add_child(w)
	w.setup(self, d)


func hit_water(from_dir := Vector3.ZERO, reach := WAVE_R) -> void:
	if _dismiss_t >= 0.0:
		return
	var d := _hit_dir(from_dir)
	_flinch(d, -0.3, 0.6)   # negative: the hit side is sucked in (a gulp)
	_gulps.append(_t)
	var w := WaterPulse.new()
	w.reach = reach
	add_child(w)
	w.setup(self, d)


## Collapses into a puddle and frees itself when the puddle has drained.
func dismiss() -> void:
	if _dismiss_t < 0.0:
		_dismiss_t = _t


func globe_centre() -> Vector3:
	return _globe_pos


func ground_point() -> Vector3:
	return _ground


func _hit_dir(from_dir: Vector3) -> Vector3:
	if from_dir.length() < 1e-3:
		var a := randf() * TAU
		from_dir = Vector3(cos(a), randf_range(-0.2, 0.4), sin(a))
	return from_dir.normalized()


func _flinch(d: Vector3, amp: float, kick: float) -> void:
	var local: Vector3 = _globe.global_basis.orthonormalized().inverse() * d
	var slot := Vector4(local.x * absf(amp), local.y * absf(amp), local.z * absf(amp), 0.0)
	if amp < 0.0:
		# a gulp: dent from the hit side too (the shader dents along +dir)
		slot = Vector4(local.x * 0.3, local.y * 0.3, local.z * 0.3, 0.0)
	_hits.append(slot)
	if _hits.size() > 4:
		_hits.pop_front()
	_sq_axis = d
	_sq_v -= 2.2 * kick


# ------------------------------------------------------------------ build

func _setup(ground_pos: Vector3) -> void:
	_ensure_shared()
	_ground = ground_pos
	_seed = randf() * 10.0
	_globe_pos = ground_pos + Vector3.UP * 0.7
	_build()
	_update(0.0)


func _build() -> void:
	_globe = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.5
	sm.height = 1.0
	sm.radial_segments = 96
	sm.rings = 48
	_globe.mesh = sm
	_globe_mat = ShaderMaterial.new()
	_globe_mat.shader = GLOBE_SHADER
	_globe_mat.set_shader_parameter("seed", _seed)
	_globe_mat.set_shader_parameter("perfectness", perfectness)
	_globe.material_override = _globe_mat
	# clear water: no solid shadow; the caustic network is what lands below it
	_globe.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_globe.extra_cull_margin = 1.0
	add_child(_globe)

	_inner_arcs = Arcs.new()
	_inner_arcs.material.shader = ARC_INNER_SHADER
	_inner_arcs.material.set_shader_parameter("core_half_width", 0.012)
	_inner_arcs.material.set_shader_parameter("glow_strength", 0.9)
	_inner_arcs.sorting_offset = 2.0
	add_child(_inner_arcs)

	_light = OmniLight3D.new()
	_light.light_energy = 0.0
	_light.omni_range = 7.0
	add_child(_light)

	# SUMMON: water streaks in from all around
	var cm := ShaderMaterial.new()
	cm.shader = CONVERGE_SHADER
	cm.set_shader_parameter("seed", _seed)
	cm.set_shader_parameter("orb_radius", RADIUS)
	cm.set_shader_parameter("r_min", 2.6)
	cm.set_shader_parameter("r_max", 4.4)
	cm.set_shader_parameter("size_min", 0.8)
	cm.set_shader_parameter("size_max", 1.5)
	cm.set_shader_parameter("seg_back", 0.12)
	cm.set_shader_parameter("chain", 7)
	cm.set_shader_parameter("opacity", 0.85)
	_converge = GPUParticles3D.new()
	_converge.process_material = cm
	_converge.draw_pass_1 = _stream_mesh
	_converge.amount = 1800
	_converge.lifetime = 0.5
	_converge.local_coords = false
	_converge.fixed_fps = 60
	_converge.interpolate = true
	_converge.visibility_aabb = AABB(Vector3(-6, -6, -6), Vector3(12, 12, 12))
	_converge.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_converge.emitting = false
	add_child(_converge)
	_converge.global_position = _ground + Vector3.UP * HOVER
	_converge.emitting = true

	# SUMMON: water drawn up off the ground into it
	var pm := drop_pm()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	pm.emission_ring_axis = Vector3.UP
	pm.emission_ring_radius = 1.3
	pm.emission_ring_inner_radius = 0.3
	pm.emission_ring_height = 0.05
	pm.direction = Vector3.UP
	pm.spread = 8.0
	pm.initial_velocity_min = 5.0
	pm.initial_velocity_max = 8.0
	pm.radial_velocity_min = -2.5
	pm.radial_velocity_max = -1.0
	pm.gravity = Vector3(0, -4.0, 0)
	pm.scale_min = 0.7
	pm.scale_max = 1.5
	pm.color_ramp = alpha_ramp([0.0, 0.15, 0.8, 1.0], [0.0, 1.0, 1.0, 0.0])
	speed_stretch(pm, 1.0, 8.0, 3.0)
	_rise = emitter(self, pm, _drop_mesh, 160, 0.26, false, 0.0)
	_rise.global_position = _ground + Vector3.UP * 0.05
	_rise.emitting = true

	# IDLE: drips off the underside
	pm = drop_pm()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	pm.emission_ring_axis = Vector3.UP
	pm.emission_ring_radius = RADIUS * 0.6
	pm.emission_ring_inner_radius = 0.0
	pm.emission_ring_height = 0.05
	pm.direction = Vector3.DOWN
	pm.spread = 10.0
	pm.initial_velocity_min = 0.1
	pm.initial_velocity_max = 0.6
	pm.gravity = Vector3(0, -9.8, 0)
	pm.scale_min = 0.9
	pm.scale_max = 1.7
	pm.scale_curve = curve_tex([Vector2(0, 0.5), Vector2(0.15, 1.0), Vector2(1.0, 0.8)])
	pm.color_ramp = alpha_ramp([0.0, 0.9, 1.0], [1.0, 1.0, 0.0])
	pm.collision_mode = ParticleProcessMaterial.COLLISION_HIDE_ON_CONTACT
	speed_stretch(pm, 1.0, 6.0, 2.4)
	_drips = emitter(self, pm, _drop_mesh, 10, 0.75, false, 0.0)
	_drips.randomness = 0.9

	# rings where the drips land in the puddle (the puddle is the real
	# Water surface; these sit just over its sheen, on the layer its
	# decal leaves out)
	_rings = MeshInstance3D.new()
	var rp := PlaneMesh.new()
	rp.size = Vector2(3.2, 3.2)
	_rings.mesh = rp
	_rings_mat = ShaderMaterial.new()
	_rings_mat.shader = DRIP_RINGS_SHADER
	_rings_mat.set_shader_parameter("seed", _seed)
	_rings_mat.set_shader_parameter("center", _ground)
	_rings_mat.set_shader_parameter("drip_r", RADIUS * 0.6)
	_rings.material_override = _rings_mat
	GroundOutline.follow(self, _ground, [_rings_mat])
	_rings.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rings.layers = DECAL_FREE_LAYERS
	add_child(_rings)
	_rings.global_position = _ground + Vector3.UP * 0.028

	# caustic light the globe throws on the ground (additive, over the puddle)
	_caustic = MeshInstance3D.new()
	var cp := PlaneMesh.new()
	cp.size = Vector2(6.0, 6.0)
	_caustic.mesh = cp
	_caustic_mat = ShaderMaterial.new()
	_caustic_mat.shader = CAUSTIC_SHADER
	_caustic_mat.set_shader_parameter("seed", _seed)
	_caustic_mat.set_shader_parameter("strength", 0.0)
	_caustic.material_override = _caustic_mat
	_caustic.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_caustic.sorting_offset = -1.0
	_caustic.layers = DECAL_FREE_LAYERS
	add_child(_caustic)
	_caustic.global_position = _ground + Vector3.UP * 0.014

	# charge skittering over the wet patch after a lightning hit
	_crawl = Crawl.new()
	_crawl.hug_floor = true
	_crawl.max_arcs = 8
	_crawl.max_length = 1.0
	_crawl.light_energy = 0.6
	_crawl.strength = 0.0
	add_child(_crawl)
	var pts := PackedVector3Array()
	var step := 0.25
	var n := int(PUDDLE_R / step)
	for i in range(-n, n + 1):
		for j in range(-n, n + 1):
			var p := Vector3(i * step, 0.0, j * step)
			if p.length() < PUDDLE_R * 0.85:
				pts.append(_ground + p)
	_crawl.points = pts
	_crawl.strength = 0.0


# ------------------------------------------------------------------ timeline

func _process(delta: float) -> void:
	_t += delta
	_update(delta)


func _update(delta: float) -> void:
	var t := _t
	for i in _hits.size():
		var h: Vector4 = _hits[i]
		h.w += delta
		_hits[i] = h
	while not _hits.is_empty() and (_hits[0] as Vector4).w > 1.6:
		_hits.pop_front()
	# squash spring (substepped for any frame time)
	var rem := delta
	while rem > 0.0:
		var dt := minf(rem, 1.0 / 120.0)
		_sq_v += (-180.0 * _sq - 9.0 * _sq_v) * dt
		_sq += _sq_v * dt
		rem -= dt

	# ---- placement, size
	var grow := 1.0
	var y := HOVER + BOB * sin(t * 1.7) + 0.025 * sin(t * 2.9 + 1.0)
	var wob := 0.04
	var wob_lo := 0.08
	var merge := 0.0
	var stretch := 0.0
	var fade := 1.0
	var tail_down := false
	if t < SUMMON_TIME + 0.4:
		var u := clampf(t / SUMMON_TIME, 0.0, 1.0)
		grow = 0.12 + 0.88 * smoothstep(0.0, 1.0, u)
		var lift := _ease_out_back(u)
		y = lerpf(0.75, y, lift)
		merge = 0.3 * sin(minf(u, 1.0) * PI * 0.92)
		wob = lerpf(0.12, 0.04, u)
		wob_lo = lerpf(0.3, 0.08, smoothstep(0.5, 1.0, u))
		# one settling slosh as the last water arrives
		var s := t - SUMMON_TIME
		if s > 0.0:
			wob_lo += 0.12 * exp(-s / 0.18) * sin(s * 20.0)
	_converge.emitting = t < SUMMON_TIME - 0.28
	_rise.emitting = t > 0.05 and t < SUMMON_TIME - 0.2

	# water reaction: gulp in (swell ~10%), contract, settle
	var gulp_s := 1.0
	var gulp_glow := 0.0
	for i in range(_gulps.size() - 1, -1, -1):
		var tw := t - _gulps[i]
		if tw > 1.2:
			_gulps.remove_at(i)
			continue
		gulp_s *= _gulp_scale(tw)
		gulp_glow = maxf(gulp_glow, sin(clampf(tw / 0.4, 0.0, 1.0) * PI))
		merge = maxf(merge, 0.25 * (1.0 - smoothstep(0.1, 0.3, tw)) * smoothstep(0.0, 0.05, tw))
	grow *= gulp_s

	var elong := 1.0  # vertical stretch, volume kept (falling drop)
	if _dismiss_t >= 0.0:
		var td := t - _dismiss_t
		if td < DISMISS_SAG:
			# smooth droop, not a crumple: the surface calms as it gathers itself
			var k := td / DISMISS_SAG
			wob = lerpf(wob, 0.05, k)
			wob_lo = lerpf(wob_lo, 0.1, k)
			stretch = 0.18 * k * k
			tail_down = true
			y += DISMISS_LIFT * smoothstep(0.0, 1.0, k)
			elong = 1.0 + 0.1 * k * k
		else:
			var tf := td - DISMISS_SAG
			var y0 := y + DISMISS_LIFT
			var fall := 0.5 * DISMISS_FALL_A * tf * tf
			tail_down = true
			if y0 - fall > DISMISS_Y_HIT:
				y = y0 - fall
				var v := clampf(DISMISS_FALL_A * tf / 7.0, 0.0, 1.0)
				stretch = 0.18 + 0.07 * v
				elong = 1.1 + 0.15 * v
				wob = 0.05
				wob_lo = 0.1
			else:
				var t_hit := sqrt(2.0 * (y0 - DISMISS_Y_HIT) / DISMISS_FALL_A)
				if not _splashed:
					_splashed = true
					_splash()
				var ca := tf - t_hit
				var kq := 1.0 - clampf(ca / 0.09, 0.0, 1.0)
				var kk := 1.0 - kq * kq
				var sink := smoothstep(0.14, 0.34, ca)
				var s := RADIUS * 2.0
				_globe.visible = ca < 0.34
				_globe.global_transform = Transform3D(Basis.from_scale(Vector3(
						s * (1.0 + 1.6 * kk), s * (1.0 - 0.8 * kk) * (1.0 - 0.6 * sink), s * (1.0 + 1.6 * kk))),
						_ground + Vector3.UP * (lerpf(DISMISS_Y_HIT * 0.85, RADIUS * 0.11, kk) * (1.0 - sink) + 0.02))
				_globe_pos = _globe.global_position
				_globe_mat.set_shader_parameter("stretch", 0.0)
				_globe_mat.set_shader_parameter("dip", 0.55 * smoothstep(0.02, 0.1, ca))
				_globe_mat.set_shader_parameter("fade", 1.0 - sink)
				_globe_mat.set_shader_parameter("wobble", 0.12)
				_globe_mat.set_shader_parameter("time", t)
				_drips.emitting = false
				_update_caustic(t, 0.0)
				_update_rings(t, maxf(1.0 - ca / 1.5, 0.0))
				_update_reactions(t, delta, 0.0)
				if ca > DISMISS_LINGER:
					queue_free()
				return

	# ---- globe transform
	_globe_pos = _ground + Vector3.UP * y
	var s := RADIUS * 2.0 * grow
	var rot := Basis(Vector3.UP, t * 0.25)
	if tail_down:
		# tail (+Z local) points down: it sags into a hanging drop
		rot = Basis(Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(0, -1, 0))
	var sq := clampf(_sq, -0.35, 0.35)
	var a := _sq_axis.normalized()
	var squash := Basis.IDENTITY.scaled(Vector3.ONE * (1.0 - 0.5 * sq))
	var outer := Basis(a * a.x * 1.5 * sq, a * a.y * 1.5 * sq, a * a.z * 1.5 * sq)
	squash = Basis(squash.x + outer.x, squash.y + outer.y, squash.z + outer.z)
	_globe.visible = grow > 0.13 or t > 0.1
	var el := Basis.from_scale(Vector3(1.0 / sqrt(elong), elong, 1.0 / sqrt(elong)))
	_globe.global_transform = Transform3D(el * squash * rot * Basis.from_scale(Vector3.ONE * s), _globe_pos)
	_globe_mat.set_shader_parameter("time", t)
	_globe_mat.set_shader_parameter("wobble", wob)
	_globe_mat.set_shader_parameter("wobble_lo", wob_lo)
	_globe_mat.set_shader_parameter("merge_bump", merge)
	_globe_mat.set_shader_parameter("stretch", stretch)
	_globe_mat.set_shader_parameter("fade", fade)
	_globe_mat.set_shader_parameter("gulp", gulp_glow)
	var hv := PackedVector4Array()
	for i in 4:
		hv.append(_hits[i] if i < _hits.size() else Vector4(0, 0, 0, -1))
	_globe_mat.set_shader_parameter("hits", hv)
	_drips.emitting = t > SUMMON_TIME * 0.6
	_drips.global_position = _globe_pos + Vector3.DOWN * RADIUS * grow * 0.85
	if _dismiss_t >= 0.0:
		_drips.amount_ratio = 1.0
	var cs := smoothstep(0.45, 1.0, grow) * (1.0 + 0.4 * gulp_glow)
	if _dismiss_t >= 0.0:
		cs *= 1.0 - smoothstep(0.0, DISMISS_SAG + 0.25, t - _dismiss_t)
	_update_caustic(t, cs)
	_update_rings(t, 1.0)
	_update_reactions(t, delta, grow)


## The drip rings: in as the puddle spreads under the summoned globe,
## `rain` fading them after the collapse stops the drips.
func _update_rings(t: float, rain: float) -> void:
	var cover := smoothstep(0.4, 1.0, t)
	_rings.visible = rain > 0.001 and cover > 0.001
	_rings_mat.set_shader_parameter("cover", cover)
	_rings_mat.set_shader_parameter("rain", rain)
	_rings_mat.set_shader_parameter("time", t)


func _update_caustic(t: float, strength: float) -> void:
	_caustic.visible = strength > 0.001
	_caustic.global_position = Vector3(_globe_pos.x, _ground.y + 0.014, _globe_pos.z)
	_caustic_mat.set_shader_parameter("strength", strength)
	_caustic_mat.set_shader_parameter("time", t)


func _update_reactions(t: float, delta: float, grow: float) -> void:
	# frost: rime on the skin, melting off
	var ti := t - _ice_t
	var ice := smoothstep(0.0, 0.08, ti) * (1.0 - smoothstep(0.35, 1.3, ti))
	_globe_mat.set_shader_parameter("ice", ice)
	# lightning: flickering charge
	var tc := t - _charge_t
	var charge := 0.0
	if tc < 0.9:
		charge = (1.0 - smoothstep(0.25, 0.9, tc)) * (0.55 + 0.45 * randf())
	_globe_mat.set_shader_parameter("charge", charge)
	if t < _inner_until and t >= _inner_next:
		_inner_next = t + 0.035
		_inner_arcs.show_arcs(_globe_arcs(grow))
	elif t >= _inner_until and _inner_arcs.mesh != null:
		_inner_arcs.show_arcs([] as Array[Arcs.Arc])
	_inner_arcs.position = to_local(_globe_pos)
	var ib := 1.0 - smoothstep(0.2, 0.6, tc)
	_inner_arcs.set_brightness(1.2 * ib, 0.9 * ib)
	_crawl_strength = maxf(_crawl_strength - delta / 1.2, 0.0)
	_crawl.strength = _crawl_strength
	# shared light: the waves flash it
	_flash_e = maxf(_flash_e * exp(-delta / 0.08), 0.0)
	_light.global_position = _globe_pos
	_light.light_energy = _flash_e


## Waves ask the globe's light to flash.
func flash_light(energy: float, col: Color) -> void:
	if energy >= _flash_e:
		_light.light_color = col
	_flash_e = maxf(_flash_e, energy)


static func _gulp_scale(tw: float) -> float:
	if tw < 0.26:
		var u := tw / 0.26
		return 1.0 + 0.1 * (1.0 - pow(1.0 - u, 2.0))
	if tw < 0.34:
		var u := (tw - 0.26) / 0.08
		return lerpf(1.1, 0.93, u * u)
	var s := tw - 0.34
	return 1.0 - 0.07 * exp(-s / 0.15) * cos(s * 16.0)


## Arcs inside the globe, in its local space (the node sits at its centre).
func _globe_arcs(grow: float) -> Array[Arcs.Arc]:
	var out: Array[Arcs.Arc] = []
	var r := RADIUS * maxf(grow, 0.3)
	for i in 5:
		var a := _rand_unit() * r * randf_range(0.0, 0.35)
		var b := _rand_unit() * r * randf_range(0.75, 0.92)
		var arc := Arcs.Arc.new(Arcs.channel(a, b, 4, 0.3), 0.07)
		arc.weight = randf_range(0.5, 1.0)
		arc.tip_fade = true
		out.append(arc)
		for br in Arcs.fork(arc, 0.12, r * 0.4, 3, 0.3, 0.04):
			out.append(br)
	return out


func _splash() -> void:
	splashed.emit()
	var p := _ground
	var b := Basis()
	# crown
	var crown := sheet_node(self, _seed + 2.0, 3.6, 1.6, 0.9, 0.12, 0.8, 0.035, 22.0, 0.72, 0.9, 1.0)
	crown.global_position = p + Vector3.UP * 0.01
	var ring := sheet_node(self, _seed + 4.0, 2.6 / 0.45, 0.45, 0.45, 0.06, 0.1, 0.13, 44.0, 0.68, 0.7, 0.7)
	ring.global_position = p + Vector3.UP * 0.01
	var life := Sheet.new()
	add_child(life)
	life.setup([crown, ring], [1.1, 0.9])
	# heavy spray up and out
	var pm := drop_pm()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.7
	pm.direction = Vector3.UP
	pm.spread = 75.0
	pm.initial_velocity_min = 3.0
	pm.initial_velocity_max = 10.0
	pm.gravity = Vector3(0, -9.8, 0)
	pm.damping_min = 0.5
	pm.damping_max = 1.5
	pm.scale_min = 0.5
	pm.scale_max = 1.5
	pm.scale_curve = curve_tex([Vector2(0, 1.0), Vector2(0.7, 0.8), Vector2(1.0, 0.2)])
	pm.color_ramp = alpha_ramp([0.0, 0.75, 1.0], [1.0, 1.0, 0.0])
	pm.lifetime_randomness = 0.4
	pm.collision_mode = ParticleProcessMaterial.COLLISION_RIGID
	pm.collision_bounce = 0.1
	pm.collision_friction = 0.2
	pm.collision_use_scale = true
	speed_stretch(pm, 0.5, 9.0, 3.0)
	var e := emitter(self, pm, _drop_mesh, 1000, 1.6, true, 1.0)
	e.global_transform = Transform3D(b, p + Vector3.UP * 0.3)
	e.restart()
	# globs
	pm = pm.duplicate()
	pm.initial_velocity_min = 2.5
	pm.initial_velocity_max = 7.0
	pm.scale_min = 2.0
	pm.scale_max = 3.8
	pm.spread = 70.0
	speed_stretch(pm, 0.5, 6.0, 2.0)
	e = emitter(self, pm, _drop_mesh, 70, 1.6, true, 1.0)
	e.global_transform = Transform3D(b, p + Vector3.UP * 0.3)
	e.restart()
	# low drops rushing out along the ground
	pm = drop_pm()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	pm.emission_ring_axis = Vector3.UP
	pm.emission_ring_radius = 0.9
	pm.emission_ring_inner_radius = 0.5
	pm.emission_ring_height = 0.1
	pm.direction = Vector3.UP
	pm.spread = 20.0
	pm.initial_velocity_min = 1.0
	pm.initial_velocity_max = 2.5
	pm.radial_velocity_min = 6.0
	pm.radial_velocity_max = 12.0
	pm.damping_min = 3.0
	pm.damping_max = 6.0
	pm.gravity = Vector3(0, -9.8, 0)
	pm.scale_min = 0.5
	pm.scale_max = 1.2
	pm.color_ramp = alpha_ramp([0.0, 0.7, 1.0], [1.0, 0.9, 0.0])
	pm.collision_mode = ParticleProcessMaterial.COLLISION_RIGID
	pm.collision_bounce = 0.05
	pm.collision_friction = 0.1
	pm.collision_use_scale = true
	speed_stretch(pm, 0.5, 10.0, 3.0)
	e = emitter(self, pm, _drop_mesh, 700, 0.9, true, 0.95)
	e.global_transform = Transform3D(b, p + Vector3.UP * 0.08)
	e.restart()
	# spray mist
	e = puff_emitter(self, _puff_mesh, 14, 1.4, 0.9, 2.5, 3.0, 0.2, 1.2, 2.2)
	e.global_transform = Transform3D(b, p + Vector3.UP * 0.4)
	e.restart()


# ------------------------------------------------------------------ shared helpers

static func _ensure_shared() -> void:
	if _drop_mesh != null:
		return
	var dm := ShaderMaterial.new()
	dm.shader = DROP_SHADER
	_drop_mesh = SphereMesh.new()
	_drop_mesh.radius = 0.024
	_drop_mesh.height = 0.052
	_drop_mesh.radial_segments = 10
	_drop_mesh.rings = 5
	_drop_mesh.material = dm
	_stream_mesh = _drop_mesh.duplicate()
	var sm: ShaderMaterial = dm.duplicate()
	sm.set_shader_parameter("edge_fres", 0.55)
	sm.set_shader_parameter("tint", Color(0.78, 0.93, 1.0))
	sm.set_shader_parameter("sky_col", Color(0.86, 0.94, 1.0))
	sm.set_shader_parameter("refract_strength", 0.3)
	sm.set_shader_parameter("spec_wide", 0.9)
	_stream_mesh.material = sm
	_crown_mesh = _make_crown_mesh(160, 16)
	_band_mesh = _make_band_mesh(256, 24)
	_puff_mesh = _sprite_mesh(0, Color(0.82, 0.88, 0.94), Color(0.6, 0.75, 0.9), 0.1, 0.35)
	_cold_puff_mesh = _sprite_mesh(0, Color(0.86, 0.93, 1.0), Color(0.55, 0.8, 1.0), 0.2, 0.32)
	_glitter_mesh = _sprite_mesh(1, Color(0.85, 0.95, 1.0), Color(0.6, 0.85, 1.0), 1.0, 1.0)
	(_glitter_mesh.material as ShaderMaterial).set_shader_parameter("intensity", 0.5)


static func _sprite_mesh(kind: int, col: Color, glow: Color, glow_s: float, density: float) -> QuadMesh:
	var m := ShaderMaterial.new()
	m.shader = SPRITE_SHADER
	m.set_shader_parameter("kind", kind)
	m.set_shader_parameter("col", col)
	m.set_shader_parameter("glow", glow)
	m.set_shader_parameter("glow_strength", glow_s)
	m.set_shader_parameter("density", density)
	var q := QuadMesh.new()
	q.material = m
	return q


static func sprite_node(parent: Node, kind: int, glow: Color) -> MeshInstance3D:
	var m := ShaderMaterial.new()
	m.shader = SPRITE_SHADER
	m.set_shader_parameter("kind", kind)
	m.set_shader_parameter("glow", glow)
	m.set_shader_parameter("col", Color(0.9, 0.95, 1.0))
	var n := MeshInstance3D.new()
	n.mesh = QuadMesh.new()
	n.material_override = m
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.sorting_offset = 3.0
	parent.add_child(n)
	return n


static func emitter(parent: Node, pm: ParticleProcessMaterial, mesh: Mesh, amount: int, life: float,
		one_shot: bool, explo: float) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.process_material = pm
	p.draw_pass_1 = mesh
	p.amount = amount
	p.lifetime = life
	p.one_shot = one_shot
	p.explosiveness = explo
	p.emitting = false
	p.local_coords = false
	p.fixed_fps = 60
	p.interpolate = true
	p.collision_base_size = 0.03
	p.visibility_aabb = AABB(Vector3(-12, -12, -12), Vector3(24, 24, 24))
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(p)
	return p


## Billboard puffs/glitter thrown out radially from a ring and braked to a
## stop near `reach` metres (damping chosen from the launch speed).
static func puff_emitter(parent: Node, mesh: Mesh, amount: int, life: float, ring_r: float,
		v_min: float, v_max: float, up: float, s_min: float, s_max: float, reach := 0.0) -> GPUParticles3D:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	pm.emission_ring_axis = Vector3.UP
	pm.emission_ring_radius = ring_r
	pm.emission_ring_inner_radius = ring_r * 0.7
	pm.emission_ring_height = 0.15
	pm.direction = Vector3.UP
	pm.spread = 15.0
	pm.initial_velocity_min = 0.0
	pm.initial_velocity_max = up
	pm.radial_velocity_min = v_min
	pm.radial_velocity_max = v_max
	if reach > 0.0:
		var v := (v_min + v_max) * 0.5
		var dmp := v * v / (2.0 * maxf(reach - ring_r, 0.5))
		pm.damping_min = dmp * 0.9
		pm.damping_max = dmp * 1.1
	else:
		pm.damping_min = 2.0
		pm.damping_max = 3.0
	pm.gravity = Vector3(0, 0.1, 0)
	pm.scale_min = s_min
	pm.scale_max = s_max
	pm.scale_curve = curve_tex([Vector2(0, 0.6), Vector2(0.4, 1.0), Vector2(1.0, 1.3)])
	pm.color_ramp = alpha_ramp([0.0, 0.08, 0.5, 1.0], [0.0, 1.0, 0.6, 0.0])
	pm.lifetime_randomness = 0.3
	var p := emitter(parent, pm, mesh, amount, life, true, 0.95)
	p.interpolate = false
	return p


static func drop_pm() -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	pm.particle_flag_align_y = true
	pm.color = Color(1, 1, 1, 1)
	return pm


static func speed_stretch(pm: ParticleProcessMaterial, vmin: float, vmax: float, max_len: float) -> void:
	var t := CurveXYZTexture.new()
	var cy := Curve.new()
	cy.max_value = max_len
	cy.add_point(Vector2(0, 1.0))
	cy.add_point(Vector2(1, max_len))
	var cx := Curve.new()
	cx.add_point(Vector2(0, 1.0))
	cx.add_point(Vector2(1, 1.0 / sqrt(max_len)))
	t.curve_x = cx
	t.curve_y = cy
	t.curve_z = cx
	pm.scale_over_velocity_curve = t
	pm.scale_over_velocity_min = vmin
	pm.scale_over_velocity_max = vmax


static func curve_tex(pts: Array) -> CurveTexture:
	var c := Curve.new()
	for p: Vector2 in pts:
		c.add_point(p)
	var ct := CurveTexture.new()
	ct.curve = c
	return ct


static func alpha_ramp(offsets: Array, alphas: Array) -> GradientTexture1D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array(offsets)
	var cols := PackedColorArray()
	for a: float in alphas:
		cols.append(Color(1, 1, 1, a))
	g.colors = cols
	var gt := GradientTexture1D.new()
	gt.gradient = g
	return gt


static func ground_disc(parent: Node, mode: int, centre: Vector3, y: float, sd: float, reach := WAVE_R) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = GROUND_SHADER
	m.set_shader_parameter("mode", mode)
	m.set_shader_parameter("center", centre)
	m.set_shader_parameter("max_r", reach)
	m.set_shader_parameter("seed", sd)
	var n := MeshInstance3D.new()
	var pl := PlaneMesh.new()
	pl.size = Vector2(reach * 2.3, reach * 2.3)
	n.mesh = pl
	n.material_override = m
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.sorting_offset = -1.0 if y < 0.1 else 0.0
	n.layers = DECAL_FREE_LAYERS
	parent.add_child(n)
	n.global_position = centre + Vector3.UP * y
	return m


static func sheet_node(parent: Node, sd: float, r1: float, h: float, flare: float, lip: float,
		droop: float, grow: float, fingers: float, rim_v: float, lobe: float, tear: float) -> MeshInstance3D:
	var m := ShaderMaterial.new()
	m.shader = SHEET_SHADER
	m.set_shader_parameter("seed", sd)
	m.set_shader_parameter("radius1", r1)
	m.set_shader_parameter("height", h)
	m.set_shader_parameter("flare", flare)
	m.set_shader_parameter("lip", lip)
	m.set_shader_parameter("droop", droop)
	m.set_shader_parameter("grow_time", grow)
	m.set_shader_parameter("fingers", fingers)
	m.set_shader_parameter("rim_v", rim_v)
	m.set_shader_parameter("lobe_amp", lobe)
	m.set_shader_parameter("tear", tear)
	m.set_shader_parameter("down_local", Vector3.DOWN)
	var c := MeshInstance3D.new()
	c.mesh = _crown_mesh
	c.material_override = m
	c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	c.extra_cull_margin = 6.0
	c.visible = false
	parent.add_child(c)
	return c


## Ring grid; real positions come from hc_sheet.gdshader (UV.x angle, UV.y height).
static func _make_crown_mesh(segs: int, rows: int) -> ArrayMesh:
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var norms := PackedVector3Array()
	var idx := PackedInt32Array()
	for j in rows + 1:
		for i in segs + 1:
			var u := float(i) / segs
			var v := float(j) / rows
			var a := u * TAU
			verts.append(Vector3(cos(a) * (0.2 + v), v, sin(a) * (0.2 + v)))
			uvs.append(Vector2(u, v))
			norms.append(Vector3(cos(a), 0, sin(a)))
	for j in rows:
		for i in segs:
			var a0 := j * (segs + 1) + i
			var b0 := a0 + segs + 1
			idx.append_array([a0, b0, a0 + 1, a0 + 1, b0, b0 + 1])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	m.custom_aabb = AABB(Vector3(-6, -2, -6), Vector3(12, 6, 12))
	return m


## Ring band: UV.x angle 0..1, UV.y across 0..1; shapes come from the shader.
static func _make_band_mesh(segs: int, rows: int) -> ArrayMesh:
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	for j in rows + 1:
		for i in segs + 1:
			var u := float(i) / segs
			var v := float(j) / rows
			verts.append(Vector3(cos(u * TAU), v, sin(u * TAU)))
			uvs.append(Vector2(u, v))
	for j in rows:
		for i in segs:
			var a0 := j * (segs + 1) + i
			var b0 := a0 + segs + 1
			idx.append_array([a0, b0, a0 + 1, a0 + 1, b0, b0 + 1])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	m.custom_aabb = AABB(Vector3(-7, -1, -7), Vector3(14, 4, 14))
	return m


static func band_node(parent: Node, shader: Shader, pos: Vector3, sd: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = shader
	m.set_shader_parameter("seed", sd)
	var n := MeshInstance3D.new()
	n.mesh = _band_mesh
	n.material_override = m
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.extra_cull_margin = 6.0
	n.layers = DECAL_FREE_LAYERS
	parent.add_child(n)
	n.global_position = pos
	return m


static func _ease_out_back(x: float) -> float:
	var c1 := 1.4
	var c3 := c1 + 1.0
	return 1.0 + c3 * pow(x - 1.0, 3.0) + c1 * pow(x - 1.0, 2.0)


static func _rand_unit() -> Vector3:
	return Vector3(randfn(0.0, 1.0), randfn(0.0, 1.0), randfn(0.0, 1.0)).normalized()


static func front_ease(u: float, p: float) -> float:
	u = clampf(u, 0.0, 1.0)
	return 1.0 - pow(1.0 - u, p)


# ================================================================== waves

## Drives sheet (crown/ring wave) materials over their lives, then frees.
class Sheet extends Node:
	var nodes: Array = []
	var lives: Array = []
	var age := 0.0

	func setup(n: Array, l: Array) -> void:
		nodes = n
		lives = l
		_tick()

	func _process(delta: float) -> void:
		age += delta
		_tick()

	func _tick() -> void:
		var alive := false
		for i in nodes.size():
			var node: MeshInstance3D = nodes[i]
			var p := age / float(lives[i])
			node.visible = p > 0.0 and p < 1.0
			if p < 1.0:
				alive = true
			if node.visible:
				var m: ShaderMaterial = node.material_override
				m.set_shader_parameter("prog", p)
				m.set_shader_parameter("age", age)
				m.set_shader_parameter("fade", 1.0 - smoothstep(0.65, 1.0, p))
		if not alive:
			for n in nodes:
				n.queue_free()
			queue_free()


## FROST WAVE: icy shock line and hoarfrost along the ground, a cold shock
## band at globe height, rolling cold mist and glitter, a cold flash.
class FrostWave extends Node3D:
	const H := preload("res://scenes/vfx/hydrosphere/hydrosphere.gd")
	const DELAY := 0.06
	const TRAVEL := 0.85
	const MELT_AT := 1.3
	const MELT := 1.0
	var host: Node3D
	var age := 0.0
	var started := false
	var gmat: ShaderMaterial
	var fogs: Array[ShaderMaterial] = []
	var centre: Vector3
	var hy := 0.0
	var reach := H.WAVE_R      # the wave ability's radius

	func setup(h: Node3D, _dir: Vector3) -> void:
		host = h
		centre = h.ground_point()
		hy = h.globe_centre().y - centre.y
		var sd := randf() * 50.0
		gmat = H.ground_disc(self, 0, centre, 0.012, sd, reach)
		gmat.set_shader_parameter("inner", 0.0)
		# two nested rolling fog bands, so the front has depth
		for k in 2:
			var f := H.band_node(self, H.FOGWALL_SHADER, centre + Vector3.UP * 0.01, sd + 5.0 + k * 9.0)
			f.set_shader_parameter("height", 0.6 if k == 0 else 0.42)
			f.set_shader_parameter("lean", 0.8 if k == 0 else 0.5)
			f.set_shader_parameter("strength", 0.0)
			fogs.append(f)
		_tick()

	func _process(delta: float) -> void:
		age += delta
		_tick()

	func _tick() -> void:
		var t := age - DELAY
		if t >= 0.0 and not started:
			started = true
			_burst()
		var u := maxf(t, 0.0) / TRAVEL
		var fr := reach * H.front_ease(u, 2.4)
		gmat.set_shader_parameter("front", fr)
		gmat.set_shader_parameter("age", age)
		gmat.set_shader_parameter("shock", (1.0 - smoothstep(0.55, 1.15, u)) * (1.0 if t >= 0.0 else 0.0))
		gmat.set_shader_parameter("melt", clampf((age - MELT_AT) / MELT, 0.0, 1.0))
		gmat.set_shader_parameter("cover", (1.0 if t >= 0.0 else 0.0))
		for k in fogs.size():
			var f := fogs[k]
			var lag := 0.5 * k
			f.set_shader_parameter("front", maxf(fr - lag, 0.3))
			f.set_shader_parameter("time", age)
			# fog thickens fast, then thins as the wave runs out and lingers a beat
			var on := smoothstep(0.0, 0.1, t) * (1.0 - smoothstep(0.6, 1.6, u))
			f.set_shader_parameter("strength", on * (1.0 if k == 0 else 0.7))
		if age > MELT_AT + MELT + 0.1:
			queue_free()

	func _burst() -> void:
		host.flash_light(0.8, Color(0.6, 0.85, 1.0))
		# cold mist rolling out along the ground, braked near the wave's end
		var e := H.puff_emitter(self, H._cold_puff_mesh, 110, 1.8, H.RADIUS * 1.1, 11.0, 16.0, 0.15, 0.45, 1.0, reach * 0.9)
		e.global_position = centre + Vector3.UP * 0.12
		e.restart()
		# a faint broken mist shell shed off the globe
		e = H.puff_emitter(self, H._cold_puff_mesh, 14, 1.0, H.RADIUS * 1.2, 4.0, 6.0, 0.2, 0.35, 0.7, 2.6)
		e.global_position = centre + Vector3.UP * hy
		e.restart()
		# glitter riding the front
		e = H.puff_emitter(self, H._glitter_mesh, 140, 1.3, H.RADIUS * 1.3, 13.0, 17.0, 0.8, 0.04, 0.09, reach)
		var pm: ParticleProcessMaterial = e.process_material
		pm.emission_ring_height = 0.5
		pm.color_ramp = H.alpha_ramp([0.0, 0.05, 0.6, 1.0], [0.0, 1.0, 0.7, 0.0])
		e.global_position = centre + Vector3.UP * 0.3
		e.restart()


## LIGHTNING WAVE: a flash at the globe, leader arcs down to the ground, a
## ring of arcs crawling out over the ground, a spherical shell pulse.
class SparkWave extends Node3D:
	const H := preload("res://scenes/vfx/hydrosphere/hydrosphere.gd")
	const Arcs := preload("res://scenes/vfx/lightning/lightning_arcs.gd")
	const DELAY := 0.1
	const TRAVEL := 0.55
	const SHELL_T := 0.38
	const SHELL_R := 2.3
	const LIFE := 1.0
	var host: Node3D
	var age := 0.0
	var started := false
	var centre: Vector3
	var gc: Vector3
	var ground_arcs: Arcs
	var shell_arcs: Arcs
	var shell: MeshInstance3D
	var shell_mat: ShaderMaterial
	var flash: MeshInstance3D
	var glow_mat: ShaderMaterial
	var next_roll := 0.0
	var reach := H.WAVE_R      # the wave ability's radius

	func setup(h: Node3D, _dir: Vector3) -> void:
		host = h
		centre = h.ground_point()
		gc = h.globe_centre()
		ground_arcs = Arcs.new()
		ground_arcs.use_flipbook(H.FLIPBOOK, 2, 8)
		ground_arcs.material.set_shader_parameter("soft_distance", 0.03)
		ground_arcs.material.set_shader_parameter("glow_color", H.ARC_GLOW)
		ground_arcs.material.set_shader_parameter("core_color", H.ARC_CORE)
		add_child(ground_arcs)
		shell_arcs = Arcs.new()
		shell_arcs.material.set_shader_parameter("core_half_width", 0.02)
		shell_arcs.material.set_shader_parameter("glow_color", H.ARC_GLOW)
		shell_arcs.material.set_shader_parameter("core_color", H.ARC_CORE)
		add_child(shell_arcs)
		shell = MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radial_segments = 48
		sm.rings = 24
		shell.mesh = sm
		shell_mat = ShaderMaterial.new()
		shell_mat.shader = H.SHELL_SPARK_SHADER
		shell_mat.set_shader_parameter("seed", randf() * 20.0)
		shell.material_override = shell_mat
		shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		shell.visible = false
		add_child(shell)
		shell.global_position = gc
		flash = H.sprite_node(self, 2, Color(0.6, 0.72, 1.0))
		flash.visible = false
		flash.global_position = gc
		glow_mat = H.ground_disc(self, 3, centre, 0.015, randf() * 30.0, reach)
		_tick()

	func _process(delta: float) -> void:
		age += delta
		_tick()

	func _front(t: float) -> float:
		return H.RADIUS * 0.7 + (reach - H.RADIUS * 0.7) * H.front_ease(t / TRAVEL, 1.8)

	func _tick() -> void:
		var t := age - DELAY
		if t < 0.0:
			glow_mat.set_shader_parameter("shock", 0.0)
			return
		if not started:
			started = true
			host.flash_light(3.5, Color(0.7, 0.6, 1.0))
		var fr := _front(t)
		var fade := 1.0 - smoothstep(TRAVEL * 0.75, TRAVEL + 0.3, t)
		if age >= next_roll:
			next_roll = age + 0.04
			_roll(t, fr, fade)
		ground_arcs.set_brightness(1.6 * fade, 1.2 * fade)
		var ss := t / SHELL_T
		shell.visible = ss < 1.0
		if shell.visible:
			var r := H.RADIUS * 1.05 + (SHELL_R - H.RADIUS * 1.05) * H.front_ease(ss, 2.0)
			shell.scale = Vector3.ONE * r
			shell_mat.set_shader_parameter("strength", (1.0 - smoothstep(0.35, 1.0, ss)) * 1.2)
			shell_mat.set_shader_parameter("time", age)
		shell_arcs.set_brightness(1.4 * (1.0 - smoothstep(0.4, 1.0, ss)), 1.0)
		var fi := exp(-t / 0.05)
		flash.visible = fi > 0.02
		flash.scale = Vector3.ONE * (1.4 + 1.2 * (1.0 - fi))
		(flash.material_override as ShaderMaterial).set_shader_parameter("intensity", fi * 0.6)
		glow_mat.set_shader_parameter("front", fr)
		glow_mat.set_shader_parameter("shock", fade)
		glow_mat.set_shader_parameter("age", age)
		if age > LIFE + DELAY:
			queue_free()

	func _roll(t: float, fr: float, fade: float) -> void:
		var arcs: Array[Arcs.Arc] = []
		if fade > 0.02:
			var n := clampi(int(TAU * fr / 1.0), 6, 30)
			for i in n:
				if randf() > 0.8:
					continue
				var a0 := (float(i) + randf() * 0.6) / n * TAU
				var span := randf_range(0.8, 1.8) / fr
				var r0 := fr + randf_range(-0.35, 0.1)
				var r1 := fr + randf_range(-0.35, 0.1)
				var p0 := to_local(centre + Vector3(cos(a0) * r0, 0.0, sin(a0) * r0))
				var p1 := to_local(centre + Vector3(cos(a0 + span) * r1, 0.0, sin(a0 + span) * r1))
				var path := Arcs.channel(p0, p1, 3, 0.18)
				var m := path.size()
				for k in m:
					var s := float(k) / float(m - 1)
					path[k].y = p0.y + 0.05 + 0.18 * sin(s * PI) * randf_range(0.3, 1.0)
				var arc := Arcs.Arc.new(path, maxf(p0.distance_to(p1) * 0.13, 0.06))
				arc.weight = randf_range(0.6, 1.0)
				arc.frame = randi()
				arc.root_fade = 0.1
				arcs.append(arc)
				# short spikes reaching back toward the globe
				if randf() < 0.3:
					var q := to_local(centre + Vector3(cos(a0), 0.0, sin(a0)) * maxf(fr - randf_range(0.5, 1.2), 0.5))
					var sp := Arcs.channel(p0 + Vector3.UP * 0.05, q + Vector3.UP * 0.05, 3, 0.2)
					var sa := Arcs.Arc.new(sp, 0.07)
					sa.frame = randi()
					sa.tip_fade = true
					sa.weight = 0.6
					arcs.append(sa)
			# leaders: globe to the ground at the start
			if t < 0.22:
				for i in 4:
					var a := randf() * TAU
					var g := to_local(centre + Vector3(cos(a), 0.0, sin(a)) * minf(fr, 2.5) + Vector3.UP * 0.04)
					var s0 := to_local(gc) + (Vector3(cos(a), -1.2, sin(a)).normalized() * H.RADIUS * 0.95)
					var la := Arcs.Arc.new(Arcs.channel(s0, g, 4, 0.22), 0.18)
					la.frame = randi()
					la.weight = 1.0
					arcs.append(la)
		ground_arcs.show_arcs(arcs)
		# arcs crawling over the expanding shell
		var sarcs: Array[Arcs.Arc] = []
		var ss := t / SHELL_T
		if ss < 1.0:
			var r := H.RADIUS * 1.05 + (SHELL_R - H.RADIUS * 1.05) * H.front_ease(ss, 2.0)
			var c := to_local(gc)
			for i in 7:
				# keep the arcs on the shell's band near the globe's height,
				# short and hugging the surface
				var a := H._rand_unit()
				a.y = clampf(a.y, -0.45, 0.35)
				a = a.normalized()
				var b := (a + H._rand_unit() * randf_range(0.35, 0.6))
				b.y = clampf(b.y, -0.45, 0.35)
				b = b.normalized()
				var pts := Arcs.channel(a * r, b * r, 4, 0.12)
				for k in pts.size():
					pts[k] = c + pts[k].normalized() * r
				var arc := Arcs.Arc.new(pts, 0.1)
				arc.weight = randf_range(0.5, 1.0)
				arc.tip_fade = true
				sarcs.append(arc)
		shell_arcs.show_arcs(sarcs)


## WATER PULSE: the gulped water fired back out as a low surging ring wave
## with spray off its crest, a refracting shell at globe height. The water
## it leaves is the real surface (water_pulse.tres's SpawnSurfaceEffect,
## front_delay DELAY and front_seconds TRAVEL), spreading behind the wave.
class WaterPulse extends Node3D:
	const H := preload("res://scenes/vfx/hydrosphere/hydrosphere.gd")
	const DELAY := 0.3          # the gulp; fires as the globe contracts
	const GROW := 0.2           # inner crown spread time
	const TRAVEL := 0.85        # surge wall reaches reach
	const SHELL_T := 0.5
	const MELT_AT := 1.4
	const MELT := 1.2
	var host: Node3D
	var age := 0.0
	var started := false
	var centre: Vector3
	var gc: Vector3
	var reach := H.WAVE_R      # the wave ability's radius
	var surge: ShaderMaterial
	var crest_e: GPUParticles3D
	var crest_pm: ParticleProcessMaterial
	var shell: MeshInstance3D
	var shell_mat: ShaderMaterial

	func setup(h: Node3D, _dir: Vector3) -> void:
		host = h
		centre = h.ground_point()
		gc = h.globe_centre()
		surge = H.band_node(self, H.SURGE_SHADER, centre + Vector3.UP * 0.005, randf() * 40.0)
		surge.set_shader_parameter("strength", 0.0)
		shell = MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radial_segments = 64
		sm.rings = 32
		shell.mesh = sm
		shell_mat = ShaderMaterial.new()
		shell_mat.shader = H.SHELL_WATER_SHADER
		shell_mat.set_shader_parameter("seed", randf() * 20.0)
		shell.material_override = shell_mat
		shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		shell.visible = false
		add_child(shell)
		_tick()

	func _process(delta: float) -> void:
		age += delta
		_tick()

	func _tick() -> void:
		var t := age - DELAY
		if t >= 0.0 and not started:
			started = true
			gc = host.globe_centre()
			shell.global_position = gc
			_burst()
		var u := maxf(t, 0.0) / TRAVEL
		var fr := (H.RADIUS * 0.8 + (reach - H.RADIUS * 0.8) * H.front_ease(u, 1.7)) if t >= 0.0 else 0.0
		# the wall rises fast, rides out, then flattens as it spends itself
		var ws := smoothstep(0.0, 0.08, t) * (1.0 - smoothstep(0.55, 1.05, u)) if t >= 0.0 else 0.0
		surge.set_shader_parameter("front", fr)
		surge.set_shader_parameter("strength", ws)
		surge.set_shader_parameter("back_len", 0.6 + 0.8 * minf(u * 2.0, 1.0))
		surge.set_shader_parameter("time", age)
		if crest_pm != null:
			crest_pm.emission_ring_radius = maxf(fr - 0.1, 0.5)
			crest_pm.emission_ring_inner_radius = maxf(fr - 0.3, 0.3)
			crest_e.emitting = ws > 0.25
		var ss := t / SHELL_T
		shell.visible = ss >= 0.0 and ss < 1.0
		if shell.visible:
			var r := H.RADIUS + (4.2 - H.RADIUS) * H.front_ease(ss, 2.2)
			shell.scale = Vector3.ONE * r
			shell_mat.set_shader_parameter("strength", 1.0 - smoothstep(0.3, 1.0, ss))
			shell_mat.set_shader_parameter("time", age)
		if age > MELT_AT + MELT + 0.1:
			queue_free()

	func _burst() -> void:
		var sd := randf() * 30.0
		# the low surging ring wave (the bolt's crown sheet, slow spread)
		var inner := H.sheet_node(self, sd + 7.0, 1.6 / 0.45, 1.1, 0.8, 0.12, 0.5, 0.06, 24.0, 0.7, 0.8, 0.9)
		inner.global_position = centre + Vector3.UP * 0.01
		var life := H.Sheet.new()
		add_child(life)
		life.setup([inner], [0.7])
		var b := Basis()
		# The wave's ground layers stop where the water the pulse lays
		# stops (walls, ledges), not at its radius; the spray doesn't.
		var outline := GroundOutline.follow(self, centre, [surge, inner.material_override])
		# drops riding the wave out along the ground
		var pm := H.drop_pm()
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
		pm.emission_ring_axis = Vector3.UP
		pm.emission_ring_radius = 1.0
		pm.emission_ring_inner_radius = 0.7
		pm.emission_ring_height = 0.1
		pm.direction = Vector3.UP
		pm.spread = 20.0
		pm.initial_velocity_min = 1.0
		pm.initial_velocity_max = 3.0
		pm.radial_velocity_min = 14.0
		pm.radial_velocity_max = 22.0
		pm.damping_min = 18.0
		pm.damping_max = 24.0
		pm.gravity = Vector3(0, -9.8, 0)
		pm.scale_min = 0.5
		pm.scale_max = 1.3
		pm.color_ramp = H.alpha_ramp([0.0, 0.7, 1.0], [1.0, 0.9, 0.0])
		pm.lifetime_randomness = 0.3
		pm.collision_mode = ParticleProcessMaterial.COLLISION_RIGID
		pm.collision_bounce = 0.05
		pm.collision_friction = 0.1
		pm.collision_use_scale = true
		H.speed_stretch(pm, 0.5, 12.0, 3.0)
		var e := H.emitter(self, pm, H._drop_mesh, 450, 1.0, true, 0.95)
		var drops_mat: ShaderMaterial = H._drop_mesh.material.duplicate()
		e.material_override = drops_mat
		outline.add(drops_mat)
		e.global_transform = Transform3D(b, centre + Vector3.UP * 0.08)
		e.restart()
		# spray thrown up and out off the crest (staggered so it leaves
		# all along the wave's run, not only at the start)
		pm = H.drop_pm()
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
		pm.emission_ring_axis = Vector3.UP
		pm.emission_ring_radius = 1.4
		pm.emission_ring_inner_radius = 0.9
		pm.emission_ring_height = 0.3
		pm.direction = Vector3.UP
		pm.spread = 25.0
		pm.initial_velocity_min = 3.0
		pm.initial_velocity_max = 6.5
		pm.radial_velocity_min = 6.0
		pm.radial_velocity_max = 13.0
		pm.damping_min = 2.0
		pm.damping_max = 4.0
		pm.gravity = Vector3(0, -9.8, 0)
		pm.scale_min = 0.4
		pm.scale_max = 1.2
		pm.scale_curve = H.curve_tex([Vector2(0, 1.0), Vector2(0.7, 0.8), Vector2(1.0, 0.3)])
		pm.color_ramp = H.alpha_ramp([0.0, 0.75, 1.0], [1.0, 1.0, 0.0])
		pm.color = Color(1, 0.75, 1, 1)
		pm.lifetime_randomness = 0.4
		pm.collision_mode = ParticleProcessMaterial.COLLISION_RIGID
		pm.collision_bounce = 0.1
		pm.collision_friction = 0.2
		pm.collision_use_scale = true
		H.speed_stretch(pm, 0.5, 10.0, 3.2)
		pm.emission_ring_height = 0.1
		pm.initial_velocity_min = 2.0
		pm.initial_velocity_max = 4.5
		pm.radial_velocity_min = 3.0
		pm.radial_velocity_max = 6.5
		pm.damping_min = 1.0
		pm.damping_max = 2.0
		e = H.emitter(self, pm, H._drop_mesh, 900, 0.8, false, 0.0)
		e.global_transform = Transform3D(b, centre + Vector3.UP * 0.35)
		e.emitting = true
		crest_e = e
		crest_pm = pm
		# a burst straight out of the globe's skin
		pm = H.drop_pm()
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE_SURFACE
		pm.emission_sphere_radius = H.RADIUS * 0.95
		pm.direction = Vector3.UP
		pm.spread = 180.0
		pm.initial_velocity_min = 0.0
		pm.initial_velocity_max = 0.5
		pm.radial_velocity_min = 5.0
		pm.radial_velocity_max = 10.0
		pm.damping_min = 4.0
		pm.damping_max = 7.0
		pm.gravity = Vector3(0, -9.8, 0)
		pm.scale_min = 0.5
		pm.scale_max = 1.2
		pm.color_ramp = H.alpha_ramp([0.0, 0.7, 1.0], [1.0, 1.0, 0.0])
		pm.collision_mode = ParticleProcessMaterial.COLLISION_RIGID
		pm.collision_use_scale = true
		H.speed_stretch(pm, 0.5, 9.0, 3.0)
		e = H.emitter(self, pm, H._drop_mesh, 500, 0.9, true, 1.0)
		e.global_transform = Transform3D(b, gc)
		e.restart()
		# fine spray mist off the crest
		e = H.puff_emitter(self, H._puff_mesh, 30, 1.2, 1.2, 12.0, 16.0, 1.0, 0.8, 1.6, reach * 0.9)
		e.global_position = centre + Vector3.UP * 0.35
		e.restart()
		host.flash_light(0.4, Color(0.6, 0.85, 1.0))
