extends SceneTree

# Sharpens the quarry's cliffs in the Terrain3D data. The bake's walls came
# out as soft drapes: a rounded lip, a long skirt at the foot, an even face.
# This works on the steep ground only and leaves everything walked or stood on
# as it is.
#
#   godot --path . --headless -s tools/quarry/sculpt_terrain3d.gd -- --sculpt [key=value ...] [--masks <png>]
#   godot --path . --headless -s tools/quarry/sculpt_terrain3d.gd -- --dry [key=value ...] [--masks <png>]
#   godot --path . --headless -s tools/quarry/sculpt_terrain3d.gd -- --report [key=value ...]
#   godot --path . --headless -s tools/quarry/sculpt_terrain3d.gd -- --restore
#   godot --path . --headless -s tools/quarry/sculpt_terrain3d.gd -- --rebase
#
# Re-runnable: the first run saves the heights as they are to sculpt_base/
# (one Image per region), and every run sculpts from that base, never from its
# own last output. So the same parameters always give the same ground, and a
# change of parameters is tried by running again. --restore writes the base
# back. --rebase takes the current heights as the new base (after editing the
# regions by hand in Terrain3D's tools: otherwise the next --sculpt throws
# those edits away). --dry does everything but write. --report compares the
# saved regions with the base.
#
# Run it windowed (no --headless) to also protect and check the bake's
# MultiMesh dressing (rocks, plants, vines): headless Godot reads every
# MultiMesh transform as zero, so headless only the rocks' colliders
# (terrain.scn's Obstacles) and the quarry scene's nodes are known.
#
# After it: nothing to rebake. The collider (GroundBody) is built from the
# region data at load (quarry_terrain3d.gd), and the nav grid is baked lazily
# from the scene's static shapes on the first query, so both follow the new
# heights the next time the quarry loads. Then run
# tools/quarry/build_terrain3d.gd -- --check.
#
# The method, on the base heights H (0.25 m vertex grid):
#  1. Slope g = |grad H|. The face: smoothstep(face_lo, face_hi, g). The zone
#     the work may touch: the face blurred out zone_m metres, so it takes in
#     the lip above and the skirt below.
#  2. Lip and toe: lo and hi, the lowest and highest ground within window_m
#     (a square min/max, blurred so it has no seams). t = (H - lo) / (hi - lo)
#     is how far up the wall a sample is. t goes through an S-curve (exponent
#     1 + contrast): the middle of the wall steepens, the skirt is pulled down
#     to the floor's level and the drape over the lip up to the top's, so each
#     wall gets a crisp lip and a crisp foot. The S-curve's pivot wanders with
#     noise (lip_jitter), so the lip is not one even line. Only where the wall
#     is at least min_relief tall.
#  3. Strata: on the face only, heights pulled toward level beds strata_step
#     apart (flat at each bed, steep between), tilted (strata_dip, a rise per
#     metre toward strata_dip_dir) and wandering (strata_jitter), so the
#     faces read as layered stone with small ledges.
#  4. Creases: ridged noise on the face, stretched down the fall line
#     (crease_vstretch), so the face has ribs and runnels.
#  5. The change is clamped to max_delta and scaled by (1 - protect).
#
# Protected (protect = 1, feathered over `feather` metres), from the bake's
# own constants (tools/quarry/bake_goblin_quarry.gd, read at run time) and
# the quarry scene:
#  - roads and paths at their walked widths: ROAD, FLOOR_PATH, SADDLE_ROAD,
#    CAMP_ROAD, TOWN_PATH; the ramp (RAMP_A-RAMP_B); the cave's way in
#  - the stream and its banks (STREAM, GULLY_HW), the pond (POND, POND_R),
#    the log bridge (LOG_A-LOG_B): the water's surfaces meet the banks
#  - the ladder (LADDER_BASE-LADDER_TOP), the shaman's ledge, the shelf, the
#    archers' knolls, the cave mouth, the worked benches (BENCH_TH)
#  - the raid camp's square (CAMP_O, RaidCampBuilder.HALF) and the pit camp
#  - every KEEP_OUT circle
#  - every node of world/goblin_quarry.tscn that stands on the ground
#    (units, props, markers, houses, the ladder's ends)
#  - the bake's rock colliders (terrain.scn Obstacles), and windowed, every
#    dressing instance (not the grass)
#  - floors: ground flatter than floor_lo..floor_hi (protect_floors)

const DIR := "res://world/goblin_quarry/terrain3d/"
const SCENE := DIR + "quarry_terrain3d.tscn"
const BASE_DIR := DIR + "sculpt_base/"
const BAKE := "res://tools/quarry/bake_goblin_quarry.gd"
const QUARRY := "res://world/goblin_quarry.tscn"
const OLD_TERRAIN := "res://world/goblin_quarry/terrain.scn"
const REGION := 256

