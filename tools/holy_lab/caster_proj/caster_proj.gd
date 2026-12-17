class_name CasterProj
extends Node3D
## LAB ONLY. 1:1 port of the PoE2 Twilight Order female caster's holy
## projectile (Act 5): holy_proj.ao + its .trl trails + light_proj_impact.pet.
## Source notes: D:\poe2_study\notes\holy_proj_emitters.md.
##
## Tags: PoE: (from source)  INFERRED: (derived)  NOT IN SOURCE: (stand-in)
##
## Timeline (PoE: holy_proj.ao):
##   fire   -> the projectile flies; 4 trails ride bone pfx_half_front_01 (t = 0).
##             The flight has NO gpu emitters (the .ao's flight pet is trails only).
##   impact -> light_proj_impact.pet: 7 GPU emitters at the hit point. Trails
##             stop following and age out at update_speed_multiplier_on_death.
## Sounds HolyProj_Cast / _Loop / _Impact are not ported.
##
## Materials: CasterProjMaterials.make(mat_basename) from materials.gd (other
## agent). Loaded dynamically; a plain unshaded fallback keeps the lab running.
##
## Trail mesh attributes (contract with the trail materials):
##   VERTEX  = pivot -/+ binormal * 1 cm * scale        (gputrails.ffx: base half width 1 cm)
##   UV      = (distance from tip / current trail length * texture_stretch, v 0..1)
##   UV2     = (segment phase 0..1, trail variance 0..1)
##   CUSTOM0 = (pivot xyz world m, distance from tip cm)   (RGBA_FLOAT)
##   COLOR   = 1 (PoE: all trail colours 1)
##   The material scales (VERTEX - pivot) by its width curve(phase).

const SirenPost := preload("res://tools/water_lab/siren_orb/siren_post.gd")
const PROCESS_SHADER := preload("res://tools/holy_lab/caster_proj/proj_process.gdshader")
const MATERIALS_PATH := "res://tools/holy_lab/caster_proj/materials.gd"

## NOT IN SOURCE: monster projectile speed comes from the skill data, not the
## effect files. Stand-in.
const PROJ_SPEED := 12.0
## INFERRED: GenerateQuadVertex is +-0.5 units; 1 unit = 1 cm.
const QUAD_M := 0.01


# ------------------------------------------------------------------ curve helper
## keys: [[time, value, type]], type "L" | "F" | "S" (siren_curve4k: 0 L, 1 F, 2 S).
static func crv(keys: Array) -> Array:
	var t := Vector4(0, 1, 1, 1)
	var v := Vector4.ZERO
	var k := Vector4(-1, -1, -1, -1)
	for i in keys.size():
		t[i] = keys[i][0]
		v[i] = keys[i][1]
		k[i] = {"L": 0.0, "F": 1.0, "S": 2.0}[keys[i][2]]
	for i in range(keys.size(), 4):
		t[i] = 1.0
		v[i] = v[keys.size() - 1]
	return [t, v, k]

const PI_ := PI

