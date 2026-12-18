extends Node3D
## LAB ONLY: original water bolt visual (no gameplay). Reads as a water
## BULLET: a small dense slug condenses at the hand, fires at high speed
## with a muzzle puff and a fine wake, and hits with a sharp radial blast. One node = one cast;
## it frees itself when the wet patch has dried.
##
##   var bolt := WaterBolt.cast(parent, origin, target, normal)
##
## Timeline (seconds after cast; all driven by accumulated delta):
##   0 .. FORM_TIME      FORM    droplets stream inward, ball coalesces + wobbles
##   FORM_TIME .. hit    FLIGHT  ball flies at SPEED, teardrop toward travel,
##                               a few droplets shed behind it
##   hit .. +0.07        squash  ball flattens against the surface, then hides
##   hit ..              IMPACT  droplet burst (ground + surface collision),
##                               run-off droplets sliding down the surface,
##                               splash crown on the surface, smaller one on the
##                               ground, mist
##   hit + 0.1 ..        AFTER   wet decals on surface and ground, dry out
##
## Particle collision is Godot-native: droplets collide with whatever
## GPUParticlesCollision* nodes the scene provides (the lab adds boxes).

const BALL_SHADER := preload("res://tools/water_lab/water_bolt/water_ball.gdshader")
const SHEET_SHADER := preload("res://tools/water_lab/water_bolt/water_sheet.gdshader")
const DROP_SHADER := preload("res://tools/water_lab/water_bolt/water_drop.gdshader")
const MIST_SHADER := preload("res://tools/water_lab/water_bolt/water_mist.gdshader")
const GATHER_SHADER := preload("res://tools/water_lab/water_bolt/water_gather.gdshader")

const FORM_TIME := 0.45
const SPEED := 40.0       # ~8 m in ~0.2 s
const BALL_RADIUS := 0.24
const SQUASH_TIME := 0.04
const CROWN_TIME := 0.62
const GROUND_CROWN_DELAY := 0.3
const GROUND_CROWN_TIME := 0.4
const BEAD_DELAY := 0.06   # crown fingers pinch off into beads
const WET_GROW := 0.8
const GROUND_WET_DELAY := 0.4   # floor patch waits for the first drops to land
const WET_HOLD := 2.5
const WET_DRY := 3.0

static var _drop_mat: ShaderMaterial
static var _drop_mesh: SphereMesh
static var _stream_mesh: SphereMesh   # gather segments: same drop, faint rim
static var _crown_mesh: ArrayMesh
static var _wet_ground_tex: Array[ImageTexture] = []
static var _wet_wall_tex: Array[ImageTexture] = []

var _t := 0.0
var _origin: Vector3
var _target: Vector3
var _normal: Vector3
var _dir: Vector3
var _hit_t := 0.0
var _impacted := false
var _ground_point: Vector3

var _ball: MeshInstance3D
var _ball_mat: ShaderMaterial
var _gather: GPUParticles3D
var _trail: GPUParticles3D
var _burst: GPUParticles3D
var _globs: GPUParticles3D
var _beads: GPUParticles3D
var _beads_started := false
var _sheet_drops: GPUParticles3D
var _muzzle: GPUParticles3D
var _fired := false
var _mist: GPUParticles3D
var _crown: MeshInstance3D
var _crown_mat: ShaderMaterial
var _gcrown: MeshInstance3D
var _gcrown_mat: ShaderMaterial
var _wet_ground: Decal
var _wet_wall: Decal


## normal: outward normal of the struck surface; ZERO = facing back along travel.
static func cast(parent: Node, origin: Vector3, target: Vector3, normal := Vector3.ZERO) -> Node3D:
	var b: Node3D = load("res://tools/water_lab/water_bolt/water_bolt.gd").new()
	parent.add_child(b)
	b._setup(origin, target, normal)
	return b


func _setup(origin: Vector3, target: Vector3, normal: Vector3) -> void:
	_origin = origin
	_target = target
	_dir = (target - origin).normalized()
	_normal = normal.normalized() if normal != Vector3.ZERO else -_dir
	_hit_t = FORM_TIME + maxf(origin.distance_to(target) - BALL_RADIUS, 0.0) / SPEED
	# the ground below the impact, nudged off the surface (lab ground is y = 0)
	_ground_point = Vector3(target.x, 0.0, target.z) + Vector3(_normal.x, 0.0, _normal.z).normalized() * 0.35
	_build()
	_update(0.0)


