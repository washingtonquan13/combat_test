## Twilight Order Sorcerer (PoE2 Act 4) holy fire beam: 1:1 port of the
## .pet emitters, .trl trail and .ao timelines (data in
## D:\poe2_study\notes\holy_beam_emitters.md). Materials come from
## BeamMats.make(); particle motion from beam_process.gdshader.
##
## play(origin, target): origin = caster hand (world), target = beam end.
## Timeline (PoE .ao, stand-in durations marked NOT IN SOURCE):
##   0.0        charge.ao "once": base_start.pet on (root, aux_up), ends 0.7
##              stafffx.epk: staffheat on the staff
##   CHARGE     holy_firebeam.ao "start": base_start.pet on (root, aux_front), 0 - 0.7
##              holy_firebeam_02.ao "beam" loop: beam_loop.pet on (root, aux_beam_end),
##              beam_hit.pet on aux_beam_end
##              impact.ao "loop": impact.pet on (root, aux_up) at the target
##   CHARGE+0.7 holy_firebeam.ao "idle" loop: base_loop.pet + holy_firebeam.trl
##   CHARGE+BEAM  stop(): every looping pet stops emitting
class_name SorcererBeam
extends Node3D

const PROCESS := preload("res://tools/holy_lab/sorcerer_beam/beam_process.gdshader")
# preload, not class_name: new class_names are unresolved in headless runs.
const BeamMesh := preload("res://tools/holy_lab/sorcerer_beam/beam_mesh.gd")
const BeamMats := preload("res://tools/holy_lab/sorcerer_beam/materials.gd")
const SirenPost := preload("res://tools/water_lab/siren_orb/siren_post.gd")

# NOT IN SOURCE: charge length comes from the skill's cast time; PoE's
# charge.ao "once" event ends at 0.7 s, used here as the cast time too.
const CHARGE := 0.7
# PoE: holy_firebeam.ao "start" animation (base_start 0 - 0.7).
const START_LEN := 0.7
# NOT IN SOURCE: channel length (skill data); stand-in.
const BEAM := 3.0

# PoE: default particle mass = water sphere of the ObjectPreset size
# (100 cm) at scale 1: 4/3 pi 50^3 * 0.997 g.
const DEFAULT_MASS := 4.18879 * 125000.0 * 0.997

# ---------------------------------------------------------------- rigs (PoE cm, static)
# PoE: holy_firebeam.ast aux_front (0,-400,0); charge/impact .ast aux_up
# (0,0,-50); holy_firebeam_02.ast aux_beam_end (0,-750,0) default, here
# moved to the target (NOT IN SOURCE: the skill places it).
const AUX_FRONT := Vector3(0, -400, 0)
const AUX_UP := Vector3(0, 0, -50)

# Curve keys: [t, v, type]; type 0 Linear, 1 Flat, 2 Smooth.
# INFERRED: "CustomSmooth" keys = Smooth.
const L := 0
const F := 1
const S := 2

# ---------------------------------------------------------------- emitters
# Fields (PoE units: cm, cm/s, g, rad, s). Absent = engine default.
#   mat / passes   render .mat basename(s) for BeamMats.make()
#   mesh           beam_mesh.gd name, "" = sprite quad
#   count | pps    fixed count / particles per second (pps_var: PPS variance)
#   life [min,max] particle_duration; span = emitter_duration; cont = is_continuous
#   burst 0..1     emit_burst / 100; delay = interval start
#   group          particles per emission (grouped emitters)
#   shape          0 bone point, 1 sphere, 2 circle, 3 bone line, 4 between bones
#   es / es_var    Emit Scale curve over the emitter phase, legacy variance
#   ls / ls_range  render Scale / Scale_OverLife: range x curve(life phase)
#   a / rgb        render Colour / LifetimeData curves over life
const BASE_START := [
	{ # E0 PoE: ribbons_charge_update / ribbons_charge_render, slicehelix
		"mat": "ribbons_charge_render", "mesh": "slicehelix",
		"count": 16, "life": [0.399, 0.401], "span": 0.9,
		"ol": {"rot_min": Vector3(-PI, -PI, -PI), "rot_max": Vector3(PI, PI, PI)},
		"es": [[0, 0.7, L], [1, 0.7, L]], "es_var": 0.2,
		"a": [[0, 1, L], [1, 0, L]],
	},
	{ # E1 PoE: sparks_charge_update / sparks_render (A dir)
		"mat": "art_sparks_render", "mesh": "",
		"count": 30, "life": [0.25, 0.25], "span": 1.0,
		"shape": 1, "radius": 150.0, "filled": 0.4525,
		"es": [[0, 0.3, L], [1, 0.3, L]], "es_var": 0.05,
		# PoE Magnetism; mass = default water sphere x scale^3 (~14 kg at 0.3).
		"magnet": {"s": 1000.0, "fd": 300.0, "falloff": 1.0},
		"a": [[0, 0, L], [0.07888, 1, L], [1, 0, L]],
		"vs": {"x": Vector2(0.6, 0.6), "y": Vector2(5, 3), "z": Vector2(1, 1), "vel": Vector2(200, 0),
			"damp": [[0, 1, L], [1, 0, L]]},
		"face_vel": true,
	},
]

