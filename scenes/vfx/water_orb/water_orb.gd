extends Node3D
## Water Orb's visual: water condenses out of the air from every direction
## into a big churning orb high over the target point, lifts and stalls,
## then slams straight down and bursts into an area deluge. Look only; the
## ability (data/abilities/water_orb.tres) owns every gameplay effect and
## lands them on the ImpactSignalStep that follows hit_time() in its
## cast_vfx.
##
## Two ways in:
##   - as a scene (water_orb.tscn) spawned by SpawnParticleStep at the
##     target: the step sets global_position after add_child, so the start
##     is deferred one call and reads it then. The orb brings its own
##     particle colliders (a ground slab at the target, plus a slab behind
##     the nearest wall the ring wave reaches, found by ray) because the
##     drops collide with GPUParticlesCollision nodes only.
##   - WaterOrb.cast(parent, target, wall_point, wall_normal), the water
##     lab's entry: the lab world supplies its own colliders and wall.
##
## Timeline (seconds after cast; all driven by accumulated delta):
##   (RISE: after FORM it lifts RISE_H, stalls, squashes; then fires down at
##    ~30 m/s, stretched into a teardrop, shedding drops upward; impact
##    pancakes it into a dished crater pool under a huge torn crown)
##   0 .. FORM_TIME        FORM   streaks and droplets converge from all
##                                around; the orb swells and churns
##   FORM_TIME .. +RISE    RISE   lifts, stalls, squashes
##   .. hit_time()         SLAM   accelerating drop, stretching vertically
##   hit .. +CRATER        orb flattens on the ground, then hides
##   hit ..                DELUGE plume, heavy spray, big torn crown, a low
##                                ring wave rushing out to ability_radius,
##                                mist
##   hit + wave time       splash up the nearest wall the wave reaches,
##                         which stays wet a while, then dries
##
## The wet ground is not drawn here: the ability's SpawnSurfaceEffect lays
## real Water (data/surfaces/water.tres) over its radius on the hit, with
## a front_seconds matched to the ring wave, so the puddle spreads behind
## the wave and is the one frost freezes and lightning charges.

const WaterFx := preload("res://scenes/vfx/water_orb/water_fx.gd")
const BALL_SHADER := preload("res://scenes/vfx/water_orb/water_ball.gdshader")
const MIST_SHADER := preload("res://scenes/vfx/water_orb/water_mist.gdshader")
const CONVERGE_SHADER := preload("res://scenes/vfx/water_orb/water_converge.gdshader")

const HEIGHT := 3.6          # orb centre above the target point
const FORM_TIME := 1.0
const RISE_TIME := 0.28      # anticipation: lifts, stalls, squashes
const RISE_H := 0.5
const DROP_V0 := 6.0         # m/s downward the instant it fires
const DROP_ACCEL := 120.0    # m/s^2: ~30 m/s by impact, ~0.2 s fall
const ORB_RADIUS := 0.65
const CRATER_TIME := 0.34    # orb flattens into a dished pool, then sinks away
const CROWN_TIME := 1.15
const WAVE_TIME := 1.0
const WAVE_GROW := 0.15      # time constant of the ring wave's spread
## The wall's wet patch: grows, holds, dries.
const WET_GROW := 0.9
const WET_HOLD := 3.0
const WET_DRY := 3.0
const WALL_PROBES := 16      # rays fanned out to find a wall for the splash
const WALL_PROBE_HEIGHT := 0.4

var _t := 0.0
var _started := false
var _origin: Vector3          # orb centre while it forms
var _target: Vector3          # point on the ground
var _end: Vector3             # orb centre at the moment of impact
var _drop_t := 0.0
var _hit_t := 0.0
var _impacted := false
var _wall_pt := Vector3.ZERO  # base of a wall the wave hits (ZERO = none)
var _wall_n := Vector3.ZERO
var _wall_t := 0.0
var _wall_done := false