# ------------------------------------------------------------------ build

func _build() -> void:
	_ensure_shared()
	var seed := randf() * 10.0
	# ball
	_ball = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.5
	sm.height = 1.0
	sm.radial_segments = 48
	sm.rings = 24
	_ball.mesh = sm
	_ball_mat = ShaderMaterial.new()
	_ball_mat.shader = BALL_SHADER
	_ball_mat.set_shader_parameter("seed", seed)
	_ball_mat.set_shader_parameter("spark", 1.6)   # camera-facing glint so the slug reads in flight
	_ball.material_override = _ball_mat
	_ball.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(_ball)

	# FORM: a few streams of droplets spiral in to the cast point (water_gather.gdshader)
	var gm := ShaderMaterial.new()
	gm.shader = GATHER_SHADER
	gm.set_shader_parameter("seed", seed)
	gm.set_shader_parameter("start_radius", 0.9)
	gm.set_shader_parameter("size_min", 0.55)
	gm.set_shader_parameter("size_max", 0.9)
	_gather = GPUParticles3D.new()
	_gather.process_material = gm
	_gather.draw_pass_1 = _stream_mesh
	_gather.amount = 280
	_gather.lifetime = 0.32
	_gather.one_shot = true
	_gather.explosiveness = 0.2
	_gather.local_coords = false
	_gather.fixed_fps = 60
	_gather.interpolate = true
	_gather.visibility_aabb = AABB(Vector3(-3, -3, -3), Vector3(6, 6, 6))
	_gather.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_gather)
	_gather.global_position = _origin
	# streams come from the side facing the target, never through the caster
	var fwd := _target - _origin
	fwd.y = 0.0
	gm.set_shader_parameter("fwd", fwd.normalized() if fwd.length() > 0.01 else Vector3(1, 0, 0))
	_gather.restart()

	# FLIGHT: droplets shed off the tail
	var pm := _drop_pm()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.06
	pm.direction = Vector3(0, 0, 1)   # emitter basis -Z = travel, so +Z = backward
	pm.spread = 12.0
	pm.initial_velocity_min = 0.5
	pm.initial_velocity_max = 2.5
	pm.inherit_velocity_ratio = 0.22   # a thin streak that lags the slug
	pm.damping_min = 25.0
	pm.damping_max = 45.0
	pm.gravity = Vector3(0, -4.0, 0)
	pm.scale_min = 0.4
	pm.scale_max = 0.9
	pm.scale_curve = _curve_tex([Vector2(0, 1.0), Vector2(1.0, 0.3)])
	pm.color_ramp = _alpha_ramp([0.0, 0.5, 1.0], [0.9, 0.6, 0.0])
	_speed_stretch(pm, 1.0, 10.0, 4.0)
	_trail = _emitter(pm, 80, 0.22, false, 0.0)
	_trail.randomness = 0.8   # uneven spacing
	_trail.emitting = false

	# IMPACT: the first 50-80 ms - a fast flat radial blast along the struck
	# surface (ring in the surface plane, high radial speed, heavy damping)
	pm = _drop_pm()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	pm.emission_ring_axis = Vector3(0, 1, 0)   # emitter basis Y = surface normal
	pm.emission_ring_radius = 0.3
	pm.emission_ring_inner_radius = 0.12
	pm.emission_ring_height = 0.02
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 10.0
	pm.initial_velocity_min = 0.3
	pm.initial_velocity_max = 1.2
	pm.radial_velocity_min = 16.0
	pm.radial_velocity_max = 26.0
	pm.damping_min = 40.0
	pm.damping_max = 70.0
	pm.gravity = Vector3(0, -9.8, 0)
	pm.scale_min = 0.35
	pm.scale_max = 0.9
	pm.scale_curve = _curve_tex([Vector2(0, 1.0), Vector2(1.0, 0.4)])
	pm.color_ramp = _alpha_ramp([0.0, 0.6, 1.0], [1.0, 0.8, 0.0])
	pm.lifetime_randomness = 0.3
	_speed_stretch(pm, 0.5, 14.0, 4.0)
	_sheet_drops = _emitter(pm, 300, 0.32, true, 1.0)

	# IMPACT: spray thrown back off the surface - many fine drops ...
	pm = _drop_pm()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.2
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 72.0
	pm.initial_velocity_min = 3.5
	pm.initial_velocity_max = 13.0
	pm.gravity = Vector3(0, -9.8, 0)
	pm.damping_min = 0.5
	pm.damping_max = 1.5
	pm.scale_min = 0.35
	pm.scale_max = 1.15
	pm.scale_curve = _curve_tex([Vector2(0, 1.0), Vector2(0.7, 0.8), Vector2(1.0, 0.2)])
	pm.color_ramp = _alpha_ramp([0.0, 0.75, 1.0], [1.0, 1.0, 0.0])
	pm.lifetime_randomness = 0.4
	pm.collision_mode = ParticleProcessMaterial.COLLISION_RIGID
	pm.collision_bounce = 0.1
	pm.collision_friction = 0.15
	pm.collision_use_scale = true
	_speed_stretch(pm, 0.5, 8.0, 3.2)
	_burst = _emitter(pm, 760, 1.6, true, 1.0)

	# ... and a few big globs
	pm = _drop_pm()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.25
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 65.0
	pm.initial_velocity_min = 2.5
	pm.initial_velocity_max = 6.5
	pm.gravity = Vector3(0, -9.8, 0)
	pm.scale_min = 1.2
	pm.scale_max = 2.0
	pm.scale_curve = _curve_tex([Vector2(0, 1.0), Vector2(0.8, 0.85), Vector2(1.0, 0.3)])
	pm.color_ramp = _alpha_ramp([0.0, 0.8, 1.0], [1.0, 1.0, 0.0])
	pm.lifetime_randomness = 0.3
	pm.collision_mode = ParticleProcessMaterial.COLLISION_RIGID
	pm.collision_bounce = 0.0
	pm.collision_friction = 0.2
	pm.collision_use_scale = true
	_speed_stretch(pm, 0.5, 6.0, 2.2)
	_globs = _emitter(pm, 22, 1.6, true, 1.0)

	# IMPACT: round beads pinched off the crown's finger tips, thrown up and
	# back off the surface (toward the viewer) and arcing down
	pm = _drop_pm()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	pm.emission_ring_axis = Vector3(0, 1, 0)
	pm.emission_ring_radius = 0.7
	pm.emission_ring_inner_radius = 0.45
	pm.emission_ring_height = 0.1
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 25.0
	pm.initial_velocity_min = 2.0
	pm.initial_velocity_max = 4.5
	pm.radial_velocity_min = 1.5
	pm.radial_velocity_max = 4.0
	pm.gravity = Vector3(0, -9.8, 0)
	pm.scale_min = 0.8
	pm.scale_max = 1.4
	pm.scale_curve = _curve_tex([Vector2(0, 1.0), Vector2(0.85, 0.85), Vector2(1.0, 0.3)])
	pm.color_ramp = _alpha_ramp([0.0, 0.85, 1.0], [1.0, 1.0, 0.0])
	pm.lifetime_randomness = 0.3
	pm.collision_mode = ParticleProcessMaterial.COLLISION_RIGID
	pm.collision_bounce = 0.0
	pm.collision_friction = 0.2
	pm.collision_use_scale = true
	_speed_stretch(pm, 1.0, 7.0, 1.2)   # beads stay round
	_beads = _emitter(pm, 40, 1.5, true, 1.0)

	# FIRE: a small muzzle puff of fine spray at release, mostly forward
	pm = _drop_pm()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.06
	pm.direction = Vector3(0, 0, -1)   # emitter basis -Z = travel
	pm.spread = 55.0
	pm.initial_velocity_min = 1.5
	pm.initial_velocity_max = 6.0
	pm.damping_min = 8.0
	pm.damping_max = 14.0
	pm.gravity = Vector3(0, -6.0, 0)
	pm.scale_min = 0.25
	pm.scale_max = 0.7
	pm.scale_curve = _curve_tex([Vector2(0, 1.0), Vector2(1.0, 0.3)])
	pm.color_ramp = _alpha_ramp([0.0, 0.6, 1.0], [1.0, 0.7, 0.0])
	pm.lifetime_randomness = 0.4
	_speed_stretch(pm, 0.5, 6.0, 2.5)
	_muzzle = _emitter(pm, 60, 0.4, true, 1.0)

	# IMPACT: mist
	var mpm := ParticleProcessMaterial.new()
	mpm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	mpm.emission_sphere_radius = 0.3
	mpm.direction = Vector3(0, 1, 0)
	mpm.spread = 70.0
	mpm.initial_velocity_min = 0.6
	mpm.initial_velocity_max = 2.4
	mpm.damping_min = 2.0
	mpm.damping_max = 3.0
	mpm.gravity = Vector3(0, -0.4, 0)
	mpm.scale_min = 0.5
	mpm.scale_max = 0.9
	mpm.scale_curve = _curve_tex([Vector2(0, 0.5), Vector2(1.0, 1.6)])
	mpm.color_ramp = _alpha_ramp([0.0, 0.08, 0.4, 1.0], [0.0, 1.0, 0.5, 0.0])
	mpm.lifetime_randomness = 0.35
	_mist = GPUParticles3D.new()
	_mist.process_material = mpm
	var q := QuadMesh.new()
	q.size = Vector2(1, 1)
	var mmat := ShaderMaterial.new()
	mmat.shader = MIST_SHADER
	q.material = mmat
	_mist.draw_pass_1 = q
	_mist.amount = 8
	_mist.lifetime = 0.6
	_mist.one_shot = true
	_mist.explosiveness = 0.9
	_mist.emitting = false
	_mist.local_coords = false
	_mist.visibility_aabb = AABB(Vector3(-8, -8, -8), Vector3(16, 16, 16))
	_mist.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mist)

	# IMPACT: crowns (surface + ground)
	_crown_mat = _crown_material(seed, 1.35, 0.6, 0.6, 0.1, 0.4)
	_crown = _crown_node(_crown_mat)
	_crown.global_basis = _basis_y(_normal)
	_crown.global_position = _target
	_crown_mat.set_shader_parameter("down_local", _crown.global_basis.inverse() * Vector3.DOWN)
	_gcrown_mat = _crown_material(seed + 3.0, 0.6, 0.2, 0.25, 0.05, 0.0)
	_gcrown = _crown_node(_gcrown_mat)
	_gcrown.global_basis = _basis_y(Vector3.UP)
	_gcrown.global_position = _ground_point + Vector3(0, 0.01, 0)
	_gcrown_mat.set_shader_parameter("down_local", Vector3.DOWN)

	# AFTER: wet decals
	_wet_ground = Decal.new()
	_wet_ground.texture_albedo = _wet_ground_tex[0]
	_wet_ground.texture_orm = _wet_ground_tex[1]
	_wet_ground.texture_normal = _wet_ground_tex[3]
	_wet_ground.size = Vector3(2.0, 0.6, 2.0)
	_wet_ground.albedo_mix = 1.0
	_wet_ground.normal_fade = 0.3
	_wet_ground.visible = false
	add_child(_wet_ground)
	_wet_ground.global_position = _ground_point + Vector3(_normal.x, 0, _normal.z).normalized() * 0.3
	_wet_ground.rotation.y = randf() * TAU

	_wet_wall = Decal.new()
	_wet_wall.texture_albedo = _wet_wall_tex[0]
	_wet_wall.texture_orm = _wet_wall_tex[1]
	_wet_wall.texture_normal = _wet_wall_tex[3]
	_wet_wall.size = Vector3(1.1, 0.5, 2.0)
	_wet_wall.albedo_mix = 1.0
	_wet_wall.normal_fade = 0.4
	_wet_wall.visible = false
	add_child(_wet_wall)
	# project along -Y into the surface; texture +Z (v) runs down the wall
	var y := _normal
	var z := Vector3.DOWN
	if absf(y.dot(z)) > 0.9:
		z = _dir
	var x := y.cross(z).normalized()
	z = x.cross(y).normalized()
	_wet_wall.global_basis = Basis(x, y, z)
	_wet_wall.global_position = _target + Vector3.DOWN * 0.6


