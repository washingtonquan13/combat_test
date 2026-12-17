extends Node3D
## LAB ONLY: the PoE2 Hydrosphere water orb (hydro_catalyst), plain water lifecycle,
## rebuilt from the .pet / .trl / .mat data studied in D:/poe2_study/notes/water_orb_hydrosphere.md.
## Own shaders and own numpy textures (bake_textures.py); no PoE2 files are used.
##
## The node sits on the ground at the orb's landing point. Everything is driven by `clock`
## (seconds, advanced by delta): travel 0-0.5, emerge 0.5, novas 1.5/2.5/3.5, end 4.5, restart 6.5.
## Ball motion and scale are the decoded rig clips: travel_01, travel_emerge_01, idle_water_01, end_01.
## Particles are GPUParticles3D running pet_emitter_process.gdshader, one per .pet emitter.

const DIR := "res://tools/water_lab/hydrosphere/"
const SH := "res://tools/water_lab/hydrosphere/shaders/"

## Decoded from rig.ast (60 fps clips of jntBnd_geo_waterball) and the .ao files; see the notes file.
## Travel distance/speed, pulse period and orb duration live in skill data that is not in the extracted
## files, so TRAVEL_FROM, T_EMERGE, NOVAS and T_END stay assumed.
const RENDER_SCALE := 0.8         # hydro_bomb_travel.ao AnimatedRender scale
const BALL_UNITS := 0.01 * RENDER_SCALE   # PoE units -> metres on the travel object
const TRAVEL_FROM := Vector3(-6.0, 0.0, 0.0)   # assumed: 6 m in 0.5 s, travelling +x
const T_EMERGE := 0.5             # assumed landing time; travel_emerge_01 + drips start here
const T_EMERGE_STOP := 1.5        # water_drips_emerge.pet: max_emitter_duration 1
const NOVAS := [1.5, 2.5, 3.5]    # water_nova pulse period 1 s (assumed)
const T_END := 4.5                # assumed orb duration
const CLIP_FPS := 60.0
const IDLE_LEN := 4.0             # idle_water_01: 240 frames, loop
const IDLE_BOB := 15.0            # idle_water_01: bone z -150 -> -165 (up) -> -150, smoothstep halves
const SPHERE_FX_UNITS := 80.0     # aux_sphere_fx sits 80 units from the ball bone: the core SphereEmitter radius
const MARKER_UNITS := 6.5         # aux_mid: exposure_marker group origin above the ground
const FADE_IN := 0.5              # hydro_grd fadein: 30 frames, smoothstep
const FADE_OUT := 1.0             # hydro_grd fadeout: 60 frames, smoothstep
const CYCLE := 6.5
## Ball bone per frame: sx, sy, sz, ty, tz in PoE bone space (z down, +y taken as the travel direction).
const RIG_TRAVEL_01 := [  # 16 frames @60: sx, sy, sz, ty, tz (PoE bone units)
	0.7, 0.7, 0.7, 0, -150,
	0.6481, 0.7667, 0.6481, 2.52, -150,
	0.5519, 0.9, 0.5519, 9.36, -150,
	0.5, 1, 0.5, 19.44, -150,
	0.5, 1.0498, 0.5, 31.68, -150,
	0.5, 1.0984, 0.5, 45, -150,
	0.5, 1.1444, 0.5, 58.32, -150,
	0.5, 1.1868, 0.5, 70.56, -150,
	0.5, 1.2243, 0.5, 80.64, -150,
	0.5, 1.2556, 0.5, 87.48, -150,
	0.5, 1.2794, 0.5, 90, -150,
	0.5, 1.2947, 0.5, 80.64, -150,
	0.5, 1.3, 0.5, 58.32, -150,
	0.5, 1.0926, 0.5, 31.68, -150,
	0.5, 0.7074, 0.5, 9.36, -150,
	0.5, 0.5, 0.5, 0, -150]
const RIG_TRAVEL_EMERGE_01 := [  # 16 frames @60: sx, sy, sz, ty, tz (PoE bone units)
	0.35, 0.35, 0.35, 0, -150,
	0.402, 0.402, 0.402, 0, -150,
	0.526, 0.526, 0.526, 0, -150,
	0.674, 0.674, 0.674, 0, -150,
	0.798, 0.798, 0.798, 0, -150,
	0.85, 0.85, 0.85, 0, -150,
	0.8458, 0.8458, 0.8458, 0, -150,
	0.8344, 0.8344, 0.8344, 0, -150,
	0.8176, 0.8176, 0.8176, 0, -150,
	0.7972, 0.7972, 0.7972, 0, -150,
	0.775, 0.775, 0.775, 0, -150,
	0.7528, 0.7528, 0.7528, 0, -150,
	0.7324, 0.7324, 0.7324, 0, -150,
	0.7156, 0.7156, 0.7156, 0, -150,
	0.7042, 0.7042, 0.7042, 0, -150,
	0.7, 0.7, 0.7, 0, -150]
const RIG_END_01 := [  # 36 frames @60: sx, sy, sz, ty, tz (PoE bone units)
	0.7, 0.7, 0.7, 0, -150,
	0.6995, 0.6995, 0.6995, 0, -150,
	0.6982, 0.6982, 0.6982, 0, -150,
	0.6961, 0.6961, 0.6961, 0, -150,
	0.6932, 0.6932, 0.6932, 0, -150,
	0.6896, 0.6896, 0.6896, 0, -150,
	0.6854, 0.6854, 0.6854, 0, -150,
	0.6807, 0.6807, 0.6807, 0, -150,
	0.6754, 0.6754, 0.6754, 0, -150,
	0.6698, 0.6698, 0.6698, 0, -150,
	0.6637, 0.6637, 0.6637, 0, -150,
	0.6573, 0.6573, 0.6573, 0, -150,
	0.6507, 0.6507, 0.6507, 0, -150,
	0.6439, 0.6439, 0.6439, 0, -150,
	0.637, 0.637, 0.637, 0, -150,
	0.63, 0.63, 0.63, 0, -150,
	0.623, 0.623, 0.623, 0, -150,
	0.6161, 0.6161, 0.6161, 0, -150,
	0.6093, 0.6093, 0.6093, 0, -150,
	0.6027, 0.6027, 0.6027, 0, -150,
	0.5963, 0.5963, 0.5963, 0, -150,
	0.5902, 0.5902, 0.5902, 0, -150,
	0.5846, 0.5846, 0.5846, 0, -150,
	0.5793, 0.5793, 0.5793, 0, -150,
	0.5746, 0.5746, 0.5746, 0, -150,
	0.5704, 0.5704, 0.5704, 0, -150,
	0.5668, 0.5668, 0.5668, 0, -150,
	0.5639, 0.5639, 0.5639, 0, -150,
	0.5618, 0.5618, 0.5618, 0, -150,
	0.5605, 0.5605, 0.5605, 0, -150,
	0.56, 0.56, 0.56, 0, -150,
	0.56, 0.56, 0.56, 0, -150,
	0.56, 0.56, 0.56, 0, -150,
	0.56, 0.56, 0.56, 0, -150,
	0.56, 0.56, 0.56, 0, -150,
	0.56, 0.56, 0.56, 0, -150]
const END_LEN := 35.0 / CLIP_FPS   # end_01: 35 frames = 0.583 s; no visibility key, the object ends with it
const PRIO_GROUND := 0
const PRIO_BLEND := 1
const PRIO_ADD := 2
const PRIO_SHIMMER := 3

## Curves are flat arrays of (t, value, key type) triplets, PoE spline key types: L Linear, F Flat, S Smooth
## (evaluated by poe_curve() in the process shader and _curve() here). Up to 8 keys.
const L := 0
const F := 1
const S := 2
const SPLASH_STRETCH_ARRIVE := [0.0, 1.13068, L, 0.166667, 1.25242, L, 0.333333, 1.35677, L, 0.5, 1.44372, L,
	0.666667, 1.53068, L, 0.833333, 1.58285, L, 1.0, 1.61764, L]
const SPLASH_STRETCH_DRIPS := [0.0, 0.678261, L, 0.166667, 0.8, L, 0.333333, 0.904348, L, 0.5, 0.991304, L,
	0.666667, 1.07826, L, 0.833333, 1.13043, L, 1.0, 1.16522, L]
const SPLASH_SCALE := [0.0, 0.0, L, 0.189076, 35.1538, S, 1.0, 66.1719, S]
const FADE_SS := [0.0, 1.0, S, 1.0, 0.0, S]
const FADE_LS := [0.0, 1.0, L, 1.0, 0.0, S]
const CIRC_SCALE := [0.0, 55.0, L, 1.0, 147.0, S]
const CIRC_STRETCH := [0.0, 1.0, S, 1.0, 1.55, L]
const DROPLET_SCALE := [0.0, 0.0, L, 0.193277, 0.174773, S, 1.0, 0.0, L]
const ONE := [0.0, 1.0, L]
const ZERO := [0.0, 0.0, L]

