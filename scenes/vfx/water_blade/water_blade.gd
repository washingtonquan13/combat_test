extends Node3D
## The Water Blade's held model (data/conjured/water_blade.tres,
## WeaponData.model_scene): a sword of clear water, laid out like the iron
## sword's model so it sits in the same grip - handle at the origin, blade
## along +Y to 0.82 m, flat across X, edges along Z.
##
## SUMMON on entering the tree: droplets gather at the hand and the water
##   forms from the hilt to the tip behind a foam line (water_blade.gdshader
##   `form`).
## IDLE: ripples, streaks and a sideways wave carried up it (back down over
##   the hilt, where now and then a drop falls off the guard), the edges never
##   straight, the tip wandering and now and then swelling into a bead that
##   drops; a drip falls off the blade now and then.
## MOTION: the tip lags the hand on a spring (the blade whips into a curve
##   in a swing and snaps back straight with one overshoot); a fast tip sheds
##   a fading sheet of water and flings drops off the edge.
## DISMISS: leave_behind() (EndConjuredWeaponBehavior, as the hand empties)
##   puts a copy in the world where this one is, which loses its shape and
##   splashes down; this one goes with the hand.
##
## One mesh (procedural, ~400 triangles) and one shared material; each
## blade's phase, lag and wobble are instance uniforms. Times advance on
## _process delta; the lag spring integrates in fixed sub-steps of it.

const SHADER := preload("res://scenes/vfx/water_blade/water_blade.gdshader")
const DROP_SHADER := preload("res://scenes/vfx/hydrosphere/hc_drop.gdshader")
const TRAIL_SHADER := preload("res://scenes/vfx/water_blade/water_blade_trail.gdshader")
const Hydro := preload("res://scenes/vfx/hydrosphere/hydrosphere.gd")

## The model's extent along +Y (UV.y 0..1 spans it).
const Y0 := -0.19
const Y1 := 0.82
const BLADE_BASE := 0.03
const BLADE_HALF_WIDTH := 0.033
const BLADE_HALF_THICK := 0.010
const SUMMON_TIME := 0.6
const DISMISS_TIME := 0.5
const DRIP_EVERY := Vector2(0.6, 1.6)
const BLADE_LEN := Y1 - BLADE_BASE
## water_blade.gdshader FLOW_AMP: the sideways flow wave's size at the tip.
const FLOW_AMP := 0.0055
## The tip's lag: a spring (rad/s, damping ratio: one overshoot) chasing the
## rigid tip; its offset times LAG_GAIN bends the blade, softly capped at
## LAG_MAX metres at the tip (a slope of ~0.5 there: never folds back).
const LAG_W := 16.0
const LAG_ZETA := 0.45
const LAG_GAIN := 0.4
const LAG_MAX := 0.2
const LAG_STEP := 1.0 / 240.0
## The restless tip's wander (m): across the flat, across the edges.
const WOBBLE := Vector2(0.004, 0.009)
## Tip speed (m/s) where shedding starts .. is full.
const SHED_SPEED := Vector2(3.5, 7.0)
const TRAIL_LIFE := 0.22
## The trail reaches back at most this far along the tip's path (m).
const TRAIL_REACH := 1.4
## The trail spans the blade from here (0 base .. 1 tip) to the tip.
const TRAIL_INNER := 0.55
const BEAD_EVERY := Vector2(2.0, 4.5)
const BEAD_GROW := 0.9

## Set before it enters the tree: start already formed (no summon).
var formed: bool = false
## Set before it enters the tree: this is the copy left behind, dismissing.
var dismissing: bool = false

static var _mesh: ArrayMesh
static var _material: ShaderMaterial
static var _drop: SphereMesh
static var _trail_material: ShaderMaterial

