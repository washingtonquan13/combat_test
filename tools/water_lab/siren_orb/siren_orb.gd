extends Node3D
## LAB ONLY: Path of Exile 2's Siren boss water orb (water_dump_01 and its
## AoE water_dump_01_aoe) rebuilt by its method, from the study in
## D:\poe2_study\notes\water_orb_siren.md. Our own shaders, meshes and
## numpy textures; PoE's layer list, counts, lives, curves, blend modes and
## parameter values (cm -> m; PoE -Z up -> Godot +Y).
##
## play("start" | "idle" | "end" | "end_02") runs one animation of the orb
## object: the rig keys (orb bone, sphere bone, scale), the timeline values
## (WO_CoreBrightness, Siren_DisplaceLocal_TLF), the effect packs, the
## light and the particle emitters its .ao fires at t = 0.
## spawn_aoe(at) runs the separate impact object (1 s, fx scale 1).
## Everything advances from _process delta.

const DIR := "res://tools/water_lab/siren_orb/"
const SirenPost := preload("res://tools/water_lab/siren_orb/siren_post.gd")
## AnimatedRender scale 0.7 on the orb object (ActorVisual FX scale).
const FX := 0.7
## Point light (lighting.ffx GetPointCutoffRadius / point attenuation): the
## median radius 300 cm x 0.7 gives a cutoff of 5.14 m; PoE's falloff
## (1 + d / r)^-2 x cutoff is matched by attenuation 2 over that range; energy =
## the largest channel x 0.882 (PoE's attenuation at the orb-to-ground distance
## against Godot's). Near the light the two curves differ (stated approximation).
const LIGHT_RANGE := 5.14
const LIGHT_ATTEN := 2.0
const LIGHT_ENERGY := 1.3713 * 0.882
const GRAVITY := 9.8

# --- rig keys (PoE cm, 30 fps) -------------------------------------------
## Full-precision translation Z keys of the rig .ast, one per frame f0-f60.
const START_JNT_Z := [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
	0.0, -76.33059, -105.43349, -126.63925, -143.71941, -158.13719, -170.6463, -181.6967,
	-191.58308, -200.51115, -208.63141, -216.05801, -222.88007, -229.16869, -234.98184, -240.36746,
	-245.36574, -250.01083, -254.33205, -258.35471, -262.10101, -265.59036, -268.84003, -271.86533,
	-274.67996, -277.29633, -279.72556, -281.97775, -284.06216, -285.98715, -287.7605, -289.38928,
	-290.88004, -292.2388, -293.47122, -294.58252, -295.57748, -296.46069, -297.23639, -297.90851,
	-298.4808, -298.95673, -299.3396, -299.63251, -299.83838, -299.96002, -300.0, -298.72003,
	-297.02115, -294.85211, -292.43533, -290.59549, -290.0]
const START_AUX_Z := [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
	0.0, -80.67974, -114.13178, -139.68671, -161.11601, -179.88293, -196.7412, -212.14075,
	-226.37628, -239.65349, -252.12291, -263.89865, -275.06985, -285.70764, -295.86993, -305.60471,
	-314.95212, -323.94638, -332.61673, -340.98856, -349.08398, -356.92252, -364.5213, -371.89575,
	-379.05957, -386.02505, -392.80344, -399.40479, -405.83835, -412.11249, -418.23499, -424.21292,
	-430.05283, -435.76074, -441.34232, -446.80273, -452.14688, -457.37924, -462.50409, -467.52536,
	-472.44678, -477.27185, -482.00388, -486.64594, -491.20096, -491.3226, -491.36258, -490.08261,
	-488.38373, -486.21469, -483.79791, -481.95807, -481.36258]
const IDLE_JNT_Z := -290.0
const IDLE_AUX_Z := -481.36258
## end: jntbnd holds to f12 then slams.
const END_JNT := [[0, -290.0], [12, -290.0], [13, -259.80505], [14, -175.65701], [15, -47.21114]]
const END_AUX := [[0, -481.36258], [12, -481.36258], [13, -451.16763], [14, -367.01959], [15, -238.57372]]
const END02_AUX := [[0, -481.36258], [3, -446.91733], [10, -366.54504], [11, -355.06326], [15, -309.13626]]
## The surface mesh water_gout: r 197.421 cm.
const ORB_R := 1.97421
## water_dump_01.ao Lights: disable_mesh_lights = true (the rig .ast light is
## off), point_light state Light_ON colour (0.597486, 1.03121, 1.3713),
## radius 300 cm, at (0, 0, -265) cm on the object (x 0.7 AnimatedRender scale).
const LIGHT_ON := Color(0.597486, 1.03121, 1.3713)
const LIGHT_R_CM := 300.0
const LIGHT_UP_CM := 265.0

var clock := 0.0
var anim := ""
var anim_t := 0.0
var wo := 1.0
var tlf := 0.0
var shake := 0.0            ## AoE screen shake amplitude now (m)

var _tex := {}
## --poe-ref (lab A/B only): PoE2's own texture files are read at RUNTIME from
## the local study extraction; nothing from them is copied into the project.
var poe_ref := false
var _emit_count := 0

const POE_ROOT := "D:/poe2_study/extracted/"
## key -> PoE2 path (the files the siren mats name). Read only with --poe-ref.
const POE_TEX := {
	"caustic03_col": "art/particles/fxlib/pbr/noise_caustic_03_colour_bc7.dds",
	"caustic03_nag": "art/particles/fxlib/pbr/noise_caustic_03_normalaogloss_bc7.dds",
	"noise_017": "art/particles/fxlib/tileables/noise_017_bc7.dds",
	"smoke_4_2": "art/particles/lib/jav/textures/noise/noise_smoke_4_2_bc7.dds",
	"smoke_1": "art/particles/lib/jav/textures/noise/noise_smoke_1_bc7.dds",
	"smoke_24": "art/particles/lib/jav/textures/noise/noise_smoke_24_bc7.dds",
	"wave_2_1": "art/particles/lib/jav/textures/noise/noise_wave_2_1_bc7.dds",
	"dots_3": "art/particles/lib/jav/textures/noise/noise_dots_3_bc7.dds",
	"tip_wave_nrm": "art/particles/fxlib/pbr/tip_wave_normal_bc7.dds",
	"crack_4_2": "art/particles/lib/jav/textures/noise/noise_crack_4_2_bc7.dds",
	"cell_2": "art/particles/lib/jav/textures/noise/noise_cell_2_bc7.dds",
	"cell_10_1": "art/particles/lib/jav/textures/noise/noise_cell_10_1_bc7.dds",
	"smoke_23": "art/particles/lib/jav/textures/noise/noise_smoke_23_dxt5.dds",
	"sewage_nrm": "art/models/terrain/jungle/tiles/jungle/textures/sewage01_normal_bc7.dds",
	"caustic_021": "art/particles/fxlib/tileables/noise_caustic_021_bc7.dds",
	"radial_01": "art/particles/fxlib/gradients/gradient_radial_01_r16.dds",
	"turb_flow": "art/particles/distortion/turbulent_flow_bc7.dds",
	"ring_3_10": "art/particles/lib/jav/textures/ring/ring_3_10_bc7.dds",
	"zoom_radial": "art/particles/distortion/zoom_radial_distort.dds",
	"caustics": "art/particles/distortion/caustics.dds",
	"wall2_1": "art/particles/lib/jav/textures/mask/mask_wall2_1_bc7.dds",
	"zoom_2": "art/particles/distortion/zoom_distort_2.dds",
	"warp_circle": "art/particles/distortion/warp_cirlce_3d.dds",
	"splash_goo": "art/particles/fxlib/splash/splash_goo_01_bc7.dds",
	"liquid_color": "art/particles/fxlib/pbr/liquid_color.dds",
	"smoke_21": "art/particles/lib/jav/textures/noise/noise_smoke_21_bc1.dds",
	"smoke_4": "art/particles/lib/jav/textures/noise/noise_smoke_4_bc7.dds",
	"noise_031": "art/particles/fxlib/tileables/noise_031_bc7.dds",
	"noise_028": "art/particles/fxlib/tileables/noise_028_bc7.dds",
	"muddle_double": "art/particles/distortion/muddle_double.dds",
	"djinn_grd": "art/particles/monster_particles/djinn_water_demon/grd.dds",
	"djinn_blood_nrm": "art/particles/monster_particles/djinn_water_demon/blood_normal_dxt5.dds",
	"djinn_cloud_mask": "art/particles/monster_particles/djinn_water_demon/cloud_mask_dxt5.dds",
	"cloud_noise07": "art/particles/noises/cloud_noise07_bc7.dds",
	"silverback_nmlao": "art/particles/monster_particles/act3_four/silverback/tex/blood_nmlao_dxt5.dds",
	"caustic_04": "art/particles/fxlib/tileables/noise_caustic_04_uncompressed.dds",
	"muddle": "art/particles/distortion/muddle_bc7.dds",
	"blacksand_nrm": "art/textures/environment/act5/ossuary/blacksand_normal_bc7.dds",
	"aoe_ring": "art/particles/monster_particles/djinn_water_demon/aoe_ring_bc7.dds",
	"shockwave": "art/particles/hydro_catalyst/textures/shockwave_bc1.dds",
	"marble_1_1": "art/particles/lib/jav/textures/noise/noise_t_marble_1_1_bc7.dds",
	"cloudy_02": "art/particles/noises/noise_cloudy_02_bc7.dds",
	"liquid08": "art/particles/environment_effects/act5_four/oriath/cistern/textures/waterfall/16f_liquid08_r16.dds",
	"perlin03": "art/particles/noises/noise_perlin03_dxt5.dds",
	"scattering": "art/2dart/lookup/scattering.dds",
	"caustic_02": "art/particles/noises/noise_caustic_02_bc1.dds",
}
var _mesh := {}
var _mats: Array[ShaderMaterial] = []
var _emitters: Array[Dictionary] = []
var _pools: Array[Dictionary] = []
var _orb: MeshInstance3D
var _orb_mat: ShaderMaterial
var _light: OmniLight3D
var _jnt := Vector3.ZERO
var _aux := Vector3.ZERO
var _scale := Vector3.ZERO
var _orb_visible := false
var _shake_t := -1.0