## Emitter table fields (PoE .pet field in brackets; dump: hydro_dump/pets.txt):
##   mat / mesh: lab draw material and mesh for [material] / [mesh_filename] ("quad" = no mesh, a sprite).
##   facing: process-shader graph from [facing_type] + mesh + [rotation_lock_type]: 0 FaceCamera, 1 FaceCamera with
##     Velocity lock, 2 XYLock sprite, 3 XZLock sprite, 4 mesh_xy / mesh_xz, 5 mesh_xy_velocity.
##   lock: [rotation_lock_type] 0 Random, 1 Velocity, 2 FixedLocal.  shape: 0 Point, 1 Sphere, 2 Line, 3 Circle.
##   bones: the .ao bone group.  cone: [scatter_cone_size].  pps / max_em / infinite: [particles_per_second],
##   [max_emitter_duration], [is_infinite].  life / life_var: [lifetime] + variance.
##   vel / vel_up / acc / scale / stretch / alpha: curves of [velocity_along], [velocity_up], [up_acceleration],
##   [scale], [stretch], [colour] alpha; var = their variances in that order.  rot_var: [rotation_speed] variance
##   (curve 0).  emit_scale / emit_alpha: [emit_scale], [emit_colour] alpha.  flip_x / flip_y / flip_mode
##   (0 none given = flip.txt, 1 Mirror_Old, 2 Rotate).  ero / ero_max: [rotation_offset(_max)] degrees;
##   mro_min / mro_max: [instance_rotation_offset_min/max] degrees; mpo_min / mpo_max:
##   [instance_position_offset_min/max]; epo_min / epo_max: [position_offset_min/max]; poff: [particle_offset].
## UNSETTLED (in the data, semantics not decoded, so not applied): emit_interval, scale_interval_durations,
## scale_duration_to_parent / scale_particle_duration, anim_speed_scale_on_death, update_speed_threshold (would
## be x max(1, |emitter velocity| / 300) = 1 here: the emitters that have it start once the orb is static).

