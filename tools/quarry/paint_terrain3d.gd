extends SceneTree

# Paints into the quarry's Terrain3D data what the bake didn't: damp ground
# spreading from the stream and the pond, and trodden ground around the raid
# camp.
#
#   godot --path . --headless -s tools/quarry/paint_terrain3d.gd -- --paint [key=value ...]
#   godot --path . --headless -s tools/quarry/paint_terrain3d.gd -- --dry [key=value ...]
#   godot --path . --headless -s tools/quarry/paint_terrain3d.gd -- --restore
#   godot --path . --headless -s tools/quarry/paint_terrain3d.gd -- --rebase
#
# Re-runnable as sculpt_terrain3d.gd is: the first run saves every region's
# colour and control maps to paint_base/, and every run paints over that
# base, never over its own last output. --restore writes the base back;
# --rebase retakes it (after painting by hand in Terrain3D's editor).
#
# The colour map is data (see quarry_t3d_ground.gdshader's header): R grass
# paint (the blades are placed from the bake, so it's left alone), G the
# riverbed, B damp, A the path's packed core. Damp only ever goes up here.
#  - Damp (B): a band past the stream's banks (STREAM, GULLY_HW) and round the
#    pond, broken up by noise, fading over damp_m metres. The shader's
#    wet_darken / wet_rough / puddle_* uniforms turn it into a look.
#  - Trodden camp ground (control map): dirt as the overlay layer, at up to
#    wear_blend, in a fraying band round the raid camp's palisade
#    (RaidCampBuilder.HALF) wear_m deep, heaviest at its gate (-z) and postern
#    (+z), on flat ground only. Where a sample's base layer is dirt already
#    it's left; where its overlay is another layer and the wear is stronger,
#    dirt takes the overlay's place.
# Heights are never touched. Run after sculpt_terrain3d.gd (flat-ground test
# uses the current heights).

const DIR := "res://world/goblin_quarry/terrain3d/"
const SCENE := DIR + "quarry_terrain3d.tscn"
const BASE_DIR := DIR + "paint_base/"
const BAKE := "res://tools/quarry/bake_goblin_quarry.gd"
const REGION := 256
const DIRT := 3

# The values the quarry was painted with (2026-12-11).
const DEFAULTS := {
	"damp": 0.85, "damp_m": 3.5, "damp_noise": 0.5, "damp_freq": 0.25, "pond_damp_m": 3.0,
	"wear": 1.0, "wear_m": 7.0, "wear_blend": 0.8, "wear_noise": 0.6, "wear_freq": 0.18,
	"gate_boost": 1.0, "flat": 0.3,
	"seed": 11.0,
}

var prm := {}
var t3d: Terrain3D
var locs: Array = []
var s := 0.25


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var mode: String = args[0] if args.size() > 0 else ""
	prm = DEFAULTS.duplicate()
	for a: String in args.slice(1):
		var kv := a.split("=", false, 1)
		if kv.size() != 2 or not prm.has(kv[0]):
			push_error("unknown parameter '%s' (have %s)" % [a, str(prm.keys())])
			quit(1)
			return
		prm[kv[0]] = float(kv[1])
	var ok := false
	if mode in ["--paint", "--dry", "--restore", "--rebase"]:
		ok = await _load()
		if ok:
			var base := _base(mode == "--rebase")
			ok = not base.is_empty()
			if ok:
				match mode:
					"--paint", "--dry":
						ok = _paint(base, mode == "--paint")
					"--restore":
						ok = _write(base)
					"--rebase":
						print("paint: base retaken from the current regions")
	else:
		push_error("usage: -- --paint|--dry|--restore|--rebase [key=value ...]")
	if t3d:
		t3d.queue_free()
	quit(0 if ok else 1)


func _load() -> bool:
	t3d = (load(SCENE) as PackedScene).instantiate()
	var cam := Camera3D.new()
	root.add_child(cam)
	root.add_child(t3d)
	t3d.set_camera(cam)
	await process_frame
	await process_frame
	s = t3d.vertex_spacing
	locs = t3d.data.get_region_locations()
	return not locs.is_empty() and t3d.region_size == REGION


