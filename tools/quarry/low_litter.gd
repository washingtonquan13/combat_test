extends SceneTree

# Makes the low meshes of the quarry's loose rocks and bark from the scans they
# stand for: 130 to 150 triangles a rock and 18 a piece of bark, where the scans
# have 535 to 2,500.
#
#   godot --path . --headless -s tools/quarry/low_litter.gd
#
# writes terrain3d/litter/{slab,lump}_*.res and bark*.res; run native_ground.gd
# --assets after it. The scans stay as they are: the big rocks in terrain.scn use
# them too. Every piece keeps its scan's box and origin, so those already placed
# need no new places.
#
#   rocks: the scan simplified by meshoptimizer on its own texture layout, with
#          the scan's normals averaged over the patch each corner stands for.
#   bark:  an arched plate, its ragged outline cut by the texture's alpha.
# The bark wears the scan's textures baked onto it: the scan is drawn flat, seen
# from above, and read back.

const SCANS := "res://world/goblin_quarry/meshes/"
const OUT := "res://world/goblin_quarry/terrain3d/litter/"
const ROCKS := {
	"slab_a": ["rock_moss_set_02_1", 130],
	"slab_b": ["rock_moss_set_02_2", 130],
	"slab_c": ["rock_moss_set_02_3", 140],
	"lump_a": ["rock_moss_set_01_4", 150],
	"lump_b": ["rock_moss_set_01_2", 150],
}
const BARK := "bark_debris_01_0"
const BARK_ROWS := 4
const BARK_ARCH := [0.0, 0.3, 0.7, 1.0]  # across the plate: rim, two ridges, rim
const BARK_BAKE := Vector2i(256, 512)

var _ok := true


func _init() -> void:
	for piece: String in ROCKS:
		_rock(piece, ROCKS[piece][0], ROCKS[piece][1])
	_bark()
	quit(0 if _ok else 1)


func _save(res: Resource, path: String) -> void:
	if ResourceSaver.save(res, path, ResourceSaver.FLAG_COMPRESS) != OK:
		push_error("can't save %s" % path)
		_ok = false


func _done(st: SurfaceTool, piece: String, scan: Mesh, mat: Material) -> void:
	var mesh := st.commit()
	mesh.surface_set_material(0, mat)
	_save(mesh, OUT + piece + ".res")
	print("%s: %d triangles (the scan %d), %s, the scan %s" % [piece, mesh.surface_get_array_index_len(0) / 3,
		scan.surface_get_array_index_len(0) / 3, mesh.get_aabb(), scan.get_aabb()])


# --- rocks

func _rock(piece: String, scan_name: String, want: int) -> void:
	var scan: Mesh = load(SCANS + scan_name + ".res")
	var a := scan.surface_get_arrays(0)
	var at: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = a[Mesh.ARRAY_TEX_UV]
	var index: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	var src := SurfaceTool.new()
	src.create_from(scan, 0)
	var low := src.generate_lod(1e6, want * 3)

	# The corners that are left, and the scan's faces shared out among them: each
	# face's normal goes to the corner it lies nearest to.
	var spots: Array[Vector3] = []
	var spot_of := {}
	for i in low:
		if not spot_of.has(at[i]):
			spot_of[at[i]] = spots.size()
			spots.append(at[i])
	var own := PackedVector3Array()
	own.resize(spots.size())
	for f in range(0, low.size(), 3):
		var n := (at[low[f + 2]] - at[low[f]]).cross(at[low[f + 1]] - at[low[f]])
		for j in 3:
			own[spot_of[at[low[f + j]]]] += n
	var sum := PackedVector3Array()
	sum.resize(spots.size())
	for f in range(0, index.size(), 3):
		var mid := (at[index[f]] + at[index[f + 1]] + at[index[f + 2]]) / 3.0
		var n := (at[index[f + 2]] - at[index[f]]).cross(at[index[f + 1]] - at[index[f]])
		var best := 0
		for s in spots.size():
			if mid.distance_squared_to(spots[s]) < mid.distance_squared_to(spots[best]):
				best = s
		sum[best] += n
	# Back to the scan's box: leaving corners out shrinks a rock a little.
	var box := AABB(spots[0], Vector3.ZERO)
	for p in spots:
		box = box.expand(p)
	var full := scan.get_aabb()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in low:
		var s: int = spot_of[at[i]]
		st.set_normal((own[s].normalized() + sum[s].normalized()).normalized())
		st.set_uv(uv[i])
		st.add_vertex(full.position + (at[i] - box.position) / box.size * full.size)
	st.generate_tangents()
	st.index()
	st.optimize_indices_for_cache()
	_done(st, piece, scan, scan.surface_get_material(0))