## water_travel_arrive.pet (group travel_group: jntBnd_geo_waterball -> root).
const ARRIVE := [
	# PoE: LineEmitter, emit_interval "1 0 0.225 0 1" + scale_interval_durations 1 UNSETTLED (not applied).
	{"mat": "splash_blend", "mesh": "quad", "facing": 0, "lock": 0, "shape": 2, "bones": "travel", "cone": PI,
		"pps": 9746.61, "max_em": 0.001, "life": 1.5, "life_var": 0.25, "vel": [0.0, 0.434782, L], "vel_up": ZERO,
		"acc": [0.0, -199.157, S, 1.0, -506.23, L], "scale": SPLASH_SCALE, "stretch": SPLASH_STRETCH_ARRIVE,
		"alpha": FADE_SS, "var": [0.26087, 0.0, 80.0, 15.0, 0.0869565, 0.0], "rot_var": 0.26087, "emit_scale": 2.0,
		"flip_x": true, "flip_y": true},
	{"mat": "splash_blend", "mesh": "quad", "facing": 1, "lock": 1, "shape": 0, "bones": "travel", "cone": 0.494362,
		"pps": 7071.07, "max_em": 0.001, "life": 1.5, "life_var": 0.25, "vel": [0.0, 154.116, L, 1.0, 0.99998, S],
		"vel_up": ZERO, "acc": ZERO, "scale": [0.0, 26.1537, L, 1.0, 66.1719, S],
		"stretch": [0.0, 1.13068, L, 0.166667, 1.25242, L, 0.333333, 1.35677, L, 0.5, 1.44372, L,
			0.789916, 1.21905, S, 1.0, 0.561905, S],
		"alpha": FADE_SS, "var": [0.1, 0.0, 0.0, 15.0, 0.25, 0.0], "rot_var": 0.26087, "emit_scale": 2.0,
		"flip_x": true, "flip_y": true, "poff": Vector2(0.2, 0.0)},
	{"mat": "circ", "mesh": "quad", "facing": 2, "lock": 0, "shape": 0, "bones": "travel", "cone": PI,
		"pps": 277.714, "max_em": 0.01, "life": 1.0, "life_var": 0.25, "vel": ZERO, "vel_up": ZERO, "acc": ZERO,
		"scale": CIRC_SCALE, "stretch": ONE, "alpha": FADE_LS, "var": [0.0, 0.0, 0.0, 1.5, 0.104348, 0.0],
		"rot_var": 0.01, "emit_scale": 2.5, "flip_x": true},
	# PoE: no lock_mode line in this emitter (unlike the others); unlocked like the rest.
	{"mat": "shimmer", "mesh": "sphere", "facing": 5, "lock": 1, "shape": 0, "bones": "travel", "cone": 0.0,
		"pps": 10.0, "max_em": 0.1, "life": 0.35, "life_var": 0.0, "vel": [0.0, 0.0100002, L, 1.0, 0.00999832, L],
		"vel_up": ZERO, "acc": ZERO, "scale": [0.0, 0.714286, L, 1.0, 1.71429, S], "stretch": ONE,
		"alpha": [0.0, 1.0, L, 0.245192, 0.231183, S, 1.0, 0.0, S], "var": [0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
		"emit_scale": 1.0, "flip_mode": 2},
]

## water_drips.pet (infinite from emerge; group core = jntBnd_geo_waterball, aux_sphere_fx).
const DRIPS := [
	{"mat": "droplet", "mesh": "sphere", "facing": 5, "lock": 1, "shape": 1, "bones": "core", "cone": 0.0,
		"pps": 18.1274, "max_em": 1.0, "infinite": true, "life": 1.25, "life_var": 0.05,
		"vel": [0.0, -5.09372, L, 1.0, -2.59375, S], "vel_up": ZERO, "acc": [0.0, 65.1953, L, 1.0, 65.1953, L],
		"scale": DROPLET_SCALE, "stretch": [0.0, 1.0, S, 1.0, 1.5, L], "alpha": ONE,
		"var": [1.35, 0.0, 1.5, 0.02, 0.04, 0.0], "rot_var": 5.0, "emit_scale": 0.215,
		"flip_x": true, "flip_y": true, "flip_mode": 1,
		"mro_min": Vector3(-180, -180, -180), "mro_max": Vector3(180, 180, 180),
		"mpo_min": Vector3(-25, -25, 0), "mpo_max": Vector3(25, 25, 0)},
	# PoE: anim_speed_scale_on_death 2 UNSETTLED (not applied).
	{"mat": "circ", "mesh": "quad", "facing": 0, "lock": 0, "shape": 1, "bones": "core", "cone": PI,
		"pps": 4.29688, "max_em": 0.01, "infinite": true, "life": 1.0, "life_var": 0.25, "vel": ZERO, "vel_up": ZERO,
		"acc": [0.0, 25.0, S, 1.0, 25.0, L], "scale": CIRC_SCALE, "stretch": CIRC_STRETCH, "alpha": FADE_LS,
		"var": [0.0, 0.0, 0.0, 1.5, 0.104348, 0.0], "rot_var": 0.5, "emit_scale": 0.7, "flip_x": true},
	{"mat": "splash_blend", "mesh": "quad", "facing": 0, "lock": 0, "shape": 1, "bones": "core", "cone": PI,
		"pps": 15.0476, "max_em": 0.01, "infinite": true, "life": 1.5, "life_var": 0.25,
		"vel": [0.0, 0.434782, L], "vel_up": ZERO, "acc": [0.0, 0.000244141, S, 1.0, 80.0002, L],
		"scale": SPLASH_SCALE, "stretch": SPLASH_STRETCH_DRIPS, "alpha": FADE_SS,
		"var": [0.26087, 0.0, 80.0, 25.0, 0.0869565, 0.0], "rot_var": 0.26087, "emit_scale": 1.42969,
		"flip_x": true, "flip_y": true},
	{"mat": "energy", "mesh": "dome", "facing": 4, "lock": 2, "shape": 0, "bones": "core", "cone": 0.0,
		"pps": 2.42188, "max_em": 1.0, "infinite": true, "life": 1.0, "life_var": 0.0, "vel": ZERO, "vel_up": ZERO,
		"acc": ZERO, "scale": [0.0, 1.25977, L, 1.0, 1.40976, S], "stretch": [0.0, 1.15, S, 1.0, 1.25, L],
		"alpha": [0.0, 0.0, L, 0.360662, 1.0, S, 1.0, 0.0, L], "var": [0.0, 0.0, 0.0, 0.0, 0.2, 0.0],
		"emit_scale": 1.15, "emit_alpha": 0.607759, "flip_x": true, "flip_mode": 2,
		"ero": Vector3(0, -179.999, 0), "ero_max": Vector3(0, 179.999, 0),
		"mro_min": Vector3(-2.5, -2.5, -180), "mro_max": Vector3(2.5, 2.5, 180),
		"mpo_min": Vector3(0, 0, 75), "mpo_max": Vector3(0, 0, 75)},
]

## water_drips_emerge.pet (max_emitter_duration 1 from emerge, group core).
const EMERGE := [
	{"mat": "droplet", "mesh": "sphere", "facing": 5, "lock": 1, "shape": 1, "bones": "core", "cone": 0.0,
		"pps": 18.1274, "max_em": 1.0, "life": 1.0, "life_var": 0.05,
		"vel": [0.0, -5.09372, L, 1.0, -2.59375, S], "vel_up": ZERO, "acc": [0.0, -501.5, S, 1.0, -500.0, L],
		"scale": DROPLET_SCALE, "stretch": [0.0, 1.0, S, 1.0, 1.5, L], "alpha": ONE,
		"var": [1.35, 0.0, 1.5, 0.02, 0.04, 0.0], "rot_var": 5.0, "emit_scale": 0.215,
		"flip_x": true, "flip_y": true, "flip_mode": 1,
		"mro_min": Vector3(-180, -180, -180), "mro_max": Vector3(180, 180, 180),
		"mpo_min": Vector3(-25, -25, 0), "mpo_max": Vector3(25, 25, 0)},
	{"mat": "circ", "mesh": "quad", "facing": 0, "lock": 0, "shape": 1, "bones": "core", "cone": PI,
		"pps": 18.6667, "max_em": 1.0, "life": 1.0, "life_var": 0.25, "vel": ZERO, "vel_up": ZERO,
		"acc": [0.0, -65.3571, S, 1.0, -250.0, S], "scale": CIRC_SCALE, "stretch": CIRC_STRETCH, "alpha": FADE_LS,
		"var": [0.0, 0.0, 0.0, 1.5, 0.104348, 0.0], "rot_var": 0.5, "emit_scale": 0.7, "flip_x": true},
	# PoE: particles_per_second [0: 41.6571 L, 1: 39.8571 L] over the emitter phase (amount_ratio in _events).
	{"mat": "splash_blend", "mesh": "quad", "facing": 0, "lock": 0, "shape": 1, "bones": "core", "cone": PI,
		"pps": 41.6571, "pps_end": 39.8571, "max_em": 1.0, "life": 1.5, "life_var": 0.25, "vel": [0.0, 0.434782, L], "vel_up": ZERO,
		"acc": [0.0, -199.157, S, 1.0, -506.23, L], "scale": SPLASH_SCALE, "stretch": SPLASH_STRETCH_ARRIVE,
		"alpha": FADE_SS, "var": [0.26087, 0.0, 80.0, 15.0, 0.0869565, 0.0], "rot_var": 0.26087,
		"emit_scale": 1.42969, "flip_x": true, "flip_y": true},
]

## exposure_marker.pet (hydro_grd group line = aux_mid -> aux_line, infinite from fadein; tessellated sprite mesh).
## UNSETTLED: rotation_offset -90 0 0 through mesh_xy (F . Rx . F before the mesh) would stand the flat
## fx_particleSpriteTesselated (z = 0 in the .fmt) on edge; the ring material measures world xy distance, which
## needs it flat. The value is kept in the table but MARKER_APPLY_ROTATION_OFFSET leaves it off (INFERRED).
const MARKER_APPLY_ROTATION_OFFSET := false
const MARKER := [
	{"mat": "marker", "mesh": "tess", "facing": 4, "lock": 2, "shape": 0, "bones": "line", "cone": 1.0,
		"pps": 4.57143, "max_em": 0.01, "infinite": true, "life": 1.0, "life_var": 0.0, "vel": ZERO, "vel_up": ZERO,
		"acc": ZERO, "scale": [0.0, 0.0, S, 0.0378151, 8.0, S, 1.0, 12.7, S], "stretch": [0.0, 1.0, L, 1.0, 1.0, L],
		"alpha": [0.0, 0.0, L, 0.591346, 0.607527, S, 1.0, 0.0, S], "var": [0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
		"emit_scale": 0.18, "flip_mode": 1, "ero": Vector3(-90, 0, 0), "ero_max": Vector3(-90, 0, 0),
		"mro_min": Vector3(0, 0, -180), "mro_max": Vector3(0, 0, 180)},
]

## water_nova.pet (group nova = root -> aux_line, two bones).
const NOVA := [
	{"mat": "shimmer", "mesh": "sphere", "facing": 5, "lock": 1, "shape": 0, "bones": "nova", "cone": 0.0,
		"pps": 10.0, "max_em": 0.1, "life": 1.0, "life_var": 0.0, "vel": ZERO, "vel_up": ZERO, "acc": ZERO,
		"scale": [0.0, 0.0, L, 0.1, 3.0, L, 1.0, 4.09524, S], "stretch": [0.0, 0.0952381, L],
		"alpha": [0.0, 0.5, S, 0.0913462, 0.104839, L, 1.0, 0.0, S], "var": [0.01, 0.0, 0.0, 0.0, 0.0, 0.0],
		"emit_scale": 1.0, "flip_mode": 2, "mro_min": Vector3(0, 0, -180), "mro_max": Vector3(0, 0, 180)},
	{"mat": "nova_ring", "mesh": "quad", "facing": 2, "lock": 0, "shape": 0, "bones": "nova", "cone": 0.0,
		"pps": 10.0, "max_em": 0.1, "life": 0.6, "life_var": 0.0, "vel": ZERO, "vel_up": ZERO, "acc": ZERO,
		"scale": [0.0, 215.0, L, 0.105042, 645.0, L, 1.0, 801.933, S], "stretch": ONE, "alpha": FADE_LS,
		"var": [0.0, 0.0, 0.0, 0.0, 0.0, 0.0], "emit_scale": 1.0, "flip_x": true, "flip_y": true},
	{"mat": "splash_blend", "mesh": "quad", "facing": 2, "lock": 0, "shape": 0, "bones": "nova", "cone": PI,
		"pps": 14.2857, "max_em": 0.01, "life": 0.65, "life_var": 0.25, "vel": [0.0, 0.434782, L], "vel_up": ZERO,
		"acc": [0.0, 0.000244141, S, 1.0, -491.367, L], "scale": [0.0, 0.0, L, 0.163866, 46.6354, S, 1.0, 66.1719, S],
		"stretch": ONE, "alpha": FADE_LS, "var": [0.26087, 0.0, 80.0, 1.89, 0.05, 0.0], "rot_var": 0.26087,
		"emit_scale": 5.49048, "flip_x": true, "flip_y": true},
]

## water_nova_circle.pet (group circle = aux_circle1, aux_midcircle, aux_circle2).
const NOVA_CIRCLE := [
	{"mat": "circ", "mesh": "quad", "facing": 2, "lock": 0, "shape": 3, "bones": "circle", "cone": 0.0,
		"pps": 1244.0, "max_em": 0.01, "life": 0.5, "life_var": 0.25, "vel": [0.0, 121.84, L, 1.0, 121.84, S],
		"vel_up": ZERO, "acc": ZERO, "scale": CIRC_SCALE, "stretch": ONE, "alpha": FADE_LS,
		"var": [0.0, 0.0, 0.0, 1.5, 0.0, 0.0], "rot_var": 0.5, "emit_scale": 0.832487, "flip_x": true},
	{"mat": "splash_add", "mesh": "quad", "facing": 0, "lock": 0, "shape": 3, "bones": "circle", "cone": 0.0,
		"pps": 2157.36, "max_em": 0.01, "life": 1.5, "life_var": 0.25,
		"vel": [0.0, 851.0, S, 0.172269, 228.261, S, 1.0, 0.000160694, S], "vel_up": ZERO,
		"acc": [0.0, -65.3571, S, 1.0, -250.0, S], "scale": CIRC_SCALE, "stretch": CIRC_STRETCH, "alpha": FADE_LS,
		"var": [32.31, 0.0, 0.0, 1.5, 0.104348, 0.0], "rot_var": 0.5, "emit_scale": 0.923858, "flip_x": true},
]

## DATA ONLY (not in the lab timeline; no cold_wisp / impact_dir material or fx_cyl01 mesh in the lab):
## water_wave_impact.ao (scale 0.4): water_nova_impact.pet on group box (AxisAlignedBoxEmitter, aux_box_01..03)
## and water_wave_impact.pet on group impact (root, aux_circle2).
const NOVA_IMPACT := [
	{"mat": "circ", "mesh": "quad", "facing": 0, "lock": 0, "shape": -1, "bones": "box", "cone": 0.143525,
		"pps": 345.781, "max_em": 0.01, "life": 1.0, "life_var": 0.25, "vel": [0.0, 342.8, L, 1.0, -37.9571, S],
		"vel_up": ZERO, "acc": [0.0, -258.883, S, 1.0, -502.538, L], "scale": [0.0, 95.075, L, 1.0, 147.0, S],
		"stretch": CIRC_STRETCH, "alpha": FADE_LS, "var": [45.0, 0.0, 194.16, 22.66, 0.104348, 0.0],
		"rot_var": 0.5, "flip_x": true, "scale_duration_to_parent": 1},
	{"mat": "splash_blend", "mesh": "quad", "facing": 0, "lock": 0, "shape": -1, "bones": "box", "cone": 0.239208,
		"pps": 710.255, "max_em": 0.01, "life": 1.5, "life_var": 0.25, "vel": [0.0, 233.503, L, 1.0, 101.523, S],
		"vel_up": ZERO, "acc": [0.0, -269.746, S, 1.0, -977.563, L], "scale": SPLASH_SCALE,
		"stretch": SPLASH_STRETCH_DRIPS, "alpha": FADE_SS, "var": [0.26087, 0.0, 147.57, 25.0, 0.0869565, 0.0],
		"rot_var": 0.26087, "emit_scale": 2.0, "flip_x": true, "flip_y": true, "scale_duration_to_parent": 1},
	{"mat": "cold_wisp", "mesh": "quad", "facing": 1, "lock": 1, "shape": -1, "bones": "box", "cone": 0.0,
		"pps": 972.0, "max_em": 0.01, "life": 1.0, "life_var": 0.25,
		"vel": [0.0, 434.158, S, 0.155462, 154.586, S, 1.0, 66.2109, S], "vel_up": ZERO, "acc": ZERO,
		"scale": [0.0, 37.812, L, 1.0, 73.8789, S], "stretch": [0.0, 0.0, L, 0.0756303, 1.25, L, 1.0, 1.4, S],
		"alpha": FADE_LS, "colour_rgb": Color(1, 1, 1.3), "var": [15.0, 0.0, 0.0, 5.0, 0.05, 0.1], "emit_scale": 2.0,
		"flip_x": true, "poff": Vector2(0.0, -0.15), "epo_min": Vector3(0, -50, 0), "epo_max": Vector3(0, -50, 0),
		"anim_speed": 0.0},
]
const WAVE_IMPACT := [
	{"mat": "splash_blend", "mesh": "quad", "facing": 0, "lock": 0, "shape": 0, "bones": "impact", "cone": 0.0,
		"pps": 140.187, "max_em": 0.01, "life": 1.5, "life_var": 0.25, "vel": [0.0, -200.0, L, 1.0, -49.2474, S],
		"vel_up": ZERO, "acc": [0.0, -269.746, S, 1.0, -122.176, L], "scale": SPLASH_SCALE,
		"stretch": SPLASH_STRETCH_DRIPS, "alpha": FADE_SS, "var": [29.07, 0.0, 147.57, 7.4, 0.0869565, 0.0],
		"rot_var": 0.26087, "emit_scale": 2.77157, "flip_x": true, "flip_y": true, "scale_duration_to_parent": 1},
	{"mat": "impact_dir", "mesh": "fx_cyl01", "facing": 4, "lock": 2, "shape": 0, "bones": "impact", "cone": 0.0,
		"pps": 616.647, "max_em": 0.01, "life": 0.7, "life_var": 0.25, "vel": ZERO, "vel_up": ZERO, "acc": ZERO,
		"scale": [0.0, 0.4, L, 1.0, 0.465, S], "stretch": [0.0, 0.0, L, 1.0, 4.0, S],
		"alpha": [0.0, 1.0, S, 0.259615, 0.306358, S, 1.0, 0.0, S], "var": [0.0, 0.0, 0.0, 0.05, 0.5, 0.0],
		"emit_scale": 1.25, "flip_x": true, "flip_mode": 2, "ero": Vector3(180, 0, 0), "ero_max": Vector3(180, 0, 0),
		"mro_min": Vector3(0, -180, 0), "mro_max": Vector3(0, 180, 0),
		"mpo_min": Vector3(-25, 0, -25), "mpo_max": Vector3(25, 0, 25)},
]

## Bone groups (rig.ast bind pose; positions in PoE units relative to the emitter node, which sits on the
## group's first bone or the object root). Travel-object groups (travel, core) are set per frame in _update_ball.
const BONE_LINE := [Vector3(0, 0, 0), Vector3(0, 0, -26.38)]            # aux_mid (0,0,-6.5) -> aux_line (0,0,-32.88)
const BONE_NOVA := [Vector3(0, 0, 0), Vector3(0, 0, -32.88)]            # root -> aux_line
const BONE_CIRCLE := [Vector3(-35, 0, 0), Vector3(0, 0, 6.5), Vector3(0, -35, 0)]  # aux_circle1, aux_midcircle, aux_circle2

## water_trl.trl on main_trl (ball centre) during travel.
const TRAIL_SEGMENT_UNITS := 30.0
const TRAIL_SEGMENT_LIFE := 1.0
const TRAIL_WIDTH := [0.0, 60.9137, L, 1.0, 85.0254, S]     # PoE: water_trl.trl scale
const TRAIL_ALPHA := [0.0, 1.0, S, 1.0, 0.150289, S]        # PoE: water_trl.trl color alpha (key 0 is Smooth)
const TRAIL_EMIT_SCALE := 2.0
const TRAIL_TEXTURE_STRETCH := 0.25

@export var loop := true
@export var playing := true

var clock := 0.0
var _tex := {}
var _obj_root: Node3D            # hydro_bomb_travel object root (on the ground)
var _ball_root: Node3D           # jntBnd_geo_waterball (ball centre); emitters ride it unscaled
var _ball: MeshInstance3D
var _ground_mat: ShaderMaterial
var _arrive_sets: Array = []      # two instances: the burst fires at travel start and again at emerge
var _drips: Array[GPUParticles3D] = []
var _emerge: Array[GPUParticles3D] = []
var _marker: Array[GPUParticles3D] = []
var _nova_sets: Array = []        # two instances alternate so a pulse never cuts the last one short
var _nova_count := 0
var _trail_mesh: ImmediateMesh
var _trail_mat: ShaderMaterial
var _trail_points: Array = []     # [Vector3 position, float age, float distance_units]
var _trail_on := false
var _trail_dist := 0.0
var _trail_last := Vector3.ZERO
var _proc_shader: Shader
var _proc_mats: Array[ShaderMaterial] = []   # every emitter's process material (camera uniforms per frame)
var _meshes := {}


func _ready() -> void:
	_load_textures()
	_proc_shader = load(DIR + "pet_emitter_process.gdshader")
	_build()
	restart_cycle()


func _process(delta: float) -> void:
	if not playing:
		return
	advance(delta)


## Moves the lifecycle forward by `delta` seconds: events, ball, trail, ground.
func advance(delta: float) -> void:
	var prev := clock
	clock += delta
	_events(prev, clock)
	_update_ball()
	_update_trail(delta)
	_update_ground()
	_update_camera()
	if loop and clock >= CYCLE:
		restart_cycle()


func restart_cycle() -> void:
	clock = 0.0
	_nova_count = 0
	_events(-1.0, 0.0)
	_update_ball()
	_update_ground()
	_update_camera()


## PoE CameraFacingBasis reads the camera position and up vector; the process shader gets them per frame.
func _update_camera() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var pos := cam.global_position
	var up := cam.global_basis.y
	for pm: ShaderMaterial in _proc_mats:
		pm.set_shader_parameter("cam_pos", pos)
		pm.set_shader_parameter("cam_up", up)


# ------------------------------------------------------------------ timeline

func _crossed(prev: float, now: float, at: float) -> bool:
	return prev < at and now >= at


func _events(prev: float, now: float) -> void:
	if _crossed(prev, now, 0.0):
		for p: GPUParticles3D in _drips + _marker + _emerge:
			p.emitting = false
		_update_ball()
		_fire(_arrive_sets[0], _ball_root.global_position)
		_trail_points.clear()
		_trail_on = true
		_trail_dist = 0.0
		_trail_last = _ball_root.global_position
		_trail_points.append([_trail_last, 0.0, 0.0])
	if _crossed(prev, now, T_EMERGE):
		_update_ball()
		_trail_on = false
		_fire(_arrive_sets[1], _ball_root.global_position)
		for p: GPUParticles3D in _drips + _emerge + _marker:
			p.emitting = true
	if _crossed(prev, now, T_EMERGE_STOP):
		for p: GPUParticles3D in _emerge:
			p.emitting = false
	for t: float in NOVAS:
		if _crossed(prev, now, t):
			_fire(_nova_sets[_nova_count % 2], global_position)
			_nova_count += 1
	if _crossed(prev, now, T_END):
		for p: GPUParticles3D in _drips + _marker:
			p.emitting = false
	# water_drips_emerge #3: particles_per_second 41.66 -> 39.86 over the emitter's 1 s.
	if now >= T_EMERGE and now < T_EMERGE_STOP:
		var k := (now - T_EMERGE) / (T_EMERGE_STOP - T_EMERGE)
		_emerge[2].amount_ratio = lerpf(41.6571, 39.8571, k) / 41.6571


func _fire(group: Array, _at: Vector3) -> void:
	for p: GPUParticles3D in group:
		p.restart()


func _update_ball() -> void:
	var t := clock
	var k := clampf(t / T_EMERGE, 0.0, 1.0)
	_obj_root.position = TRAVEL_FROM.lerp(Vector3.ZERO, k)
	# Bone pose: sx, sy, sz, ty, tz.
	var b: Array
	if t < T_EMERGE:
		b = _clip(RIG_TRAVEL_01, t)               # plays once, holds its last frame
	elif t < T_EMERGE + 15.0 / CLIP_FPS:
		b = _clip(RIG_TRAVEL_EMERGE_01, t - T_EMERGE)
	elif t < T_END:
		var ph := fmod(t - T_EMERGE - 15.0 / CLIP_FPS, IDLE_LEN) / (IDLE_LEN * 0.5)
		var w := ph if ph < 1.0 else 2.0 - ph
		b = [0.7, 0.7, 0.7, 0.0, -150.0 - IDLE_BOB * w * w * (3.0 - 2.0 * w)]
	else:
		b = _clip(RIG_END_01, t - T_END)
	var visible_now := t < T_END + END_LEN
	# PoE (x, y, z-down) -> Godot (x, -z, y); the object is yawed so PoE +y (travel) points along world +x.
	_ball_root.position = Vector3(0.0, -b[4], b[3]) * BALL_UNITS
	_ball.visible = visible_now
	_ball.scale = Vector3(b[0], b[2], b[1]) * RENDER_SCALE
	# Group core = (jntBnd_geo_waterball, aux_sphere_fx): aux_sphere_fx sits 80 units along the ball bone's x, so
	# it moves with the bone scale (SphereEmitter radius = |b1 - b0|).
	for p: GPUParticles3D in _drips + _emerge:
		(p.process_material as ShaderMaterial).set_shader_parameter("b1",
			Vector3(SPHERE_FX_UNITS * float(b[0]) * BALL_UNITS, 0.0, 0.0))
	# Group travel_group = (jntBnd_geo_waterball, root): ball centre -> object root on the ground.
	for grp: Array in _arrive_sets:
		for p: GPUParticles3D in grp:
			(p.process_material as ShaderMaterial).set_shader_parameter("b1", -_ball_root.position)


## Ball-bone pose at time t into a clip table (5 values per frame, linear between frames, last frame held).
static func _clip(table: Array, t: float) -> Array:
	var n := int(table.size() / 5.0)
	var f := clampf(t * CLIP_FPS, 0.0, float(n - 1))
	var i := mini(int(f), n - 2)
	var w := f - float(i)
	var out: Array = []
	for c in 5:
		out.append(lerpf(table[i * 5 + c], table[(i + 1) * 5 + c], w))
	return out


func _update_ground() -> void:
	var t := clock
	var f := 0.0
	if t >= T_EMERGE and t < T_END:
		f = smoothstep(0.0, 1.0, (t - T_EMERGE) / FADE_IN)        # fadein: g5 0 -> 1, smoothstep
	elif t >= T_END:
		f = 1.0 - smoothstep(0.0, 1.0, (t - T_END) / FADE_OUT)    # fadeout: g5 1 -> 0, smoothstep
	_ground_mat.set_shader_parameter("fade", f)


func _update_trail(delta: float) -> void:
	for pt: Array in _trail_points:
		pt[1] += delta
	while _trail_points.size() > 0 and _trail_points[0][1] >= TRAIL_SEGMENT_LIFE:
		_trail_points.pop_front()
	var head := _ball_root.global_position
	if _trail_on:
		var step := TRAIL_SEGMENT_UNITS * BALL_UNITS
		var d := _trail_last.distance_to(head)
		while d >= step:
			_trail_last = _trail_last.move_toward(head, step)
			_trail_dist += TRAIL_SEGMENT_UNITS * RENDER_SCALE
			_trail_points.append([_trail_last, 0.0, _trail_dist])
			d -= step
	_draw_trail(head)


func _draw_trail(head: Vector3) -> void:
	_trail_mesh.clear_surfaces()
	var pts: Array = _trail_points.duplicate()
	if _trail_on:
		pts.append([head, 0.0, _trail_dist + _trail_last.distance_to(head) * 100.0])
	if pts.size() < 2:
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var eye := cam.global_position
	_trail_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP, _trail_mat)
	for i in pts.size():
		var p: Vector3 = pts[i][0]
		var age: float = clampf(pts[i][1] / TRAIL_SEGMENT_LIFE, 0.0, 1.0)
		var a: Vector3 = pts[maxi(i - 1, 0)][0]
		var b: Vector3 = pts[mini(i + 1, pts.size() - 1)][0]
		var tangent := (b - a).normalized()
		if tangent.length() < 0.5:
			tangent = Vector3.RIGHT
		var to_eye := (eye - p).normalized()
		var side := tangent.cross(to_eye).normalized()
		var w := _curve(TRAIL_WIDTH, age) * TRAIL_EMIT_SCALE * BALL_UNITS
		var alpha := _curve(TRAIL_ALPHA, age)
		# uv_mode 1: U runs with distance travelled (texture_stretch 0.25 per 100 units, assumed).
		var u: float = pts[i][2] / 100.0 * TRAIL_TEXTURE_STRETCH
		for j in 2:
			_trail_mesh.surface_set_color(Color(1, 1, 1, alpha))
			_trail_mesh.surface_set_normal(to_eye)
			_trail_mesh.surface_set_tangent(Plane(tangent, 1.0))
			_trail_mesh.surface_set_uv(Vector2(u, float(j)))
			_trail_mesh.surface_add_vertex(p + side * w * (float(j) - 0.5))
	_trail_mesh.surface_end()


## PoE spline (same as poe_curve() in the process shader and siren_curve4k): key types L / F / S.
## Flat: slope 0. Smooth: middle key (v_next - v_prev) / (t_next - t_prev), end key 0. Linear: unconstrained.
## Segment with no constrained end: line; one: quadratic; both: cubic Hermite.
static func _curve(c: Array, t: float) -> float:
	var n := int(c.size() / 3.0)
	if n == 1 or t <= c[0]:
		return c[1]
	if t >= c[n * 3 - 3]:
		return c[n * 3 - 2]
	var i := 0
	for j in n - 1:
		if t >= c[j * 3]:
			i = j
	var h := maxf(c[i * 3 + 3] - c[i * 3], 1e-5)
	var u := clampf((t - c[i * 3]) / h, 0.0, 1.0)
	var p0: float = c[i * 3 + 1]
	var p1: float = c[i * 3 + 4]
	var c0: bool = c[i * 3 + 2] > 0
	var c1: bool = c[i * 3 + 5] > 0
	var d0 := _key_slope(c, i, n) * h
	var d1 := _key_slope(c, i + 1, n) * h
	if not c0 and not c1:
		return lerpf(p0, p1, u)
	if c0 and not c1:
		return p0 + d0 * u + (p1 - p0 - d0) * u * u
	if c1 and not c0:
		return p0 + (2.0 * (p1 - p0) - d1) * u + (d1 - (p1 - p0)) * u * u
	var u2 := u * u
	var u3 := u2 * u
	return (2.0 * u3 - 3.0 * u2 + 1.0) * p0 + (u3 - 2.0 * u2 + u) * d0 + (-2.0 * u3 + 3.0 * u2) * p1 + (u3 - u2) * d1


static func _key_slope(c: Array, i: int, n: int) -> float:
	if int(c[i * 3 + 2]) == S and i > 0 and i < n - 1:
		return (c[i * 3 + 4] - c[i * 3 - 2]) / maxf(c[i * 3 + 3] - c[i * 3 - 3], 1e-5)
	return 0.0


# ------------------------------------------------------------------ build

## LOCAL A/B ONLY, default off: with --poe-ref=<dir> on the command line (or poe_ref_dir set), the lab reads
## PNG conversions of the original PoE2 textures from <dir> at runtime instead of our bakes. Nothing is copied
## into the project; never point this at a folder inside it.
const POE_REF := {
	"ocean_p": "ocean_v10_p_uncompressed", "ocean_norm": "ocean_v10_norm_uncompressed",
	"cusp": "cuspmap2_uncompressed", "foam_colour": "gushing_water_colour_uncompressed",
	"ocean_bubbles": "ocean_bubbles_dxt5", "splash": "water_splash_02_dxt5",
	"splash_nrm": "water_splash_02_normalaogloss_dxt5", "circular_splash": "water_circular_splash_dxt5",
	"energy": "energy_dxt5", "cellnoise": "cellnoise_01_dxt5", "noise_caustic": "noise_caustic_02_bc1",
	"ring": "aoe_ring_dxt5", "shockwave": "shockwave_bc7", "grad_radial": "grad_radial3_dxt5",
	"caustics": "caustics_uncompressed", "turbulent_flow": "turbulent_flow_bc7", "muddle": "muddle_uncompressed",
	"muddle_double": "muddle_double", "bubbles": "bubbles_bc7", "water_normal": "water_normal_dxt5",
	"perlin": "noise_perlin03_dxt5", "trail_clr": "blood_clr_dxt5", "trail_nrm": "blood_nmlao_dxt5",
}
@export var poe_ref_dir := ""
const POE_SCATTER := "D:/poe2_study/extracted/art/2dart/lookup/scattering.dds"


func _load_textures() -> void:
	var dir := ProjectSettings.globalize_path(DIR + "textures/")
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--poe-ref="):
			poe_ref_dir = a.substr(10)
	if poe_ref_dir != "":
		print("HYDRO: POE REFERENCE TEXTURES from ", poe_ref_dir)
	for name: String in ["ocean_p", "ocean_norm", "cusp", "foam_colour", "ocean_bubbles", "splash",
			"splash_nrm", "circular_splash", "energy", "cellnoise", "noise_caustic", "ring", "shockwave",
			"grad_radial", "caustics", "turbulent_flow", "muddle", "muddle_double", "bubbles",
			"water_normal", "perlin", "trail_clr", "trail_nrm"]:
		var path := dir + name + ".png"
		if poe_ref_dir != "" and POE_REF.has(name):
			path = poe_ref_dir.path_join(POE_REF[name] + ".png")
		var img := Image.load_from_file(path)
		img.generate_mipmaps()
		_tex[name] = ImageTexture.create_from_image(img)
	_tex["scatter"] = ImageTexture.create_from_image(_scatter_table())


# Scattering lookup as an RG float image. Ours: scatter_lut.png, 8-bit RGBA carrying two 16-bit values per texel
# (R,G = log2(avg scatter) over [-8, 8], B,A = rel avg path over [0, 16], high byte first), decoded here so the
# GPU filters real floats. In --poe-ref mode the original A32B32G32R32F scattering.dds is read raw at runtime.
func _scatter_table() -> Image:
	var data := PackedFloat32Array()
	data.resize(64 * 64 * 2)
	if poe_ref_dir != "" and FileAccess.file_exists(POE_SCATTER):
		var raw := FileAccess.get_file_as_bytes(POE_SCATTER)
		for i in 64 * 64:
			data[i * 2] = raw.decode_float(128 + i * 16)
			data[i * 2 + 1] = raw.decode_float(128 + i * 16 + 4)
		print("HYDRO: POE REFERENCE scattering table")
	else:
		var img := Image.load_from_file(ProjectSettings.globalize_path(DIR + "textures/scatter_lut.png"))
		img.convert(Image.FORMAT_RGBA8)
		var px := img.get_data()
		for i in 64 * 64:
			var l := float(px[i * 4] * 256 + px[i * 4 + 1]) / 65535.0
			var g := float(px[i * 4 + 2] * 256 + px[i * 4 + 3]) / 65535.0
			data[i * 2] = pow(2.0, l * 16.0 - 8.0)
			data[i * 2 + 1] = g * 16.0
	return Image.create_from_data(64, 64, false, Image.FORMAT_RGF, data.to_byte_array())


func _build() -> void:
	_meshes = {
		"quad": QuadMesh.new(),
		"plane": PlaneMesh.new(),
		"tess": _tess_plane(),
		"sphere": _cube_sphere(8, false),   # mid_sphere.fmt
		"dome": _dome(),
	}
	(_meshes["plane"] as PlaneMesh).size = Vector2.ONE
	# Ground (hydro_grd, geo_watergrdShape): flat 4x4-quad grid +-100 units, graph scale 2.5 -> 5 m square.
	# Lifted 1 cm off the lab floor against z-fighting (the original sits at 0).
	var ground := MeshInstance3D.new()
	var grid := PlaneMesh.new()
	grid.size = Vector2(5.0, 5.0)
	grid.subdivide_width = 3
	grid.subdivide_depth = 3
	ground.mesh = grid
	ground.position = Vector3(0.0, 0.01, 0.0)
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ground_mat = _mat(SH + "hs_ground.gdshader", {"water_normal": "water_normal", "grad": "grad_radial",
		"muddle": "muddle", "bubbles": "bubbles", "grit": "perlin"})
	_ground_mat.render_priority = PRIO_GROUND
	ground.material_override = _ground_mat
	add_child(ground)
	# Travel object (hydro_bomb_travel): root on the ground, yawed so PoE +y points along +x (travel).
	_obj_root = Node3D.new()
	_obj_root.name = "TravelObject"
	_obj_root.rotation.y = PI * 0.5
	add_child(_obj_root)
	# Ball bone and the ball (geo_waterballShape, water_sphere.mat): cube-sphere ~99.4 units, bone scale x 0.8.
	_ball_root = Node3D.new()
	_ball_root.name = "Ball"
	_obj_root.add_child(_ball_root)
	_ball = MeshInstance3D.new()
	_ball.mesh = _cube_sphere(32, true)
	_ball.material_override = _water_mat(SH + "hs_sphere.gdshader", false)
	_ball.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF  # blend mode OpaqueNoShadow
	_ball_root.add_child(_ball)
	# Travel-object emitters ride the ball (x0.8); arrive twice so the emerge burst keeps the travel one alive.
	for i in 2:
		_arrive_sets.append(_emitters(ARRIVE, _ball_root, RENDER_SCALE, "Arrive%d" % i))
	_drips = _typed(_emitters(DRIPS, _ball_root, RENDER_SCALE, "Drips"))
	_emerge = _typed(_emitters(EMERGE, _ball_root, RENDER_SCALE, "Emerge"))
	# Ground object (scale 1): marker.  Pulse object (scale 1): nova at the root, nova circle at aux_midcircle
	# (ground level, radius 35 = aux_circle1/2 distance).
	var ground_fx := Node3D.new()
	ground_fx.position = Vector3(0.0, MARKER_UNITS * 0.01, 0.0)   # group line starts at aux_mid
	add_child(ground_fx)
	_marker = _typed(_emitters(MARKER, ground_fx, 1.0, "Marker"))
	var nova_fx := Node3D.new()
	nova_fx.position = Vector3(0.0, 0.02, 0.0)   # NOT IN SOURCE: 2 cm lift against z-fighting (root is at 0)
	add_child(nova_fx)
	for i in 2:
		var pulse: Array = _emitters(NOVA, nova_fx, 1.0, "Nova%d" % i)
		pulse.append_array(_emitters(NOVA_CIRCLE, nova_fx, 1.0, "NovaCircle%d" % i))
		_nova_sets.append(pulse)
	# Trail ribbon.
	_trail_mesh = ImmediateMesh.new()
	var trail := MeshInstance3D.new()
	trail.mesh = _trail_mesh
	trail.top_level = true
	trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	trail.custom_aabb = AABB(Vector3(-50, -50, -50), Vector3(100, 100, 100))
	add_child(trail)
	_trail_mat = _mat(SH + "hs_trail.gdshader", {"clr_tex": "trail_clr", "nrm_tex": "trail_nrm",
		"cells": "cellnoise", "grit": "perlin", "flow_tex": "turbulent_flow", "muddle": "muddle", "caustic": "noise_caustic"})
	# NOT IN SOURCE: detail_nrm (blood_normal) has no lab bake yet; left unbound = flat.
	_trail_mat.render_priority = PRIO_ADD


func _typed(a: Array) -> Array[GPUParticles3D]:
	var out: Array[GPUParticles3D] = []
	for p in a:
		out.append(p)
	return out


func _mat(path: String, textures: Dictionary) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(path)
	for k: String in textures:
		m.set_shader_parameter(k, _tex[textures[k]])
	return m


func _water_mat(path: String, droplet: bool) -> ShaderMaterial:
	var m := _mat(path, {"sw_displ": "ocean_p", "sw_norm": "ocean_norm", "sw_cusp": "cusp",
		"sw_foam_col": "foam_colour", "sw_noise": "turbulent_flow", "sw_inner": "ocean_bubbles",
		"sw_scatter": "scatter"})
	# The graph samples mip 6 of the 1024 ocean_v10_P: the same 16-texel level on any map size.
	var pw := (_tex["ocean_p"] as ImageTexture).get_width()
	m.set_shader_parameter("sw_displ_mip", log(float(pw) / 16.0) / log(2.0))
	if droplet:
		# WaterDroplets graph parameters (water_droplets.mat).
		m.set_shader_parameter("sw_material_freq", Vector2(0.35, 0.35))
		m.set_shader_parameter("sw_displ_intensity", Vector2(0.5, 0.5))
		m.set_shader_parameter("sw_wind_velocity", Vector2(0.1, 0.1))
		m.set_shader_parameter("sw_turbulence", 500.0)
		m.set_shader_parameter("sw_foam_bias", 1.3)
		m.set_shader_parameter("field_tex", _tex["muddle_double"])  # VTX_DisplacementField flow map
	return m


func _draw_mat(kind: String, face: int) -> ShaderMaterial:
	var m: ShaderMaterial
	match kind:
		"splash_blend":
			m = _mat(SH + "hs_splash_blend.gdshader", {"splash_tex": "splash", "splash_nrm": "splash_nrm",
				"flow_tex": "turbulent_flow"})
			m.render_priority = PRIO_BLEND
		"splash_add":
			m = _mat(SH + "hs_splash_add.gdshader", {"splash_tex": "splash", "splash_nrm": "splash_nrm",
				"flow_tex": "turbulent_flow"})
			m.render_priority = PRIO_ADD
		"circ":
			m = _mat(SH + "hs_circular_splash.gdshader", {"tex": "circular_splash", "muddle2": "muddle_double",
				"flow_tex": "turbulent_flow"})
			m.render_priority = PRIO_ADD
		"shimmer":
			m = _mat(SH + "hs_caustics_shimmer.gdshader", {"tex": "caustics"})
			m.render_priority = PRIO_SHIMMER
		"droplet":
			m = _water_mat(SH + "hs_droplet.gdshader", true)
		"energy":
			m = _mat(SH + "hs_energy_waveup.gdshader", {"tex": "energy", "grit": "perlin"})
			m.render_priority = PRIO_ADD
		"marker":
			m = _mat(SH + "hs_marker_ring.gdshader", {"tex": "ring", "caustic": "noise_caustic",
				"muddle": "muddle", "flow_tex": "turbulent_flow"})
			m.set_shader_parameter("centre_world", global_position)
			m.render_priority = PRIO_ADD
		"nova_ring":
			m = _mat(SH + "hs_nova_ring.gdshader", {"tex": "ring", "shock": "shockwave", "cells": "cellnoise",
				"muddle": "muddle"})
			m.render_priority = PRIO_BLEND
	m.set_shader_parameter("face", face)
	return m


## PoE .ao bone groups as emitter-local Godot positions ("travel" / "core" b1 is set per frame in _update_ball).
static func _bones(group: String, unit_m: float) -> Array:
	match group:
		"line":
			return [_poe_vec(BONE_LINE[0], unit_m), _poe_vec(BONE_LINE[1], unit_m)]
		"nova":
			return [_poe_vec(BONE_NOVA[0], unit_m), _poe_vec(BONE_NOVA[1], unit_m)]
		"circle":
			return [_poe_vec(BONE_CIRCLE[0], unit_m), _poe_vec(BONE_CIRCLE[1], unit_m), _poe_vec(BONE_CIRCLE[2], unit_m)]
		"travel":
			return [Vector3.ZERO, Vector3(0.0, -1.2, 0.0)]
		_:  # core
			return [Vector3.ZERO, Vector3(SPHERE_FX_UNITS * 0.7 * unit_m, 0.0, 0.0)]


## PoE offsets are (x, y, z) with z pointing down; Godot is (x, up, z).
static func _poe_vec(v: Vector3, unit_m: float) -> Vector3:
	return Vector3(v.x, -v.z, v.y) * unit_m


func _emitters(table: Array, parent: Node3D, render_scale: float, tag: String) -> Array:
	var out: Array = []
	var i := 0
	for d: Dictionary in table:
		var p := _emitter(d, render_scale)
		p.name = "%s_%d" % [tag, i]
		parent.add_child(p)
		out.append(p)
		i += 1
	return out


var _emitter_n := 0

func _emitter(d: Dictionary, render_scale: float) -> GPUParticles3D:
	# INFERRED: bone positions (and so particle positions and sizes) are scaled by the object's render scale
	# (0.8 on hydro_bomb_travel); is_locked_to_bone is 0 for every emitter here, so particles live in world space.
	var unit_m := 0.01 * render_scale
	var life: float = d["life"]
	var life_var: float = d.get("life_var", 0.0)
	var p := GPUParticles3D.new()
	# Fixed seed per emitter (as the holy and siren labs): renders repeat exactly, so
	# library migrations can be checked pixel for pixel.
	_emitter_n += 1
	p.use_fixed_seed = true
	p.seed = _emitter_n * 7919 + 17
	p.lifetime = life + life_var
	p.fixed_fps = 0
	p.interpolate = false
	p.local_coords = false
	p.draw_order = GPUParticles3D.DRAW_ORDER_VIEW_DEPTH
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-12, -4, -12), Vector3(24, 14, 24))
	var pps: float = d["pps"]
	var max_em: float = d["max_em"]
	p.emitting = false
	if not d.get("infinite", false) and max_em < 0.1:
		# Burst: the emitter runs max_emitter_duration (0.001 / 0.01 s) at particles_per_second, so it spawns
		# ceil(pps x duration) at once. INFERRED: ceil (a partial particle still spawns).
		p.amount = maxi(1, ceili(pps * max_em))
		p.one_shot = true
		p.explosiveness = 1.0
	else:
		# Continuous (is_infinite, or emerge's 1 s window, stopped in _events): pool = rate x longest life.
		var rate: float = maxf(pps, d.get("pps_end", 0.0))
		p.amount = maxi(1, ceili(rate * p.lifetime))
		p.one_shot = false
		p.explosiveness = 0.0
	var pm := ShaderMaterial.new()
	pm.shader = _proc_shader
	var ck := PackedVector3Array()
	ck.resize(48)
	var cn := PackedInt32Array([0, 0, 0, 0, 0, 0])
	var curves := [d["vel"], d["vel_up"], d["acc"], d["scale"], d["stretch"], d["alpha"]]
	for c in 6:
		var arr: Array = curves[c]
		var n := int(arr.size() / 3.0)
		assert(n <= 8)
		cn[c] = n
		for k in n:
			ck[c * 8 + k] = Vector3(arr[k * 3], arr[k * 3 + 1], arr[k * 3 + 2])
	pm.set_shader_parameter("ck", ck)
	pm.set_shader_parameter("cn", cn)
	pm.set_shader_parameter("cvar", PackedFloat32Array(d["var"]))
	pm.set_shader_parameter("shape", int(d["shape"]))
	var bones := _bones(d["bones"], unit_m)
	pm.set_shader_parameter("bone_count", bones.size())
	pm.set_shader_parameter("b0", bones[0])
	pm.set_shader_parameter("b1", bones[1])
	pm.set_shader_parameter("b2", bones[2] if bones.size() > 2 else Vector3.ZERO)
	pm.set_shader_parameter("cone", float(d["cone"]))
	pm.set_shader_parameter("unit_m", unit_m)
	pm.set_shader_parameter("life", life)
	pm.set_shader_parameter("life_var", life_var)
	pm.set_shader_parameter("emit_scale", float(d.get("emit_scale", 1.0)))
	pm.set_shader_parameter("emit_colour", Color(1, 1, 1, float(d.get("emit_alpha", 1.0))))
	pm.set_shader_parameter("colour_rgb", d.get("colour_rgb", Color(1, 1, 1)))
	pm.set_shader_parameter("rot_speed", 0.0)   # PoE: rotation_speed curve is 0 in every emitter here
	pm.set_shader_parameter("rot_var", float(d.get("rot_var", 0.0)))
	pm.set_shader_parameter("rot_dir", 0)       # PoE: rotation_direction 0 everywhere
	pm.set_shader_parameter("lock", int(d["lock"]))
	pm.set_shader_parameter("facing", int(d["facing"]))
	pm.set_shader_parameter("flip_x", bool(d.get("flip_x", false)))
	pm.set_shader_parameter("flip_y", bool(d.get("flip_y", false)))
	pm.set_shader_parameter("flip_mode", int(d.get("flip_mode", 0)))
	pm.set_shader_parameter("particle_offset", d.get("poff", Vector2.ZERO))
	# INFERRED: the .pet rotation offsets are degrees (values like 179.999 / -90), converted here.
	var ero_on: bool = d["mat"] != "marker" or MARKER_APPLY_ROTATION_OFFSET
	var ero: Vector3 = d.get("ero", Vector3.ZERO) if ero_on else Vector3.ZERO
	var ero_max: Vector3 = d.get("ero_max", ero) if ero_on else Vector3.ZERO
	pm.set_shader_parameter("ero_min", ero * PI / 180.0)
	pm.set_shader_parameter("ero_max", ero_max * PI / 180.0)
	pm.set_shader_parameter("mro_min", d.get("mro_min", Vector3.ZERO) * PI / 180.0)
	pm.set_shader_parameter("mro_max", d.get("mro_max", Vector3.ZERO) * PI / 180.0)
	pm.set_shader_parameter("epo_min", d.get("epo_min", Vector3.ZERO))
	pm.set_shader_parameter("epo_max", d.get("epo_max", Vector3.ZERO))
	pm.set_shader_parameter("mpo_min", d.get("mpo_min", Vector3.ZERO))
	pm.set_shader_parameter("mpo_max", d.get("mpo_max", Vector3.ZERO))
	p.process_material = pm
	_proc_mats.append(pm)
	p.draw_pass_1 = _meshes[d["mesh"]]
	# The process shader writes the full particle matrix (sprites included), so every draw shader takes the
	# MODELVIEW path of pet_vertex (face != 0).
	p.material_override = _draw_mat(d["mat"], 1)
	return p