func _ready() -> void:
	_load_textures()
	_build_meshes()
	_orb = MeshInstance3D.new()
	_orb.mesh = _mesh["orb"]
	_orb_mat = _water_mat(false, 0)
	_setp(_orb_mat, {
		"tex_web": _tex["caustic03_col"], "tex_nag": _tex["caustic03_nag"], "tex_thick": _tex["noise_017"],
		"tex_mask": _tex["crack_4_2"], "tex_flow": _tex["turb_flow"],
		"dl": Vector4(5, 5, 0, 0), "dl_scroll": Vector3(0.06178, 0.08494, 0.1235),
		"dw": Vector4(30, 2, 0, 0), "dw_scroll": Vector3(0.1197, 0.1313, 0.1506),
		"dw_curve_t": Vector4(0, 1, 1, 1), "dw_curve_v": Vector4(0, 1, 1, 1),
		"tlf_amp": 150.0, "curl_amp": 0.5,
		"albedo_mult": Vector3(0.9023, 0.9714, 1.0), "albedo_gain": 0.2,
		"gloss_mult": 2.0, "fresnel_on": true, "fresnel_rim": false, "fresnel_end": 1.0,
		"fade_tile": Vector2(1, 1), "darken": 0.208,
	})
	_orb.material_override = _orb_mat
	_orb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_orb.visible = false
	add_child(_orb)
	_light = OmniLight3D.new()
	_light.visible = false
	_light.shadow_enabled = false
	add_child(_light)


# --- public ----------------------------------------------------------------

func play(name: String) -> void:
	# Pools of the animation being left stop emitting; their particles live out.
	for p: Dictionary in _pools:
		(p["pm"] as ShaderMaterial).set_shader_parameter("pool_on", false)
		p["die_at"] = clock + 5.0
	_pools.clear()
	anim = name
	anim_t = 0.0
	match name:
		"start":
			_fire_start()
		"idle":
			_fire_idle()
		"end":
			_fire_end()
		"end_02":
			_fire_end02()
	_pose()


func spawn_aoe(at: Vector3) -> void:
	_fire_aoe(at)
	_shake_t = 0.0


func stop() -> void:
	play("")
	anim = ""


# --- per frame -------------------------------------------------------------

func _process(delta: float) -> void:
	if delta <= 0.0:
		return
	clock += delta
	if anim != "":
		anim_t += delta
		if anim == "idle" and anim_t >= 2.0:
			anim_t -= 2.0
	_pose()
	for m: ShaderMaterial in _mats:
		m.set_shader_parameter("clock", clock)
	# Emitters that ride a bone get its position each frame.
	var keep: Array[Dictionary] = []
	for e: Dictionary in _emitters:
		var node: GPUParticles3D = e["node"]
		if clock >= e["die_at"]:
			node.queue_free()
			continue
		var follow: String = e["follow"]
		if follow != "":
			var pm: ShaderMaterial = e["pm"]
			pm.set_shader_parameter("origin", _bone(follow) + (e["offset"] as Vector3))
			pm.set_shader_parameter("bone_radius", (_aux - _jnt).length())
			if e.has("target_offset"):
				pm.set_shader_parameter("attract_target", _bone(follow) + (e["target_offset"] as Vector3))
		keep.append(e)
	_emitters = keep
	if _shake_t >= 0.0:
		_shake_t += delta
		# freq 150, amp 20, 0.15 s, LinearDown.
		shake = 0.2 * max(0.0, 1.0 - _shake_t / 0.15) if _shake_t < 0.15 else 0.0
		if _shake_t >= 0.15:
			_shake_t = -1.0


func _bone(which: String) -> Vector3:
	match which:
		"jnt":
			return global_position + _jnt
		"aux":
			return global_position + _aux
	return global_position


## Rig keys, timeline values, effect packs and light for the current
## animation at anim_t.
func _pose() -> void:
	var f := anim_t * 30.0
	var jz := IDLE_JNT_Z
	var az := IDLE_AUX_Z
	var s := Vector3.ONE
	var light_on := false
	tlf = 0.0
	var curl_on := 0.0
	var fade := 0.0
	var tlf_amp := 150.0
	_orb_visible = true
	match anim:
		"start":
			jz = _frames(START_JNT_Z, f)
			az = _frames(START_AUX_Z, f)
			# jntbnd scale: 0 to f8, (0.88, 0.88, 1) at f52, 1 at f58.
			if f <= 8.0:
				s = Vector3.ZERO
			elif f <= 52.0:
				var k := (f - 8.0) / 44.0
				s = Vector3(0.88 * k, 1.0 * k, 0.88 * k)
			else:
				var k2: float = clamp((f - 52.0) / 6.0, 0.0, 1.0)
				s = Vector3(lerp(0.88, 1.0, k2), 1.0, lerp(0.88, 1.0, k2))
			wo = clamp(anim_t / 2.0, 0.0, 1.0)
			light_on = anim_t >= 0.20956112
		"idle":
			wo = 1.0
			light_on = true
		"end":
			jz = _keys(END_JNT, f)
			az = _keys(END_AUX, f)
			wo = _keys([[0.0, 1.0], [0.2097, 0.129], [0.261, 0.129], [0.466, 0.1288]], anim_t)
			# buildup_craziness.epk 0-0.466 s: curl + a second TLF node.
			if anim_t <= 0.466:
				tlf = 1.0 - anim_t / 0.466
				curl_on = 1.0
				tlf_amp = 300.0
			light_on = anim_t < 0.40257999
			if anim_t >= 0.5:
				_orb_visible = false
		"end_02":
			az = _keys(END02_AUX, f)
			var k3: float = clamp(anim_t / 0.5, 0.0, 1.0)
			s = Vector3.ONE * lerp(1.0, 0.1, k3)
			fade = k3
			light_on = false
			if anim_t >= 0.5:
				_orb_visible = false
		_:
			_orb_visible = false
	_jnt = Vector3(0, -jz / 100.0 * FX, 0)
	_aux = Vector3(0, -az / 100.0 * FX, 0)
	_scale = s
	_orb.visible = _orb_visible and s.length() > 0.001
	_orb.position = _jnt
	_orb.scale = Vector3(max(s.x, 1e-4), max(s.y, 1e-4), max(s.z, 1e-4)) * FX
	_orb_mat.set_shader_parameter("wo_core", wo)
	_orb_mat.set_shader_parameter("tlf_value", tlf)
	_orb_mat.set_shader_parameter("tlf_amp", tlf_amp)
	_orb_mat.set_shader_parameter("curl_on", curl_on)
	_orb_mat.set_shader_parameter("fade_noise", fade)
	_light.visible = light_on
	_light.position = Vector3(0, LIGHT_UP_CM / 100.0 * FX, 0)
	var mx: float = max(LIGHT_ON.r, max(LIGHT_ON.g, LIGHT_ON.b))
	_light.light_color = Color(LIGHT_ON.r / mx, LIGHT_ON.g / mx, LIGHT_ON.b / mx)
	_light.light_energy = LIGHT_ENERGY
	_light.omni_range = LIGHT_RANGE
	_light.omni_attenuation = LIGHT_ATTEN


static func _frames(keys: Array, f: float) -> float:
	var i := int(floor(f))
	if i >= keys.size() - 1:
		return keys[keys.size() - 1]
	return lerp(float(keys[i]), float(keys[i + 1]), f - i)


static func _keys(keys: Array, x: float) -> float:
	if x <= keys[0][0]:
		return keys[0][1]
	for i in range(1, keys.size()):
		if x <= keys[i][0]:
			var a: Array = keys[i - 1]
			var b: Array = keys[i]
			return lerp(float(a[1]), float(b[1]), (x - a[0]) / max(b[0] - a[0], 1e-5))
	return keys[keys.size() - 1][1]


# --- the .ao events ----------------------------------------------------------