func _base(retake: bool) -> Dictionary:
	# {loc: [colour Image, control Image]}
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(BASE_DIR))
	var out := {}
	var made := 0
	for loc: Vector2i in locs:
		var cp := BASE_DIR + "color_%d_%d.res" % [loc.x, loc.y]
		var kp := BASE_DIR + "control_%d_%d.res" % [loc.x, loc.y]
		var col: Image = null
		var ctl: Image = null
		if not retake and ResourceLoader.exists(cp) and ResourceLoader.exists(kp):
			col = ResourceLoader.load(cp, "", ResourceLoader.CACHE_MODE_IGNORE) as Image
			ctl = ResourceLoader.load(kp, "", ResourceLoader.CACHE_MODE_IGNORE) as Image
		if col == null or ctl == null:
			var reg := t3d.data.get_region(loc)
			col = Image.create_from_data(REGION, REGION, false, Image.FORMAT_RGBA8, _rgba8(reg.color_map).get_data())
			var cm := reg.control_map.duplicate() as Image
			cm.clear_mipmaps()
			ctl = Image.create_from_data(REGION, REGION, false, Image.FORMAT_RF, cm.get_data())
			if ResourceSaver.save(col, cp, ResourceSaver.FLAG_COMPRESS) != OK or ResourceSaver.save(ctl, kp, ResourceSaver.FLAG_COMPRESS) != OK:
				push_error("can't save the paint base for %s" % loc)
				return {}
			made += 1
		out[loc] = [col, ctl]
	print("paint: base from %s (%d of %d regions saved now)" % [BASE_DIR, made, locs.size()])
	return out


func _rgba8(img: Image) -> Image:
	var c := img.duplicate() as Image
	c.clear_mipmaps()
	if c.get_format() != Image.FORMAT_RGBA8:
		c.convert(Image.FORMAT_RGBA8)
	return c


func _seg_d(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-9), 0.0, 1.0)
	return p.distance_to(a + ab * t)


func _line_d(p: Vector2, pts: Array) -> float:
	var d := INF
	for i in pts.size() - 1:
		d = minf(d, _seg_d(p, pts[i], pts[i + 1]))
	return d