# ------------------------------------------------------------------ impact emitters
## PoE: light_proj_impact.pet (emitter data) + *_U.mat (update graphs) +
## *_R.mat vertex nodes. Count is [min, max] for Random counts.
static func impact_emitters() -> Array:
	return [
		{   # E0 imp_core. PoE: mp_sphere, 1, life 0.25, E 0.25, burst 100, once, Camera
			"name": "imp_core", "mat": "light_imp_core_01_r", "mesh": "mp_sphere",
			"count": [1, 1], "life": Vector2(0.25, 0.25), "E": 0.25, "burst": 1.0, "once": true,
			"delay": 0.0, "face": 0,
			"scale": crv([[0.0, 0.0, "L"], [1.0, 1.2314270734786987, "S"]]), "scale_range": Vector2(0.85, 1.15),
		},
		{   # E1 imp_shim. PoE: quad, 1, life 0.15, E 1.0, once, Camera
			"name": "imp_shim", "mat": "imp_shim_01_r", "mesh": "quad",
			"count": [1, 1], "life": Vector2(0.15, 0.15), "E": 1.0, "burst": 1.0, "once": true,
			"delay": 0.0, "face": 0,
			"scale": crv([[0.0, 0.0, "L"], [1.0, 1.0, "S"]]), "scale_range": Vector2(30, 30),
			"rl1": [Vector3(0, 0, -PI_), Vector3(0, 0, PI_)],
		},
		{   # E2 embers. PoE: quad, 16, life 0.5-0.9, E 0.1, burst 100, NOT once, Camera_Velocity
			"name": "embers", "mat": "light_imp_embers_01_r", "mesh": "quad",
			"count": [16, 16], "life": Vector2(0.5, 0.9), "E": 0.1, "burst": 1.0, "once": false,
			"delay": 0.0, "face": 1,
			"sphere": [18.22376, 0.5354191],
			"physics": {"size": 0.315, "collision": true},
			"along": [0.3285326, crv([[0.0, 1510.535, "L"], [0.2258064, 358.0429, "S"], [1.0, 0.0, "S"]])],
			"wvm1": [Vector2(0.25, 1.25), crv([[0.0, 1.0, "L"], [1.0, 0.0, "S"]])],
			"turb1": {"damp": crv([[0.0, 0.7777778, "L"], [0.7, 0.4999999, "F"], [1.0, 0.4999999, "S"]]),
					"var": 0.15, "freq": Vector2(1, 1), "scroll": Vector3(0.221, -0.12, 1.0), "vel": Vector2(500, 500)},
			"turb2": {"damp": crv([[0.0, 0.5555556, "L"], [1.0, 1.0, "S"]]),
					"var": 0.3, "freq": Vector2(3, 3), "scroll": Vector3(-0.325, 0.173, 0.5), "vel": Vector2(500, 500)},
			"wvm2": [Vector2(0.5, 0.8), crv([[0.0, 1.0, "L"]])],
			"emit_scale": [Vector2(0.34375, 0.34375), Vector2(0, 0), 0.1],
			"scale": crv([[0.0, 1.0, "S"], [0.8, 1.0, "L"], [1.0, 1.0, "S"]]), "scale_range": Vector2(0.95, 1.15),
			# PoE: VelocityScale X (0.3 at 750, 0.8 at 150), Y (20 at 750, 1 at 150) cm/s
			"vel_scale": [Vector2(0.3, 0.8), Vector2(20, 1), Vector2(7.5, 1.5)],
		},
		{   # E3 sparks. PoE: quad, Random 16-32, life 0.2-0.5, E 0.5, burst 90, once, Old_Camera_Velocity
			"name": "sparks", "mat": "light_imp_sparks_01_r", "mesh": "quad",
			"count": [16, 32], "life": Vector2(0.2, 0.5), "E": 0.5, "burst": 0.9, "once": true,
			"delay": 0.0, "face": 2,
			"sphere": [18.8088, 1.0],
			"physics": {"size": 1.0, "collision": true},
			"along": [0.3065675, crv([[0.0, 1665.316, "S"], [0.5, 0.0, "F"], [1.0, 0.0, "S"]])],
			"wvm1": [Vector2(0.75, 2.0), crv([[0.0, 0.4466912, "L"]])],
			"emit_scale": [Vector2(0.34375, 0.34375), Vector2(0, 0), 0.1],
			"scale": crv([[0.0, 1.0, "S"], [0.8, 0.71, "L"], [1.0, 0.0, "S"]]), "scale_range": Vector2(1, 1),
			"vel_scale": [Vector2(0.9, 1.0), Vector2(18, 1), Vector2(8.0, 0.0)],
		},
		{   # E4 dropbolt. PoE: lightningdropLOD2FF, Random 6-8, life 0.1-0.6, E 0.15, burst 25, once, Along
			"name": "dropbolt", "mat": "light_proj_dropbolt_01_r", "mesh": "dropbolt",
			"count": [6, 8], "life": Vector2(0.1, 0.6), "E": 0.15, "burst": 0.25, "once": true,
			"delay": 0.0, "face": 3,
			"sphere": [35.51955, 0.0],
			"emit_scale": [Vector2(0.9743121, 0.439358), Vector2(2, 2), 0.0],
			"scale": crv([[0.0, 0.0, "L"], [0.2817, 0.6858, "S"], [1.0, 1.0, "S"]]), "scale_range": Vector2(0.5, 0.6),
			"alpha": crv([[0.0, 0.0, "L"], [0.1445, 1.0, "S"], [1.0, 0.0, "S"]]),
			"rl1": [Vector3(0, 1.5708, 0), Vector3(0, 1.5708, 0)],
			"rl2": [Vector3(0, 0, -PI_), Vector3(0, 0, PI_)],
			"rs": [Vector3(0.5, 0, 0), Vector2(0.65, 3.0)],
		},
		{   # E5 core. PoE: low_sphere_nDS, 2, life 0.35, E 0.1, NOT once, Z lock
			"name": "core", "mat": "core_r", "mesh": "low_sphere",
			"count": [2, 2], "life": Vector2(0.35, 0.35), "E": 0.1, "burst": 1.0, "once": false,
			"delay": 0.0, "face": 4,
			"scale": crv([[0.0, 0.107059, "L"], [0.125471, 0.939449, "L"], [1.0, 1.2, "S"]]), "scale_range": Vector2(1, 1),
			"alpha": crv([[0.0, 1.0, "S"], [1.0, 0.0, "S"]]),
			"rl1": [Vector3(-PI_, -PI_, -PI_), Vector3(PI_, PI_, PI_)],
		},
		{   # E6 flare. PoE: quad, 8, life 0.25-0.55, E 0.1, once, min_start 0.05, Camera
			"name": "flare", "mat": "explosion_flare_r", "mesh": "quad",
			"count": [8, 8], "life": Vector2(0.25, 0.55), "E": 0.1, "burst": 1.0, "once": true,
			"delay": 0.05, "face": 0,
			"emit_scale": [Vector2(26.45057, 26.45057), Vector2(0, 2), 10.0],
			"scale": crv([[0.0, 0.0, "L"], [0.306637, 0.791554, "S"], [1.0, 1.1, "S"]]), "scale_range": Vector2(1, 1),
			"rl1": [Vector3(-0.7854, -0.7854, -PI_), Vector3(0.7854, 0.7854, PI_)],
		},
	]