const BASE_LOOP := [
	{ # E0 PoE: main_beam_update / main_beam_render, lightbeamcenter
		"mat": "main_beam_render", "mesh": "lightbeamcenter",
		"count": 3, "life": [0.0, 1.0], "span": 1.0, "burst": 1.0,
		"infinite": true, "usod": 2.0,
		# PoE: render LifetimeData "Lifetime Control" A curve.
		"a": [[0, 0, L], [0.2432, 1, L], [0.7814, 1, L], [1, 0, L]],
	},
	{ # E1 PoE: distortion_update / distortion_render
		"mat": "distortion_render", "mesh": "",
		"count": 24, "life": [0.75, 0.75], "span": 1.0, "cont": true,
		"es": [[0, 3.721, S], [0.1697, 8.681, S], [1, 2.401, S]],
		"rot_random": true,
		"ol": {"off_min": Vector3(10, 0, 0), "off_max": Vector3(10, 0, 0),
			"rot_min": Vector3(0, -PI, 0), "rot_max": Vector3(0, PI, 0), "rotate": true},
		"vl": [[0, -1500, L], [1, -0.0001221, L]],
		"a": [[0, 0, L], [0.2145, 0.09271, S], [1, 0, L]],
	},
	{ # E2 PoE: glow_update / glow_render (A dir)
		"mat": "art_glow_render", "mesh": "",
		"count": 6, "life": [0.05, 0.25], "span": 1.0, "cont": true,
		"es": [[0, 0, L], [0.5, 25, S], [1, 0, L]], "es_var": 5.0,
		"rot_random": true,
	},
	{ # E3 PoE: sparks_forward_update / sparks_render (A dir)
		"mat": "art_sparks_render", "mesh": "",
		"count": 10, "life": [0.5, 0.5], "span": 1.0, "cont": true,
		"ol": {"off_min": Vector3(5, 0, 0), "off_max": Vector3(11, 0, 0),
			"rot_min": Vector3(0, -PI, 0), "rot_max": Vector3(0, PI, 0), "rotate": true},
		"es": [[0, 0.2861, L], [1, 0.2861, L]], "es_var": 0.05,
		"vl": [[0, -1400, L], [1, -1400, L]],
		"air": true, "mass": 30.0,
		"a": [[0, 0, L], [0.07888, 1, L], [1, 0, L]],
		"vs": {"x": Vector2(0.6, 0.6), "y": Vector2(5, 3), "z": Vector2(1, 1), "vel": Vector2(200, 0),
			"damp": [[0, 1, L], [1, 0, L]]},
		"face_vel": true,
	},
	{ # E4 PoE: sparks_spread_update / sparks_render (A dir)
		"mat": "art_sparks_render", "mesh": "",
		"count": 40, "life": [0.15, 0.35], "span": 1.0, "cont": true,
		"vel_random": Vector2(676.5, 210.0),
		"es": [[0, 0.1657, L], [1, 0.1657, L]], "es_var": 0.12,
		"air": true, "mass": 3.653,
		"turb": {"freq": Vector2(16, 16), "scroll": Vector3(0, 0, 2), "vel": Vector2(900, 1500),
			"group": [[0, 0.4314, L], [0.1051, 1, F], [1, 1, S]]},
		"a": [[0, 0, L], [0.07888, 1, L], [1, 0, L]],
		"vs": {"x": Vector2(0.6, 0.6), "y": Vector2(5, 3), "z": Vector2(1, 1), "vel": Vector2(200, 0),
			"damp": [[0, 1, L], [1, 0, L]]},
		"face_vel": true,
	},
	{ # E5 PoE: descry_circle_update / descry_circle_render (A dir), halfsphereTD
		"mat": "art_descry_circle_render", "mesh": "halfsphere",
		"count": 1, "life": [2.0, 2.0], "span": 1.0, "cont": true, "burst": 1.0,
		"usod": 5.0, "infinite": true,
		"emit_xyz": Vector3(0.5, 0.2, 0.5),
		# PoE RotationOverTime_Override axis (0,-1,0); INFERRED 2 rad/s.
		"rot_axis": Vector3(0, -1, 0), "rot_speed": 2.0,
		"a": [[0, 0, L], [0.15, 1, F], [0.5, 1, F], [1, 0, L]],
	},
	{ # E6 PoE: imp_sparks_update / imp_sparks_render (Old_Camera_Velocity)
		"mat": "imp_sparks_render", "mesh": "",
		"pps": 19.333, "life": [0.0, 0.6], "span": 1.0,
		"shape": 2, "radius": 3.07, "filled": 1.0,
		"eo_rot": Vector3(-PI / 2, 0, 0),
		"vw": [[0, -1500, L], [1, -544.1, L]], "vw_var": 200.3,
		"ls_range": Vector2(2.01 - 0.66, 2.01 + 0.66),
		"ls": [[0, 0.005098, L], [0.2074, 0, L], [0.3884, 0.08824, F], [1, 0.005098, L]],
		"vs": {"x": Vector2(1, 1), "y": Vector2(100, 0.5), "z": Vector2(1, 1), "vel": Vector2(500, 0),
			"damp": [[0, 1.18, L], [0.07959, 1.18, F], [1, 0, L]], "var": 0.09},
		"face_vel": true,
	},
	{ # E7 PoE: sphere_distortion_update / sphere_distortion_render, mid_sphere_td
		"mat": "sphere_distortion_render", "mesh": "mid_sphere",
		"pps": 10.0, "life": [0.4, 0.4], "span": 1.0,
		"ls_range": Vector2(0.6344, 0.6344),
		"ls": [[0, 1, L], [0.3219, 1, F], [1, 0, F]],
		"a": [[0, 1, L], [1, 0, S]],
	},
	{ # E8 PoE: pinch_cone_update / pinch_cone_render, cone_lod1
		"mat": "pinch_cone_render", "mesh": "cone",
		"count": 1, "life": [1.0, 1.0], "span": 1.0, "cont": true, "burst": 1.0,
		"usod": 5.0,
		"eo_off": Vector3(0, -15, 0), "eo_rot": Vector3(0, 0, PI / 2),
	},
	{ # E9 PoE: flames_update / flames_render
		"mat": "flames_render", "mesh": "",
		"pps": 77.333, "life": [0.5, 1.5], "span": 1.0, "cont": true,
		"shape": 3,
		"es": [[0, 0, S], [1, 3.881, S]],
		"rot_random": true,
		# INFERRED: VelocityLocal Y treated as an emit velocity.
		"vl": [[0, -6.104e-5, L], [1, -6.104e-5, L]],
		"ol": {"off_min": Vector3(4, 0, 0), "off_max": Vector3(4, 0, 0),
			"rot_min": Vector3(0, -PI, 0), "rot_max": Vector3(0, PI, 0), "rotate": true},
		"usod": 4.0,
		"a": [[0, 0, L], [0.1528, 1, S], [1, 0, L]],
	},
	{ # E10 PoE: ball_explosion_update / ball_explosion_render, mid_sphere_nds
		"mat": "ball_explosion_render", "mesh": "mid_sphere",
		"pps": 8.7333, "life": [0.37, 0.47], "span": 0.01, "cont": true,
		"ls_range": Vector2(0.15, 0.15),
		"ls": [[0, 0.5502, L], [0.2047, 1.113, S], [1, 1.247, F]],
		"ro": Vector3(0, 1, 0),
	},
	{ # E11 PoE: pinch_air_update / pinch_air_render, cone_lod1
		"mat": "pinch_air_render", "mesh": "cone",
		"count": 1, "life": [1.0, 1.0], "span": 1.0, "cont": true, "burst": 1.0,
		"usod": 5.0,
		"eo_off": Vector3(0, -40, 0), "eo_rot": Vector3(0, 0, PI / 2),
	},
]

