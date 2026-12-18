extends Node3D
## The Water Blade's held model (data/conjured/water_blade.tres,
## WeaponData.model_scene): a sword of clear water, laid out like the iron
## sword's model so it sits in the same grip - handle at the origin, blade
## along +Y to 0.82 m, flat across X, edges along Z.
##
## SUMMON on entering the tree: droplets gather at the hand and the water
##   forms from the hilt to the tip behind a foam line (water_blade.gdshader
##   `form`).
## IDLE: ripples run up it, a faint caustic shimmer inside, now and then a
##   drip falls off.
## DISMISS: leave_behind() (EndConjuredWeaponBehavior, as the hand empties)
##   puts a copy in the world where this one is, which loses its shape and
##   splashes down; this one goes with the hand.
##
## One mesh (procedural, ~400 triangles) and one shared material; each
## blade's phase is an instance uniform. Times advance on _process delta.

const SHADER := preload("res://scenes/vfx/water_blade/water_blade.gdshader")
const DROP_SHADER := preload("res://scenes/vfx/hydrosphere/hc_drop.gdshader")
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

## Set before it enters the tree: start already formed (no summon).
var formed: bool = false
## Set before it enters the tree: this is the copy left behind, dismissing.
var dismissing: bool = false

static var _mesh: ArrayMesh
static var _material: ShaderMaterial
static var _drop: SphereMesh

var _body: MeshInstance3D
var _form: float = 0.0
var _dissolve: float = 0.0
var _t: float = 0.0
var _drips: GPUParticles3D
var _next_drip: float = 0.0


func _ready() -> void:
	_ensure_shared()
	_body = MeshInstance3D.new()
	_body.name = "Water"
	_body.mesh = _mesh
	_body.material_override = _material
	_body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_body)
	_form = 1.0 if formed or dismissing else 0.0
	_apply()
	if dismissing:
		_splash()
		return
	_drips = _drip_emitter()
	if not formed:
		_gather()
	_next_drip = randf_range(DRIP_EVERY.x, DRIP_EVERY.y)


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
	elif is_instance_valid(_drips):
		_next_drip -= delta
		if _next_drip <= 0.0:
			_next_drip = randf_range(DRIP_EVERY.x, DRIP_EVERY.y)
			# one drop off somewhere along the blade (its life is shorter
			# than the shortest wait, so a restart never cuts one short)
			_drips.position = Vector3(0.0, randf_range(0.15, 0.7), randf_range(-0.025, 0.025))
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