# ------------------------------------------------------------------ trails
## PoE: holy_proj .trl v4. All four: camera_facing 1, spline_strength 1,
## segment_duration 0.5, texture_stretch 1, uv_mode 3, scale 1, colours 1,
## velocities 0. death = update_speed_multiplier_on_death (1 when absent).
static func trail_defs() -> Array:
	return [
		{"mat": "blurtrail_01_r", "max_seg": 40.0, "death": 2.5, "u_tess": 2, "v_tess": 1,
			"len": 1000.0, "len_var": 400.0, "dur": 0.5, "dur_var": 0.25, "ratio": 1.0},
		{"mat": "light_proj_trail_01", "max_seg": 40.0, "death": 1.0, "u_tess": 2, "v_tess": 2,
			"len": 400.0, "len_var": 0.0, "dur": 0.5, "dur_var": 0.1, "ratio": 1.0},
		{"mat": "light_proj_trail_02_r", "max_seg": 40.0, "death": 2.5, "u_tess": 2, "v_tess": 1,
			"len": 700.0, "len_var": 200.0, "dur": 0.5, "dur_var": 0.15, "ratio": 1.0},
		{"mat": "projectile_main", "max_seg": 200.0, "death": 2.0, "u_tess": 4, "v_tess": 2,
			"len": 0.0, "len_var": 0.0, "dur": 0.5, "dur_var": 0.0, "ratio": 0.0},
	]