# The values the quarry was sculpted with (2026-12-11): a plain --sculpt
# reproduces the saved ground from sculpt_base/.
const DEFAULTS := {
	# The face: slope (rise over run) where it starts and is full.
	"face_lo": 0.55, "face_hi": 1.0,
	# How far past the face the lip and the skirt are worked.
	"zone_m": 2.5,
	# Lip and toe: the min/max window's half size, its blur, the least wall
	# height worked, the S-curve's steepness and how much of it is used.
	"window_m": 6.0, "minmax_blur_m": 1.5, "min_relief": 1.5, "contrast": 3.0, "sharpen": 1.0,
	# The lip's pivot wandering, and the noise's frequency (per metre).
	"lip_jitter": 0.12, "lip_freq": 0.12,
	# Strata: strength (0 off), bed spacing, flatness of the beds, wander
	# (metres), dip (rise per metre) and its direction (radians).
	"strata": 0.0, "strata_step": 1.4, "strata_shape": 2.0, "strata_jitter": 0.3, "strata_dip": 0.05, "strata_dip_dir": 0.6,
	# Creases: amplitude (metres, 0 off), frequency, stretch down the face.
	"crease": 0.0, "crease_freq": 0.3, "crease_vstretch": 0.3,
	# Rock form (stage 3): the morphological open/close radius that flattens
	# fins and tent peaks into lips and fills the organ-pipe runnels (0 off);
	# terraces (0 off: the old strata above instead) with their band height
	# wandering between band_lo and band_hi at band_freq per metre, and the
	# share of each band that is riser; no ground may rise above (or sink
	# below) what was within peak_m of it; despike passes.
	# Terraces are OFF (2026-12-11): on the 0.25 m grid a ledge on a face
	# steeper than ~60 deg is under a sample deep, so its riser steps in plan
	# and renders as saw teeth (vertical fluting, jagged lips); any low-pass
	# that hides the teeth erases the ledge. Kept for gentler ground and tests.
	"open_m": 1.5, "terrace": 0.0, "band_lo": 1.5, "band_hi": 3.0, "band_freq": 0.025, "riser": 0.45,
	"peak_m": 1.5, "despike": 2.0, "terrace_smooth_m": 1.0, "terrace_keep": 0.25, "terrace_aa_m": 0.0, "terrace_max_slope": 2.0,
	"max_delta": 2.0,
	# Protection.
	"feather": 2.0, "protect_floors": 1.0, "floor_lo": 0.2, "floor_hi": 0.35,
	"node_r": 2.5, "body_r": 4.0, "obstacle_margin": 0.4, "dressing_r": 0.8, "obstacles": 1.0, "benches": 1.0, "vine_r": 0.0, "bank_pad": 1.5, "keep_out_pad": 1.0,
	"path_pad": 0.5,
	"seed": 7.0,
}

var prm := {}
var masks_out := ""

# The vertex grid over every region: vertex (gx0 + ix, gz0 + iz) is world
# ((gx0 + ix) * s, (gz0 + iz) * s).
var s := 0.25
var gx0 := 0
var gz0 := 0
var gw := 0
var gd := 0
var have := PackedByteArray()
var base := PackedFloat32Array()
var locs: Array = []

var t3d: Terrain3D
# Where to check the ground didn't move: [name, world xz, radius].
var seats: Array = []
var dressing_seen := 0
var _last_out := PackedFloat32Array()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var mode: String = args[0] if args.size() > 0 else ""
	prm = DEFAULTS.duplicate()
	var i := 1
	while i < args.size():
		var a: String = args[i]
		if a == "--masks" and i + 1 < args.size():
			masks_out = args[i + 1]
			i += 1
		elif a.contains("="):
			var kv := a.split("=", false, 1)
			if not prm.has(kv[0]):
				push_error("unknown parameter %s (have %s)" % [kv[0], str(prm.keys())])
				quit(1)
				return
			prm[kv[0]] = float(kv[1])
		i += 1
	var ok := false
	if mode in ["--sculpt", "--dry", "--report", "--restore", "--rebase"]:
		ok = await _load_terrain() and _load_base(mode == "--rebase")
		if ok:
			match mode:
				"--sculpt", "--dry":
					ok = _sculpt(mode == "--sculpt")
				"--report":
					ok = _report()
				"--restore":
					ok = _write(base)
				"--rebase":
					print("sculpt: base retaken from the current regions")
	else:
		push_error("usage: -- --sculpt|--dry|--report|--restore|--rebase [key=value ...] [--masks <png>]")
	if t3d:
		t3d.queue_free()
	quit(0 if ok else 1)


# ------------------------------------------------------------------ data

func _load_terrain() -> bool:
	t3d = (load(SCENE) as PackedScene).instantiate()
	var cam := Camera3D.new()
	root.add_child(cam)
	root.add_child(t3d)
	t3d.set_camera(cam)
	await process_frame
	await process_frame
	s = t3d.vertex_spacing
	locs = t3d.data.get_region_locations()
	if locs.is_empty() or t3d.region_size != REGION:
		push_error("no regions, or region size %d is not %d" % [t3d.region_size, REGION])
		return false
	var lx0 := 1 << 20
	var lz0 := 1 << 20
	var lx1 := -(1 << 20)
	var lz1 := -(1 << 20)
	for loc: Vector2i in locs:
		lx0 = mini(lx0, loc.x)
		lz0 = mini(lz0, loc.y)
		lx1 = maxi(lx1, loc.x)
		lz1 = maxi(lz1, loc.y)
	gx0 = lx0 * REGION
	gz0 = lz0 * REGION
	gw = (lx1 - lx0 + 1) * REGION
	gd = (lz1 - lz0 + 1) * REGION
	have.resize(gw * gd)
	have.fill(0)
	base.resize(gw * gd)
	base.fill(0.0)
	print("sculpt: %d regions, grid %d x %d vertices from (%d, %d), spacing %.2f" % [locs.size(), gw, gd, gx0, gz0, s])
	return true


func _region_heights(loc: Vector2i) -> PackedFloat32Array:
	return t3d.data.get_region(loc).height_map.get_data().to_float32_array()