# ------------------------------------------------------------------ meshes

## fx_particleSpriteTesselated: a 200-unit (2.0 at mesh scale 1) flat sprite, subdivided.
func _tess_plane() -> PlaneMesh:
	var m := PlaneMesh.new()
	m.size = Vector2(2.0, 2.0)
	m.subdivide_width = 8
	m.subdivide_depth = 8
	return m


## fx_spherewave03: an open dome +-47 units wide and 100 tall (mesh units / 100), base at y 0.
## U runs round, V from the apex (0) to the rim (1).
func _dome() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var seg := 48
	var rings := 16
	for j in rings:
		for i in seg:
			var quad := [[i, j], [i + 1, j], [i + 1, j + 1], [i, j], [i + 1, j + 1], [i, j + 1]]
			for q: Array in quad:
				var u := float(q[0]) / seg
				var v := float(q[1]) / rings
				var phi := v * PI * 0.5
				var a := u * TAU
				var pos := Vector3(sin(phi) * cos(a) * 0.47, cos(phi) * 1.0, sin(phi) * sin(a) * 0.47)
				st.set_uv(Vector2(u, v))
				st.set_normal(Vector3(pos.x / 0.2209, pos.y, pos.z / 0.2209).normalized())
				st.add_vertex(pos)
	st.generate_tangents()
	return st.commit()