var _body: MeshInstance3D
var _form: float = 0.0
var _dissolve: float = 0.0
var _t: float = 0.0
var _drips: GPUParticles3D
var _next_drip: float = 0.0
# tip lag spring (world): the water tip's position and velocity
var _lag_ready: bool = false
var _lag_p: Vector3
var _lag_v: Vector3
var _tip_prev: Vector3
var _tip_speed: float = 0.0
## (lag x, lag z, wobble x, wobble z), blade-local metres; as the shader has it.
var _sway: Vector4 = Vector4.ZERO
var _trail: MeshInstance3D
var _trail_mesh: ImmediateMesh
## [blade transform, inner: Vector3, outer: Vector3 (blade-local, bent),
##  age: float, strength: float], oldest first
var _trail_pts: Array = []
var _fling: GPUParticles3D
var _hilt: GPUParticles3D
var _bead: MeshInstance3D
var _tip_drip: GPUParticles3D
var _bead_t: float = -1.0
var _next_bead: float = 0.0


func _ready() -> void:
	_ensure_shared()
	_body = MeshInstance3D.new()
	_body.name = "Water"
	_body.mesh = _mesh
	_body.material_override = _material
	_body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# the bend and waves move vertices past the mesh's own bounds
	_body.extra_cull_margin = 0.3
	add_child(_body)
	_form = 1.0 if formed or dismissing else 0.0
	_apply()
	if dismissing:
		_splash()
		return
	_drips = _drip_emitter()
	_tip_drip = _drip_emitter()
	_fling = _fling_emitter()
	_hilt = _hilt_emitter()
	_bead = MeshInstance3D.new()
	_bead.name = "Bead"
	_bead.mesh = _drop
	_bead.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_bead.visible = false
	add_child(_bead)
	_trail_mesh = ImmediateMesh.new()
	_trail = MeshInstance3D.new()
	_trail.name = "Trail"
	_trail.mesh = _trail_mesh
	_trail.material_override = _trail_material
	_trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_trail.top_level = true
	add_child(_trail)
	if not formed:
		_gather()
	_next_drip = randf_range(DRIP_EVERY.x, DRIP_EVERY.y)
	_next_bead = randf_range(BEAD_EVERY.x, BEAD_EVERY.y)


func _process(delta: float) -> void:
	_t += delta
	if dismissing:
		_dissolve = minf(_t / DISMISS_TIME, 1.0)
		_apply()
		if _t > DISMISS_TIME + 0.9:
			queue_free()
		return
	if _form < 1.0:
		_form = minf(_form + delta / SUMMON_TIME, 1.0)
		_apply()
	_update_sway(delta)
	if _form < 1.0:
		return
	_update_trail(delta)
	_update_bead(delta)
	var shed := smoothstep(SHED_SPEED.x, SHED_SPEED.y, _tip_speed)
	_fling.emitting = shed > 0.25
	_fling.amount_ratio = clampf(shed, 0.3, 1.0)
	_hilt.emitting = true
	_next_drip -= delta
	if _next_drip <= 0.0:
		_next_drip = randf_range(DRIP_EVERY.x, DRIP_EVERY.y)
		# one drop off somewhere along the blade (its life is shorter
		# than the shortest wait, so a restart never cuts one short)
		var at := _blade_point(randf_range(0.15, 0.85))
		_drips.position = at + Vector3(0.0, 0.0, randf_range(-0.025, 0.025))
		_drips.restart()


## Puts this blade's going-away look in the world where it is now: a copy
## that loses its shape and splashes down, then frees itself. This one is
## left to whoever holds it (the hand empties).
func leave_behind() -> Node3D:
	var host: Node = self
	while host.get_parent() is Node3D:
		host = host.get_parent()
	if host == self or host.get_parent() == null:
		return null
	var copy: Node3D = (load(scene_file_path) as PackedScene).instantiate() if scene_file_path != "" \
			else (get_script() as GDScript).new()
	copy.dismissing = true
	host.get_parent().add_child(copy)
	copy.global_transform = global_transform
	visible = false
	return copy


func _apply() -> void:
	# summon eases in: quick at first, settling at the tip
	var f: float = 1.0 - pow(1.0 - _form, 2.2)
	_body.set_instance_shader_parameter(&"form", f)
	_body.set_instance_shader_parameter(&"dissolve", _dissolve)


# ------------------------------------------------------------------ motion