const BEAM_LOOP := [
	{ # E0 PoE: Loop_Ribbons, 4 render passes, 32 per group between bones
		"passes": ["holy_ribbons_r", "holy_ribbons_r1", "holy_ribbons_r2", "holy_ribbons_r3"],
		"mesh": "",
		# PoE: PPS curve 3 -> 2.96; INFERRED: curve mean 2.98 as the rate.
		"pps": 2.98, "life": [0.9375, 1.0625], "span": 0.35, "cont": true,
		"group": 32, "delay": 0.075, "shape": 4,
		"usod": 100.0,
		# PoE: CustomWindTurbulence present but no Air behaviour -> no effect.
	},
	{ # E1 PoE: ribbons_update / ribbons_render, slicehelix
		"mat": "ribbons_render", "mesh": "slicehelix",
		"count": 6, "life": [0.8, 0.8], "span": 1.0, "cont": true,
		"a": [[0, 1, L], [1, 0, L]],
		"xyz": {"x": [[0, 0.3588, L], [1, 0.12, S]], "y": [[0, 0, L], [1, 1.1, S]],
			"z": [[0, 0.3941, L], [1, 0.12, S]], "var": Vector3(0.1, 0.3, 0.1)},
	},
	{ # E2 PoE: glow_update / glow_render (M dir)
		"mat": "glow_render", "mesh": "",
		"count": 6, "life": [0.3, 0.5], "span": 1.0, "cont": true,
		"es": [[0, 0, L], [0.5, 25, S], [1, 0, L]], "es_var": 5.0,
		"rot_random": true,
	},
	{ # E3 PoE: sparks_spread_update / sparks_render (M dir)
		"mat": "sparks_render", "mesh": "",
		"count": 40, "life": [0.15, 0.35], "span": 1.0, "cont": true,
		"vel_random": Vector2(676.5, 210.0),
		"es": [[0, 0.25, L], [1, 0.25, L]], "es_var": 0.05,
		"air": true, "mass": 3.653,
		"turb": {"freq": Vector2(16, 16), "scroll": Vector3(0, 0, 2), "vel": Vector2(900, 1500),
			"group": [[0, 0.4314, L], [0.1051, 1, F], [1, 1, S]]},
		"a": [[0, 0, L], [0.07888, 1, L], [1, 0, L]],
		"vs": {"x": Vector2(1, 1), "y": Vector2(7, 1), "z": Vector2(1, 1), "vel": Vector2(200, 0),
			"damp": [[0, 1, L], [1, 0, L]]},
		"face_vel": true,
	},
	{ # E4 PoE: dark_glow_update / dark_glow_render
		"mat": "dark_glow_render", "mesh": "",
		"count": 3, "life": [0.5, 0.5], "span": 1.0, "cont": true,
		"es": [[0, 15, L], [1, 15, L]], "es_var": 3.0,
		"a": [[0, 0, L], [0.4733, 1, S], [1, 0, L]],
	},
	{ # E5 PoE: descry_circle_update / descry_circle_render (M dir), halfsphereTD
		"mat": "descry_circle_render", "mesh": "halfsphere",
		"count": 1, "life": [2.0, 2.0], "span": 1.0, "cont": true, "burst": 1.0,
		"usod": 5.0, "infinite": true,
		"emit_xyz": Vector3(0.5, 0.2, 0.5),
		"rot_axis": Vector3(0, -1, 0), "rot_speed": 2.0,
		"a": [[0, 0, L], [0.15, 1, F], [0.5, 1, F], [1, 0, L]],
	},
]

