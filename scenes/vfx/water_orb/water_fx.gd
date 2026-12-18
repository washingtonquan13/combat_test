extends RefCounted
## Shared pieces of the water VFX (Water Orb): the drop and stream meshes
## every emitter draws, the crown/wave sheet ring mesh, the procedural wet
## decal textures, and the small curve/ramp builders. Built once on first
## use (ensure_shared) and kept for the session. Ported from the water lab
## (tools/water_lab/water_bolt/water_bolt.gd), unchanged in look.

const DROP_SHADER := preload("res://scenes/vfx/water_orb/water_drop.gdshader")
const SHEET_SHADER := preload("res://scenes/vfx/water_orb/water_sheet.gdshader")

static var _drop_mat: ShaderMaterial
static var _drop_mesh: SphereMesh
static var _stream_mesh: SphereMesh   # converge segments: same drop, faint rim
static var _crown_mesh: ArrayMesh
static var _wet_ground_tex: Array[ImageTexture] = []
static var _wet_wall_tex: Array[ImageTexture] = []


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