## Cube-sphere meshes rebuilt from their measured shape (not their data). Both originals are 6 faces of n x n quads
## with grid lines at c_k = 0.866 tan(pi/4 k/(n/2)) + 0.134 k/(n/2) (k = -n/2..n/2) across a face, radial
## normals, and the same u layout: u = fract((lon - 90 deg) / 360) with lon = atan2(PoE y, PoE x); v runs with
## the polar angle off PoE +z (down) through a per-mesh table (median of the original per 10 degrees, ~0.01 off).
## Quads split along the diagonal that points at the face centre. Metres = units x 0.01, PoE axes -> Godot.
## geo_waterballShape (the ball): n 32, radius 99.18 units at a face centre, 99.41 at edge midpoints, 99.96 at
##   corners; v = 1 at the bottom pole; u shifted to [-1, 0]; single-sided.
const BALL_V := [0.9995, 0.8765, 0.7939, 0.7329, 0.6826, 0.6406, 0.603, 0.5669, 0.5339, 0.5, 0.4656, 0.4324,
	0.396, 0.3575, 0.3152, 0.2651, 0.2031, 0.1227, 0.0]
## mid_sphere.fmt (droplets, caustics shimmer): n 8, radius 99.05 units; v = 0 at the bottom pole; u in [0, 1];
##   DOUBLE-SIDED: an outward shell plus a second shell with reversed winding and inward normals.
const MID_V := [0.0005, 0.1401, 0.2064, 0.2727, 0.3152, 0.3589, 0.3931, 0.428, 0.4624, 0.5, 0.5378, 0.5725,
	0.6073, 0.6418, 0.6859, 0.7292, 0.7953, 0.8614, 1.0]