## start: start/midup.pet on grd_midup (ground point and orb bone).
func _fire_start() -> void:
	# 0 wave_grd_linger, disc200.
	_emit({"mesh": "disc", "count": 8, "life": Vector2(0.9, 1.1), "span": 1.2, "fx": FX,
		"follow": "grd", "offset": Vector3(0, 0.02, 0),
		"p": {"speed_along": Vector2(0.2475, 0.0247), "offset_y": Vector2(-0.01, 0.01),
			"scale_t": Vector4(0, 0.8455, 1, 1), "scale_v": Vector4(2, 1.407, 0, 0),
			"alpha_t": Vector4(0, 0.2048, 1, 1), "alpha_v": Vector4(0, 0.5, 0, 0), "rot_mode": 1},
		"draw": _ground_wave(Vector3(0.8645, 0.8988, 0.9823), 1.5, 0.9), "prio": -3})
	# 1 water_sucked_up, waterfall_mesh flipped by X pi.
	_emit({"mesh": "funnel", "count": 8, "life": Vector2(0.9, 1.1), "span": 1.2, "fx": FX,
		"follow": "grd",
		"p": {"size": 4.0, "size_var": 0.1, "scale_y": Vector2(0.6471, 1.146), "scale_y_var": 0.24,
			"alpha_t": Vector4(0, 0.2048, 1, 1), "alpha_v": Vector4(0, 1, 0, 0)},
		"draw": _funnel(Vector3(0.8472, 0.9428, 1.0), 0.033, 0.337, 8.0, Vector3(0.88, 0.9409, 1.0), 0.2, 4.0,
			Vector2(0.5, -0.493), Vector2.ZERO),
		"prio": 1})
	# 2 bu_droplets: filled circle r 276.7 +- 40, drawn by the orb surface
	# material, pulled by CustomWindAttraction to (0, 0, -300).
	var drop := _water_mat(true, 0)
	_setp(drop, {
		"tex_web": _tex["caustic03_col"], "tex_nag": _tex["caustic03_nag"], "tex_thick": _tex["noise_017"],
		"tex_mask": _tex["cell_2"], "tex_flow": _tex["turb_flow"], "fade_by_alpha": true,
		"dl": Vector4(5, 5, 0, 0), "dl_scroll": Vector3(0.06178, 0.08494, 0.1235),
		"dw": Vector4(5, 7, 0, 0), "dw_scroll": Vector3(0.09266, 0.1313, 0.112),
		"dw_curve_t": Vector4(0, 1, 1, 1), "dw_curve_v": Vector4(0, 1, 1, 1),
		"pos_offset": Vector3(0, 1, 0), "albedo_mult": Vector3(0.9023, 0.9714, 1.0), "albedo_gain": 0.2,
		"gloss_mult": 2.0, "wo_core": 1.0,
	})
	# Physics: ObjectPreset Water Size 100 (x spawn scale) + Air: quadratic drag
	# toward the wind. Attraction offset (0,0,-300) cm is unscaled: +3.0 m.
	# INFERRED: Wind Velocity Lock scales strength and turbulence by FX.
	_emit({"mesh": "sphere4", "count": 256, "life": Vector2(0.75, 1.25), "span": 1.0, "fx": FX,
		"follow": "grd", "target_offset": Vector3(0, 3.0, 0),
		"p": {"shape": 3, "radius": Vector2(2.7673, 2.7673), "radius_var": 0.4,
			"emit_scale": Vector2(0.24154, 0.0403149), "emit_scale_var": 0.12,
			"phys_size": 100.0,
			"attract_speed": 182.767 * FX, "attract_var": 8.8 * FX, "attract_falloff": 0.556868,
			"attract_field": 5.0,
			"turbulence": 50.0 * FX, "turb_freq": 1.0, "turb_scroll": Vector3(0, 0, 1),
			"scale_t": Vector4(0, 1, 1, 1), "scale_v": Vector4(0, 0.60398, 0.60398, 0.60398), "size_var": 0.07,
			"alpha_t": Vector4(0, 1, 1, 1), "alpha_v": Vector4(1, 0, 0, 0),
			# face_lock Velocity; VelocityScale_XYZ PoE X, Y (0.5, 1) = Godot X, Z.
			"rot_mode": 3, "vel_scale_x": Vector2(0.5, 1.0), "vel_scale_z": Vector2(0.5, 1.0),
			"vel_scale_speed": Vector2(5.0, 0.0)},
		"draw": drop, "prio": 2})


## idle: idle/grd_midup.pet (ground, pps) and idle/midup.pet (orb), all
## continuous while idle loops.
func _fire_idle() -> void:
	# grd 0 water_ripple on fx_thickwave01: 10/s, life 0.9-1.1.
	var rip := _additive(0, {"tex_a": _tex["smoke_23"], "tex_b": _tex["cell_10_1"], "tex_c": _tex["sewage_nrm"],
		"albedo_gain": 0.01, "gloss_mult": 1.465, "alpha_ss": Vector2(0.1, 0.7)})
	_emit({"mesh": "thickwave", "count": 10, "life": Vector2(0.9, 1.1), "pool": true, "fx": FX,
		"follow": "grd", "offset": Vector3(0, 0.01, 0),
		"p": {"scale_t": Vector4(0, 1, 1, 1), "scale_v": Vector4(1.76, 2.746, 2.746, 2.746), "size_var": 0.42,
			"scale_y": Vector2(0.3704, 0.3704), "rot_mode": 1,
			"alpha_t": Vector4(0, 0.1, 1, 1), "alpha_v": Vector4(0, 1, 0, 0)},
		"draw": rip, "prio": -1})
	# grd 1 grd_caustics on disc200: 10.54/s, life 0.9-1.1.
	_emit({"mesh": "disc", "count": 11, "life": Vector2(0.9, 1.1), "pool": true, "fx": FX,
		"follow": "grd", "offset": Vector3(0, 0.03, 0),
		"p": {"scale_t": Vector4(0, 1, 1, 1), "scale_v": Vector4(1.761, 2.504, 2.504, 2.504), "size_var": 0.345,
			"alpha_t": Vector4(0, 0.06024, 0.8434, 1), "alpha_v": Vector4(0, 0.537, 0.537, 0)},
		"draw": _caustics(Vector3(0.1639, 0.7096, 1.0), Vector3(0.2388, 0.8771, 1.0)), "prio": -2})
	# midup 0 zeroG droplets: 64 alive, life 2-4, bone sphere.
	_emit({"mesh": "sphere1", "count": 64, "life": Vector2(2.0, 4.0), "pool": true, "fx": FX,
		"follow": "jnt",
		"p": {"shape": 1, "radius_from_bone": true, "speed_along": Vector2(0.2174, 0.1442), "cone": TAU,
			# BloodDrop preset (SpawnSize 0.2 cm, SpawnMass 0.0512 g) + Air; CurlNoise_Wind damp.
			"emit_scale": Vector2(0.1, 0.1), "curl_damp": Vector2(0.2451, 0.0),
			"phys_size": 0.2, "phys_mass": 0.0512,
			"scale_t": Vector4(0, 1, 1, 1), "scale_v": Vector4(0, 0.4163, 0.4163, 0.4163), "size_var": 0.11,
			"scale_y": Vector2(1, 2), "rot_mode": 1,
			"alpha_t": Vector4(0, 0.1, 1, 1), "alpha_v": Vector4(0, 1, 0, 0)},
		"draw": _zerog_draw(), "prio": 2})
	# midup 1 water_drops_sphere shells: 8 alive, life 1.775-2.225, ride the bone.
	var shell := _water_mat(true, 1)
	_setp(shell, _field("smoke_24", 1.0, 0.75, Vector2(5, 10), Vector2(0, 0.072), 1.2))
	_setp(shell, {
		"tex_thick": _tex["smoke_1"], "tex_mask": _tex["smoke_1"], "tex_flow": _tex["turb_flow"],
		"dl": Vector4(30, 5, 0, 0), "dl_scroll": Vector3(0, 0, 0), "dl_life": Vector2(1, 0),
		"dw": Vector4(30, 2, 0, 0), "dw_scroll": Vector3(0.1197, 0.1313, 0.1506),
		"dw_curve_t": Vector4(0, 1, 1, 1), "dw_curve_v": Vector4(0, 1, 1, 1),
		"uv_tile": Vector2(4, 1), "uv_move": Vector2(0.054, -0.044),
		"sss_color": Vector3.ZERO, "sub_from_ssr": true, "front_scatter": 1.0, "lifetime_alpha": true,
		"gloss_mult": 1.517, "albedo_mult": Vector3(0.9302, 1.0, 0.999), "albedo_gain": 0.093,
		"depth_var": 2.0, "scatter_col": Vector3(0.1651, 0.1774, 0.1831), "scatter_op": 0.2,
		"clarity_col": Vector3(0.3308, 0.3308, 0.3308), "clarity_op": 2.0,
		"fresnel_on": true, "fresnel_end": 0.2857,
	})
	_emit({"mesh": "sphere2", "count": 8, "life": Vector2(1.775, 2.225), "pool": true, "fx": FX,
		"follow": "jnt",
		"p": {"lock_to_origin": true, "size": 2.11, "rot_mode": 2,
			"alpha_t": Vector4(0, 0.1, 0.4121, 1), "alpha_v": Vector4(0, 1, 1, 0)},
		"draw": shell, "prio": 3})