## The tip lags the hand: a damped spring chases the rigid tip (world space,
## fixed sub-steps of delta, so any frame rate gives the same curve); the
## gap, in blade-local terms, bends the blade (shader `sway`).
func _update_sway(delta: float) -> void:
	if delta <= 0.0:
		return
	var xf := global_transform
	var tip := xf * Vector3(0.0, Y1, 0.0)
	if not _lag_ready or tip.distance_to(_tip_prev) > 3.0:
		_lag_p = tip
		_lag_v = Vector3.ZERO
		_tip_prev = tip
		_lag_ready = true
	var tv := (tip - _tip_prev) / delta
	var n := maxi(1, ceili(delta / LAG_STEP))
	var h := delta / n
	for i in n:
		var target := _tip_prev.lerp(tip, float(i + 1) / n)
		var acc := -LAG_W * LAG_W * (_lag_p - target) - 2.0 * LAG_ZETA * LAG_W * (_lag_v - tv)
		_lag_v += acc * h
		_lag_p += _lag_v * h
	_tip_speed = tv.length()
	_tip_prev = tip
	var e := xf.basis.inverse() * (_lag_p - tip) * LAG_GAIN
	var b := Vector2(e.x, e.z)
	var l := b.length()
	if l > 1e-6:
		b *= LAG_MAX * tanh(l / LAG_MAX) / l
	# the restless tip: two incommensurate sines per axis
	var w := Vector2(sin(_t * 2.3) * 0.6 + sin(_t * 3.71 + 1.3) * 0.4,
			sin(_t * 1.7 + 0.4) * 0.6 + sin(_t * 2.93 + 2.1) * 0.4) * WOBBLE
	_sway = Vector4(b.x, b.y, w.x, w.y)
	_body.set_instance_shader_parameter(&"sway", _sway)
	_body.set_instance_shader_parameter(&"clock", _t)


## A point on the blade's centreline as the shader bends it (t 0 base .. 1
## tip), blade-local.
func _blade_point(t: float) -> Vector3:
	var a1 := t * 10.0 - _t * 6.0 + 1.1
	var a2 := t * 8.5 - _t * 5.2
	var o := Vector2(0.3 * sin(a1), sin(a2)) * FLOW_AMP * t
	var lag := Vector2(_sway.x, _sway.y)
	o += lag * t * t
	var u := clampf((t - 0.78) / 0.22, 0.0, 1.0)
	var wt := u * u * (3.0 - 2.0 * u)
	o += Vector2(_sway.z, _sway.w) * wt * wt
	var y := BLADE_BASE + t * BLADE_LEN - 0.6667 * lag.dot(lag) / BLADE_LEN * t * t * t
	return Vector3(o.x, y, o.y)


## A fast tip sheds a sheet of water off the outer blade: a ribbon through
## where the blade was over the last TRAIL_LIFE, but no further back than
## TRAIL_REACH of tip travel, fading with age and distance. Between frames
## the blade's transform is interpolated, so a fast arc stays an arc.
func _update_trail(delta: float) -> void:
	for p: Array in _trail_pts:
		p[3] += delta
	while not _trail_pts.is_empty() and _trail_pts[0][3] > TRAIL_LIFE:
		_trail_pts.pop_front()
	var k := smoothstep(SHED_SPEED.x, SHED_SPEED.y, _tip_speed)
	var live := k > 0.0
	for p: Array in _trail_pts:
		live = live or p[4] > 0.0
	if not live:
		if not _trail_pts.is_empty():
			_trail_pts.clear()
			_trail_mesh.clear_surfaces()
		return
	_trail_pts.append([global_transform, _blade_point(TRAIL_INNER), _blade_point(1.0), 0.0, k])
	while _trail_pts.size() > 24:
		_trail_pts.pop_front()
	_trail_mesh.clear_surfaces()
	if _trail_pts.size() < 2:
		return
	_trail_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var dist := 0.0
	var last := Vector3.ZERO
	var first := true
	for i in range(_trail_pts.size() - 1, 0, -1):
		var nb: Array = _trail_pts[i]
		var od: Array = _trail_pts[i - 1]
		var span: float = ((nb[0] as Transform3D) * (nb[2] as Vector3)).distance_to((od[0] as Transform3D) * (od[2] as Vector3))
		var steps := clampi(ceili(span / 0.08), 1, 12)
		for j in range(0 if first else 1, steps + 1):
			var f := float(j) / steps
			var xf: Transform3D = (nb[0] as Transform3D).interpolate_with(od[0], f)
			var inner: Vector3 = xf * (nb[1] as Vector3).lerp(od[1], f)
			var outer: Vector3 = xf * (nb[2] as Vector3).lerp(od[2], f)
			if not first:
				dist += outer.distance_to(last)
			first = false
			last = outer
			var age: float = lerpf(nb[3], od[3], f) / TRAIL_LIFE
			var fade := maxf(age, dist / TRAIL_REACH)
			var col := Color(1.0, 1.0, 1.0, lerpf(nb[4], od[4], f) * (1.0 - fade) * (1.0 - fade))
			_trail_mesh.surface_set_color(col)
			_trail_mesh.surface_set_uv(Vector2(fade, 0.0))
			_trail_mesh.surface_add_vertex(inner)
			_trail_mesh.surface_set_color(col)
			_trail_mesh.surface_set_uv(Vector2(fade, 1.0))
			_trail_mesh.surface_add_vertex(outer)
			if fade >= 1.0:
				break
		if dist >= TRAIL_REACH:
			break
	_trail_mesh.surface_end()