const BEAM_HIT := [
	{ # E0 PoE: beamhit_r2
		"mat": "beamhit_r2", "mesh": "",
		# INFERRED: PPS variance 4.7 sampled once per emitter instance.
		"pps": 10.0, "pps_var": 4.7, "life": [0.2, 0.6], "span": 1.0,
		"ol": {"rot_min": Vector3(PI / 2, 0, 0), "rot_max": Vector3(PI / 2, 0, 0)},
		"ls_range": Vector2(1.53, 5.53),
		"ls": [[0, 0.7353, L], [0.2919, 1, F], [1, 1, S]],
	},
	{ # E1 PoE: shimmerwave_render, ring_lod00_ff
		# PoE interval active 0.01, pause 0 -> treated as continuous.
		"mat": "shimmerwave_render", "mesh": "ring",
		"pps": 10.0, "life": [0.55, 0.75], "span": 0.01, "cont": true, "delay": 0.03,
		"a": [[0, 0.2, L], [1, 0, S]],
		"ls_range": Vector2(0.08647, 0.08647),
		"ls": [[0, 0, L], [1, 5.556, S]],
	},
	{ # E2 PoE: hit_sphere_render, mp_sphere_lod1
		"mat": "hit_sphere_render", "mesh": "mp_sphere",
		"pps": 6.7778, "life": [0.4, 0.6], "span": 0.01, "cont": true,
		"rgb": [[0, 10, L], [0.3609, 0.5508, L], [1, 0, L]],
		"a": [[0, 0.7157, L], [1, 0, L]],
		# Two Scale nodes: 0.5827 +-0.12 and the curve.
		"ls_range": Vector2(0.5827 - 0.12, 0.5827 + 0.12),
		"ls": [[0, 0.2941, L], [0.3562, 0.8235, S], [1, 1, F]],
		"ro": Vector3(1, 1, 1),
	},
	{ # E3 PoE: shockwave_render
		"mat": "shockwave_render", "mesh": "",
		"pps": 6.1111, "life": [0.4, 0.4], "span": 1.0, "cont": true,
		"vw": [[0, -0.4902, L], [1, -0.4902, L]], "vw_var": 0.28,
		"a": [[0, 1, L], [0.3503, 0.3333, S], [1, 0, F]],
		"ls_range": Vector2(0.8319 - 0.14, 0.8319 + 0.14),
		"ls": [[0, 0, L], [1, 9.479, L]],
		"ro": Vector3(0, 0, 1),
	},
]