## end: end/midup.pet on the orb; buildup_craziness.epk is in _pose().
func _fire_end() -> void:
	# 0 buildup zoom_distort: 8 over 0.5 s, life 0.2, camera quad.
	_emit({"mesh": "quad", "count": 8, "life": Vector2(0.2, 0.2), "span": 0.5, "fx": FX,
		"follow": "jnt",
		"p": {"size": 0.75, "size_var": 0.08, "emit_scale": Vector2(1.0, 0.5588),
			"scale_t": Vector4(0, 1, 1, 1), "scale_v": Vector4(1, 0, 0, 0),
			"alpha_t": Vector4(0, 1, 1, 1), "alpha_v": Vector4(0.1807, 0, 0, 0)},
		"draw": _distort(0, 1, 0.02), "prio": 6})
	# 1 buildup water_drops_sphere: 1, life 0.4-0.6, gravity.
	var shell := _water_mat(true, 1, "cyl")
	_setp(shell, _field("wave_2_1", 1.0, 0.75, Vector2(2, 1), Vector2(0, -0.344), 0.778))
	_setp(shell, _shell_common("tip_wave_nrm"))
	_setp(shell, {
		"uv_tile": Vector2(3, 2), "uv_move": Vector2(0, 0.159),
		"gloss_mult": 1.5, "albedo_mult": Vector3.ONE, "albedo_gain": 0.049, "mask_height_on": true,
		"mask_height": Vector2(1.2, 0.8696),
		"depth_var": 2.0, "scatter_col": Vector3(0.2208, 0.2462, 0.2581), "scatter_op": 0.08,
		"clarity_col": Vector3(0.2492, 0.2705, 0.2754), "clarity_op": 2.0,
	})
	_emit({"mesh": "sphere3", "count": 1, "life": Vector2(0.4, 0.6), "span": 0.5, "fx": FX, "follow": "jnt",
		"p": {"gravity": GRAVITY * FX, "rot_mode": 2, "size_var": 0.2,
			"scale_t": Vector4(0, 0.3173, 1, 1), "scale_v": Vector4(0.7726, 1.439, 1.622, 1.622),
			"alpha_t": Vector4(0, 1, 1, 1), "alpha_v": Vector4(0.7941, 0.5098, 0.5098, 0.5098)},
		"draw": shell, "prio": 3})
	# 2 foam_spray: 16 burst, sphere shell r 26.91, rotated along the normal.
	_emit(_foam_spray(FX, 0.2691, 0.58, "jnt"))
	# 3 tailsplash_02: 4 over 0.1 s, shell r 52.22, 309.8 cm/s up, gravity x 0.3725.
	_emit(_tailsplash(FX, 1.82, "jnt"))


## end_02: circle.pet on the ground circle, midup.pet on the orb.
func _fire_end02() -> void:
	_emit({"mesh": "sphere1", "count": 64, "life": Vector2(1.5, 2.5), "span": 1.2, "fx": FX,
		"follow": "grd",
		"p": {"shape": 4, "radius": Vector2(2.601, 0.0), "speed_along": Vector2(1.0, 0.0), "cone": 1.0,
			"emit_scale": Vector2(0.1, 0.1), "world_up": Vector2(3.232, 0.744),
			"gravity": GRAVITY * FX, "custom_gravity": Vector3(0, -1.2 * FX, 0), "curl_damp": Vector2(0.2059, 0.0),
			# BloodDrop preset + Air (as idle mid G0).
			"phys_size": 0.2, "phys_mass": 0.0512,
			"scale_t": Vector4(0, 1, 1, 1), "scale_v": Vector4(0, 0.4163, 0.4163, 0.4163), "size_var": 0.11,
			"scale_y": Vector2(1, 2), "rot_mode": 1,
			"alpha_t": Vector4(0, 0.1, 1, 1), "alpha_v": Vector4(0, 1, 0, 0)},
		"draw": _zerog_draw(), "prio": 2})
	_emit({"mesh": "disc", "count": 8, "life": Vector2(0.7, 0.9), "span": 0.4, "fx": FX,
		"follow": "jnt",
		"p": {"speed_along": Vector2(0.2475, 0.0247), "offset_y": Vector2(-0.01, 0.01), "size_var": 0.16,
			"scale_t": Vector4(0, 0.8455, 1, 1), "scale_v": Vector4(1.789, 1.196, 0, 0),
			"alpha_t": Vector4(0, 0.1804, 1, 1), "alpha_v": Vector4(0, 0.7059, 0, 0), "rot_mode": 1},
		"draw": _ground_wave(Vector3(0.8585, 0.958, 1.0), 1.0, 0.7), "prio": -3})
	_emit({"mesh": "funnel", "count": 8, "life": Vector2(0.35, 0.45), "span": 0.01, "fx": FX,
		"follow": "jnt",
		"p": {"size": 4.0, "size_var": 0.1, "scale_y": Vector2(1.003, 1.003), "scale_y_var": 0.24,
			"alpha_t": Vector4(0, 0.2048, 1, 1), "alpha_v": Vector4(0, 1, 0, 0)},
		# OffsetLocal Z (-22, 22) cm acts on the mesh vertex (LocalTransform_Calc): vertex shader.
		"draw": _funnel(Vector3(0.8304, 0.9362, 1.0), 0.014, 0.559, 0.282, Vector3(0.02093, 0.0238, 0.02697), 0.181, 2.0,
			Vector2(0.5, -0.675), Vector2(-0.22, 0.22)),
		"prio": 1})
	var shell := _water_mat(true, 1, "cyl")
	_setp(shell, _field("dots_3", 0.5, 0.738, Vector2(20, 1), Vector2(0.5, 0.5), 0.589))
	_setp(shell, _shell_common("caustic03_nag"))
	_setp(shell, {
		"uv_tile": Vector2(3, 2), "uv_move": Vector2(0, -0.75), "muddle_pos": Vector4(0.08, 3.0, 20.0, 0.7),
		"gloss_mult": 1.5, "albedo_mult": Vector3.ONE, "albedo_gain": 0.049, "mask_height_on": true,
		"mask_height": Vector2(1.2, 0.8696),
		"depth_var": 2.0, "scatter_col": Vector3(0.4569, 0.5256, 0.5581), "scatter_op": 0.2,
		"clarity_col": Vector3(0.4415, 0.5705, 0.6047), "clarity_op": 4.0,
	})
	_emit({"mesh": "sphere3", "count": 8, "life": Vector2(0.9, 1.1), "span": 0.4, "fx": FX, "follow": "jnt",
		"p": {"rot_mode": 2, "emit_scale": Vector2(1.353, 0.9154), "emit_scale_y": Vector2(0.4457, 1.0),
			"scale_t": Vector4(0, 1, 1, 1), "scale_v": Vector4(1.678, 0.4784, 0.4784, 0.4784), "size_var": 0.11,
			"scale_y": Vector2(0.3627, 1.0),
			"alpha_t": Vector4(0, 0.1944, 0.6071, 1), "alpha_v": Vector4(0.6667, 0.8137, 0.7647, 0.6667)},
		"draw": shell, "prio": 3})