## Now and then a bead swells on the tip, hangs, and drops (a fast swing
## throws it off at once).
func _update_bead(delta: float) -> void:
	if _bead_t < 0.0:
		_next_bead -= delta
		if _next_bead > 0.0:
			return
		_bead_t = 0.0
		_bead.visible = true
	_bead_t += delta
	var g := _bead_t / BEAD_GROW
	var tip := _blade_point(1.0)
	if g >= 1.0 or _tip_speed > SHED_SPEED.x:
		_bead.visible = false
		_bead_t = -1.0
		_next_bead = randf_range(BEAD_EVERY.x, BEAD_EVERY.y)
		_tip_drip.position = tip
		_tip_drip.restart()
		return
	_bead.scale = Vector3.ONE * lerpf(0.25, 0.85, g * g)
	# it hangs: sags toward the ground as it grows
	_bead.global_position = global_transform * tip + Vector3.DOWN * 0.008 * g


# ------------------------------------------------------------------ droplets

func _drop_pm() -> ParticleProcessMaterial:
	var pm := Hydro.drop_pm()
	pm.color_ramp = Hydro.alpha_ramp([0.0, 0.1, 0.8, 1.0], [0.0, 1.0, 1.0, 0.0])
	return pm


## SUMMON: water drawn in from the air around the hand onto the blade.
func _gather() -> void:
	var pm := _drop_pm()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE_SURFACE
	pm.emission_sphere_radius = 0.32
	pm.radial_velocity_min = -1.4
	pm.radial_velocity_max = -1.0
	pm.gravity = Vector3.ZERO
	pm.scale_min = 0.5
	pm.scale_max = 1.0
	Hydro.speed_stretch(pm, 0.5, 2.0, 2.2)
	var p := Hydro.emitter(self, pm, _drop, 48, 0.3, true, 0.5)
	p.local_coords = true
	p.position = Vector3(0.0, 0.12, 0.0)
	p.emitting = true


## IDLE: now and then a drop runs off and falls (one per restart).
func _drip_emitter() -> GPUParticles3D:
	var pm := _drop_pm()
	pm.gravity = Vector3(0, -9.8, 0)
	pm.scale_min = 0.6
	pm.scale_max = 0.9
	pm.color_ramp = Hydro.alpha_ramp([0.0, 0.05, 0.85, 1.0], [0.0, 1.0, 1.0, 0.0])
	Hydro.speed_stretch(pm, 0.5, 5.0, 2.6)
	return Hydro.emitter(self, pm, _drop, 1, 0.55, true, 1.0)