# --- bark

func _bark() -> void:
	var scan: Mesh = load(SCANS + BARK + ".res")
	var a := scan.surface_get_arrays(0)
	var at: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var index: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	var box := scan.get_aabb()
	var flat := PackedVector3Array()
	flat.resize(at.size())
	for i in at.size():
		flat[i] = Vector3((at[i].x - box.position.x) / box.size.x, (at[i].z - box.position.z) / box.size.z, at[i].y)
	var place: Array[Vector3] = []
	for row in BARK_ROWS:
		var v := float(row) / (BARK_ROWS - 1)
		var lo := INF
		var hi := -INF
		for p in flat:
			if absf(p.y - v) < 0.5 / (BARK_ROWS - 1):
				lo = minf(lo, p.x)
				hi = maxf(hi, p.x)
		for across: float in BARK_ARCH:
			var u := lerpf(lo, hi, across)
			# The ridges lie along the top of the scan, the rims along its foot.
			var near := PackedFloat32Array()
			for p in flat:
				if absf(p.x - u) < 0.14 and absf(p.y - v) < 0.14:
					near.append(p.z)
			near.sort()
			var rim := across == 0.0 or across == 1.0
			var y: float = box.position.y if near.is_empty() else near[int((near.size() - 1) * (0.1 if rim else 0.9))]
			place.append(Vector3(box.position.x + box.size.x * u, y, box.position.z + box.size.z * v))
	var n := BARK_ARCH.size()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(0)
	for p in place:
		st.set_uv(Vector2((p.x - box.position.x) / box.size.x, (p.z - box.position.z) / box.size.z))
		st.add_vertex(p)
	for row in BARK_ROWS - 1:
		for c in n - 1:
			var i := row * n + c
			for x: int in [i, i + 1, i + n, i + 1, i + n + 1, i + n]:
				st.add_index(x)
	st.generate_normals()
	st.generate_tangents()
	_bake(st, scan, flat, index, BARK_BAKE, "bark")


# --- baking