## water_dump_01_aoe ptEmit.pet: legacy L1-L3 and GPU G0-G8, fx scale 1.
func _fire_aoe(at: Vector3) -> void:
	var p := at - global_position
	# L1 nova_aoe_water ring quad, life 0.6.
	_emit({"mesh": "flat", "count": 1, "life": Vector2(0.6, 0.6), "fx": 1.0, "follow": "", "at": p + Vector3(0, 0.04, 0),
		"p": {"emit_scale": Vector2(1.75, 1.75),
			"scale_t": Vector4(0, 0.105, 1, 1), "scale_v": Vector4(2.15, 6.45, 8.019, 8.019),
			"alpha_t": Vector4(0, 1, 1, 1), "alpha_v": Vector4(1, 0, 0, 0)},
		"draw": _ring(), "prio": -1})
	# L2 wave_grd_linger on octagon1, ~5, life 2 +- 0.26, emit scale 0.292.
	_emit({"mesh": "octagon", "count": 5, "life": Vector2(1.74, 2.26), "fx": 1.0, "follow": "", "at": p + Vector3(0, 0.02, 0),
		"p": {"emit_scale": Vector2(0.292, 0.292), "rot_mode": 1,
			"scale_t": Vector4(0, 0.113, 0.613, 1), "scale_v": Vector4(0, 15.3, 17.6, 19.4),
			"alpha_t": Vector4(0, 0.096, 0.245, 1), "alpha_v": Vector4(1, 0.444, 0.224, 0)},
		"draw": _ground_wave(Vector3(0.8645, 0.8988, 0.9823), 1.5, 0.9), "prio": -3})
	# L3 whitefoama_scroll on mid_sphere (double-sided: seen from inside too),
	# 229.6/s for 0.01 s (~2.3), life 0.4 +- 0.25, emit_scale 1.15,
	# scale 1.478 -> 8.074 linear, scale_variance 0.16, alpha 0 -> 1 @0.125 -> 0.
	# 229.6/s x 0.01 s = 2.296: always 2, a third on ~30% of casts (seeded by the emit counter).
	var foam_n := 3 if posmod(_emit_count * 7919 + 17, 1000) < 296 else 2
	_emit({"mesh": "midsphere", "count": foam_n, "life": Vector2(0.15, 0.65), "fx": 1.0, "follow": "", "at": p,
		"p": {"emit_scale": Vector2(1.15, 1.15), "size_var": 0.16,
			"scale_t": Vector4(0, 1, 1, 1), "scale_v": Vector4(1.478, 8.074, 8.074, 8.074), "rot_mode": 1,
			"alpha_t": Vector4(0, 0.125, 1, 1), "alpha_v": Vector4(0, 1, 0, 0)},
		"draw": _additive(4, {"tex_a": _tex["marble_1_1"], "tex_b": _tex["muddle_double"], "tex_c": _tex["dots_3"],
			"uv_tile": Vector2(2, 2), "uv_move": Vector2(0.027, 0.0811),
			"albedo_col": Vector3(0.7796, 0.9387, 1.0), "albedo_gain": 0.708, "alpha_ss": Vector2(0.0, 0.4392),
			"soft_dist": 0.1, "fresnel_fade": 0.1, "fresnel_fade_k": 1.3}),
		"prio": 0})
	# G0 zoom_distort, life 0.2, scale 0 -> 268.
	_emit({"mesh": "quad", "count": 1, "life": Vector2(0.2, 0.2), "fx": 1.0, "follow": "", "at": p,
		"p": {"size": 2.68235, "size_var": 6.0 / 268.235, "scale_t": Vector4(0, 1, 1, 1), "scale_v": Vector4(0, 1, 1, 1),
			"alpha_t": Vector4(0, 1, 1, 1), "alpha_v": Vector4(1, 0, 0, 0)},
		"draw": _distort(0, 1, 0.02), "prio": 6})
	# G1 sphere_distortion on mid_sphere_TD (double-sided).
	var g1 := _distort(1, 0, 0.0)
	g1.set_shader_parameter("front_only", false)
	_emit({"mesh": "midsphere_td", "count": 1, "life": Vector2(0.199, 0.201), "fx": 1.0, "follow": "", "at": p,
		"p": {"scale_t": Vector4(0, 0.2439, 1, 1), "scale_v": Vector4(0, 4.324, 6.314, 6.314),
			"alpha_t": Vector4(0, 1, 1, 1), "alpha_v": Vector4(1, 0, 0, 0)},
		"draw": g1, "prio": 6})
	# G2 grd_caustics on disc200, 1, life 0.45-0.55.
	_emit({"mesh": "disc", "count": 1, "life": Vector2(0.45, 0.55), "fx": 1.0, "follow": "", "at": p + Vector3(0, 0.03, 0),
		"p": {"alpha_t": Vector4(0, 0.06024, 1, 1), "alpha_v": Vector4(0, 1, 0, 0)},
		"draw": _caustics(Vector3(0.1581, 0.7063, 1.0), Vector3(0.2388, 1.0, 0.9565)), "prio": -2})
	# G3 water_grd wet decal on mediumDecalLQ, life 3, scale 5.82.
	var wet := ShaderMaterial.new()
	wet.shader = load(DIR + "siren_ground.gdshader")
	_setp(wet, {"fx_mode": 1, "tex_ring": _tex["djinn_grd"], "tex_zoom": _tex["muddle_double"],
		"tex_caus": _tex["caustic_02"], "tex_grit": _tex["djinn_cloud_mask"], "tex_nrm": _tex["djinn_blood_nrm"]})
	_mats.append(wet)
	_emit({"mesh": "decal", "count": 1, "life": Vector2(3, 3), "fx": 1.0, "follow": "", "at": p + Vector3(0, 0.01, 0),
		"p": {"size": 5.82, "alpha_t": Vector4(0, 1, 1, 1), "alpha_v": Vector4(0.5958, 0, 0, 0)},
		"draw": wet, "prio": -4})
	# G4 water_impact on fx_cyl01 (double-sided), two passes R and R2; ForceAlphaTest.
	# FX_Cyl_CTRLs per pass in the vertex shader: R RHS (2, 0) MaskInt (1, 0) Ind (1, 1);
	# R2 RHS (1.25, 0.5), Ind 0. RefractionAlpha reflection: R 0, R2 0.1.
	for pass_i in 2:
		var col := _water_mat(true, 4, "cyl")
		_setp(col, {"tex_web": _tex["cloud_noise07"], "tex_nag": _tex["silverback_nmlao"],
			"tex_luma": _tex["caustic_04"], "tex_muddle2": _tex["muddle"], "tex_detail": _tex["blacksand_nrm"],
			"tex_flow": _tex["turb_flow"], "mask_height": Vector2(1.13, 0.8696), "luma_power": 1.2,
			"absorb": Vector4(0.1, 0.19, 0.22, 0.01), "ior": 1.1, "rim_gain": 0.0 if pass_i == 0 else 0.1,
			"fade_bias_on": true, "sss_color": 2.0 * Vector3(0.9023, 1.0, 0.9986), "front_scatter": 0.4,
			"fxc_on": true, "fxc_rhs": Vector2(2, 0) if pass_i == 0 else Vector2(1.25, 0.5),
			"fxc_mask_int": Vector2(1, 0), "fxc_ind": Vector2(1, 1) if pass_i == 0 else Vector2.ZERO})
		_emit({"mesh": "cylinder", "count": 1, "life": Vector2(1, 1), "fx": 1.0, "follow": "", "at": p,
			"p": {"size": 0.84 if pass_i == 0 else 0.25, "gravity": GRAVITY * 0.1, "rot_mode": 1,
				"scale_t": Vector4(0, 0.3574, 1, 1), "scale_v": Vector4(0, 0.7239, 1, 1),
				"scale_y": Vector2(10, 3.093),
				"alpha_t": Vector4(0, 0.1, 1, 1), "alpha_v": Vector4(0, 1, 0, 0)},
			"draw": col, "prio": 1 + pass_i})
	# G5 tailsplash, G6 foam_spray.
	_emit(_tailsplash(1.0, 2.44, "", p))
	_emit(_foam_spray(1.0, 0.5222, 1.0, "", p))
	# G7 mblur_sphere on mp_sphere_LOD0_FF (single-sided), life 0.5, scale 3.83.
	_emit({"mesh": "sphere0", "count": 1, "life": Vector2(0.5, 0.5), "fx": 1.0, "follow": "", "at": p,
		"p": {"size": 3.83, "scale_t": Vector4(0, 0.3163, 1, 1), "scale_v": Vector4(0, 0.8543, 1, 1),
			"alpha_t": Vector4(0, 0.1, 1, 1), "alpha_v": Vector4(0, 1, 0, 0)},
		# Writes blur vectors only; siren_post.gd blurs the finished frame along them.
		"draw": _distort(2, 0, 0.0), "prio": -10})
	# G8 water_droplets: 128, life 3, filled sphere r 200, wind out + up.
	var dr := _additive(6, {"tex_a": _tex["noise_028"], "albedo_col": Vector3(0.2221, 0.305, 0.3992),
		"emis_col": Vector3(0.2221, 0.305, 0.3992), "emis_gain": 0.3, "gloss_mult": 1.856})
	dr.set_shader_parameter("billboard", 2)
	# emit 1.0, emit_once, burst 100. ObjectPreset Water Size 10 + Air: quadratic drag
	# toward CustomWindAlong (axis, INFERRED up) + CustomWindWorldXYZ up.
	# INFERRED: the legacy Scale 0.22336 is render only, so physics Size stays 10 cm.
	# KillOnCollision 100 % -> ground kill.
	_emit({"mesh": "quad", "count": 128, "life": Vector2(3, 3), "span": 1.0, "burst": 1.0, "once": true,
		"fx": 1.0, "follow": "", "at": p,
		"p": {"shape": 2, "radius": Vector2(2.0, 2.0),
			"size": 0.1, "scale_t": Vector4(0, 1, 1, 1), "scale_v": Vector4(0.22336, 0.22336, 0.22336, 0.22336),
			"size_var": 0.14,
			"phys_size": 10.0, "gravity": GRAVITY,
			"wind_along": Vector2(18.5044, 4.35256), "wind_along_var": 1.0,
			"wind_up": Vector2(19.4989, 1.17987), "wind_up_var": 0.5341,
			"ground_kill": true, "ground_y": at.y,
			# Camera_Velocity: VelocityScale_XYZ Y (5, 1) on the velocity axis, X random (0.76, 1.24).
			"rot_mode": 3, "vel_scale_y": Vector2(5.0, 1.0), "vel_scale_speed": Vector2(5.0, 0.0),
			"vel_rand_x": Vector2(0.76, 1.24),
			"alpha_t": Vector4(0, 0.1, 1, 1), "alpha_v": Vector4(0, 1, 0, 0)},
		"draw": dr, "prio": 4})


# --- shared layer builders ---------------------------------------------------

## FieldSplash inputs: the liquid08 field (R16) and the material's AddMask texture.
func _field(mask_key: String, h: float, multi: float, scale: Vector2, move: Vector2, density: float) -> Dictionary:
	var f: Texture2D = _tex["liquid08"]
	var am: Texture2D = _tex[mask_key]
	return {"tex_field": f, "field_size": Vector2(f.get_size()), "tex_addmask": am,
		"addmask_size": Vector2(am.get_size()), "field_height": h, "field_alpha_multi": multi,
		"field_scale": scale, "field_move": move, "field_density": density}


## end / end_02 water_drops_sphere: DielectricSpecGloss solid black albedo with
## a NormalGlossAO map, FX_Cyl_CTRLs (2, 0) (1, 1) (0, 1) (0.2, 0.2) (0.5, 0.5),
## AlphaFade_Bias, SubsurfaceRefraction (smoke_1 thickness).
func _shell_common(nag_key: String) -> Dictionary:
	return {"tex_nag": _tex[nag_key], "use_nag": true, "albedo_base": 0.0,
		"tex_web": _tex["caustic03_col"], "tex_thick": _tex["smoke_1"], "tex_mask": _tex["smoke_1"],
		"tex_flow": _tex["turb_flow"],
		"fxc_on": true, "fxc_rhs": Vector2(2, 0), "fxc_mask_int": Vector2(1, 1), "fxc_mask_move": Vector2(0, 1),
		"fxc_ind": Vector2(0.2, 0.2), "fxc_bottom": Vector2(0.5, 0.5),
		"fade_bias_on": true, "front_scatter": 1.0}