## SWING: drops flung off the edge, carrying on with the blade's motion.
func _fling_emitter() -> GPUParticles3D:
	var pm := _drop_pm()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(0.006, BLADE_LEN * 0.3, BLADE_HALF_WIDTH)
	pm.inherit_velocity_ratio = 0.55
	pm.direction = Vector3(0, 0, 1)
	pm.spread = 180.0
	pm.initial_velocity_min = 0.3
	pm.initial_velocity_max = 1.2
	pm.gravity = Vector3(0, -9.8, 0)
	pm.scale_min = 0.35
	pm.scale_max = 0.75
	pm.lifetime_randomness = 0.3
	pm.color_ramp = Hydro.alpha_ramp([0.0, 0.05, 0.7, 1.0], [0.0, 1.0, 1.0, 0.0])
	Hydro.speed_stretch(pm, 0.5, 6.0, 2.6)
	var p := Hydro.emitter(self, pm, _drop, 20, 0.5, false, 0.0)
	p.position = Vector3(0.0, BLADE_BASE + BLADE_LEN * 0.68, 0.0)
	return p


## IDLE: water running back over the guard drips off it past the fingers.
func _hilt_emitter() -> GPUParticles3D:
	var pm := _drop_pm()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(0.012, 0.006, 0.08)
	pm.gravity = Vector3(0, -9.8, 0)
	pm.scale_min = 0.35
	pm.scale_max = 0.6
	pm.lifetime_randomness = 0.4
	pm.color_ramp = Hydro.alpha_ramp([0.0, 0.1, 0.8, 1.0], [0.0, 1.0, 1.0, 0.0])
	Hydro.speed_stretch(pm, 0.3, 4.0, 2.6)
	var p := Hydro.emitter(self, pm, _drop, 3, 0.5, false, 0.0)
	p.position = Vector3(0.0, 0.02, 0.0)
	return p


## DISMISS: the water falls out of the shape and splashes down.
func _splash() -> void:
	var pm := _drop_pm()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(0.02, (Y1 - BLADE_BASE) * 0.5, BLADE_HALF_WIDTH)
	pm.direction = Vector3(0, 0, 1)
	pm.spread = 180.0
	pm.initial_velocity_min = 0.2
	pm.initial_velocity_max = 0.9
	pm.gravity = Vector3(0, -9.8, 0)
	pm.scale_min = 0.6
	pm.scale_max = 1.3
	pm.lifetime_randomness = 0.3
	Hydro.speed_stretch(pm, 0.5, 5.0, 2.8)
	var p := Hydro.emitter(self, pm, _drop, 44, 0.75, true, 0.7)
	p.position = Vector3(0.0, (Y1 + BLADE_BASE) * 0.5, 0.0)
	p.emitting = true


# ------------------------------------------------------------------ mesh

static func _ensure_shared() -> void:
	if _mesh != null:
		return
	_material = ShaderMaterial.new()
	_material.shader = SHADER
	var dm := ShaderMaterial.new()
	dm.shader = DROP_SHADER
	dm.set_shader_parameter("edge_fres", 0.5)
	dm.set_shader_parameter("spec_wide", 0.6)
	_drop = SphereMesh.new()
	_drop.radius = 0.014
	_drop.height = 0.03
	_drop.radial_segments = 8
	_drop.rings = 4
	_drop.material = dm
	_trail_material = ShaderMaterial.new()
	_trail_material.shader = TRAIL_SHADER
	_mesh = build_mesh()