var _orb: MeshInstance3D
var _orb_mat: ShaderMaterial
var _converge: GPUParticles3D
var _drips: GPUParticles3D
var _shed: GPUParticles3D
var _flash: GPUParticles3D
var _fired := false
var _plume: GPUParticles3D
var _spray: GPUParticles3D
var _globs: GPUParticles3D
var _ring_drops: GPUParticles3D
var _wall_spray: GPUParticles3D
var _mist: GPUParticles3D
var _mist_mat: ShaderMaterial
var _crown: MeshInstance3D
var _crown_mat: ShaderMaterial
var _wave: MeshInstance3D
var _wave_mat: ShaderMaterial
var _wet_wall: Decal
## How far the ring wave rushes out: the ability's AreaTargeting radius,
## which its Water surface covers too (SpawnParticleStep sets it; the lab
## passes it to cast()). One number, so the wave and the puddle agree.
var ability_radius := 3.0


## Seconds from cast to the orb touching the ground: the moment the
## ability's effects land (its cast_vfx DelayStep waits this long).
static func hit_time() -> float:
	var h := HEIGHT + RISE_H - ORB_RADIUS * 0.6
	return FORM_TIME + RISE_TIME + (-DROP_V0 + sqrt(DROP_V0 * DROP_V0 + 2.0 * DROP_ACCEL * h)) / DROP_ACCEL


## wall_point / wall_normal: base of a wall near the target that the wave
## should splash up (lab: the pillar face). Leave ZERO for open ground.
static func cast(parent: Node, target: Vector3,
		wall_point := Vector3.ZERO, wall_normal := Vector3.ZERO, radius := 3.0) -> Node3D:
	var o: Node3D = load("res://scenes/vfx/water_orb/water_orb.gd").new()
	o._started = true
	o.ability_radius = radius
	parent.add_child(o)
	o._setup(target, wall_point, wall_normal)
	return o


func _ready() -> void:
	if not _started:
		set_process(false)
		_start_at_own_position.call_deferred()


## Scene entry: the spawner has placed this node on the target by now.
func _start_at_own_position() -> void:
	if _started or not is_inside_tree():
		return
	_started = true
	var target := global_position
	var wall := _find_wall(target)
	_add_ground_collider(target)
	if not wall.is_empty():
		_add_wall_collider(wall[0], wall[1])
		_setup(target, wall[0], wall[1])
	else:
		_setup(target, Vector3.ZERO, Vector3.ZERO)
	set_process(true)


## The nearest wall face (base point, outward normal) the ring wave reaches,
## or [] on open ground. Units and loose props are not walls.
func _find_wall(target: Vector3) -> Array:
	var space := get_world_3d().direct_space_state
	var from := target + Vector3.UP * WALL_PROBE_HEIGHT
	var best: Array = []
	var best_d := INF
	for i in WALL_PROBES:
		var a := TAU * float(i) / float(WALL_PROBES)
		var to := from + Vector3(cos(a), 0.0, sin(a)) * ability_radius * 0.95
		var q := PhysicsRayQueryParameters3D.create(from, to, 1)
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			continue
		if hit.collider is CharacterBody3D or hit.collider is RigidBody3D:
			continue
		var n: Vector3 = hit.normal
		if absf(n.y) > 0.5:
			continue
		var d := from.distance_to(hit.position)
		if d < best_d:
			best_d = d
			n.y = 0.0
			best = [Vector3(hit.position.x, target.y, hit.position.z), n.normalized()]
	return best


## Drops come to rest on GPUParticlesCollision nodes, not on physics: a
## slab whose top is the target's ground height (as the lab's ground).
func _add_ground_collider(target: Vector3) -> void:
	var c := GPUParticlesCollisionBox3D.new()
	c.size = Vector3(ability_radius * 4.0, 2.0, ability_radius * 4.0)
	add_child(c)
	c.global_position = target + Vector3.DOWN * 1.0


## A slab behind the wall face so the wall splash's drops run down it.
func _add_wall_collider(point: Vector3, normal: Vector3) -> void:
	var c := GPUParticlesCollisionBox3D.new()
	c.size = Vector3(4.0, 4.0, 1.0)
	add_child(c)
	var z := normal
	var x := Vector3.UP.cross(z).normalized()
	c.global_basis = Basis(x, Vector3.UP, z)
	c.global_position = point - normal * 0.5 + Vector3.UP * 2.0


