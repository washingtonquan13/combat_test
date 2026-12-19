extends SceneTree

# Packs the CC0 ground sets in assets/level/quarry/textures/cc0/<id>/ into
# Terrain3D's two textures per layer, beside their sources:
#   <id>_albedo_height.res  albedo RGB, height in A        (DXT5, sRGB, mipmapped)
#   <id>_normal_rough.res   normal RG (OpenGL), AO in B, roughness in A   (BC7)
# the same layout tools/quarry/build_terrain3d.gd packs the current layers in
# (the quarry shader rebuilds the normal's Z, so B is free for AO).
#
#   godot --path . --headless -s tools/quarry/pack_cc0_textures.gd -- --pack [id ...] [--normalize-height]
#   godot --path . --headless -s tools/quarry/pack_cc0_textures.gd -- --assign rock=quarry_wall,bed=river_small_rocks [--out <assets.tres>] [--uv soil=0.30,...]
#
# --pack: every set (or the ids named). Prints each height map's range: the
# layers' height blend compares heights across layers, so a set whose height
# sits in a narrow band will lose (or always win) against its neighbours.
# --normalize-height stretches each height to 0..1 (its 0.5 and 99.5
# percentiles) before packing.
#
# --assign: a copy of the quarry's Terrain3DAssets with the slots named
# (rock, soil, grass, dirt, bed: ids 0-4) on the packed CC0 sets; the rest
# kept. Written to quarry_t3d_assets_cc0.tres by default, so the live assets
# stay as they are until the A/B says otherwise (tools/quarry/ground_look_ab.gd
# --assets <path>). Rock and bed tile by the shader's rock_tile and bed_tile;
# soil, grass and dirt by the asset's uv_scale, kept from the slot unless
# --uv gives a tile (repeats per metre) for it.

const SRC := "res://assets/level/quarry/textures/cc0/"
const IDS := ["quarry_wall", "river_small_rocks", "forest_ground_04", "Grass004", "Ground054"]
const DIR := "res://world/goblin_quarry/terrain3d/"
const ASSETS := DIR + "quarry_t3d_assets.tres"
const OUT := DIR + "quarry_t3d_assets_cc0.tres"
const SLOTS := {"rock": 0, "soil": 1, "grass": 2, "dirt": 3, "bed": 4}
const SIZE := 2048


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var ok := false
	if args.size() > 0 and args[0] == "--pack":
		var ids: Array = []
		var norm := false
		for a: String in args.slice(1):
			if a == "--normalize-height":
				norm = true
			else:
				ids.append(a)
		if ids.is_empty():
			ids = IDS.duplicate()
		ok = true
		for id: String in ids:
			ok = _pack(id, norm) and ok
	elif args.size() > 1 and args[0] == "--assign":
		var out := OUT
		var uv := {}
		var i := 2
		while i < args.size():
			if args[i] == "--out" and i + 1 < args.size():
				out = args[i + 1]
				i += 1
			elif args[i] == "--uv" and i + 1 < args.size():
				for kv: String in args[i + 1].split(",", false):
					var p := kv.split("=")
					uv[p[0]] = float(p[1])
				i += 1
			i += 1
		ok = _assign(args[1], out, uv)
	else:
		push_error("usage: -- --pack [id ...] [--normalize-height] | --assign slot=id,... [--out path] [--uv slot=tile,...]")
	quit(0 if ok else 1)


func _src(id: String, kind: String) -> Image:
	var path := SRC + "%s/%s_%s.jpg" % [id, id, kind]
	var img := Image.load_from_file(ProjectSettings.globalize_path(path))
	if img == null or img.is_empty():
		push_error("can't read %s" % path)
		return null
	img.convert(Image.FORMAT_RGBA8)
	if img.get_size() != Vector2i(SIZE, SIZE):
		push_error("%s is %s, not %d" % [path, img.get_size(), SIZE])
		return null
	return img