const IMPACT := [
	{ # E0 PoE: impact_waves_update / impact_waves_render
		"mat": "impact_waves_render", "mesh": "",
		"count": 3, "life": [0.3, 0.3], "span": 1.0, "cont": true,
		"es": [[0, 0, L], [1, 10, L]],
		"rot_random": true,
		"a": [[0, 1, S], [1, 0, L]],
	},
	{ # E1 PoE: impact_glow_update / impact_glow_render
		"mat": "impact_glow_render", "mesh": "",
		"count": 8, "life": [0.3, 0.3], "span": 1.0, "cont": true,
		"es": [[0, 20, L], [1, 20, S]], "es_var": 5.0,
		"rot_random": true,
		"flip": Vector3(1, 1, 0),
		"a": [[0, 0, S], [0.4733, 1, S], [1, 0, S]],
	},
]

# PoE holy_firebeam.trl
const TRAIL_SEGMENT_DURATION := 0.15
const TRAIL_MAX_SEGMENT_LENGTH := 40.0   # cm
const TRAIL_ALPHA := [[0, 1, S], [1, 0, S]]

var clock := 0.0
var _emitters: Array = []      # {node, pm, die_at, stops}
var _events: Array = []        # [clock, callable]
var _meshes := {}
var _trail: MeshInstance3D
var _trail_on := false
var _trail_hist: Array = []    # [clock, root, aux]
var _trail_rig: Array = [Vector3.ZERO, Vector3.ZERO]   # root, aux_front
var _staff: MeshInstance3D
var _n := 0
var _stopped := true


func _ready() -> void:
	_trail = MeshInstance3D.new()
	_trail.mesh = ImmediateMesh.new()
	_trail.material_override = BeamMats.make("holy_trail")
	_trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_trail)
	_trail.top_level = true


## Rig frame: root at `at`, local -Z (PoE -Y) toward `toward`, unscaled.
## NOT IN SOURCE: the game drives these bones from the caster's hand.
static func rig_basis(at: Vector3, toward: Vector3) -> Basis:
	var d := toward - at
	d.y = 0.0
	if d.length() < 1e-3:
		d = Vector3(0, 0, -1)
	return Basis.looking_at(d.normalized(), Vector3.UP)


static func poe_to_godot(p: Vector3) -> Vector3:
	return Vector3(p.x, -p.z, p.y) * 0.01


func play(origin: Vector3, target: Vector3) -> void:
	stop()
	_events.clear()
	var b := rig_basis(origin, target)
	var up := origin + b * poe_to_godot(AUX_UP)
	var front := origin + b * poe_to_godot(AUX_FRONT)
	var hit_up := target + b * poe_to_godot(AUX_UP)
	_stopped = false
	# PoE charge.ao "once": base_start t 0, end 0.7.
	var charge := _spawn_pet(BASE_START, origin, up, b)
	_at(CHARGE, func(): _stop_list(charge))
	_staff_on(origin)
	# PoE holy_firebeam.ao "start" (base_start 0 - 0.7) then "idle".
	_at(CHARGE, func():
		var st := _spawn_pet(BASE_START, origin, front, b)
		_at(START_LEN, func(): _stop_list(st)))   # relative to now
	_at(CHARGE + START_LEN, func():
		_spawn_pet(BASE_LOOP, origin, front, b, true)
		_trail_rig = [origin, front]
		_trail_on = true)
	# PoE holy_firebeam_02.ao "beam" loop.
	_at(CHARGE, func():
		_spawn_pet(BEAM_LOOP, origin, target, b, true)
		_spawn_pet(BEAM_HIT, target, target, b, true))
	# PoE impact.ao "loop" at the target.
	_at(CHARGE, func(): _spawn_pet(IMPACT, target, hit_up, b, true))
	_at(CHARGE + BEAM, stop)


func stop() -> void:
	_trail_on = false
	_events.clear()
	for e in _emitters:
		if e.stops:
			_stop_one(e)
	if _staff:
		_staff.queue_free()
		_staff = null
	_stopped = true


func _at(t: float, f: Callable) -> void:
	_events.append([clock + t, f])


func _stop_list(list: Array) -> void:
	for e in list:
		_stop_one(e)


func _stop_one(e: Dictionary) -> void:
	if e.pm.get_shader_parameter("stop_clock") < 1e8:
		return
	e.pm.set_shader_parameter("stop_clock", clock)
	e.die_at = minf(e.die_at, clock + e.tail)