func _cube_sphere(n: int = 32, ball: bool = true) -> ArrayMesh:
	var h := n / 2
	var grid := PackedFloat32Array()
	for k in range(-h, h + 1):
		var a := absf(float(k)) / float(h)
		grid.append(signf(float(k)) * (0.866 * tan(PI * 0.25 * a) + 0.134 * a))
	var vtab: Array = BALL_V if ball else MID_V
	# Face frames in PoE axes: (normal, u axis, v axis), u x v = normal.
	var faces := [[Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1)], [Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 0)],
		[Vector3(0, 1, 0), Vector3(0, 0, 1), Vector3(1, 0, 0)], [Vector3(0, -1, 0), Vector3(1, 0, 0), Vector3(0, 0, 1)],
		[Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0)], [Vector3(0, 0, -1), Vector3(0, 1, 0), Vector3(1, 0, 0)]]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for shell in (1 if ball else 2):
		for f: Array in faces:
			var fn: Vector3 = f[0]
			var fu: Vector3 = f[1]
			var fv: Vector3 = f[2]
			for j in n:
				for i in n:
					var c := [[i, j], [i + 1, j], [i + 1, j + 1], [i, j + 1]]
					# Diagonal through the corner nearest the face centre. These orders run clockwise seen from
					# outside (Godot front faces); the inner shell takes them reversed.
					var tris: Array
					if (i < h) == (j < h):
						tris = [[0, 2, 1], [0, 3, 2]]
					else:
						tris = [[0, 3, 1], [1, 3, 2]]
					for tri: Array in tris:
						if shell == 1:
							tri = [tri[0], tri[2], tri[1]]
						_cube_sphere_tri(st, tri, c, grid, fn, fu, fv, vtab, ball, shell == 1)
	st.generate_tangents()
	return st.commit()