func _base_path(loc: Vector2i) -> String:
	return BASE_DIR + "height_%d_%d.res" % [loc.x, loc.y]


func _load_base(retake: bool) -> bool:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(BASE_DIR))
	var made := 0
	for loc: Vector2i in locs:
		var path := _base_path(loc)
		var img: Image = null
		if not retake and ResourceLoader.exists(path):
			img = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as Image
		if img == null:
			img = Image.create_from_data(REGION, REGION, false, Image.FORMAT_RF, _region_heights(loc).to_byte_array())
			if ResourceSaver.save(img, path, ResourceSaver.FLAG_COMPRESS) != OK:
				push_error("can't save %s" % path)
				return false
			made += 1
		if img.get_format() != Image.FORMAT_RF or img.get_width() != REGION or img.get_height() != REGION:
			push_error("%s is not a %d x %d RF image" % [path, REGION, REGION])
			return false
		var hs := img.get_data().to_float32_array()
		var ox := loc.x * REGION - gx0
		var oz := loc.y * REGION - gz0
		for y in REGION:
			var row := (oz + y) * gw + ox
			for x in REGION:
				base[row + x] = hs[x + y * REGION]
				have[row + x] = 1
	print("sculpt: base from %s (%d of %d regions saved now)" % [BASE_DIR, made, locs.size()])
	return true


func _write(heights: PackedFloat32Array) -> bool:
	var data := t3d.data
	for loc: Vector2i in locs:
		var ox := loc.x * REGION - gx0
		var oz := loc.y * REGION - gz0
		var a := PackedFloat32Array()
		for y in REGION:
			var row := (oz + y) * gw + ox
			a.append_array(heights.slice(row, row + REGION))
		var reg := data.get_region(loc)
		reg.height_map = Image.create_from_data(REGION, REGION, false, Image.FORMAT_RF, a.to_byte_array())
		reg.set_modified(true)
	data.calc_height_range(true)
	data.update_maps(Terrain3DRegion.TYPE_HEIGHT, true, false)
	data.save_directory(DIR.trim_suffix("/"))
	# Read back from the files themselves.
	var worst := 0.0
	for loc: Vector2i in locs:
		var path := DIR + Terrain3DUtil.location_to_filename(loc)
		var reg := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as Terrain3DRegion
		if reg == null:
			push_error("can't read back %s" % path)
			return false
		var hs := reg.height_map.get_data().to_float32_array()
		var ox := loc.x * REGION - gx0
		var oz := loc.y * REGION - gz0
		for y in REGION:
			for x in REGION:
				worst = maxf(worst, absf(hs[x + y * REGION] - heights[(oz + y) * gw + ox + x]))
	print("sculpt: wrote %d regions to %s, read back max |error| %.6f m" % [locs.size(), DIR, worst])
	return worst < 1e-5


# ------------------------------------------------------------------ grid ops

func _idx(x: float, z: float) -> Vector2:
	return Vector2(x / s - gx0, z / s - gz0)


func _box(src: PackedFloat32Array, r: int) -> PackedFloat32Array:
	# Separable box blur, edges clamped, as running sums.
	if r <= 0:
		return src.duplicate()
	var n := 2 * r + 1
	var tmp := PackedFloat32Array()
	tmp.resize(gw * gd)
	for iz in gd:
		var row := iz * gw
		var acc := 0.0
		for k in range(-r, r + 1):
			acc += src[clampi(k, 0, gw - 1) + row]
		for ix in gw:
			tmp[ix + row] = acc / n
			acc += src[mini(ix + r + 1, gw - 1) + row] - src[maxi(ix - r, 0) + row]
	var out := PackedFloat32Array()
	out.resize(gw * gd)
	for ix in gw:
		var acc := 0.0
		for k in range(-r, r + 1):
			acc += tmp[ix + clampi(k, 0, gd - 1) * gw]
		for iz in gd:
			out[ix + iz * gw] = acc / n
			acc += tmp[ix + mini(iz + r + 1, gd - 1) * gw] - tmp[ix + maxi(iz - r, 0) * gw]
	return out


func _run_extreme(line: PackedFloat32Array, r: int, want_max: bool) -> PackedFloat32Array:
	# Max (or min) over [i - r, i + r] for every i, edges replicated: van Herk /
	# Gil-Werman, three compares a sample whatever r is.
	var n := line.size()
	var w := 2 * r + 1
	var m := n + 2 * r
	var p := PackedFloat32Array()
	p.resize(m)
	for j in m:
		p[j] = line[clampi(j - r, 0, n - 1)]
	var g := PackedFloat32Array()
	g.resize(m)
	var h := PackedFloat32Array()
	h.resize(m)
	for j in m:
		if j % w == 0:
			g[j] = p[j]
		else:
			g[j] = maxf(g[j - 1], p[j]) if want_max else minf(g[j - 1], p[j])
	for j in range(m - 1, -1, -1):
		if j == m - 1 or (j + 1) % w == 0:
			h[j] = p[j]
		else:
			h[j] = maxf(h[j + 1], p[j]) if want_max else minf(h[j + 1], p[j])
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		out[i] = maxf(h[i], g[i + w - 1]) if want_max else minf(h[i], g[i + w - 1])
	return out