## Spawns every emitter of a .pet on one rig. `looping` pets live until stop().
func _spawn_pet(pet: Array, root: Vector3, bone1: Vector3, b: Basis, looping: bool = false) -> Array:
	var out := []
	for d in pet:
		var e := _emit(d, root, bone1, b)
		e.stops = looping
		out.append(e)
	return out


func _mesh(name_: String) -> Mesh:
	if not _meshes.has(name_):
		_meshes[name_] = BeamMesh.make(name_)
	return _meshes[name_]


static func _curve(pm: ShaderMaterial, prefix: String, keys: Array) -> void:
	var t := Vector4(0, 1, 0, 0)
	var v := Vector4(0, 0, 0, 0)
	var k := Vector4(-1, -1, -1, -1)
	for i in mini(keys.size(), 4):
		t[i] = keys[i][0]
		v[i] = keys[i][1]
		k[i] = keys[i][2]
	pm.set_shader_parameter(prefix + "_t", t)
	pm.set_shader_parameter(prefix + "_v", v)
	pm.set_shader_parameter(prefix + "_k", k)


func _emit(d: Dictionary, root: Vector3, bone1: Vector3, b: Basis) -> Dictionary:
	_n += 1
	var pm := ShaderMaterial.new()
	pm.shader = PROCESS
	var life: Array = d.get("life", [1.0, 1.0])
	var span: float = d.get("span", 1.0)
	var cont: bool = d.get("cont", false)
	var group: int = d.get("group", 1)
	var pps: float = d.get("pps", 0.0)
	var pps_var: float = d.get("pps_var", 0.0)
	var usod: float = d.get("usod", 1.0)
	var delay: float = d.get("delay", 0.0)
	var slots := 1
	if pps > 0.0:
		slots = ceili((pps + pps_var) * life[1]) + 1
	else:
		slots = d.count
	pm.set_shader_parameter("e_origin", root)
	pm.set_shader_parameter("e_bone1", bone1)
	pm.set_shader_parameter("e_basis", b)
	pm.set_shader_parameter("clock", clock)
	pm.set_shader_parameter("e_start", clock)
	pm.set_shader_parameter("stop_clock", 1e9)
	pm.set_shader_parameter("start_delay", delay)
	pm.set_shader_parameter("emit_span", span)
	pm.set_shader_parameter("burst", d.get("burst", 0.0))
	pm.set_shader_parameter("pool", cont)
	pm.set_shader_parameter("life", Vector2(life[0], life[1]))
	pm.set_shader_parameter("pps", pps)
	pm.set_shader_parameter("pps_var", pps_var)
	pm.set_shader_parameter("slots", float(slots))
	pm.set_shader_parameter("group", group)
	pm.set_shader_parameter("infinite", d.get("infinite", false))
	pm.set_shader_parameter("usod", usod)
	pm.set_shader_parameter("emitter_seed", fposmod(_n * 0.6180339 + 0.137, 1.0))
	pm.set_shader_parameter("shape", d.get("shape", 0))
	pm.set_shader_parameter("radius", d.get("radius", 0.0))
	pm.set_shader_parameter("filled", d.get("filled", 0.0))
	pm.set_shader_parameter("eo_offset", d.get("eo_off", Vector3.ZERO))
	pm.set_shader_parameter("eo_rot", d.get("eo_rot", Vector3.ZERO))
	if d.has("ol"):
		var ol: Dictionary = d.ol
		pm.set_shader_parameter("ol_on", true)
		pm.set_shader_parameter("ol_off_min", ol.get("off_min", Vector3.ZERO))
		pm.set_shader_parameter("ol_off_max", ol.get("off_max", Vector3.ZERO))
		pm.set_shader_parameter("ol_rot_min", ol.get("rot_min", Vector3.ZERO))
		pm.set_shader_parameter("ol_rot_max", ol.get("rot_max", Vector3.ZERO))
		pm.set_shader_parameter("ol_rotate", ol.get("rotate", false))
	if d.has("vl"):
		pm.set_shader_parameter("vl_on", true)
		_curve(pm, "c_vl", d.vl)
		pm.set_shader_parameter("vl_var", d.get("vl_var", 0.0))
	if d.has("vw"):
		pm.set_shader_parameter("vw_on", true)
		_curve(pm, "c_vw", d.vw)
		pm.set_shader_parameter("vw_var", d.get("vw_var", 0.0))
	pm.set_shader_parameter("vel_random", d.get("vel_random", Vector2.ZERO))
	pm.set_shader_parameter("phys_mass", d.get("mass", DEFAULT_MASS))
	pm.set_shader_parameter("air", d.get("air", false))
	if d.has("magnet"):
		pm.set_shader_parameter("magnet", true)
		pm.set_shader_parameter("mag_strength", d.magnet.s)
		pm.set_shader_parameter("mag_fd", d.magnet.fd)
		pm.set_shader_parameter("mag_falloff", d.magnet.falloff)
	if d.has("turb"):
		var tb: Dictionary = d.turb
		pm.set_shader_parameter("turb", true)
		pm.set_shader_parameter("turb_freq", tb.freq)
		pm.set_shader_parameter("turb_scroll", tb.scroll)
		pm.set_shader_parameter("turb_vel", tb.vel)
		pm.set_shader_parameter("turb_rand", tb.get("rand", 0))
		_curve(pm, "c_tg", tb.group)
	_curve(pm, "c_es", d.get("es", [[0, 1, L], [1, 1, L]]))
	pm.set_shader_parameter("es_var", d.get("es_var", 0.0))
	pm.set_shader_parameter("emit_xyz", d.get("emit_xyz", Vector3.ONE))
	if d.has("ls"):
		pm.set_shader_parameter("ls_on", true)
		pm.set_shader_parameter("ls_range", d.ls_range)
		_curve(pm, "c_ls", d.ls)
	if d.has("xyz"):
		pm.set_shader_parameter("xyz_on", true)
		_curve(pm, "c_sx", d.xyz.x)
		_curve(pm, "c_sy", d.xyz.y)
		_curve(pm, "c_sz", d.xyz.z)
		pm.set_shader_parameter("xyz_var", d.xyz.var)
	if d.has("vs"):
		var vs: Dictionary = d.vs
		pm.set_shader_parameter("vs_on", true)
		pm.set_shader_parameter("vs_x", vs.x)
		pm.set_shader_parameter("vs_y", vs.y)
		pm.set_shader_parameter("vs_z", vs.z)
		pm.set_shader_parameter("vs_vel", vs.vel)
		_curve(pm, "c_vd", vs.damp)
		pm.set_shader_parameter("vd_var", vs.get("var", 0.0))
	pm.set_shader_parameter("flip", d.get("flip", Vector3.ZERO))
	pm.set_shader_parameter("face_vel", d.get("face_vel", false))
	pm.set_shader_parameter("rot_random", d.get("rot_random", false))
	pm.set_shader_parameter("ro_mask", d.get("ro", Vector3.ZERO))
	pm.set_shader_parameter("rot_axis", d.get("rot_axis", Vector3(0, -1, 0)))
	pm.set_shader_parameter("rot_speed", d.get("rot_speed", 0.0))
	if d.has("rgb"):
		pm.set_shader_parameter("rgb_on", true)
		_curve(pm, "c_rgb", d.rgb)
	_curve(pm, "c_a", d.get("a", [[0, 1, L], [1, 1, L]]))

	var p := GPUParticles3D.new()
	p.amount = slots * group
	p.lifetime = 1000.0
	p.one_shot = true
	p.explosiveness = 1.0
	p.local_coords = false
	p.interpolate = false
	p.fixed_fps = 0
	p.use_fixed_seed = true
	p.seed = _n * 7919 + 17
	p.visibility_aabb = AABB(Vector3(-30, -10, -30), Vector3(60, 40, 60))
	p.process_material = pm
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var twin: GPUParticles3D = null
	if d.has("passes"):
		# PoE: one emitter, several render .mat passes over the same particles.
		# Post-layer passes (shim/blur) go on a twin node: same process material
		# and seed, so it simulates the same particles, drawn on the post layer.
		var colour := []
		var post := []
		for name_: String in d.passes:
			var mat := BeamMats.make(name_)
			(post if mat.has_meta("post_layer") else colour).append(mat)
		if not post.is_empty():
			twin = p.duplicate()
			_set_passes(twin, post, d.get("mesh", ""))
			_apply_post_layer(twin, post[0])
		_set_passes(p, colour, d.get("mesh", ""))
	else:
		p.draw_pass_1 = _mesh(d.get("mesh", ""))
		p.material_override = BeamMats.make(d.mat)
		_apply_post_layer(p, p.material_override)
	add_child(p)
	if twin != null:
		p.add_child(twin)
		twin.global_transform = Transform3D.IDENTITY
		twin.emitting = true
	p.global_transform = Transform3D.IDENTITY
	p.emitting = true
	# Lab isolation: --only=mat1,mat2 hides every other emitter.
	var only := _only_list()
	if not only.is_empty():
		var names: Array = d.get("passes", [d.get("mat", "")])
		p.visible = names.any(func(x: String) -> bool: return only.has(x))
		if twin != null:
			twin.visible = p.visible
	var tail: float = life[1] / maxf(usod, 1e-3) + 0.2
	if d.get("infinite", false):
		tail = 0.5 * life[1] / maxf(usod, 1e-3) + 0.2
	var die_at := 1e9
	if not cont:
		# Non-continuous: last birth at delay + span (fixed count) or the
		# last PPS birth inside the span; dead one life later.
		die_at = clock + delay + span + life[1] + 0.2
		if d.get("infinite", false):
			die_at = 1e9
	var e := {"node": p, "pm": pm, "die_at": die_at, "tail": tail, "stops": false}
	_emitters.append(e)
	return e