class Trail extends MeshInstance3D:
	var d: Dictionary
	var pts: Array = []          # [{p: Vector3, phase: float}], oldest first
	var head := Vector3.ZERO
	var dist_since := 0.0        # cm travelled since the last emitted point
	var dead := false
	var time_mult := 1.0
	var variance := 0.0
	var tip_phase := 0.0
	var _am := ArrayMesh.new()

	func _init(def: Dictionary, start: Vector3, var01: float, mat: Material) -> void:
		d = def
		head = start
		variance = var01
		mesh = _am
		material_override = mat
		if mat != null and mat.has_meta("post_layer"):
			layers = SirenPost.LAYER_BLUR if str(mat.get_meta("post_layer")) == "blur" else SirenPost.LAYER_SHIM
		cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		top_level = true
		pts.append({"p": start, "phase": 0.0})

	func move_head(p: Vector3) -> void:
		dist_since += head.distance_to(p) * 100.0
		head = p
		# PoE: a new point each max_segment_length cm of head travel.
		while dist_since >= d.max_seg:
			dist_since -= d.max_seg
			pts.append({"p": head, "phase": 0.0})

	func die() -> void:
		dead = true
		time_mult = d.death   # PoE: update_speed_multiplier_on_death

	func step(dt: float, cam: Camera3D) -> void:
		# PoE gputrails.ffx segment phase. v = (variance - 0.5) * 2 per trail.
		var v := (variance - 0.5) * 2.0
		var seg_dur: float = d.dur + v * d.dur_var
		var tlen: float = d.len + v * d.len_var
		var td := dt / maxf(seg_dur, 1e-4) * time_mult
		var chain := _chain()
		var dists := _dists(chain)
		var n := pts.size()
		for i in n:
			var dft: float = dists[i]
			var ld: float = (dft / tlen - pts[i].phase) if tlen > 0.0 else 0.0
			pts[i].phase += maxf(lerpf(td, ld, d.ratio), td)
		if dead:
			# INFERRED: the live tip freezes at impact and ages like a point.
			var dft_tip: float = dists[n] if dists.size() > n else 0.0
			var ldt := (dft_tip / tlen - tip_phase) if tlen > 0.0 else 0.0
			tip_phase += maxf(lerpf(td, ldt, d.ratio), td)
		pts = pts.filter(func(q: Dictionary) -> bool: return q.phase <= 1.0)
		_build(cam)

	## Pivots oldest -> tip, the tip last.
	func _chain() -> Array:
		var c: Array = []
		for q: Dictionary in pts:
			c.append(q.p)
		c.append(head)
		return c

	func _dists(c: Array) -> PackedFloat32Array:
		var out := PackedFloat32Array()
		out.resize(c.size())
		var acc := 0.0
		for i in range(c.size() - 1, -1, -1):
			if i < c.size() - 1:
				acc += (c[i] as Vector3).distance_to(c[i + 1]) * 100.0
			out[i] = acc
		return out

	func _build(cam: Camera3D) -> void:
		_am.clear_surfaces()
		if dead and tip_phase > 1.0 and pts.is_empty():
			queue_free()
			return
		var c := _chain()
		var phases: Array = []
		for q: Dictionary in pts:
			phases.append(q.phase)
		phases.append(tip_phase)
		if dead and tip_phase > 1.0:
			c.pop_back()
			phases.pop_back()
		if c.size() < 2 or cam == null:
			return
		var dists := _dists(c)
		var total := maxf(dists[0], 1e-4)
		var u_tess: int = maxi(d.u_tess, 1)
		var v_tess: int = maxi(d.v_tess, 1)
		var cam_pos := cam.global_position
		var verts := PackedVector3Array()
		var uvs := PackedVector2Array()
		var uv2s := PackedVector2Array()
		var cols := PackedColorArray()
		var cust := PackedFloat32Array()
		var idx := PackedInt32Array()
		var rows := 0
		for i in c.size() - 1:
			var p0: Vector3 = c[i]
			var p1: Vector3 = c[i + 1]
			# PoE: Hermite with Catmull-Rom tangents, spline_strength 1.
			var m0: Vector3 = ((p1 - (c[i - 1] if i > 0 else p0)) * 0.5)
			var m1: Vector3 = (((c[i + 2] if i + 2 < c.size() else p1) - p0) * 0.5)
			var last := i == c.size() - 2
			for s in (u_tess + 1 if last else u_tess):
				var u := float(s) / u_tess
				var u2 := u * u
				var u3 := u2 * u
				var piv: Vector3 = (2 * u3 - 3 * u2 + 1) * p0 + (u3 - 2 * u2 + u) * m0 \
						+ (-2 * u3 + 3 * u2) * p1 + (u3 - u2) * m1
				var tan: Vector3 = (6 * u2 - 6 * u) * p0 + (3 * u2 - 4 * u + 1) * m0 \
						+ (-6 * u2 + 6 * u) * p1 + (3 * u2 - 2 * u) * m1
				var ph := lerpf(phases[i], phases[i + 1], u)
				var dft := lerpf(dists[i], dists[i + 1], u)
				var to_cam := (cam_pos - piv).normalized()
				var bn := to_cam.cross(tan.normalized() if tan.length() > 1e-6 else Vector3.RIGHT)
				bn = bn.normalized() if bn.length() > 1e-6 else Vector3.UP
				for vv in v_tess + 1:
					var vf := float(vv) / v_tess
					# PoE: vertex = pivot - binormal * scale * (2v - 1); base half width 1 cm.
					verts.append(piv - bn * 0.01 * (2.0 * vf - 1.0))
					uvs.append(Vector2(dft / total * 1.0, vf))   # PoE: texture_stretch 1; uv_mode 3 NOT IN SOURCE
					uv2s.append(Vector2(ph, variance))
					cols.append(Color(1, 1, 1, 1))
					cust.append_array([piv.x, piv.y, piv.z, dft])
				rows += 1
		for r in rows - 1:
			for vv in v_tess:
				var a := r * (v_tess + 1) + vv
				var b := a + v_tess + 1
				idx.append_array([a, b, a + 1, a + 1, b, b + 1])
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = verts
		arr[Mesh.ARRAY_TEX_UV] = uvs
		arr[Mesh.ARRAY_TEX_UV2] = uv2s
		arr[Mesh.ARRAY_COLOR] = cols
		arr[Mesh.ARRAY_CUSTOM0] = cust
		arr[Mesh.ARRAY_INDEX] = idx
		_am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {},
				Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)