func _square_extreme(src: PackedFloat32Array, r: int, want_max: bool) -> PackedFloat32Array:
	var tmp := PackedFloat32Array()
	tmp.resize(gw * gd)
	for iz in gd:
		var row := iz * gw
		var line := _run_extreme(src.slice(row, row + gw), r, want_max)
		for ix in gw:
			tmp[row + ix] = line[ix]
	var out := PackedFloat32Array()
	out.resize(gw * gd)
	var col := PackedFloat32Array()
	col.resize(gd)
	for ix in gw:
		for iz in gd:
			col[iz] = tmp[ix + iz * gw]
		var line := _run_extreme(col, r, want_max)
		for iz in gd:
			out[ix + iz * gw] = line[iz]
	return out


func _slope(h: PackedFloat32Array) -> PackedFloat32Array:
	var g := PackedFloat32Array()
	g.resize(gw * gd)
	var inv := 1.0 / (2.0 * s)
	for iz in gd:
		var zm := maxi(iz - 1, 0) * gw
		var zp := mini(iz + 1, gd - 1) * gw
		var row := iz * gw
		for ix in gw:
			var dx := (h[row + mini(ix + 1, gw - 1)] - h[row + maxi(ix - 1, 0)]) * inv
			var dz := (h[zp + ix] - h[zm + ix]) * inv
			g[row + ix] = sqrt(dx * dx + dz * dz)
	return g


func _sample(a: PackedFloat32Array, x: float, z: float) -> float:
	# Bilinear at a world point.
	var p := _idx(x, z)
	var ix := clampi(floori(p.x), 0, gw - 2)
	var iz := clampi(floori(p.y), 0, gd - 2)
	var fx := clampf(p.x - ix, 0.0, 1.0)
	var fz := clampf(p.y - iz, 0.0, 1.0)
	var i := ix + iz * gw
	return lerpf(lerpf(a[i], a[i + 1], fx), lerpf(a[i + gw], a[i + gw + 1], fx), fz)


# ------------------------------------------------------------------ protection

func _stamp(prot: PackedFloat32Array, bb: Rect2, dist: Callable, r: float) -> void:
	# protect = 1 within r of the shape (dist: world xz -> metres, negative
	# inside), falling to 0 over `feather` metres past it.
	var f: float = prm.feather
	bb = bb.grow(r + f)
	var a := _idx(bb.position.x, bb.position.y)
	var b := _idx(bb.end.x, bb.end.y)
	for iz in range(maxi(floori(a.y), 0), mini(ceili(b.y) + 1, gd)):
		for ix in range(maxi(floori(a.x), 0), mini(ceili(b.x) + 1, gw)):
			var d: float = dist.call(Vector2((gx0 + ix) * s, (gz0 + iz) * s))
			var v := 1.0 - smoothstep(r, r + f, d)
			var i := ix + iz * gw
			if v > prot[i]:
				prot[i] = v


func _seg_d(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-9), 0.0, 1.0)
	return p.distance_to(a + ab * t)


func _line(prot: PackedFloat32Array, pts: Array, r: float, what: String) -> void:
	for i in pts.size() - 1:
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		_stamp(prot, Rect2(a, Vector2.ZERO).expand(b), func(p: Vector2) -> float: return _seg_d(p, a, b), r)
	seats.append([what, pts[0], r])


func _disc(prot: PackedFloat32Array, c: Vector2, r: float, what: String) -> void:
	_stamp(prot, Rect2(c, Vector2.ZERO), func(p: Vector2) -> float: return p.distance_to(c), r)
	seats.append([what, c, r])


func _ellipse_d(p: Vector2, r: Vector2) -> float:
	var k1 := (p / (r * r)).length()
	if k1 < 1e-6:
		return -minf(r.x, r.y)
	var k0 := (p / r).length()
	return k0 * (k0 - 1.0) / k1


func _bench_d(p: Vector2, pit: Vector2, th: float, half: float) -> float:
	# Distance outside the worked benches' sector, 8..26 m from the pit's middle.
	var q := p - pit
	var rr := q.length()
	var off := absf(wrapf(atan2(q.y, q.x) - th, -PI, PI)) - half
	return maxf(off * rr, maxf(8.0 - rr, rr - 26.0))


func _square_d(p: Vector2, c: Vector2, half: float) -> float:
	var d := (p - c).abs() - Vector2(half, half)
	return Vector2(maxf(d.x, 0.0), maxf(d.y, 0.0)).length() + minf(maxf(d.x, d.y), 0.0)