func _emitter(pm: ParticleProcessMaterial, amount: int, life: float, one_shot: bool, explo: float) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.process_material = pm
	p.draw_pass_1 = _drop_mesh
	p.amount = amount
	p.lifetime = life
	p.one_shot = one_shot
	p.explosiveness = explo
	p.emitting = false
	p.local_coords = false
	p.fixed_fps = 60
	p.interpolate = true
	p.collision_base_size = 0.03
	p.visibility_aabb = AABB(Vector3(-10, -10, -10), Vector3(20, 20, 20))
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)
	return p


## Native per-axis scale-over-speed: with align_y, Y is the velocity, so fast
## drops stretch into streaks and thin out; slow ones round up.
func _speed_stretch(pm: ParticleProcessMaterial, vmin: float, vmax: float, max_len: float) -> void:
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


## Particle colour carries the aeration amount to water_drop.gdshader
## (foam = 1 - COLOR.g), so one shared drop material serves every emitter.
static func _foam(f: float) -> Color:
	return Color(1.0, 1.0 - f, 1.0, 1.0)


func _drop_pm() -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	pm.particle_flag_align_y = true
	pm.color = Color(1, 1, 1, 1)
	return pm


func _crown_material(seed: float, r1: float, h: float, flare: float, lip: float, droop: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SHEET_SHADER
	m.set_shader_parameter("seed", seed)
	m.set_shader_parameter("radius1", r1)
	m.set_shader_parameter("height", h)
	m.set_shader_parameter("lip", lip)
	m.set_shader_parameter("flare", flare)
	m.set_shader_parameter("droop", droop)
	return m


func _crown_node(mat: ShaderMaterial) -> MeshInstance3D:
	var c := MeshInstance3D.new()
	c.mesh = _crown_mesh
	c.material_override = mat
	c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	c.extra_cull_margin = 2.0
	c.visible = false
	add_child(c)
	return c


static func _basis_y(up: Vector3) -> Basis:
	var y := up.normalized()
	var ref := Vector3.FORWARD if absf(y.dot(Vector3.UP)) > 0.9 else Vector3.UP
	var x := ref.cross(y).normalized()
	var z := x.cross(y).normalized()
	return Basis(x, y, z)


static func _curve_tex(pts: Array) -> CurveTexture:
	var c := Curve.new()
	for p: Vector2 in pts:
		c.add_point(p)
	var ct := CurveTexture.new()
	ct.curve = c
	return ct


static func _alpha_ramp(offsets: Array, alphas: Array) -> GradientTexture1D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array(offsets)
	var cols := PackedColorArray()
	for a: float in alphas:
		cols.append(Color(1, 1, 1, a))
	g.colors = cols
	var gt := GradientTexture1D.new()
	gt.gradient = g
	return gt


# ------------------------------------------------------------------ shared resources

static func _ensure_shared() -> void:
	if _drop_mat != null:
		return
	_drop_mat = ShaderMaterial.new()
	_drop_mat.shader = DROP_SHADER
	_drop_mesh = SphereMesh.new()
	_drop_mesh.radius = 0.024
	_drop_mesh.height = 0.052
	_drop_mesh.radial_segments = 10
	_drop_mesh.rings = 5
	_drop_mesh.material = _drop_mat
	_stream_mesh = _drop_mesh.duplicate()
	var stream_mat: ShaderMaterial = _drop_mat.duplicate()
	stream_mat.set_shader_parameter("edge_fres", 0.15)
	_stream_mesh.material = stream_mat
	_crown_mesh = _make_crown_mesh(128, 16)
	_wet_ground_tex = _make_wet_textures(128, false)
	_wet_wall_tex = _make_wet_textures(128, true)


## Ring grid; real positions come from water_sheet.gdshader (UV.x angle, UV.y height).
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
	m.custom_aabb = AABB(Vector3(-2, -2, -2), Vector3(4, 4, 4))
	return m


## [albedo, orm]. Ground: blotchy pool + splatter dots. Wall: splat + streaks
## running toward +v (down the wall).
static func _make_wet_textures(n: int, streaks: bool) -> Array[ImageTexture]:
	var noise := FastNoiseLite.new()
	noise.seed = 7 if streaks else 3
	noise.frequency = 0.045
	noise.fractal_octaves = 3
	var rng := RandomNumberGenerator.new()
	rng.seed = 11 if streaks else 5
	var dots: Array[Vector3] = []
	for i in 26:
		var a := rng.randf() * TAU
		var r := rng.randf_range(0.45, 0.92)
		dots.append(Vector3(0.5 + cos(a) * r * 0.5, 0.5 + sin(a) * r * 0.5, rng.randf_range(0.008, 0.03)))
	var runs: Array[Vector3] = []   # x, start v, length
	for i in 7:
		runs.append(Vector3(rng.randf_range(0.28, 0.72), rng.randf_range(0.35, 0.5), rng.randf_range(0.2, 0.45)))
	var alb := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var orm := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var emi := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var nrm := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var ripple := FastNoiseLite.new()
	ripple.seed = noise.seed + 20
	ripple.frequency = 0.035
	ripple.fractal_octaves = 2
	for py in n:
		for px in n:
			var u := (px + 0.5) / n
			var v := (py + 0.5) / n
			var nz := noise.get_noise_2d(px, py) * 0.5 + 0.5
			var a := 0.0
			if streaks:
				# soft irregular splat; runs are wide, soft-edged, wander with the
				# noise and taper + fade out (no hard stripes, no tip beads)
				var d := Vector2((u - 0.5) * 1.5, (v - 0.38) * 1.9).length()
				a = clampf((0.5 - d + (nz - 0.5) * 0.6) * 5.0, 0.0, 1.0)
				for s: Vector3 in runs:
					var along := (v - s.y) / s.z
					if along > 0.0 and along < 1.0:
						var wob := (noise.get_noise_2d(s.x * 300.0, py * 0.6) * 0.04)
						var dx := absf(u - s.x - wob)
						var w := (0.035 + 0.02 * nz) * (1.0 - along)
						var run := clampf((w - dx) / 0.02, 0.0, 1.0) * (1.0 - along * along) * 0.8
						a = maxf(a, run)
			else:
				var d := Vector2(u - 0.5, v - 0.5).length() * 2.0
				a = clampf((0.62 - d + (nz - 0.5) * 0.6) * 14.0, 0.0, 1.0)
			for dot: Vector3 in dots:
				var dd := Vector2(u - dot.x, v - dot.y).length()
				a = maxf(a, clampf((dot.z - dd) / 0.004, 0.0, 1.0))
			# edge reads darker (water line), centre a bit less
			alb.set_pixel(px, py, Color(0.07, 0.07, 0.075, a * 0.62))
			orm.set_pixel(px, py, Color(1.0, 0.04, 0.0, a))
			# fake sky sheen: brightest on the thin film just inside the edge,
			# broken up by noise, so the patch reads wet rather than sooty
			var film := clampf(a * (1.0 - a) * 4.0, 0.0, 1.0) * 0.3 + a * 0.7
			var sh := film * (0.4 + 0.6 * smoothstep(0.3, 0.8, nz))
			emi.set_pixel(px, py, Color(0.62 * sh, 0.70 * sh, 0.80 * sh, a))
			# shallow film surface: gentle slope from noise, steeper at the water line
			var hx := ripple.get_noise_2d(px + 1, py) - ripple.get_noise_2d(px - 1, py)
			var hy := ripple.get_noise_2d(px, py + 1) - ripple.get_noise_2d(px, py - 1)
			var nv := Vector3(-hx * 0.9, -hy * 0.9, 1.0).normalized()
			nrm.set_pixel(px, py, Color(nv.x * 0.5 + 0.5, nv.y * 0.5 + 0.5, nv.z * 0.5 + 0.5, a))
	alb.generate_mipmaps()
	orm.generate_mipmaps()
	emi.generate_mipmaps()
	nrm.generate_mipmaps()
	var out: Array[ImageTexture] = [ImageTexture.create_from_image(alb), ImageTexture.create_from_image(orm),
			ImageTexture.create_from_image(emi), ImageTexture.create_from_image(nrm)]
	return out


# ------------------------------------------------------------------ timeline

func _process(delta: float) -> void:
	_t += delta
	_update(_t)
	if _t > _hit_t + WET_GROW + WET_HOLD + WET_DRY + 0.2:
		queue_free()


func _update(t: float) -> void:
	var dist := _origin.distance_to(_target) - BALL_RADIUS
	if t < _hit_t:
		var form := clampf(t / FORM_TIME, 0.0, 1.0)
		var tf := maxf(t - FORM_TIME, 0.0)
		var pos := _origin + _dir * minf(tf * SPEED, dist)
		_ball.visible = form > 0.1
		_ball.global_position = pos
		_ball.look_at(_target if _target.distance_to(pos) > 0.01 else pos + _dir, Vector3.UP)
		# grows as the streams arrive (they land from ~0.42 s), sloshing hard
		var grow := smoothstep(0.1, 1.0, form)
		var s := BALL_RADIUS * 2.0 * (0.25 + 0.75 * grow)
		_ball.scale = Vector3.ONE * maxf(s, 0.001)
		_ball_mat.set_shader_parameter("wobble", lerpf(0.12, 0.04, form))
		_ball_mat.set_shader_parameter("wobble_lo", lerpf(0.3, 0.07, smoothstep(0.6, 1.0, form)))
		_ball_mat.set_shader_parameter("stretch", 0.5 * smoothstep(0.0, 0.03, tf))
		_trail.emitting = tf > 0.01
		if tf > 0.0 and not _fired:
			_fired = true
			_muzzle.global_transform = _ball.global_transform.orthonormalized()
			_muzzle.restart()
		_trail.global_transform = _ball.global_transform.orthonormalized()
	else:
		if not _impacted:
			_impact()
		var k := clampf((t - _hit_t) / SQUASH_TIME, 0.0, 1.0)
		var s := BALL_RADIUS * 2.0
		_ball.visible = k < 1.0
		_ball.scale = Vector3(s * (1.0 + 0.8 * k), s * (1.0 + 0.8 * k), s * (1.0 - 0.7 * k))
		_ball.global_position = _target - _dir * (BALL_RADIUS * (1.0 - 0.7 * k))
		_ball_mat.set_shader_parameter("stretch", 0.0)
		_ball_mat.set_shader_parameter("wobble", 0.12)
		_trail.emitting = false
	if _impacted:
		_update_beads(t - _hit_t)
	_update_crown(_crown, _crown_mat, t - _hit_t, CROWN_TIME)
	_update_crown(_gcrown, _gcrown_mat, t - _hit_t - GROUND_CROWN_DELAY, GROUND_CROWN_TIME)
	_update_wet(_wet_ground, t - _hit_t - GROUND_WET_DELAY, Vector3(2.0, 0.6, 2.0))
	_update_wet(_wet_wall, t - _hit_t - 0.03, Vector3(1.1, 0.5, 2.0))


func _impact() -> void:
	_impacted = true
	_trail.emitting = false
	var b := _basis_y(_normal)
	_burst.global_transform = Transform3D(b, _target + _normal * 0.08)
	_burst.restart()
	_globs.global_transform = Transform3D(b, _target + _normal * 0.12)
	_globs.restart()
	_sheet_drops.global_transform = Transform3D(b, _target + _normal * 0.06)
	_sheet_drops.restart()
	_mist.global_transform = Transform3D(b, _target + _normal * 0.25)
	_mist.restart()


func _update_beads(age: float) -> void:
	if age >= BEAD_DELAY and not _beads_started:
		_beads_started = true
		_beads.global_transform = Transform3D(_basis_y(_normal), _target + _normal * 0.35)
		_beads.restart()


func _update_crown(node: MeshInstance3D, mat: ShaderMaterial, age: float, life: float) -> void:
	var p := age / life
	node.visible = p > 0.0 and p < 1.0
	if node.visible:
		mat.set_shader_parameter("prog", p)
		mat.set_shader_parameter("age", age)
		mat.set_shader_parameter("fade", 1.0 - smoothstep(0.7, 1.0, p))


func _update_wet(d: Decal, tw: float, full: Vector3) -> void:
	d.visible = tw > 0.0
	if not d.visible:
		return
	var g := 1.0 - pow(1.0 - clampf(tw / WET_GROW, 0.0, 1.0), 2.0)
	d.size = Vector3(full.x * (0.15 + 0.85 * g), full.y, full.z * (0.15 + 0.85 * g))
	var dry := clampf((tw - WET_GROW - WET_HOLD) / WET_DRY, 0.0, 1.0)
	d.modulate = Color(1, 1, 1, 1.0 - dry)


static func _ease_out_back(x: float) -> float:
	var c1 := 1.70158
	var c3 := c1 + 1.0
	return 1.0 + c3 * pow(x - 1.0, 3.0) + c1 * pow(x - 1.0, 2.0)