# ------------------------------------------------------------------ node
var _rng := RandomNumberGenerator.new()
var _materials: Script
var _shots: Array = []   # [{pos, target, trails: [Trail], alive}]
var _mat_cache := {}

func _ready() -> void:
	_rng.seed = 2026
	if ResourceLoader.exists(MATERIALS_PATH):
		_materials = load(MATERIALS_PATH)


func mat(name_: String) -> Material:
	if _mat_cache.has(name_):
		return _mat_cache[name_]
	var m: Material = null
	if _materials != null and _materials.has_method("make"):
		m = _materials.call("make", name_)
	if m == null:
		var s := StandardMaterial3D.new()
		s.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		s.vertex_color_use_as_albedo = true
		s.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		s.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		m = s
	_mat_cache[name_] = m
	return m


## Plays the projectile from origin to target, then the impact.
func fire(origin: Vector3, target: Vector3) -> void:
	var shot := {"pos": origin, "target": target, "trails": [], "alive": true}
	for td: Dictionary in trail_defs():
		var t := Trail.new(td, origin, _rng.randf(), mat(td.mat))
		add_child(t)
		shot.trails.append(t)
	_shots.append(shot)


func _process(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	for shot: Dictionary in _shots.duplicate():
		if shot.alive:
			var to: Vector3 = shot.target - shot.pos
			var step := PROJ_SPEED * delta
			if to.length() <= step:
				shot.pos = shot.target
				shot.alive = false
			else:
				shot.pos += to.normalized() * step
			for t in shot.trails:
				if is_instance_valid(t):
					t.move_head(shot.pos)
			if not shot.alive:
				for t in shot.trails:
					if is_instance_valid(t):
						t.die()
				impact(shot.target)
		var any := false
		for t in shot.trails:
			if is_instance_valid(t) and not t.is_queued_for_deletion():
				t.step(delta, cam)
				any = true
		if not shot.alive and not any:
			_shots.erase(shot)


## light_proj_impact.pet at `at`. Emitter rotation: identity (INFERRED).
func impact(at: Vector3) -> void:
	for d: Dictionary in impact_emitters():
		if d.delay > 0.0:
			# PoE: min_start_time; applied as a spawn delay of the whole emitter.
			get_tree().create_timer(d.delay, false).timeout.connect(_emit.bind(d, at))
		else:
			_emit(d, at)


func _mesh(kind: String) -> Mesh:
	match kind:
		"quad":
			var q := QuadMesh.new()
			q.size = Vector2.ONE   # +-0.5 units; QUAD_M applied by mesh_unit
			return q
		"mp_sphere":
			var s := SphereMesh.new()   # NOT IN SOURCE: procedural stand-in, PoE r 1.0 m
			s.radius = 1.0
			s.height = 2.0
			return s
		"low_sphere":
			var s2 := SphereMesh.new()   # NOT IN SOURCE: stand-in, PoE r 0.9905 m
			s2.radius = 0.9905
			s2.height = 1.981
			s2.radial_segments = 16
			s2.rings = 8
			return s2
		_:
			return _dropbolt_mesh()


## NOT IN SOURCE: stand-in for lightningdropLOD2FF: two crossed quads along
## +X from -0.092 to 1.763 m (XZ quad z -0.629..0.528, XY quad y +-0.272),
## matching the source mesh bounds.
static func _dropbolt_mesh() -> ArrayMesh:
	var v := PackedVector3Array([
		Vector3(-0.092, 0, -0.629), Vector3(1.763, 0, -0.629), Vector3(1.763, 0, 0.528), Vector3(-0.092, 0, 0.528),
		Vector3(-0.092, -0.272, 0), Vector3(1.763, -0.272, 0), Vector3(1.763, 0.272, 0), Vector3(-0.092, 0.272, 0)])
	var uv := PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1),
		Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])
	var idx := PackedInt32Array([0, 1, 2, 0, 2, 3, 4, 5, 6, 4, 6, 7])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