func _protect(slope_g: PackedFloat32Array) -> PackedFloat32Array:
	var prot := PackedFloat32Array()
	prot.resize(gw * gd)
	prot.fill(0.0)
	seats.clear()
	var k: Dictionary = (load(BAKE) as GDScript).get_script_constant_map()
	var camp_half: float = (k.RaidCampBuilder as GDScript).get_script_constant_map().HALF
	var pad: float = prm.path_pad
	# Walked ground, at the bake's full widths (_road, _floor_path, _on_ramp).
	_line(prot, k.ROAD, 3.0 + pad, "road")
	_line(prot, k.FLOOR_PATH, 1.8 + pad, "floor path")
	_line(prot, k.SADDLE_ROAD, 2.6 + pad, "saddle road")
	_line(prot, k.CAMP_ROAD, 3.0 + pad, "camp road")
	_line(prot, k.TOWN_PATH, 2.0 + pad, "town path")
	_line(prot, [k.RAMP_A, k.RAMP_B], 3.2 + pad, "ramp")
	var cave: Vector2 = k.CAVE_MOUTH
	_line(prot, [cave + Vector2(0, 2), cave + Vector2(0, 12.5)], 3.6 + pad, "cave way in")
	_disc(prot, cave, 7.0, "cave mouth")
	# Water: the stream's bed and banks, the pond, the log over it.
	_line(prot, k.STREAM, float(k.GULLY_HW) + float(prm.bank_pad), "stream")
	var pond: Vector2 = k.POND
	var pond_r: Vector2 = k.POND_R
	_stamp(prot, Rect2(pond - pond_r, pond_r * 2.0), func(p: Vector2) -> float: return _ellipse_d(p - pond, pond_r), 1.5)
	seats.append(["pond", pond, 1.5])
	_line(prot, [k.LOG_A, k.LOG_B], 2.5, "log bridge")
	# Set pieces: the ladder up the straight cut, the shaman's ledge, the
	# shelf, the archers' knolls, the pit camp.
	_line(prot, [k.LADDER_BASE, k.LADDER_TOP], 4.0, "ladder")
	var ledge := Vector2(0.0, -58.5)
	_stamp(prot, Rect2(ledge - Vector2(5.5, 3.0), Vector2(11.0, 6.0)), func(p: Vector2) -> float: return _ellipse_d(p - ledge, Vector2(5.5, 3.0)), 1.0)
	seats.append(["shaman ledge", ledge, 1.0])
	_disc(prot, k.SHELF, 3.5, "shelf")
	for kn: Array in k.KNOLLS:
		_disc(prot, kn[0], 3.5, "knoll")
	_disc(prot, k.CAMP, 6.0, "pit camp")
	# The worked benches: their sector of the pit wall (_bench_w), 8..26 m
	# out from the pit's middle.
	var bench_th: float = k.BENCH_TH
	var bench_half: float = k.BENCH_HALF + 0.15
	var pit := Vector2(0.0, -47.0)
	if float(prm.benches) > 0.0:
		_stamp(prot, Rect2(pit - Vector2(26, 26), Vector2(52, 52)), _bench_d.bind(pit, bench_th, bench_half), 0.0)
		seats.append(["benches", pit + Vector2.from_angle(bench_th) * 16.0, 0.0])
	# The raid camp's square, palisade and all.
	var co: Vector2 = k.CAMP_O
	_stamp(prot, Rect2(co - Vector2(camp_half, camp_half), Vector2(camp_half, camp_half) * 2.0), _square_d.bind(co, camp_half), 3.0)
	seats.append(["raid camp", co, 3.0])
	for ko: Array in k.KEEP_OUT:
		_disc(prot, ko[0], float(ko[1]) + float(prm.keep_out_pad), "keep out")
	var nodes := _scene_points()
	for n: Array in nodes:
		_disc(prot, n[1], n[2], n[0])
	var obst := _dressing_points()
	for o: Array in obst:
		_stamp(prot, Rect2(o[1], Vector2.ZERO), func(p: Vector2) -> float: return p.distance_to(o[1]), o[2])
	# Floors: flat ground stays as it is, whatever is near.
	if float(prm.protect_floors) > 0.0:
		var gb := _box(slope_g, roundi(0.75 / s))
		var lo: float = prm.floor_lo
		var hi: float = prm.floor_hi
		var amt: float = prm.protect_floors
		for i in gw * gd:
			var v := (1.0 - smoothstep(lo, hi, gb[i])) * amt
			if v > prot[i]:
				prot[i] = v
	print("sculpt: protected %d scene nodes, %d dressing points (%s), bake's paths, water, set pieces and keep-outs" % [
		nodes.size(), obst.size(), "colliders + MultiMesh" if dressing_seen > 0 else "colliders only: run windowed for MultiMesh dressing"])
	return prot


func _scene_points() -> Array:
	# The quarry scene's nodes that stand on the ground, from its packed state
	# (not instanced: no scripts run): instances and bodies and markers, their
	# transforms composed down the tree. The terrain itself, the raid camp
	# (protected as its square), the camera and lights are left out.
	var state := (load(QUARRY) as PackedScene).get_state()
	var xf := {}
	var out := []
	var skip := ["./LevelGeometry/Terrain", "./LevelGeometry/RaidCamp", "./CRPGCamera", "./WorldEnvironment", "./DirectionalLight3D"]
	for i in state.get_node_count():
		var path := str(state.get_node_path(i))
		var parent := str(state.get_node_path(i, true)) if i > 0 else ""
		var local := Transform3D.IDENTITY
		for p in state.get_node_property_count(i):
			if state.get_node_property_name(i, p) == "transform":
				local = state.get_node_property_value(i, p)
		var g: Transform3D = xf.get(parent, Transform3D.IDENTITY) * local
		xf[path] = g
		if i == 0 or skip.any(func(sp: String) -> bool: return path.begins_with(sp)):
			continue
		var type := state.get_node_type(i)
		var r := 0.0
		if type == "StaticBody3D":
			r = prm.body_r
		elif state.get_node_instance(i) != null or type in ["Marker3D", "Area3D"] or (type == "Node3D" and local.origin != Vector3.ZERO):
			r = prm.node_r
		if r > 0.0:
			out.append([path.trim_prefix("./"), Vector2(g.origin.x, g.origin.z), r])
	_terrain_xf = xf.get("./LevelGeometry/Terrain", Transform3D.IDENTITY)
	return out


var _terrain_xf := Transform3D.IDENTITY


func _global_in(node: Node3D, top: Node) -> Transform3D:
	var t := node.transform
	var p := node.get_parent()
	while p != null and p != top:
		if p is Node3D:
			t = (p as Node3D).transform * t
		p = p.get_parent()
	# The scene root's own transform is replaced by the instance's (_terrain_xf).
	return _terrain_xf * t