func _setup(target: Vector3, wall_point: Vector3, wall_normal: Vector3) -> void:
	_target = target
	_origin = target + Vector3.UP * HEIGHT
	_end = target + Vector3.UP * ORB_RADIUS * 0.6
	_drop_t = FORM_TIME + RISE_TIME
	_hit_t = hit_time()
	if wall_normal != Vector3.ZERO:
		_wall_pt = wall_point
		_wall_n = wall_normal.normalized()
		# when the ring wave's front reaches the wall
		var d := Vector2(wall_point.x - target.x, wall_point.z - target.z).length()
		var k := clampf(d / (ability_radius * 0.95), 0.0, 0.95)
		_wall_t = -WAVE_GROW * log(1.0 - k)
	_build()
	_update(0.0)


# ------------------------------------------------------------------ build

func _build() -> void:
	WaterFx._ensure_shared()
	var seed := randf() * 10.0
	# orb
	_orb = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.5
	sm.height = 1.0
	sm.radial_segments = 64
	sm.rings = 32
	_orb.mesh = sm
	_orb_mat = ShaderMaterial.new()
	_orb_mat.shader = BALL_SHADER
	_orb_mat.set_shader_parameter("seed", seed)
	_orb_mat.set_shader_parameter("swirl", 2.2)
	_orb_mat.set_shader_parameter("caustic", 0.22)
	_orb_mat.set_shader_parameter("flow_speed", 2.4)
	_orb_mat.set_shader_parameter("refract_strength", 0.1)
	_orb_mat.set_shader_parameter("wobble_freq", 1.8)
	_orb_mat.set_shader_parameter("spark", 0.6)
	_orb.material_override = _orb_mat
	_orb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(_orb)

	# FORM: streaks and droplets converging from every direction
	var cm := ShaderMaterial.new()
	cm.shader = CONVERGE_SHADER
	cm.set_shader_parameter("seed", seed)
	cm.set_shader_parameter("orb_radius", ORB_RADIUS)
	cm.set_shader_parameter("size_min", 0.7)
	cm.set_shader_parameter("size_max", 1.3)
	cm.set_shader_parameter("seg_back", 0.12)
	cm.set_shader_parameter("chain", 7)
	cm.set_shader_parameter("opacity", 0.85)
	_converge = GPUParticles3D.new()
	_converge.process_material = cm
	_converge.draw_pass_1 = WaterFx._stream_mesh
	var cmat: ShaderMaterial = WaterFx._stream_mesh.material.duplicate()
	cmat.set_shader_parameter("tint", Color(0.78, 0.93, 1.0))
	cmat.set_shader_parameter("sky_col", Color(0.86, 0.94, 1.0))
	cmat.set_shader_parameter("edge_fres", 0.55)
	cmat.set_shader_parameter("refract_strength", 0.3)
	cmat.set_shader_parameter("spec_wide", 0.9)
	_converge.material_override = cmat
	_converge.amount = 1400
	_converge.lifetime = 0.5
	_converge.emitting = false
	_converge.local_coords = false
	_converge.fixed_fps = 60
	_converge.interpolate = true
	_converge.visibility_aabb = AABB(Vector3(-5, -5, -5), Vector3(10, 10, 10))
	_converge.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_converge)
	_converge.global_position = _origin
	_converge.emitting = true

	# HANG/SLAM: heavy drips shed from the underside
	var pm := _drop_pm()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE_SURFACE
	pm.emission_sphere_radius = ORB_RADIUS * 0.85
	pm.direction = Vector3(0, -1, 0)
	pm.spread = 40.0
	pm.initial_velocity_min = 0.2
	pm.initial_velocity_max = 1.0
	pm.inherit_velocity_ratio = 0.6
	pm.gravity = Vector3(0, -9.8, 0)
	pm.scale_min = 0.8
	pm.scale_max = 1.6
	pm.scale_curve = WaterFx._curve_tex([Vector2(0, 0.6), Vector2(0.2, 1.0), Vector2(1.0, 0.5)])
	pm.color_ramp = WaterFx._alpha_ramp([0.0, 0.8, 1.0], [1.0, 1.0, 0.0])
	pm.collision_mode = ParticleProcessMaterial.COLLISION_RIGID
	pm.collision_bounce = 0.0
	pm.collision_friction = 0.3
	pm.collision_use_scale = true
	_speed_stretch(pm, 1.0, 9.0, 2.2)
	_drips = _emitter(pm, 40, 0.9, false, 0.0)
	_drips.randomness = 0.8

	# FIRE: drops left hanging behind as the orb is thrown down
	pm = _drop_pm()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE_SURFACE
	pm.emission_sphere_radius = ORB_RADIUS * 0.8
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 35.0
	pm.initial_velocity_min = 1.0
	pm.initial_velocity_max = 4.0
	pm.gravity = Vector3(0, -9.8, 0)
	pm.scale_min = 0.8
	pm.scale_max = 2.0
	pm.scale_curve = WaterFx._curve_tex([Vector2(0, 1.0), Vector2(1.0, 0.4)])
	pm.color_ramp = WaterFx._alpha_ramp([0.0, 0.7, 1.0], [1.0, 1.0, 0.0])
	pm.lifetime_randomness = 0.3
	_speed_stretch(pm, 0.5, 5.0, 2.0)
	_shed = _emitter(pm, 60, 0.8, true, 1.0)

	# DELUGE: contact flash, a dense very fast burst, some very high
	pm = _drop_pm()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.7
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 80.0
	pm.initial_velocity_min = 7.0
	pm.initial_velocity_max = 21.0
	pm.gravity = Vector3(0, -9.8, 0)
	pm.damping_min = 1.0
	pm.damping_max = 3.0
	pm.scale_min = 0.4
	pm.scale_max = 1.2
	pm.scale_curve = WaterFx._curve_tex([Vector2(0, 1.0), Vector2(0.6, 0.8), Vector2(1.0, 0.2)])
	pm.color_ramp = WaterFx._alpha_ramp([0.0, 0.6, 1.0], [1.0, 1.0, 0.0])
	pm.color = Color(1, 0.8, 1, 1)    # lightly aerated
	pm.lifetime_randomness = 0.5
	pm.collision_mode = ParticleProcessMaterial.COLLISION_RIGID
	pm.collision_bounce = 0.1
	pm.collision_friction = 0.2
	pm.collision_use_scale = true
	_speed_stretch(pm, 1.0, 18.0, 5.0)
	_flash = _emitter(pm, 700, 1.5, true, 1.0)

	# DELUGE: central plume of big drops thrown straight up
	pm = _drop_pm()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.35
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 18.0
	pm.initial_velocity_min = 6.0
	pm.initial_velocity_max = 14.0
	pm.gravity = Vector3(0, -9.8, 0)
	pm.scale_min = 0.9
	pm.scale_max = 2.0
	pm.scale_curve = WaterFx._curve_tex([Vector2(0, 1.0), Vector2(0.8, 0.85), Vector2(1.0, 0.3)])
	pm.color_ramp = WaterFx._alpha_ramp([0.0, 0.85, 1.0], [1.0, 1.0, 0.0])
	pm.lifetime_randomness = 0.3
	pm.collision_mode = ParticleProcessMaterial.COLLISION_RIGID
	pm.collision_friction = 0.3
	pm.collision_use_scale = true
	_speed_stretch(pm, 0.5, 8.0, 3.0)
	_plume = _emitter(pm, 220, 2.4, true, 0.9)

	# DELUGE: heavy spray in every upward direction
	pm = _drop_pm()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.5
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 75.0
	pm.initial_velocity_min = 4.0
	pm.initial_velocity_max = 14.0
	pm.gravity = Vector3(0, -9.8, 0)
	pm.damping_min = 0.5
	pm.damping_max = 1.5
	pm.scale_min = 0.4
	pm.scale_max = 1.3
	pm.scale_curve = WaterFx._curve_tex([Vector2(0, 1.0), Vector2(0.7, 0.8), Vector2(1.0, 0.2)])
	pm.color_ramp = WaterFx._alpha_ramp([0.0, 0.75, 1.0], [1.0, 1.0, 0.0])
	pm.lifetime_randomness = 0.4
	pm.collision_mode = ParticleProcessMaterial.COLLISION_RIGID
	pm.collision_bounce = 0.1
	pm.collision_friction = 0.2
	pm.collision_use_scale = true
	_speed_stretch(pm, 0.5, 9.0, 3.4)
	_spray = _emitter(pm, 1400, 2.0, true, 1.0)

	# DELUGE: big globs
	pm = _drop_pm()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.5
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 78.0
	pm.initial_velocity_min = 4.0
	pm.initial_velocity_max = 10.0
	pm.gravity = Vector3(0, -9.8, 0)
	pm.scale_min = 2.2
	pm.scale_max = 4.2
	pm.scale_curve = WaterFx._curve_tex([Vector2(0, 1.0), Vector2(0.8, 0.85), Vector2(1.0, 0.3)])
	pm.color_ramp = WaterFx._alpha_ramp([0.0, 0.8, 1.0], [1.0, 1.0, 0.0])
	pm.lifetime_randomness = 0.3
	pm.collision_mode = ParticleProcessMaterial.COLLISION_RIGID
	pm.collision_friction = 0.3
	pm.collision_use_scale = true
	_speed_stretch(pm, 0.5, 6.0, 2.0)
	_globs = _emitter(pm, 90, 2.0, true, 1.0)

	# DELUGE: low drops riding the ring wave outward along the ground
	pm = _drop_pm()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	pm.emission_ring_axis = Vector3(0, 1, 0)
	pm.emission_ring_radius = 0.7
	pm.emission_ring_inner_radius = 0.4
	pm.emission_ring_height = 0.1
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 20.0
	pm.initial_velocity_min = 1.0
	pm.initial_velocity_max = 3.0
	pm.radial_velocity_min = 9.0
	pm.radial_velocity_max = 18.0
	pm.damping_min = 3.0
	pm.damping_max = 6.0
	pm.gravity = Vector3(0, -9.8, 0)
	pm.scale_min = 0.5
	pm.scale_max = 1.2
	pm.scale_curve = WaterFx._curve_tex([Vector2(0, 1.0), Vector2(1.0, 0.3)])
	pm.color_ramp = WaterFx._alpha_ramp([0.0, 0.7, 1.0], [1.0, 0.9, 0.0])
	pm.lifetime_randomness = 0.3
	pm.collision_mode = ParticleProcessMaterial.COLLISION_RIGID
	pm.collision_bounce = 0.05
	pm.collision_friction = 0.1
	pm.collision_use_scale = true
	_speed_stretch(pm, 0.5, 10.0, 3.0)
	_ring_drops = _emitter(pm, 1100, 0.9, true, 0.95)

	# WALL: the wave slams into a wall and sheets up it
	pm = _drop_pm()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(0.8, 0.15, 0.1)
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 28.0
	pm.initial_velocity_min = 7.0
	pm.initial_velocity_max = 15.0
	pm.gravity = Vector3(0, -9.8, 0)
	pm.scale_min = 0.5
	pm.scale_max = 2.4
	pm.scale_curve = WaterFx._curve_tex([Vector2(0, 1.0), Vector2(0.8, 0.8), Vector2(1.0, 0.2)])
	pm.color_ramp = WaterFx._alpha_ramp([0.0, 0.75, 1.0], [1.0, 1.0, 0.0])
	pm.lifetime_randomness = 0.4
	pm.collision_mode = ParticleProcessMaterial.COLLISION_RIGID
	pm.collision_friction = 0.15
	pm.collision_use_scale = true
	_speed_stretch(pm, 0.5, 12.0, 3.5)
	_wall_spray = _emitter(pm, 1000, 1.6, true, 0.9)

	# mist
	var mpm := ParticleProcessMaterial.new()
	mpm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	mpm.emission_ring_axis = Vector3(0, 1, 0)
	mpm.emission_ring_radius = 0.9
	mpm.emission_ring_inner_radius = 0.0
	mpm.emission_ring_height = 0.3
	mpm.direction = Vector3(0, 1, 0)
	mpm.spread = 80.0
	mpm.initial_velocity_min = 0.5
	mpm.initial_velocity_max = 2.0
	mpm.radial_velocity_min = 1.0
	mpm.radial_velocity_max = 3.0
	mpm.damping_min = 1.5
	mpm.damping_max = 2.5
	mpm.gravity = Vector3(0, -0.3, 0)
	mpm.scale_min = 1.2
	mpm.scale_max = 2.0
	mpm.scale_curve = WaterFx._curve_tex([Vector2(0, 0.5), Vector2(1.0, 1.6)])
	mpm.color_ramp = WaterFx._alpha_ramp([0.0, 0.08, 0.4, 1.0], [0.0, 1.0, 0.5, 0.0])
	mpm.lifetime_randomness = 0.35
	_mist = GPUParticles3D.new()
	_mist.process_material = mpm
	var q := QuadMesh.new()
	var mmat := ShaderMaterial.new()
	mmat.shader = MIST_SHADER
	q.material = mmat
	_mist_mat = mmat
	_mist.draw_pass_1 = q
	_mist.amount = 16
	_mist.lifetime = 1.1
	_mist.one_shot = true
	_mist.explosiveness = 0.9
	_mist.emitting = false
	_mist.local_coords = false
	_mist.visibility_aabb = AABB(Vector3(-10, -10, -10), Vector3(20, 20, 20))
	_mist.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mist)

	# big crown and the low rushing ring wave (both the bolt's crown sheet)
	_crown_mat = _sheet_mat(seed, 4.2, 2.7, 1.1, 0.14, 1.0, 0.03, 19.0, 0.74)
	_crown = _sheet_node(_crown_mat)
	_crown_mat.set_shader_parameter("lobe_amp", 1.15)
	_wave_mat = _sheet_mat(seed + 5.0, ability_radius / 0.45, 0.8, 0.55, 0.08, 0.15, WAVE_GROW, 44.0, 0.68)
	_wave_mat.set_shader_parameter("lobe_amp", 0.8)
	_wave = _sheet_node(_wave_mat)
	_crown_mat.set_shader_parameter("tear", 1.0)
	_wave_mat.set_shader_parameter("tear", 0.7)

	# AFTER: a wet patch up the wall the wave hit (the ground's water is
	# the real surface, see the header)
	_wet_wall = Decal.new()
	_wet_wall.texture_albedo = WaterFx._wet_wall_tex[0]
	_wet_wall.texture_orm = WaterFx._wet_wall_tex[1]
	_wet_wall.texture_normal = WaterFx._wet_wall_tex[3]
	_wet_wall.albedo_mix = 0.4
	_wet_wall.normal_fade = 0.4
	_wet_wall.visible = false
	_wet_wall.cull_mask &= ~(1 << (Unit.RENDER_LAYER - 1))
	add_child(_wet_wall)
	if _wall_n != Vector3.ZERO:
		# project into the wall; texture +Z (v) runs down it
		var y := _wall_n
		var x := y.cross(Vector3.DOWN).normalized()
		var z := x.cross(y).normalized()
		_wet_wall.global_basis = Basis(x, y, z)
		_wet_wall.global_position = _wall_pt + Vector3.UP * 0.55