func _paint(base: Dictionary, write: bool) -> bool:
	var k: Dictionary = (load(BAKE) as GDScript).get_script_constant_map()
	var half: float = (k.RaidCampBuilder as GDScript).get_script_constant_map().HALF
	var stream: Array = k.STREAM
	var gully: float = k.GULLY_HW
	var pond: Vector2 = k.POND
	var pond_r: Vector2 = k.POND_R
	var co: Vector2 = k.CAMP_O
	var sb := Rect2(stream[0], Vector2.ZERO)
	for p: Vector2 in stream:
		sb = sb.expand(p)
	var damp_m: float = prm.damp_m
	sb = sb.grow(gully + damp_m + 1.0).merge(Rect2(pond - pond_r, pond_r * 2.0).grow(float(prm.pond_damp_m) + 1.0))
	var wear_m: float = prm.wear_m
	var cb := Rect2(co - Vector2(half, half), Vector2(half, half) * 2.0).grow(wear_m + 1.0)

	var dn := FastNoiseLite.new()
	dn.seed = int(prm.seed)
	dn.frequency = prm.damp_freq
	var wn := FastNoiseLite.new()
	wn.seed = int(prm.seed) + 1
	wn.frequency = prm.wear_freq
	var damp: float = prm.damp
	var damp_noise: float = prm.damp_noise
	var pond_m: float = prm.pond_damp_m
	var wear: float = prm.wear
	var wear_blend: float = prm.wear_blend
	var wear_noise: float = prm.wear_noise
	var gate_boost: float = prm.gate_boost
	var flat: float = prm.flat

	var damped := 0
	var worn := 0
	var out := {}
	for loc: Vector2i in locs:
		var col: PackedByteArray = (base[loc][0] as Image).get_data()
		var ctl: PackedInt32Array = (base[loc][1] as Image).get_data().to_int32_array()
		var o := Vector2(loc.x * REGION, loc.y * REGION) * s
		var rb := Rect2(o, Vector2(REGION, REGION) * s)
		var touch_d := rb.intersects(sb)
		var touch_w := rb.intersects(cb) and wear > 0.0
		if touch_d or touch_w:
			for y in REGION:
				for x in REGION:
					var p := o + Vector2(x, y) * s
					var i := x + y * REGION
					if touch_d and sb.has_point(p):
						# Distance past the bank: the stream's bed is gully wide,
						# the pond's an ellipse (approximated by its radii).
						var ds := _line_d(p, stream) - gully
						var q := (p - pond) / pond_r
						var dp := (q.length() - 1.0) * minf(pond_r.x, pond_r.y)
						var f := maxf(1.0 - smoothstep(0.0, damp_m, ds), 1.0 - smoothstep(0.0, pond_m, dp))
						if f > 0.0:
							var v := f * damp * (1.0 - damp_noise * (0.5 + 0.5 * dn.get_noise_2d(p.x, p.y)))
							var b := roundi(clampf(v, 0.0, 1.0) * 255.0)
							if b > col[i * 4 + 2]:
								col[i * 4 + 2] = b
								damped += 1
					if touch_w and cb.has_point(p):
						var d := (p - co).abs() - Vector2(half, half)
						var out_d := Vector2(maxf(d.x, 0.0), maxf(d.y, 0.0)).length() + minf(maxf(d.x, d.y), 0.0)
						if out_d < -2.0 or out_d > wear_m:
							continue
						# Heaviest at the gate and postern, where the camp's feet go.
						var gate := 1.0 - smoothstep(2.0, 8.0, absf(p.x - co.x))
						var f := (1.0 - smoothstep(0.0, wear_m * (0.6 + 0.4 * gate * gate_boost), out_d))
						f *= 1.0 - wear_noise * (0.5 + 0.5 * wn.get_noise_2d(p.x, p.y))
						f *= 1.0 - smoothstep(flat * 0.7, flat, _slope_at(p))
						var bl := roundi(clampf(f * wear, 0.0, 1.0) * wear_blend * 255.0)
						if bl <= 0:
							continue
						var c := ctl[i]
						var bse := (c >> 27) & 0x1F
						var cur := (c >> 14) & 0xFF
						# Dirt already the base, or an overlay (dirt or not) at least
						# as strong: left.
						if bse == DIRT or bl <= cur:
							continue
						c = (c & ~(0x1F << 22) & ~(0xFF << 14)) | (DIRT << 22) | (bl << 14)
						ctl[i] = c
						worn += 1
		out[loc] = [Image.create_from_data(REGION, REGION, false, Image.FORMAT_RGBA8, col),
			Image.create_from_data(REGION, REGION, false, Image.FORMAT_RF, ctl.to_byte_array())]
	print("paint: %d samples damper, %d samples trodden (of %d regions)" % [damped, worn, locs.size()])
	if not write:
		print("paint: dry run, nothing written")
		return true
	return _write(out)


func _slope_at(p: Vector2) -> float:
	var e := s
	var hx := t3d.data.get_surface_height(Vector3(p.x + e, 0, p.y)) - t3d.data.get_surface_height(Vector3(p.x - e, 0, p.y))
	var hz := t3d.data.get_surface_height(Vector3(p.x, 0, p.y + e)) - t3d.data.get_surface_height(Vector3(p.x, 0, p.y - e))
	return Vector2(hx, hz).length() / (2.0 * e)


func _write(maps: Dictionary) -> bool:
	for loc: Vector2i in locs:
		var reg := t3d.data.get_region(loc)
		var col := (maps[loc][0] as Image).duplicate() as Image
		col.generate_mipmaps()  # as Terrain3D keeps its colour maps
		reg.color_map = col
		reg.control_map = maps[loc][1]
		reg.set_modified(true)
	t3d.data.update_maps(Terrain3DRegion.TYPE_MAX, true, false)
	t3d.data.save_directory(DIR.trim_suffix("/"))
	print("paint: wrote %d regions to %s" % [locs.size(), DIR])
	return true