func _dressing_points() -> Array:
	# terrain.scn's rock colliders (Obstacles: real nodes, readable headless)
	# and, when the MultiMesh transforms can be read (windowed), every
	# dressing instance but the grass.
	var out := []
	dressing_seen = 0
	var terrain: Node = (load(OLD_TERRAIN) as PackedScene).instantiate()
	var margin: float = prm.obstacle_margin
	# Vines hang on the wall they were grown on: it has to stay put under them.
	if float(prm.vine_r) > 0.0:
		for v: Node in terrain.get_node("Vines").get_children():
			var bb := _global_in(v, terrain) * (v as MeshInstance3D).get_aabb()
			var mid := bb.get_center()
			out.append(["vine", Vector2(mid.x, mid.z), maxf(bb.size.x, bb.size.z) * 0.5 + float(prm.vine_r)])
	for c: Node in terrain.find_children("*", "CollisionShape3D", true, false):
		if float(prm.obstacles) <= 0.0 or not str(terrain.get_path_to(c)).begins_with("Obstacles"):
			continue
		var cs := c as CollisionShape3D
		var g := _global_in(cs, terrain)
		var r := 1.0
		var sc := g.basis.get_scale()
		var sxz := maxf(sc.x, sc.z)
		if cs.shape is ConvexPolygonShape3D:
			r = 0.0
			for q: Vector3 in (cs.shape as ConvexPolygonShape3D).points:
				r = maxf(r, Vector2(q.x, q.z).length())
			r *= sxz
		elif cs.shape is SphereShape3D:
			r = (cs.shape as SphereShape3D).radius * sxz
		elif cs.shape is CylinderShape3D:
			r = (cs.shape as CylinderShape3D).radius * sxz
		elif cs.shape is CapsuleShape3D:
			r = (cs.shape as CapsuleShape3D).radius * sxz
		elif cs.shape is BoxShape3D:
			var b := (cs.shape as BoxShape3D).size
			r = Vector2(b.x, b.z).length() * 0.5 * sxz
		out.append(["obstacle " + c.get_parent().name, Vector2(g.origin.x, g.origin.z), r + margin])
	var dr: float = prm.dressing_r
	for c: Node in terrain.find_children("*", "MultiMeshInstance3D", true, false):
		var path := str(terrain.get_path_to(c))
		if path.to_lower().contains("grass") or path.to_lower().contains("blade"):
			continue
		var mmi := c as MultiMeshInstance3D
		if mmi.multimesh == null:
			continue
		var g := _global_in(mmi, terrain)
		var mm := mmi.multimesh
		for j in mm.instance_count:
			var o := (g * mm.get_instance_transform(j)).origin
			if o == g.origin:
				continue  # headless: every transform reads as zero
			dressing_seen += 1
			if dr > 0.0:
				out.append([String(mmi.name), Vector2(o.x, o.z), dr])
	terrain.free()
	return out


# ------------------------------------------------------------------ sculpt