func _emitter(pm: ParticleProcessMaterial, amount: int, life: float, one_shot: bool, explo: float) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.process_material = pm
	p.draw_pass_1 = WaterFx._drop_mesh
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
	add_child(p)
	return p


func _drop_pm() -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	pm.particle_flag_align_y = true
	pm.color = Color(1, 1, 1, 1)
	return pm


## Speed stretch along velocity (align_y), as in the bolt.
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


func _sheet_mat(seed: float, r1: float, h: float, flare: float, lip: float, droop: float,
		grow: float, fingers: float, rim_v: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = WaterFx.SHEET_SHADER
	m.set_shader_parameter("seed", seed)
	m.set_shader_parameter("radius1", r1)
	m.set_shader_parameter("height", h)
	m.set_shader_parameter("flare", flare)
	m.set_shader_parameter("lip", lip)
	m.set_shader_parameter("droop", droop)
	m.set_shader_parameter("grow_time", grow)
	m.set_shader_parameter("fingers", fingers)
	m.set_shader_parameter("rim_v", rim_v)
	m.set_shader_parameter("down_local", Vector3.DOWN)
	return m


func _sheet_node(mat: ShaderMaterial) -> MeshInstance3D:
	var c := MeshInstance3D.new()
	c.mesh = WaterFx._crown_mesh
	c.material_override = mat
	c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	c.extra_cull_margin = 4.0
	c.visible = false
	add_child(c)
	c.global_position = _target + Vector3(0, 0.01, 0)
	return c


# ------------------------------------------------------------------ timeline

func _process(delta: float) -> void:
	_t += delta
	_update(_t)
	if _t > _hit_t + _linger():
		queue_free()


## Seconds after the hit until nothing of this is left to show: the
## crown, wave and mist, or the wall's wet patch drying.
func _linger() -> float:
	if _wall_n != Vector3.ZERO:
		return _wall_t + 0.05 + WET_GROW + WET_HOLD + WET_DRY + 0.2
	return maxf(CROWN_TIME, WAVE_TIME) + 1.5


func _update(t: float) -> void:
	if t < _hit_t:
		var form := clampf(t / FORM_TIME, 0.0, 1.0)
		var pos := _origin
		var sy := 1.0
		var sxz := 1.0
		var stretch := 0.0
		if t < FORM_TIME:
			# swells and churns as the water arrives
			var grow := smoothstep(0.0, 1.0, form)
			var churn := 0.04 * sin(t * 13.0) * sin(form * PI)
			sxz = (0.1 + 0.9 * grow) * (1.0 + churn)
			sy = (0.1 + 0.9 * grow) * (1.0 - churn)
		elif t < _drop_t:
			# anticipation: lifts (ease-out), stalls and squashes at the top
			var u := (t - FORM_TIME) / RISE_TIME
			var lift := 1.0 - pow(1.0 - clampf(u / 0.8, 0.0, 1.0), 3.0)
			pos = _origin + Vector3.UP * RISE_H * lift
			var sq := smoothstep(0.45, 1.0, u)
			sy = 1.0 + 0.06 * sin(clampf(u / 0.45, 0.0, 1.0) * PI) - 0.2 * sq
			sxz = 1.0 / sqrt(maxf(sy, 0.5))
		else:
			if not _fired:
				_fired = true
				_shed.global_transform = Transform3D(Basis(), pos + Vector3.UP * RISE_H)
				_shed.restart()
			var td := t - _drop_t
			pos = _origin + Vector3.UP * RISE_H + Vector3.DOWN * (DROP_V0 * td + 0.5 * DROP_ACCEL * td * td)
			var v := DROP_V0 + DROP_ACCEL * td
			var st := clampf(v / 30.0, 0.0, 1.0)
			sy = 1.0 + 0.5 * st
			sxz = 1.0 / sqrt(1.0 + 0.9 * st)
			stretch = 0.4 * st
		var s := ORB_RADIUS * 2.0
		_orb.visible = form > 0.04
		# ball tail grows along local +Z: point +Z up so it trails the drop
		var b := Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0))
		_orb.global_transform = Transform3D(b * Basis.from_scale(Vector3(s * sxz, s * sxz, s * sy)), pos)
		_orb_mat.set_shader_parameter("stretch", stretch)
		_orb_mat.set_shader_parameter("merge_bump", 0.22 * sin(clampf(form, 0.0, 1.0) * PI * 0.92) if t < FORM_TIME else 0.0)
		_orb_mat.set_shader_parameter("dip", 0.0)
		_orb_mat.set_shader_parameter("wobble", lerpf(0.12, 0.05, form))
		_orb_mat.set_shader_parameter("wobble_lo", lerpf(0.3, 0.12, form))
		_converge.emitting = t < FORM_TIME - _converge.lifetime * 0.5
		_drips.emitting = t > FORM_TIME * 0.7 and t < _drop_t
		_drips.global_transform = Transform3D(Basis(), pos)
	else:
		if not _impacted:
			_impact()
		# crater: the orb pancakes into a dished pool in ~50 ms, the centre
		# punches down, then the pool sinks and fades as the crown takes it
		var ca := t - _hit_t
		var k := 1.0 - pow(1.0 - clampf(ca / 0.05, 0.0, 1.0), 2.0)
		var sink := smoothstep(0.16, CRATER_TIME, ca)
		var s := ORB_RADIUS * 2.0
		_orb.visible = ca < CRATER_TIME
		_orb.global_transform = Transform3D(Basis.from_scale(Vector3(
				s * (1.0 + 1.9 * k), s * (1.0 - 0.8 * k) * (1.0 - 0.6 * sink), s * (1.0 + 1.9 * k))),
				_target + Vector3.UP * (ORB_RADIUS * (1.0 - 0.8 * k) * 0.55 * (1.0 - sink) + 0.02))
		_orb_mat.set_shader_parameter("stretch", 0.0)
		_orb_mat.set_shader_parameter("merge_bump", 0.0)
		_orb_mat.set_shader_parameter("dip", 0.55 * smoothstep(0.02, 0.1, ca))
		_orb_mat.set_shader_parameter("fade", 1.0 - sink)
		_drips.emitting = false
		_converge.emitting = false
		var age := t - _hit_t
		if _wall_n != Vector3.ZERO and not _wall_done and age >= _wall_t:
			_wall_done = true
			var y := (_wall_n * 0.6 + Vector3.UP).normalized()
			var b := WaterFx._basis_y(y)
			_wall_spray.global_transform = Transform3D(b, _wall_pt + _wall_n * 0.15 + Vector3.UP * 0.1)
			_wall_spray.restart()
		_update_sheet(_crown, _crown_mat, age, CROWN_TIME)
		_update_sheet(_wave, _wave_mat, age, WAVE_TIME)
		if _wall_n != Vector3.ZERO:
			_update_wet_wall(age - _wall_t - 0.05)