func _pack(id: String, norm: bool) -> bool:
	var alb := _src(id, "albedo")
	var nor := _src(id, "normal_gl")
	var rough := _src(id, "rough")
	var hgt := _src(id, "height")
	var ao := _src(id, "ao")
	if alb == null or nor == null or rough == null or hgt == null or ao == null:
		return false
	var a := alb.get_data()
	var n := nor.get_data()
	var r := rough.get_data()
	var h := hgt.get_data()
	var o := ao.get_data()
	# Height range (R of the grey map), and the percentiles to stretch by.
	var hist := PackedInt32Array()
	hist.resize(256)
	for p in range(0, h.size(), 4):
		hist[h[p]] += 1
	var total := h.size() / 4
	var lo := _pct(hist, total, 0.005)
	var hi := _pct(hist, total, 0.995)
	var mean := 0.0
	for v in 256:
		mean += v * hist[v]
	mean /= total * 255.0
	var rmean := 0.0
	for p in range(0, r.size(), 4 * 64):
		rmean += r[p]
	rmean /= (r.size() / (4 * 64)) * 255.0
	var scale := 255.0 / maxf(hi - lo, 1.0) if norm else 1.0
	var off := lo if norm else 0
	for p in range(0, a.size(), 4):
		a[p + 3] = clampi(roundi((h[p] - off) * scale), 0, 255)
		n[p + 2] = o[p]
		n[p + 3] = r[p]
	print("cc0 %s: height 0.5%%..99.5%% %.2f..%.2f, mean %.2f%s; roughness mean %.2f" % [
		id, lo / 255.0, hi / 255.0, mean, " (stretched to 0..1)" if norm else "", rmean])
	var base := SRC + "%s/%s_" % [id, id]
	return _save(Image.create_from_data(SIZE, SIZE, false, Image.FORMAT_RGBA8, a), base + "albedo_height.res", true) \
		and _save(Image.create_from_data(SIZE, SIZE, false, Image.FORMAT_RGBA8, n), base + "normal_rough.res", false)


func _pct(hist: PackedInt32Array, total: int, q: float) -> int:
	var acc := 0
	for v in 256:
		acc += hist[v]
		if acc >= total * q:
			return v
	return 255


func _save(img: Image, path: String, srgb: bool) -> bool:
	# As build_terrain3d.gd's _save_texture: mipmaps, DXT5 for albedo +
	# height, BC7 for normal + AO + roughness (DXT5 would let the AO in B bend
	# the normal's RG), saved as .res so nothing needs importing.
	img.generate_mipmaps(false)
	var err := img.compress(Image.COMPRESS_S3TC if srgb else Image.COMPRESS_BPTC,
		Image.COMPRESS_SOURCE_SRGB if srgb else Image.COMPRESS_SOURCE_GENERIC)
	if err != OK:
		push_error("can't compress %s: %d" % [path, err])
		return false
	err = ResourceSaver.save(ImageTexture.create_from_image(img), path, ResourceSaver.FLAG_COMPRESS)
	if err != OK:
		push_error("can't save %s: %d" % [path, err])
		return false
	print("cc0: saved %s" % path)
	return true


func _assign(spec: String, out: String, uv: Dictionary) -> bool:
	var live := load(ASSETS) as Terrain3DAssets
	if live == null:
		push_error("can't load %s" % ASSETS)
		return false
	var want := {}
	for kv: String in spec.split(",", false):
		var p := kv.split("=")
		if p.size() != 2 or not SLOTS.has(p[0]) or not p[1] in IDS:
			push_error("bad slot=id '%s' (slots %s, ids %s)" % [kv, str(SLOTS.keys()), str(IDS)])
			return false
		want[SLOTS[p[0]]] = p[1]
	# Terrain3D 1.0.2 decodes the control map's default scale bits to 0.5,
	# so uv_scale is twice the tile (see build_terrain3d.gd).
	var control_scale := 0.5
	var assets := Terrain3DAssets.new()
	for i in live.get_texture_count():
		var src := live.get_texture_asset(i)
		var ta := Terrain3DTextureAsset.new()
		ta.name = src.name
		ta.id = i
		ta.albedo_color = src.albedo_color
		ta.albedo_texture = src.albedo_texture
		ta.normal_texture = src.normal_texture
		ta.uv_scale = src.uv_scale
		ta.normal_depth = src.normal_depth
		ta.ao_strength = src.ao_strength
		ta.roughness = src.roughness
		ta.detiling_rotation = src.detiling_rotation
		ta.detiling_shift = src.detiling_shift
		if want.has(i):
			var id: String = want[i]
			var base := SRC + "%s/%s_" % [id, id]
			var at := load(base + "albedo_height.res") as Texture2D
			var nt := load(base + "normal_rough.res") as Texture2D
			if at == null or nt == null:
				push_error("%s isn't packed: run --pack %s first" % [id, id])
				return false
			ta.albedo_texture = at
			ta.normal_texture = nt
			print("cc0: slot %d (%s) -> %s" % [i, src.name, id])
		var slot_name: String = SLOTS.find_key(i) if SLOTS.find_key(i) != null else ""
		if uv.has(slot_name):
			ta.uv_scale = float(uv[slot_name]) / control_scale
		assets.set_texture_asset(i, ta)
	if ResourceSaver.save(assets, out) != OK:
		push_error("can't save %s" % out)
		return false
	print("cc0: wrote %s (the live %s is unchanged)" % [out, ASSETS])
	return true