## Gives the low piece in `st` the scan's colour, relief and roughness. `flat` is
## where each of the scan's corners falls on the low piece's texture, 0..1, and
## how far out it lies; the outermost face shows.
func _bake(st: SurfaceTool, scan: Mesh, flat: PackedVector3Array, index: PackedInt32Array, size: Vector2i, piece: String) -> void:
	var a := scan.surface_get_arrays(0)
	var old: StandardMaterial3D = scan.surface_get_material(0)
	var colour := _image(old.albedo_texture)
	var relief := _image(old.normal_texture)
	var rough := _image(old.roughness_texture)
	var at: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var normal: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
	var uv: PackedVector2Array = a[Mesh.ARRAY_TEX_UV]
	var tangent: PackedFloat32Array = a[Mesh.ARRAY_TANGENT]
	var depth := PackedFloat32Array()
	depth.resize(size.x * size.y)
	depth.fill(-INF)
	var out := Image.create(size.x, size.y, false, Image.FORMAT_RGBA8)
	var bent := PackedVector3Array()   # the scan's normal, in the piece's own space
	bent.resize(size.x * size.y)
	var dull := PackedFloat32Array()
	dull.resize(size.x * size.y)
	for f in range(0, index.size(), 3):
		var c := [index[f], index[f + 1], index[f + 2]]
		var q: Array = c.map(func(i: int) -> Vector3: return flat[i])
		_draw(q.map(func(p: Vector3) -> Vector2: return Vector2(p.x, p.y) * Vector2(size)), size, func(pixel: Vector2i, w: Vector3) -> void:
			var i := pixel.y * size.x + pixel.x
			var far: float = q[0].z * w.x + q[1].z * w.y + q[2].z * w.z
			if far <= depth[i]:
				return
			depth[i] = far
			var t: Vector2 = uv[c[0]] * w.x + uv[c[1]] * w.y + uv[c[2]] * w.z
			var px := Vector2i(t.posmod(1.0) * Vector2(colour.get_size())).min(colour.get_size() - Vector2i.ONE)
			out.set_pixelv(pixel, Color(colour.get_pixelv(px), 1.0))
			dull[i] = rough.get_pixelv(px).g
			var n := (normal[c[0]] * w.x + normal[c[1]] * w.y + normal[c[2]] * w.z).normalized()
			var along := Vector3.ZERO
			for j in 3:
				along += Vector3(tangent[c[j] * 4], tangent[c[j] * 4 + 1], tangent[c[j] * 4 + 2]) * w[j]
			along = (along - n * n.dot(along)).normalized()
			var up := n.cross(along) * tangent[c[0] * 4 + 3]
			var map := relief.get_pixelv(px)
			var b := Vector2(map.r, map.g) * 2.0 - Vector2.ONE
			bent[i] = (along * b.x + up * b.y + n * sqrt(maxf(1.0 - b.length_squared(), 0.0))).normalized())
	# The relief again, as the low piece's own normal map.
	var mesh := st.commit()
	var low := mesh.surface_get_arrays(0)
	var bumps := Image.create(size.x, size.y, false, Image.FORMAT_RGBA8)
	bumps.fill(Color(0.5, 0.5, 1.0, 0.9))
	for f in range(0, low[Mesh.ARRAY_INDEX].size(), 3):
		var c := [low[Mesh.ARRAY_INDEX][f], low[Mesh.ARRAY_INDEX][f + 1], low[Mesh.ARRAY_INDEX][f + 2]]
		_draw(c.map(func(i: int) -> Vector2: return low[Mesh.ARRAY_TEX_UV][i] * Vector2(size)), size, func(pixel: Vector2i, w: Vector3) -> void:
			var i := pixel.y * size.x + pixel.x
			if depth[i] == -INF:
				return
			var n := Vector3.ZERO
			var along := Vector3.ZERO
			var tg: PackedFloat32Array = low[Mesh.ARRAY_TANGENT]
			for j in 3:
				n += low[Mesh.ARRAY_NORMAL][c[j]] * w[j]
				along += Vector3(tg[c[j] * 4], tg[c[j] * 4 + 1], tg[c[j] * 4 + 2]) * w[j]
			n = n.normalized()
			along = (along - n * n.dot(along)).normalized()
			var up := n.cross(along) * tg[c[0] * 4 + 3]
			var b := Vector3(bent[i].dot(along), bent[i].dot(up), maxf(bent[i].dot(n), 0.15)).normalized()
			bumps.set_pixelv(pixel, Color(b.x * 0.5 + 0.5, b.y * 0.5 + 0.5, b.z * 0.5 + 0.5, dull[i])))
	var shown := 0
	for d in depth:
		shown += int(d > -INF)
	print("%s: the scan covers %d%% of its texture" % [piece, shown * 100 / depth.size()])
	out.fix_alpha_edges()
	var mat := old.duplicate() as StandardMaterial3D
	mat.albedo_texture = _texture(out, true, piece + "_albedo")
	mat.normal_texture = _texture(bumps, false, piece + "_normal_rough")
	mat.roughness_texture = mat.normal_texture
	mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_ALPHA
	mat.metallic_texture = null
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	mat.alpha_scissor_threshold = 0.4
	_done(st, piece, scan, mat)


func _image(t: Texture2D) -> Image:
	var img := t.get_image()
	if img.is_compressed():
		img.decompress()
	img.clear_mipmaps()
	return img


func _texture(img: Image, srgb: bool, file: String) -> Texture2D:
	img.generate_mipmaps()
	var err := img.compress(Image.COMPRESS_S3TC if srgb else Image.COMPRESS_BPTC,
		Image.COMPRESS_SOURCE_SRGB if srgb else Image.COMPRESS_SOURCE_GENERIC)
	if err != OK:
		push_error("can't compress %s: %d" % [file, err])
		_ok = false
	var path := OUT + file + ".res"
	_save(ImageTexture.create_from_image(img), path)
	return load(path)


## Calls `put` with every pixel under a flat triangle and its corners' weights.
func _draw(p: Array, size: Vector2i, put: Callable) -> void:
	var a: Vector2 = p[0]
	var b: Vector2 = p[1]
	var c: Vector2 = p[2]
	var all := (b - a).cross(c - a)
	if absf(all) < 1e-9:
		return
	var lo := Vector2i(a.min(b).min(c).floor()).max(Vector2i.ZERO)
	var hi := Vector2i(a.max(b).max(c).ceil()).min(size)
	for y in range(lo.y, hi.y):
		for x in range(lo.x, hi.x):
			var q := Vector2(x + 0.5, y + 0.5)
			var w := Vector3((b - q).cross(c - q), (c - q).cross(a - q), (a - q).cross(b - q)) / all
			if minf(w.x, minf(w.y, w.z)) >= -0.001:
				put.call(Vector2i(x, y), w)