## The whole sword in one surface: pommel, grip, guard (round, smooth) and
## a diamond-section blade (faceted, so its edges catch the light).
static func build_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var X := Vector3.RIGHT
	var Z := Vector3.BACK
	# pommel: a bead of water
	var cs: Array[Vector3] = []
	var rs: Array[Vector2] = []
	for i in 7:
		var a: float = PI * float(i) / 6.0
		cs.append(Vector3(0, -0.168 - 0.022 * cos(a), 0))
		rs.append(Vector2.ONE * 0.022 * sin(a))
	_tube(st, cs, rs, X, Z, 8, true, 0.0)
	# grip: a twisting column, a little thicker in the middle
	cs = []
	rs = []
	for i in 7:
		var t: float = float(i) / 6.0
		cs.append(Vector3(0, lerpf(-0.155, 0.0, t), 0))
		rs.append(Vector2.ONE * (0.015 + 0.003 * sin(PI * t)))
	_tube(st, cs, rs, X, Z, 8, true, 0.0)
	# guard: a curved bar across the edges, tips swept toward the blade
	cs = []
	rs = []
	for i in 13:
		var t: float = float(i) / 12.0 * 2.0 - 1.0
		cs.append(Vector3(0, 0.012 + 0.03 * t * t, 0.115 * t))
		var w: float = 1.0 - pow(absf(t), 3.0)
		rs.append(Vector2(0.016, 0.013) * maxf(w, 0.0) + Vector2(0.002, 0.002) * (1.0 - absf(t)))
	_tube(st, cs, rs, X, Vector3.UP, 8, true, 0.0, Z)
	# blade: diamond section, widest a third up, the last stretch to a point
	cs = []
	rs = []
	var n := 20
	for i in n + 1:
		var t: float = float(i) / n
		var y: float = lerpf(BLADE_BASE, Y1, t)
		var w: float = BLADE_HALF_WIDTH * (1.0 + 0.1 * sin(PI * minf(t / 0.7, 1.0)))
		if t > 0.8:
			w *= sqrt(maxf(1.0 - (t - 0.8) / 0.2, 0.0))
		var h: float = BLADE_HALF_THICK * (1.0 - 0.45 * t)
		if t > 0.8:
			h *= maxf(1.0 - (t - 0.8) / 0.2, 0.0)
		cs.append(Vector3(0, y, 0))
		rs.append(Vector2(h, w))
	_tube(st, cs, rs, X, Z, 4, false, 1.0)
	return st.commit()


## A tube through centers, cross-section corners c + u*cos*r.x + v*sin*r.y
## (n of them). axis: the tube's direction, for which way is "outward" at
## the ends; defaults to the line between centers. Flat: one normal per
## face (the blade's facets). Triangles are wound clockwise from outside.
static func _tube(st: SurfaceTool, cs: Array[Vector3], rs: Array[Vector2], u: Vector3, v: Vector3,
		n: int, smooth: bool, blade: float, _axis := Vector3.ZERO) -> void:
	var ring := func(k: int, j: int) -> Vector3:
		var a: float = TAU * float(j % n) / n
		return cs[k] + u * cos(a) * rs[k].x + v * sin(a) * rs[k].y
	var normal := func(k: int, j: int) -> Vector3:
		var a: float = TAU * float(j % n) / n
		var nn: Vector3 = u * cos(a) / maxf(rs[k].x, 1e-4) + v * sin(a) / maxf(rs[k].y, 1e-4)
		return nn.normalized()
	for k in cs.size() - 1:
		for j in n:
			var p00: Vector3 = ring.call(k, j)
			var p01: Vector3 = ring.call(k, j + 1)
			var p10: Vector3 = ring.call(k + 1, j)
			var p11: Vector3 = ring.call(k + 1, j + 1)
			var mid: Vector3 = (p00 + p01 + p10 + p11) * 0.25
			var centre: Vector3 = (cs[k] + cs[k + 1]) * 0.5
			var fn: Vector3 = (p11 - p00).cross(p10 - p01)
			if fn.dot(mid - centre) < 0.0:
				fn = -fn
			fn = fn.normalized() if fn.length_squared() > 1e-14 else (mid - centre).normalized()
			var verts := [[p00, k, j], [p01, k, j + 1], [p10, k + 1, j], [p11, k + 1, j + 1]]
			for tri in [[0, 2, 1], [1, 2, 3]]:
				var a: Array = verts[tri[0]]
				var b: Array = verts[tri[1]]
				var c: Array = verts[tri[2]]
				# clockwise seen from outside: (b - a) x (c - a) points in
				if ((b[0] as Vector3) - a[0]).cross((c[0] as Vector3) - a[0]).dot(fn) > 0.0:
					var swap: Array = b
					b = c
					c = swap
				for vtx: Array in [a, b, c]:
					var kk: int = vtx[1]
					var jj: int = vtx[2]
					var ang: float = TAU * float(jj % n) / n
					st.set_normal(normal.call(kk, jj) if smooth else fn)
					var p: Vector3 = vtx[0]
					st.set_uv(Vector2(float(jj) / n, clampf((p.y - Y0) / (Y1 - Y0), 0.0, 1.0)))
					st.set_color(Color(blade, absf(sin(ang)) if blade > 0.5 else 0.3, 0.0, 1.0))
					st.add_vertex(p)