func _cube_sphere_tri(st: SurfaceTool, tri: Array, c: Array, grid: PackedFloat32Array, fn: Vector3, fu: Vector3,
		fv: Vector3, vtab: Array, ball: bool, inner: bool) -> void:
	var pts: Array = []
	for q: int in tri:
		var cu: float = grid[c[q][0]]
		var cv: float = grid[c[q][1]]
		pts.append([(fn + fu * cu + fv * cv).normalized(), cu, cv])
	# One side of the u seam per triangle; at a pole take a neighbour's longitude.
	var ref_lon := 0.0
	for q in 3:
		var dq: Vector3 = pts[q][0]
		if Vector2(dq.x, dq.y).length() > 1e-4:
			ref_lon = atan2(dq.y, dq.x)
			break
	var uvs: Array = []
	for q in 3:
		var dq: Vector3 = pts[q][0]
		var lon := ref_lon
		if Vector2(dq.x, dq.y).length() > 1e-4:
			lon = ref_lon + wrapf(atan2(dq.y, dq.x) - ref_lon, -PI, PI)
		var th := rad_to_deg(acos(clampf(dq.z, -1.0, 1.0))) / 10.0
		var ti := mini(int(th), 17)
		uvs.append(Vector2(lon / TAU - 0.25, lerpf(vtab[ti], vtab[ti + 1], th - float(ti))))
	var shift: float = floorf((uvs[0].x + uvs[1].x + uvs[2].x) / 3.0) + (1.0 if ball else 0.0)
	for q in 3:
		var dq: Vector3 = pts[q][0]
		var cu: float = pts[q][1]
		var cv: float = pts[q][2]
		var r := 99.05
		if ball:
			r = 99.176 * (1.0 + 0.00231 * (cu * cu + cv * cv) + 0.00333 * cu * cu * cv * cv)
		var g := Vector3(dq.x, -dq.z, dq.y)
		st.set_normal(-g if inner else g)
		st.set_uv(Vector2(uvs[q].x - shift, uvs[q].y))
		st.add_vertex(g * r * 0.01)