func _foam_spray(fx: float, shell_r: float, size: float, follow: String, at := Vector3.ZERO) -> Dictionary:
	var m := _additive(2, {"tex_a": _tex["caustic03_col"], "tex_b": _tex["splash_goo"], "tex_c": _tex["caustic03_nag"],
		"albedo_col": Vector3(0.5565, 0.834, 1.0), "emis_col": Vector3(0.5565, 0.834, 1.0), "emis_gain": 0.2,
		"gloss_mult": 1.2, "uv_tile": Vector2(2, 2)})
	var fd := _field("liquid_color", 0.8, 0.653, Vector2(2, 2), Vector2(0, -0.02), 1.2)
	fd.erase("field_move")   # Field_UV_Move unset: the shader keeps the graph default
	_setp(m, fd)
	m.set_shader_parameter("billboard", 2)
	# emit 1.0, emit_once, burst 100. ObjectPreset Water Size 10 + Air.
	# Scale_OverLife (size -+ 0.09 cm) multiplied by A[0 -> 1].
	return {"mesh": "quad", "count": 16, "life": Vector2(0.525, 0.975), "span": 1.0, "burst": 1.0, "once": true,
		"fx": fx, "follow": follow, "at": at,
		"p": {"shape": 1, "radius": Vector2(shell_r, shell_r), "speed_normal": Vector2(0.0032371, 0.0),
			"phys_size": 10.0, "size": size, "size_var": 0.0009 / size, "size_var_mult": true,
			"scale_t": Vector4(0, 1, 1, 1), "scale_v": Vector4(0, 1, 1, 1),
			"scale_x": Vector2(0.8, 0.8), "scale_y": Vector2(1.64 * 0.4956, 1.64), "rot_mode": 4,
			"alpha_t": Vector4(0, 0.052, 0.228, 1), "alpha_v": Vector4(0, 1, 0.6275, 0)},
		"draw": m, "prio": 4}


func _tailsplash(fx: float, z_scale: float, follow: String, at := Vector3.ZERO) -> Dictionary:
	var m := _additive(3, {"tex_a": _tex["smoke_21"], "tex_c": _tex["sewage_nrm"],
		"albedo_col": Vector3(0.5565, 0.834, 1.0), "emis_col": Vector3(0.5565, 0.834, 1.0), "emis_gain": 0.2,
		"gloss_mult": 1.2, "uv_tile": Vector2(2, 2), "ramp_on": true,
		"fxc_on": true, "fxc_rhs": Vector2(0.5, 0), "fxc_mask_int": Vector2(1, 0), "fxc_ind": Vector2(1, 1)})
	var fd := _field("smoke_4", 0.8, 0.653, Vector2(2, 2), Vector2(0, -0.02), 0.7)
	fd.erase("field_move")
	_setp(m, fd)
	# emit 0.1, burst 100. EmitMassMultiplier 0.3725 scales mass only (gravity is
	# mass-free) and there is no Air behaviour, so it changes nothing visible here.
	# Scale_OverLife (4.91, 5.09) multiplied by A[0 -> 1].
	return {"mesh": "splash", "count": 4, "life": Vector2(0.75, 1.25), "span": 0.1, "burst": 1.0,
		"fx": fx, "follow": follow, "at": at,
		"p": {"shape": 1, "radius": Vector2(0.522237, 0.522237), "speed_along": Vector2(3.09827, 0.2426),
			"gravity": GRAVITY * fx, "mass_mult": 0.3725, "size": 5.0, "size_var": 0.018, "size_var_mult": true,
			"scale_t": Vector4(0, 1, 1, 1), "scale_v": Vector4(0, 1, 1, 1),
			"scale_y": Vector2(z_scale * 0.6531, z_scale), "rot_mode": 1,
			"alpha_t": Vector4(0, 0.052, 0.228, 1), "alpha_v": Vector4(0, 1, 0.6275, 0)},
		"draw": m, "prio": 4}


func _zerog_draw() -> ShaderMaterial:
	var m := _water_mat(true, 3, "cyl")   # mp_sphere_LOD1 carries both windings
	_setp(m, {"tex_mask": _tex["noise_031"], "tex_web": _tex["caustic03_col"], "tex_nag": _tex["caustic03_nag"],
		"tex_thick": _tex["noise_031"], "tex_flow": _tex["turb_flow"],
		"fade_by_alpha": true, "fade_tile": Vector2(2, 2), "pos_offset": Vector3(0, 1, 0),
		"dl": Vector4(5, 5, 0, 0), "dw": Vector4(30, 7, 0, 0), "dw_scroll": Vector3(0.1197, 0.1313, 0.1506),
		"dw_curve_t": Vector4(0, 0.5177, 1, 1), "dw_curve_v": Vector4(0, 0.3906, 1, 1)})
	return m