func _emit(d: Dictionary, at: Vector3) -> void:
	var pm := ShaderMaterial.new()
	pm.shader = PROCESS_SHADER
	var count: int = _rng.randi_range(d.count[0], d.count[1])   # INFERRED: uniform integer pick
	pm.set_shader_parameter("origin", at)
	pm.set_shader_parameter("emit_span", d.E)
	pm.set_shader_parameter("burst", d.burst)
	pm.set_shader_parameter("emit_once", d.once)
	pm.set_shader_parameter("life", d.life)
	pm.set_shader_parameter("emitter_seed", _rng.randf())
	pm.set_shader_parameter("live_count", count)
	pm.set_shader_parameter("face_lock", d.face)
	pm.set_shader_parameter("mesh_unit", QUAD_M if d.mesh == "quad" else 1.0)
	pm.set_shader_parameter("ground_y", 0.0)
	if d.has("sphere"):
		pm.set_shader_parameter("shape", 1)
		pm.set_shader_parameter("sphere_radius_cm", d.sphere[0])
		pm.set_shader_parameter("sphere_filled", d.sphere[1])
	if d.has("physics"):
		pm.set_shader_parameter("physics", true)
		pm.set_shader_parameter("phys_size_cm", d.physics.size)
		pm.set_shader_parameter("collision", d.physics.collision)
	_curve(pm, "along", d.get("along", [0.0, null])[1])
	if d.has("along"):
		pm.set_shader_parameter("along_on", true)
		pm.set_shader_parameter("along_cone", d.along[0])
	for w in ["wvm1", "wvm2"]:
		if d.has(w):
			pm.set_shader_parameter(w + "_on", true)
			pm.set_shader_parameter(w + "_vm", d[w][0])
			_curve(pm, w, d[w][1])
	for w in ["turb1", "turb2"]:
		if d.has(w):
			pm.set_shader_parameter(w + "_on", true)
			_curve(pm, w, d[w].damp)
			pm.set_shader_parameter(w + "_var", d[w].var)
			pm.set_shader_parameter(w + "_freq", d[w].freq)
			pm.set_shader_parameter(w + "_scroll", d[w].scroll)
			pm.set_shader_parameter(w + "_vel", d[w].vel)
	if d.has("emit_scale"):
		pm.set_shader_parameter("emit_scale", d.emit_scale[0])
		pm.set_shader_parameter("emit_scale_k", d.emit_scale[1])
		pm.set_shader_parameter("emit_scale_var", d.emit_scale[2])
	_curve(pm, "scale", d.scale)
	pm.set_shader_parameter("scale_range", d.scale_range)
	if d.has("alpha"):
		_curve(pm, "alpha", d.alpha)
	if d.has("vel_scale"):
		pm.set_shader_parameter("vel_scale_on", true)
		pm.set_shader_parameter("vel_scale_x", d.vel_scale[0])
		pm.set_shader_parameter("vel_scale_y", d.vel_scale[1])
		pm.set_shader_parameter("vel_scale_speed", d.vel_scale[2])
	for r in ["rl1", "rl2"]:
		if d.has(r):
			pm.set_shader_parameter(r + "_on", true)
			pm.set_shader_parameter(r + "_min", d[r][0])
			pm.set_shader_parameter(r + "_max", d[r][1])
	if d.has("rs"):
		pm.set_shader_parameter("rs_on", true)
		pm.set_shader_parameter("rs_axis", d.rs[0])
		pm.set_shader_parameter("rs_range", d.rs[1])
	var p := GPUParticles3D.new()
	p.name = d.name
	p.amount = int(d.count[1])
	p.lifetime = d.E + d.life.y + 0.2
	p.one_shot = true
	p.explosiveness = 1.0
	p.local_coords = false
	p.interpolate = false
	p.fixed_fps = 0
	p.use_fixed_seed = true
	p.seed = _rng.randi() % 100000
	p.visibility_aabb = AABB(Vector3(-25, -5, -25), Vector3(50, 30, 50))
	p.process_material = pm
	p.draw_pass_1 = _mesh(d.mesh)
	p.material_override = mat(d.mat)
	_apply_post_layer(p, p.material_override)
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)
	p.emitting = true
	get_tree().create_timer(p.lifetime + 0.5, false).timeout.connect(p.queue_free)


func _curve(pm: ShaderMaterial, prefix: String, c: Variant) -> void:
	if c == null:
		return
	pm.set_shader_parameter(prefix + "_t", c[0])
	pm.set_shader_parameter(prefix + "_v", c[1])
	pm.set_shader_parameter(prefix + "_k", c[2])


## Distortion materials (meta post_layer "shim"/"blur") draw only into the siren
## post buffers, never into the colour frame.
static func _apply_post_layer(node: VisualInstance3D, m: Material) -> void:
	if m == null or not m.has_meta("post_layer"):
		return
	node.layers = SirenPost.LAYER_BLUR if str(m.get_meta("post_layer")) == "blur" else SirenPost.LAYER_SHIM