func _impact() -> void:
	_impacted = true
	var b := Basis()
	var p := _target
	_flash.global_transform = Transform3D(b, p + Vector3.UP * 0.2)
	_flash.restart()
	_plume.global_transform = Transform3D(b, p + Vector3.UP * 0.3)
	_plume.restart()
	_spray.global_transform = Transform3D(b, p + Vector3.UP * 0.25)
	_spray.restart()
	_globs.global_transform = Transform3D(b, p + Vector3.UP * 0.3)
	_globs.restart()
	_ring_drops.global_transform = Transform3D(b, p + Vector3.UP * 0.08)
	_ring_drops.restart()
	_mist.global_transform = Transform3D(b, p + Vector3.UP * 0.3)
	_mist.restart()
	# The ground layers stop where the water this spell laid stops (walls,
	# ledges), not at the ability's circle; the splash in the air doesn't.
	var drops_mat: ShaderMaterial = WaterFx._drop_mat.duplicate()
	_ring_drops.material_override = drops_mat
	GroundOutline.follow(self, p, [_wave_mat, drops_mat, _mist_mat])


func _update_sheet(node: MeshInstance3D, mat: ShaderMaterial, age: float, life: float) -> void:
	var p := age / life
	node.visible = p > 0.0 and p < 1.0
	if node.visible:
		mat.set_shader_parameter("prog", p)
		mat.set_shader_parameter("age", age)
		mat.set_shader_parameter("fade", 1.0 - smoothstep(0.65, 1.0, p))


func _update_wet_wall(tw: float) -> void:
	_wet_wall.visible = tw > 0.0
	if not _wet_wall.visible:
		return
	var g := 1.0 - pow(1.0 - clampf(tw / 0.5, 0.0, 1.0), 2.0)
	_wet_wall.size = Vector3(1.3, 0.5, 1.3 * (0.3 + 0.7 * g))
	var dry := clampf((tw - WET_GROW - WET_HOLD) / WET_DRY, 0.0, 1.0)
	_wet_wall.modulate = Color(1, 1, 1, 1.0 - dry)