func _sculpt(write: bool) -> bool:
	var t0 := Time.get_ticks_msec()
	var n := gw * gd
	var g := _box(_slope(base), 1)
	var prot := _protect(g)
	print("sculpt: protection in %.1f s" % ((Time.get_ticks_msec() - t0) / 1000.0))

	var face_lo: float = prm.face_lo
	var face_hi: float = prm.face_hi
	var face := PackedFloat32Array()
	face.resize(n)
	for i in n:
		face[i] = smoothstep(face_lo, face_hi, g[i])
	var zone := _box(face, roundi(float(prm.zone_m) / s))
	for i in n:
		zone[i] = clampf(zone[i] * 2.5, 0.0, 1.0)

	# Rock form: open (fins and peaks cut to flat tops) then close (runnels
	# filled). A flat structuring element keeps a step a step, so walls and
	# lips stay put while anything thinner than 2 * open_m goes.
	var orad := roundi(float(prm.open_m) / s)
	var form := base
	if orad > 0:
		form = _square_extreme(_square_extreme(base, orad, false), orad, true)
		form = _square_extreme(_square_extreme(form, orad, true), orad, false)
	var prad := maxi(roundi(float(prm.peak_m) / s), 1)
	var floor_h := _square_extreme(base, prad, false)
	var ceil_h := _square_extreme(base, prad, true)
	var wr := roundi(float(prm.window_m) / s)
	var br := roundi(float(prm.minmax_blur_m) / s)
	var lo := _box(_box(_square_extreme(form, wr, false), br), br)
	var hi := _box(_box(_square_extreme(form, wr, true), br), br)
	print("sculpt: masks in %.1f s" % ((Time.get_ticks_msec() - t0) / 1000.0))

	var sd := int(prm.seed)
	var lip_n := FastNoiseLite.new()
	lip_n.seed = sd
	lip_n.frequency = prm.lip_freq
	lip_n.fractal_octaves = 2
	var strata_n := FastNoiseLite.new()
	strata_n.seed = sd + 1
	strata_n.frequency = 0.08
	strata_n.fractal_octaves = 2
	var crease_n := FastNoiseLite.new()
	crease_n.seed = sd + 2
	crease_n.frequency = prm.crease_freq
	crease_n.fractal_type = FastNoiseLite.FRACTAL_NONE

	var min_relief: float = prm.min_relief
	var p_exp := 1.0 + float(prm.contrast)
	var sharpen: float = prm.sharpen
	var lip_j: float = prm.lip_jitter
	var strata: float = prm.strata
	var step: float = maxf(float(prm.strata_step), 0.05)
	var k_exp := 1.0 + float(prm.strata_shape)
	var s_jit: float = prm.strata_jitter
	var dip := Vector2.from_angle(float(prm.strata_dip_dir)) * float(prm.strata_dip)
	var crease: float = prm.crease
	var vst: float = prm.crease_vstretch
	var max_d: float = prm.max_delta
	var terrace: float = prm.terrace
	var band_lo: float = prm.band_lo
	var band_hi: float = prm.band_hi
	var riser: float = clampf(float(prm.riser), 0.02, 1.0)
	var band_n := FastNoiseLite.new()
	band_n.seed = sd + 3
	band_n.frequency = prm.band_freq
	band_n.fractal_octaves = 1

	# Pass 1: rock form and the lip S-curve, everywhere worked.
	var h1a := base.duplicate()
	for i in n:
		if have[i] == 0 or prot[i] >= 1.0 or zone[i] <= 0.0:
			continue
		var relief := hi[i] - lo[i]
		var rr := smoothstep(min_relief, 2.0 * min_relief, relief)
		if rr <= 0.0:
			continue
		var z := zone[i]
		var h := lerpf(base[i], form[i], z * rr)
		var t := clampf((h - lo[i]) / relief, 0.0, 1.0)
		var wx := (gx0 + i % gw) * s
		var wz := (gz0 + i / gw) * s
		var b := clampf(0.5 + lip_j * lip_n.get_noise_2d(wx, wz), 0.1, 0.9)
		var tb := t / ((1.0 / b - 2.0) * (1.0 - t) + 1.0)
		var tp := pow(tb, p_exp)
		var sc := tp / maxf(tp + pow(1.0 - tb, p_exp), 1e-9)
		h1a[i] = h + (lo[i] + relief * lerpf(t, sc, sharpen) - h) * z * rr
	# Terraces step the smoothed surface, so ledges run as clean lines rather
	# than following every bump; a share of the bumps rides back on top.
	var tsr := roundi(float(prm.terrace_smooth_m) / s)
	var h1s := _box(_box(h1a, tsr), tsr) if tsr > 0 else h1a
	var t_keep: float = prm.terrace_keep
	# The grid carries a ledge only where the face is gentle enough for it to
	# be a sample or more deep: on steeper ground the risers alias to saw
	# teeth, so the terraces fade out above terrace_max_slope.
	var gs := _slope(h1s)
	var tms: float = prm.terrace_max_slope

	var out := base.duplicate()
	var delta := PackedFloat32Array()
	delta.resize(n)
	delta.fill(0.0)
	var worked := 0
	var tdel := PackedFloat32Array()
	tdel.resize(n)
	tdel.fill(0.0)
	var dpre := PackedFloat32Array()
	dpre.resize(n)
	dpre.fill(0.0)
	var todo := PackedByteArray()
	todo.resize(n)
	todo.fill(0)
	for i in n:
		if have[i] == 0:
			continue
		var open := 1.0 - prot[i]
		var z := zone[i]
		if open <= 0.0 or z <= 0.0:
			continue
		var relief := hi[i] - lo[i]
		var rr := smoothstep(min_relief, 2.0 * min_relief, relief)
		if rr <= 0.0:
			continue
		var ix := i % gw
		var iz := i / gw
		var wx := (gx0 + ix) * s
		var wz := (gz0 + iz) * s
		var h0 := base[i]
		var h1 := h1a[i]
		var d := h1 - h0
		var f := face[i] * rr
		if f > 0.0:
			if terrace > 0.0:
				# Terraces: flat ledges, hard risers. The band height wanders,
				# the beds dip and wander, so no two ledges run level.
				var step_t := lerpf(band_lo, band_hi, 0.5 + 0.5 * band_n.get_noise_2d(wx, wz))
				var off := dip.x * wx + dip.y * wz + s_jit * strata_n.get_noise_2d(wx, wz)
				var hs := h1s[i]
				var x := (hs + off) / step_t
				var c := floorf(x)
				var terr := (c + smoothstep(1.0 - riser, 1.0, x - c)) * step_t - off
				terr += (h1 - hs) * t_keep
				var tw := 1.0 - smoothstep(tms * 0.75, tms, gs[i])
				tdel[i] = (terr - h1) * terrace * f * tw
			elif strata > 0.0:
				var x := (h1 + dip.x * wx + dip.y * wz + s_jit * strata_n.get_noise_2d(wx, wz)) / step
				var c := roundf(x)
				var u := 2.0 * (x - c)
				var terr := c + 0.5 * signf(u) * pow(absf(u), k_exp)
				d += (terr - x) * step * strata * f
			if crease > 0.0:
				var rn := 1.0 - absf(crease_n.get_noise_3d(wx, h1 * vst, wz))
				d += (rn * rn - 0.5) * 2.0 * crease * f
		dpre[i] = d
		todo[i] = 1
		worked += 1
	# A riser sharper than the 0.25 m grid steps in plan and renders as saw
	# teeth (fluting): low-pass the terraces to what the grid can carry.
	var aar := roundi(float(prm.terrace_aa_m) / s)
	if aar > 0:
		tdel = _box(tdel, aar)
	for i in n:
		if todo[i] == 0:
			continue
		var h0 := base[i]
		var d := dpre[i] + tdel[i]
		# Nothing new stands above (or sinks below) what was within peak_m.
		d = clampf(h0 + d, floor_h[i], ceil_h[i]) - h0
		d = clampf(d, -max_d, max_d) * (1.0 - prot[i])
		delta[i] = d
		out[i] = h0 + d
	# Despike: a worked sample may not stand above all eight neighbours or
	# below them all.
	for pass_i in int(prm.despike):
		var src := out.duplicate()
		for i in n:
			if delta[i] == 0.0:
				continue
			var ix := i % gw
			var iz := i / gw
			if ix == 0 or iz == 0 or ix == gw - 1 or iz == gd - 1:
				continue
			var mn := INF
			var mx := -INF
			for k: int in [i - gw - 1, i - gw, i - gw + 1, i - 1, i + 1, i + gw - 1, i + gw, i + gw + 1]:
				mn = minf(mn, src[k])
				mx = maxf(mx, src[k])
			var v := clampf(src[i], mn, mx)
			if v != src[i]:
				var nd := clampf(v - base[i], -max_d, max_d) * (1.0 - prot[i])
				delta[i] = nd if nd != 0.0 else 1e-9
				out[i] = base[i] + nd
	print("sculpt: %d samples worked in %.1f s" % [worked, (Time.get_ticks_msec() - t0) / 1000.0])
	_stats(out, delta, prot)
	_last_out = out
	if masks_out != "":
		_save_masks(prot, zone, delta)
	if not write:
		print("sculpt: dry run, nothing written")
		return true
	return _write(out)