func _staff_on(origin: Vector3) -> void:
	# PoE stafffx.epk: staffheat.mat on the caster's staff mesh.
	# NOT IN SOURCE: stand-in staff (a 1.6 m pole under the hand).
	_staff = MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.02
	cyl.bottom_radius = 0.02
	cyl.height = 1.6
	_staff.mesh = cyl
	_staff.material_override = BeamMats.make("staffheat")
	add_child(_staff)
	_staff.top_level = true
	_staff.global_position = origin + Vector3(0, -0.6, 0)


func _process(delta: float) -> void:
	clock += delta
	var due := []
	for ev in _events:
		if clock >= ev[0]:
			due.append(ev)
	for ev in due:
		_events.erase(ev)
		ev[1].call()
	var alive := []
	for e in _emitters:
		if clock >= e.die_at:
			e.node.queue_free()
			continue
		e.pm.set_shader_parameter("clock", clock)
		alive.append(e)
	_emitters = alive
	_update_trail()


## PoE holy_firebeam.trl: ribbon over the history of the root -> aux_front
## edge; a sample lives segment_duration, alpha 1 -> 0 (Smooth) over its
## age; the edge is cut into pieces of at most max_segment_length.
## The rig is static here, so the history collapses to one edge.
func _update_trail() -> void:
	var im: ImmediateMesh = _trail.mesh
	im.clear_surfaces()
	if _trail_on:
		_trail_hist.push_front([clock, _trail_rig[0], _trail_rig[1]])
	while not _trail_hist.is_empty() and clock - _trail_hist.back()[0] > TRAIL_SEGMENT_DURATION:
		_trail_hist.pop_back()
	if _trail_hist.size() < 2:
		return
	var seg_n := 1
	var h0: Array = _trail_hist[0]
	seg_n = maxi(1, ceili((h0[2] - h0[1]).length() * 100.0 / TRAIL_MAX_SEGMENT_LENGTH))
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in _trail_hist.size() - 1:
		var a: Array = _trail_hist[i]
		var c: Array = _trail_hist[i + 1]
		var ta := clampf((clock - a[0]) / TRAIL_SEGMENT_DURATION, 0, 1)
		var tc := clampf((clock - c[0]) / TRAIL_SEGMENT_DURATION, 0, 1)
		var al := _key_eval(TRAIL_ALPHA, ta)
		var cl := _key_eval(TRAIL_ALPHA, tc)
		for s in seg_n:
			var u0 := float(s) / seg_n
			var u1 := float(s + 1) / seg_n
			var q := [[a[1].lerp(a[2], u0), Vector2(u0, ta), al], [a[1].lerp(a[2], u1), Vector2(u1, ta), al],
				[c[1].lerp(c[2], u1), Vector2(u1, tc), cl], [c[1].lerp(c[2], u0), Vector2(u0, tc), cl]]
			for idx in [0, 1, 2, 0, 2, 3]:
				im.surface_set_color(Color(1, 1, 1, q[idx][2]))
				im.surface_set_uv(q[idx][1])
				im.surface_add_vertex(q[idx][0])
	im.surface_end()


## Two-key Smooth curve (PoE spline, end slopes 0) for the trail alpha.
static func _set_passes(p: GPUParticles3D, mats: Array, mesh_name: String) -> void:
	p.draw_passes = maxi(mats.size(), 1)
	for i in mats.size():
		var m := BeamMesh.make(mesh_name)
		if m is PrimitiveMesh:
			(m as PrimitiveMesh).material = mats[i]
		else:
			m.surface_set_material(0, mats[i])
		p.set_draw_pass_mesh(i, m)


static func _apply_post_layer(node: VisualInstance3D, m: Material) -> void:
	if m == null or not m.has_meta("post_layer"):
		return
	node.layers = SirenPost.LAYER_BLUR if str(m.get_meta("post_layer")) == "blur" else SirenPost.LAYER_SHIM


static func _only_list() -> PackedStringArray:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			return a.substr(7).split(",", false)
	return PackedStringArray()


static func _key_eval(keys: Array, x: float) -> float:
	var a: Array = keys[0]
	var b: Array = keys[1]
	var t := clampf((x - a[0]) / (b[0] - a[0]), 0, 1)
	return lerpf(a[1], b[1], t * t * (3.0 - 2.0 * t))