func _ground_wave(col: Vector3, gain: float, steep: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(DIR + "siren_ground.gdshader")
	_setp(m, {"fx_mode": 0, "tex_ring": _tex["ring_3_10"], "tex_zoom": _tex["zoom_radial"], "tex_caus": _tex["caustics"],
		"tex_grit": _tex["perlin03"], "albedo_col": col, "albedo_gain": gain, "lum_steep": steep})
	_mats.append(m)
	return m


## water_sucked_up funnel on waterfall_mesh (single-sided, outward faces only).
func _funnel(emis: Vector3, emis_gain: float, alpha_steep: float, scatter_op: float, glow: Vector3, chroma: float,
		depth_var: float, rhs: Vector2, off: Vector2) -> ShaderMaterial:
	var m := _water_mat(true, 2, "soft")
	_setp(m, {"tex_web": _tex["caustic03_col"], "tex_nag": _tex["caustic03_nag"], "tex_mask": _tex["wall2_1"],
		"tex_thick": _tex["smoke_4_2"], "tex_flow": _tex["turb_flow"], "front_only": true,
		"uv_tile": Vector2(2, 1), "uv_move": Vector2(0, -0.7), "uv_rand": true,
		"albedo_mult": emis, "albedo_gain": emis_gain, "gloss_mult": 1.303,
		"mask_ss": Vector2(0.0, 0.5), "alpha_ss": Vector2(1.0, alpha_steep),
		"fresnel_fade": 0.3, "fresnel_fade_k": 1.2, "soft_dist": 0.01,
		"depth_var": depth_var, "scatter_col": Vector3(0.1549, 0.1741, 0.1831), "scatter_op": scatter_op,
		"clarity_col": Vector3(0.4182, 0.4845, 0.5), "clarity_op": 2.0, "glow_col": glow, "chroma": chroma,
		"thick_mip": 2.0, "cloudiness": 0.0,
		"fxc_on": true, "fxc_rhs": rhs, "fxc_mask_int": Vector2(1, 0), "fxc_mask_move": Vector2(1, 0),
		"offset_local_rand": off})
	return m


func _caustics(alb: Vector3, emis: Vector3) -> ShaderMaterial:
	return _additive(1, {"tex_a": _tex["caustic_021"], "tex_b": _tex["radial_01"], "tex_flow": _tex["turb_flow"],
		"albedo_col": alb, "emis_col": emis, "emis_gain": 0.15, "alpha_ss": Vector2(0.1, 0.3354)})


func _additive(mode: int, params: Dictionary) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(DIR + "siren_additive.gdshader")
	m.set_shader_parameter("fx_mode", mode)
	if not params.has("tex_flow"):
		params["tex_flow"] = _tex["turb_flow"]
	_setp(m, params)
	_mats.append(m)
	return m


## Shimmer textures: zoom_distort_2 (camera quads), warp_cirlce_3d (sphere).
func _distort(mode: int, billboard: int, z_bias: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(DIR + "siren_distort.gdshader")
	_setp(m, {"fx_mode": mode, "billboard": billboard, "z_bias": z_bias,
		"tex_a": _tex["warp_circle"] if mode == 1 else _tex["zoom_2"]})
	m.set_meta("post_layer", SirenPost.LAYER_BLUR if mode == 2 else SirenPost.LAYER_SHIM)
	return m


## wrapper "cut": ForceAlphaTest, back faces culled (orb, _FF shells, droplets);
## "cyl": ForceAlphaTest on double-sided meshes (fx_cyl01, mp_sphere_LOD3);
## "soft": blended, no depth write (funnel).
func _water_mat(particle: bool, mode: int, wrapper := "cut") -> ShaderMaterial:
	var m := ShaderMaterial.new()
	var sh := {"cut": "siren_water.gdshader", "cyl": "siren_water_cyl.gdshader", "soft": "siren_water_soft.gdshader"}
	m.shader = load(DIR + String(sh[wrapper]))
	m.set_shader_parameter("material_mode", mode)
	m.set_shader_parameter("is_particle", particle)
	m.set_shader_parameter("tex_sub", _tex["cloudy_02"])   # SubsurfaceRefraction interior noise
	m.set_shader_parameter("tex_lut", _tex["scattering"])
	_mats.append(m)
	return m


func _ring() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(DIR + "siren_ring.gdshader")
	_setp(m, {"tex_a": _tex["aoe_ring"], "tex_b": _tex["shockwave"], "tex_c": _tex["muddle"],
		"albedo_col": Vector3(0.797, 0.899, 1.0), "albedo_gain": 0.6})
	_mats.append(m)
	return m


static func _setp(m: ShaderMaterial, params: Dictionary) -> void:
	for k: String in params:
		m.set_shader_parameter(k, params[k])


## One PoE emitter as a GPUParticles3D running siren_process.gdshader.
func _emit(d: Dictionary) -> GPUParticles3D:
	var pm := ShaderMaterial.new()
	pm.shader = load(DIR + "siren_process.gdshader")
	var follow: String = d.get("follow", "")
	var offset: Vector3 = d.get("offset", Vector3.ZERO)
	var at: Vector3 = d.get("at", Vector3.ZERO)
	var origin := (_bone(follow) + offset) if follow != "" else global_position + at
	var life: Vector2 = d["life"]
	var span: float = d.get("span", 0.0)
	var pool: bool = d.get("pool", false)
	# burst = emit_burst / 100; once = emit_once (no re-roll inside the span, INFERRED);
	# emitter_seed feeds CurlNoise_Wind's per-emitter offset.
	_setp(pm, {"origin": origin, "fx_scale": d.get("fx", 1.0), "emit_span": span, "pool": pool,
		"pool_on": true, "life": life, "bone_radius": (_aux - _jnt).length(), "clock": clock,
		"count": float(d["count"]), "burst": d.get("burst", 0.0), "emit_once": d.get("once", false),
		"emitter_seed": fposmod(float(_emit_count) * 0.6180339 + 0.137, 1.0)})
	if d.has("target_offset"):
		pm.set_shader_parameter("attract_target", origin + (d["target_offset"] as Vector3))
	_setp(pm, d.get("p", {}))
	_mats.append(pm)
	var node := GPUParticles3D.new()
	node.amount = int(d["count"])
	node.lifetime = 1000.0 if pool else span + life.y + 0.2
	node.one_shot = true
	node.explosiveness = 1.0
	node.local_coords = false
	node.interpolate = false
	node.fixed_fps = 0
	# Same random draw every run (lab harness, not PoE behaviour): RANDOM_SEED is
	# otherwise fresh per run, so A/B stills could differ by particle luck alone.
	node.use_fixed_seed = true
	node.seed = _emit_count * 7919 + 17
	_emit_count += 1
	node.visibility_aabb = AABB(Vector3(-25, -5, -25), Vector3(50, 30, 50))
	node.process_material = pm
	node.draw_pass_1 = _mesh[d["mesh"]]
	var dm: ShaderMaterial = d["draw"]
	dm.render_priority = int(d.get("prio", 0))
	node.material_override = dm
	if dm.has_meta("post_layer"):
		node.layers = int(dm.get_meta("post_layer"))
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	node.global_transform = Transform3D.IDENTITY
	node.emitting = true
	var e := {"node": node, "pm": pm, "follow": follow, "offset": offset,
		"die_at": clock + (1.0e9 if pool else node.lifetime + 0.1)}
	if d.has("target_offset"):
		e["target_offset"] = d["target_offset"]
	_emitters.append(e)
	if pool:
		_pools.append(e)
	return node


# --- textures and meshes -------------------------------------------------------

## Own mode (default): textures/<key>.png from bake_recipes.py (recipe noise
## matched to measured statistics), textures/liquid08.r16, textures/scatter_lut.png.
## --poe-ref (lab A/B only): PoE2's own files read at runtime from POE_ROOT.
func _load_textures() -> void:
	# --poe-ref: every texture from the PoE2 files at runtime (local A/B only).
	# --poe-ref=a,b: only those keys from PoE2, the rest our own (isolates a gap).
	var only: PackedStringArray = []
	for a: String in OS.get_cmdline_user_args():
		if a == "--poe-ref":
			poe_ref = true
		elif a.begins_with("--poe-ref="):
			only = a.trim_prefix("--poe-ref=").split(",")
	print("siren_orb: textures from ", "PoE2 files at runtime (--poe-ref)" if poe_ref
			else ("own bakes, PoE2 for %s" % ",".join(only) if not only.is_empty() else "own bakes"))
	for key: String in POE_TEX:
		var t: Texture2D = _load_poe(key) if (poe_ref or only.has(key)) else _load_own(key)
		if t == null:
			push_error("siren_orb: missing texture %s" % key)
			var g := Image.create(4, 4, false, Image.FORMAT_RGBA8)
			g.fill(Color(0.5, 0.5, 0.5, 1.0))
			t = ImageTexture.create_from_image(g)
		_tex[key] = t


func _load_own(key: String) -> Texture2D:
	var base := ProjectSettings.globalize_path(DIR + "textures/")
	if key == "liquid08":
		return _r16_texture(base + "liquid08.r16", 0, 512, 512)
	if key == "scattering":
		# RGBA8 = R hi, R lo, G hi, G lo of a 16-bit log2 code over [-8, 8].
		var lut := Image.load_from_file(base + "scatter_lut.png")
		if lut == null:
			return null
		lut.convert(Image.FORMAT_RGBA8)
		var w := lut.get_width()
		var h := lut.get_height()
		var src := lut.get_data()
		var out := PackedFloat32Array()
		out.resize(w * h * 2)
		for i in w * h:
			var r := (src[i * 4] * 256 + src[i * 4 + 1]) / 65535.0
			var gg := (src[i * 4 + 2] * 256 + src[i * 4 + 3]) / 65535.0
			out[i * 2] = pow(2.0, r * 16.0 - 8.0)
			out[i * 2 + 1] = pow(2.0, gg * 16.0 - 8.0)
		return ImageTexture.create_from_image(Image.create_from_data(w, h, false, Image.FORMAT_RGF, out.to_byte_array()))
	var path := base + key + ".png"
	if not FileAccess.file_exists(path):
		return null
	var img := Image.load_from_file(path)
	if img == null:
		return null
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _load_poe(key: String) -> Texture2D:
	var path: String = POE_ROOT + String(POE_TEX[key])
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	var hd := f.get_buffer(148)
	f.close()
	var h := hd.decode_u32(12)
	var w := hd.decode_u32(16)
	var fourcc := hd.decode_u32(84)
	if fourcc == 0x30315844 and hd.decode_u32(128) == 56:   # DX10 R16_UNORM
		return _r16_texture(path, 148, w, h)
	if fourcc == 116:   # D3DFMT_A32B32G32R32F (the scattering table)
		var fr := FileAccess.open(path, FileAccess.READ)
		fr.seek(128)
		var d := fr.get_buffer(w * h * 16)
		return ImageTexture.create_from_image(Image.create_from_data(w, h, false, Image.FORMAT_RGBAF, d))
	return ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as Texture2D


## Raw 16-bit unsigned little-endian single channel -> RF with mips.
static func _r16_texture(path: String, offset: int, w: int, h: int) -> Texture2D:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	f.seek(offset)
	var d := f.get_buffer(w * h * 2)
	if d.size() < w * h * 2:
		return null
	var out := PackedFloat32Array()
	out.resize(w * h)
	for i in w * h:
		out[i] = d.decode_u16(i * 2) / 65535.0
	var img := Image.create_from_data(w, h, false, Image.FORMAT_RF, out.to_byte_array())
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _build_meshes() -> void:
	var orb := SphereMesh.new()
	orb.radius = ORB_R
	orb.height = ORB_R * 2.0
	orb.radial_segments = 40
	orb.rings = 40
	_mesh["orb"] = orb
	# mp_sphere LOD0..4 (r 100 cm), S segments x B bands: 40x20, 20x20, 20x10, 10x6, 6x4.
	# Godot SphereMesh makes rings + 1 bands, so rings = B - 1. v = 0 at the top in both.
	# INFERRED: Godot's pole/seam U layout and radial normals stand in for the stored
	# (pole u = (k + 0.5)/S, seam at 360/S, smoothed) ones.
	var lods := [[40, 20], [20, 20], [20, 10], [10, 6], [6, 4]]
	for i in lods.size():
		var s := SphereMesh.new()
		s.radius = 1.0
		s.height = 2.0
		s.radial_segments = lods[i][0]
		s.rings = lods[i][1] - 1
		_mesh["sphere%d" % i] = s
	# mid_sphere / mid_sphere_TD: r 99.0504 cm, Catmull-Clark x3 of a cube on disk;
	# a 40x20 UV sphere stands in (shape-equivalent at this size). v = 0 at the top.
	var mid := SphereMesh.new()
	mid.radius = 0.990504
	mid.height = 0.990504 * 2.0
	mid.radial_segments = 40
	mid.rings = 19
	_mesh["midsphere"] = mid
	# mid_sphere_TD: same sphere, but its UV is a planar top-down projection
	# (decoded: u = 0.004996 x - 0.49986, v = -0.004996 y - 0.49986, range -1..0,
	# 200.16 cm per UV unit). Wrapped into 0..1 here; texture-equivalent.
	var arr := mid.get_mesh_arrays()
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var uvs := PackedVector2Array()
	uvs.resize(verts.size())
	for i in verts.size():
		uvs[i] = Vector2(verts[i].x / 2.0016 + 0.5, verts[i].z / 2.0016 + 0.5)
	arr[Mesh.ARRAY_TEX_UV] = uvs
	var td := ArrayMesh.new()
	td.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	_mesh["midsphere_td"] = td
	_mesh["disc"] = _disc(2.205, 48)
	# Octagon: r 99.34 cm, 8 segments, first corner at 0 degrees.
	_mesh["octagon"] = _disc(0.9934, 8)
	var quad := QuadMesh.new()
	quad.size = Vector2(1, 1)
	_mesh["quad"] = quad
	var flat := PlaneMesh.new()
	flat.size = Vector2(1, 1)
	_mesh["flat"] = flat
	var decal := PlaneMesh.new()
	decal.size = Vector2(2, 2)
	_mesh["decal"] = decal
	# fx_thickwave01: closed disc, 26 segments, 11 profile rings [r cm, h cm, V]
	# (V = 0 at the centre, 1 at the rim; crest 15.13 cm at r 73.77).
	var tw := []
	for k: Array in [[0.014, 0.49, 0.0], [10.85, 0.49, 0.1176], [21.70, 0.55, 0.2351], [30.99, 0.82, 0.3359],
			[41.31, 1.88, 0.4480], [51.64, 4.97, 0.5596], [62.70, 12.34, 0.6797], [73.77, 15.13, 0.7998],
			[82.99, 11.97, 0.8999], [91.27, 4.33, 0.9497], [99.84, 0.0, 1.0]]:
		tw.append([k[0] / 100.0, k[1] / 100.0, k[2]])
	_mesh["thickwave"] = _lathe(tw, 26)
	# waterfall_mesh, 20 segments, 13 rings. Ring i: V = 0.005 + 0.9896 * i / 12, from the
	# wide lip (r 34.023, h +7.64) to the narrow end (r 7.107, h -100.32). The emitter's
	# RotX pi flips it, so Godot y = -h: wide lip at the bone, narrow end 1 m up.
	var wf := []
	var hs := [7.64, -1.86, -11.22, -19.84, -27.67, -35.32, -43.53, -52.62, -62.08, -71.63, -81.19, -90.75, -100.32]
	var rs := [34.023, 34.926, 33.065, 28.965, 23.477, 17.727, 12.846, 9.899, 8.509, 7.888, 7.442, 7.146, 7.107]
	for i in hs.size():
		wf.append([rs[i] / 100.0, -hs[i] / 100.0, 0.005 + 0.9896 * float(i) / 12.0])
	_mesh["funnel"] = _lathe(wf, 20)
	_mesh["splash"] = _splash_mesh()
	# fx_cyl01: open cylinder r 100 cm, 0 -> 100 cm up, 20 segments x 4 rows,
	# V = 1 - height (1 at the base, 0 at the top), double-sided on disk.
	# FX_Cyl_CTRLs runs in the vertex shaders. INFERRED: Godot's U seam at 0 degrees
	# (the file's seam sits at 18 degrees).
	var rows := []
	for i in 5:
		rows.append([1.0, i / 4.0, 1.0 - i / 4.0])
	_mesh["cylinder"] = _lathe(rows, 20)


## splash_01 (own build matched to the decoded mesh's measured stats, its data
## is not copied): ~10 large curved sheets (diagonal 60-120 cm), ~40 strips
## 20-60 cm, 178 shards (149 single triangles, diagonal ~10.7 cm, height
## 32 +- 27 cm, radius 30 +- 17 cm) and a flat skirt (h 0-7 cm, r 1-50 cm);
## top 112 cm. Single-sided here: the original carries both windings and the
## additive shader draws both sides. Each piece's v runs 0 at its base to 1 at
## its tip (the original's v is atlas-like; stated approximation).
static func _splash_mesh() -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2026121601
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tri := func(a: Vector3, b: Vector3, c: Vector3, ua: Vector2, ub: Vector2, uc: Vector2) -> void:
		for v: Array in [[a, ua], [c, uc], [b, ub]]:
			st.set_uv(v[1])
			st.add_vertex(v[0])
	# skirt
	var segs := 24
	for j in segs:
		var a0 := TAU * j / segs
		var a1 := TAU * (j + 1) / segs
		var ring := [[0.01, 0.0, 0.0], [0.25, 0.04, 0.15], [0.5, 0.07, 0.3]]
		for i in 2:
			var r0: Array = ring[i]
			var r1: Array = ring[i + 1]
			var p00 := Vector3(cos(a0) * r0[0], r0[1], sin(a0) * r0[0])
			var p10 := Vector3(cos(a1) * r0[0], r0[1], sin(a1) * r0[0])
			var p01 := Vector3(cos(a0) * r1[0], r1[1], sin(a0) * r1[0])
			var p11 := Vector3(cos(a1) * r1[0], r1[1], sin(a1) * r1[0])
			tri.call(p00, p10, p01, Vector2(0, r0[2]), Vector2(1, r0[2]), Vector2(0, r1[2]))
			tri.call(p10, p11, p01, Vector2(1, r0[2]), Vector2(1, r1[2]), Vector2(0, r1[2]))
	# sheets: 4 rows x 3 columns, rising and leaning out
	for k in 10:
		var th := rng.randf() * TAU
		var hw := rng.randf_range(0.15, 0.35)
		var r0 := rng.randf_range(0.05, 0.25)
		var hgt := rng.randf_range(0.6, 1.04)
		var r1: float = min(r0 + rng.randf_range(0.2, 0.42), 0.67)
		var grid := []
		for i in 4:
			var t := i / 3.0
			var row := []
			for c in 3:
				var ang := th + (c / 2.0 - 0.5) * 2.0 * hw * (1.0 + 0.5 * t)
				var r: float = lerp(r0, r1, pow(t, 1.3))
				row.append(Vector3(cos(ang) * r, hgt * t, sin(ang) * r))
			grid.append(row)
		for i in 3:
			for c in 2:
				var t0 := i / 3.0
				var t1 := (i + 1) / 3.0
				tri.call(grid[i][c], grid[i][c + 1], grid[i + 1][c],
					Vector2(c / 2.0, t0), Vector2((c + 1) / 2.0, t0), Vector2(c / 2.0, t1))
				tri.call(grid[i][c + 1], grid[i + 1][c + 1], grid[i + 1][c],
					Vector2((c + 1) / 2.0, t0), Vector2((c + 1) / 2.0, t1), Vector2(c / 2.0, t1))
	# strips: 3 segments, 20-60 cm long, 3-8 cm wide
	for k in 40:
		var th := rng.randf() * TAU
		var out := Vector3(cos(th), 0, sin(th))
		var tang := Vector3(-sin(th), 0, cos(th))
		var r0 := rng.randf_range(0.1, 0.5)
		var y0 := rng.randf_range(0.0, 0.5)
		var ln := rng.randf_range(0.2, 0.6)
		var wd := rng.randf_range(0.03, 0.08)
		var el := deg_to_rad(rng.randf_range(40.0, 80.0))
		var dir := (out * cos(el) + Vector3.UP * sin(el)).normalized()
		var c0 := out * r0 + Vector3(0, y0, 0)
		for sgi in 3:
			var s0 := sgi / 3.0
			var s1 := (sgi + 1) / 3.0
			var w0 := wd * (1.0 - 0.6 * s0)
			var w1 := wd * (1.0 - 0.6 * s1)
			var a := c0 + dir * ln * s0 - tang * w0 * 0.5
			var b := c0 + dir * ln * s0 + tang * w0 * 0.5
			var c := c0 + dir * ln * s1 - tang * w1 * 0.5
			var d := c0 + dir * ln * s1 + tang * w1 * 0.5
			tri.call(a, b, c, Vector2(0, s0), Vector2(1, s0), Vector2(0, s1))
			tri.call(b, d, c, Vector2(1, s0), Vector2(1, s1), Vector2(0, s1))
	# shards: 149 single triangles + 29 two-triangle pieces
	for k in 178:
		var th := rng.randf() * TAU
		var out := Vector3(cos(th), 0, sin(th))
		var tang := Vector3(-sin(th), 0, cos(th))
		var hy: float = clamp(rng.randfn(0.32, 0.27), 0.0, 1.12)
		var rr: float = clamp(rng.randfn(0.30, 0.17), 0.01, 0.67)
		var sz: float = max(rng.randfn(0.107, 0.03), 0.04) * 0.6
		var roll := rng.randf() * TAU
		var tilt := rng.randf_range(-0.6, 0.6)
		var nrm := (out * cos(tilt) + Vector3.UP * sin(tilt)).normalized()
		var ax := tang
		var ay := nrm.cross(ax).normalized()
		var cen := out * rr + Vector3(0, hy, 0)
		var v0: float = clamp(hy / 1.12, 0.0, 0.97)
		var u0 := rng.randf()
		var pts := []
		for q in 3:
			var ang := roll + TAU * q / 3.0
			pts.append(cen + (ax * cos(ang) + ay * sin(ang)) * sz)
		tri.call(pts[0], pts[1], pts[2], Vector2(u0, v0), Vector2(u0 + 0.03, v0), Vector2(u0, v0 + 0.03))
		if k >= 149:
			var p3: Vector3 = pts[0] + pts[2] - pts[1]
			tri.call(pts[0], pts[2], p3, Vector2(u0, v0), Vector2(u0, v0 + 0.03), Vector2(u0 - 0.03, v0 + 0.03))
	st.generate_normals()
	return st.commit()


## Surface of revolution about +Y from [radius, y, v] rows; u runs round.
## Wound clockwise seen from outside (Godot's front face), so the generated
## normals point out and back-face culling keeps the outer side.
static func _lathe(profile: Array, segs: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in profile.size() - 1:
		var a: Array = profile[i]
		var b: Array = profile[i + 1]
		for j in segs:
			var u0 := float(j) / segs
			var u1 := float(j + 1) / segs
			var p00 := Vector3(cos(u0 * TAU) * a[0], a[1], sin(u0 * TAU) * a[0])
			var p10 := Vector3(cos(u1 * TAU) * a[0], a[1], sin(u1 * TAU) * a[0])
			var p01 := Vector3(cos(u0 * TAU) * b[0], b[1], sin(u0 * TAU) * b[0])
			var p11 := Vector3(cos(u1 * TAU) * b[0], b[1], sin(u1 * TAU) * b[0])
			for v: Array in [[p00, Vector2(u0, a[2])], [p10, Vector2(u1, a[2])], [p01, Vector2(u0, b[2])],
					[p10, Vector2(u1, a[2])], [p11, Vector2(u1, b[2])], [p01, Vector2(u0, b[2])]]:
				st.set_uv(v[1])
				st.add_vertex(v[0])
	st.generate_normals()
	return st.commit()


## Flat disc in XZ facing +Y, planar UV over its square bounds.
static func _disc(r: float, segs: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in segs:
		var a0 := TAU * j / segs
		var a1 := TAU * (j + 1) / segs
		for p: Vector3 in [Vector3.ZERO, Vector3(cos(a1) * r, 0, sin(a1) * r), Vector3(cos(a0) * r, 0, sin(a0) * r)]:
			st.set_normal(Vector3.UP)
			st.set_uv(Vector2(p.x / (2.0 * r) + 0.5, p.z / (2.0 * r) + 0.5))
			st.add_vertex(p)
	return st.commit()