func _stats(out: PackedFloat32Array, delta: PackedFloat32Array, prot: PackedFloat32Array) -> bool:
	# What moved and how far, that nothing protected did, and how much steep
	# face there is before and after.
	var n := gw * gd
	var moved := 0
	var worst := 0.0
	var worst_prot := 0.0
	var prot_n := 0
	for i in n:
		var a := absf(delta[i])
		if a > 0.001:
			moved += 1
		worst = maxf(worst, a)
		if prot[i] >= 0.999:
			prot_n += 1
			worst_prot = maxf(worst_prot, a)
	var g0 := _slope(base)
	var g1 := _slope(out)
	var bins := [0.5, 1.0, 1.73, 2.75]
	var c0 := [0, 0, 0, 0]
	var c1 := [0, 0, 0, 0]
	for i in n:
		if have[i] == 0:
			continue
		for b in bins.size():
			if g0[i] > bins[b]:
				c0[b] += 1
			if g1[i] > bins[b]:
				c1[b] += 1
	print("sculpt: %d samples moved, max |delta| %.3f m; %d fully protected samples, max |delta| there %.6f m" % [moved, worst, prot_n, worst_prot])
	for b in bins.size():
		print("sculpt: slope over %.2f (%.0f deg): %d -> %d samples" % [bins[b], rad_to_deg(atan(bins[b])), c0[b], c1[b]])
	# Every seat: the ground under it must not have moved.
	var bad := []
	for st: Array in seats:
		var p: Vector2 = st[1]
		var dv := absf(_sample(delta, p.x, p.y))
		if dv > 0.01:
			bad.append("%s (%.1f, %.1f) %.3f m" % [st[0], p.x, p.y, dv])
	print("sculpt: %d of %d protected seats moved > 1 cm%s" % [bad.size(), seats.size(), (": " + ", ".join(bad.slice(0, 12))) if bad.size() > 0 else ""])
	return worst_prot < 1e-6 and bad.is_empty()


func _save_masks(prot: PackedFloat32Array, zone: PackedFloat32Array, delta: PackedFloat32Array) -> void:
	# R protect, G zone, B the change (0.5 none, 0 = -max_delta, 1 = +max_delta).
	var max_d: float = maxf(float(prm.max_delta), 1e-3)
	var bytes := PackedByteArray()
	bytes.resize(gw * gd * 3)
	for i in gw * gd:
		bytes[i * 3] = clampi(roundi(prot[i] * 255.0), 0, 255)
		bytes[i * 3 + 1] = clampi(roundi(zone[i] * 255.0), 0, 255)
		bytes[i * 3 + 2] = clampi(roundi((0.5 + 0.5 * delta[i] / max_d) * 255.0), 0, 255)
	var img := Image.create_from_data(gw, gd, false, Image.FORMAT_RGB8, bytes)
	var path := ProjectSettings.globalize_path(masks_out) if masks_out.begins_with("res://") else masks_out
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	img.save_png(path)
	# The heights before and after, raw float32 rows (for hillshades).
	for pair in [["_base.f32", base], ["_out.f32", _last_out]]:
		var fa := FileAccess.open(path.get_basename() + pair[0], FileAccess.WRITE)
		if fa:
			fa.store_buffer((pair[1] as PackedFloat32Array).to_byte_array())
	print("sculpt: masks %s (R protect, G zone, B change; x east from %.1f, y south from %.1f, %.2f m a pixel)" % [path, gx0 * s, gz0 * s, s])


func _report() -> bool:
	# The saved regions against the base, with the protection as the current
	# parameters make it.
	var cur := PackedFloat32Array()
	cur.resize(gw * gd)
	for loc: Vector2i in locs:
		var hs := _region_heights(loc)
		var ox := loc.x * REGION - gx0
		var oz := loc.y * REGION - gz0
		for y in REGION:
			for x in REGION:
				cur[(oz + y) * gw + ox + x] = hs[x + y * REGION]
	var delta := PackedFloat32Array()
	delta.resize(gw * gd)
	for i in gw * gd:
		delta[i] = cur[i] - base[i]
	var prot := _protect(_box(_slope(base), 1))
	return _stats(cur, delta, prot)
