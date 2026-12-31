class_name BellayCity
extends Node3D
## The city grown in Blender, put up from its data (BellayData): ground, houses and trees in tiles, highway, bridges and
## landmarks, water, and what stops a walker. Nothing here decides where anything goes; Blender does.
## Owned by the overworld (docs/systems/overworld_kit.md, "The grown city"). What a chaser may stand on is under Ground;
## the water's edge and the map's are Edge.

const KIT := "res://assets/level/bellay/"
const SIZE := 1792
const CORNER := Vector3(-768, 0, -768)
const HALF := 640.0            ## the walkable map's half side; the land goes on past it
const TILE := 256.0
const SHORE := 1 << 21
const SHADES := {"live_oak": 0.80, "tupelo": 0.42, "willow": 0.34, "scrub": 0.42, "palmetto": 0.34, "cane": 0.5}
const OWN := ["Deck", "Bridge_stump", "Bridge_fallen", "Kerbs"]
const ASPHALT := {"asphalt": KIT + "scans/road_a.res", "asphalt_normal": KIT + "scans/road_n.res", "cracks": KIT + "scans/road_cracks.res",
	"gravel": "res://world/goblin_quarry/terrain3d/textures_native/gravel_albedo_height.res",
	"dust": "res://world/goblin_quarry/terrain3d/textures_native/dry_ground_albedo_height.res",
	"grass": KIT + "ground/tex/grass_ground_albedo_height.res"}

var ground: Terrain3D
var plan: Dictionary
var _data: BellayData
var _floor: Node3D
var _kinds := {}


func _ready() -> void:
	_data = load(KIT + "city_data.res")
	plan = _data.plan
	_floor = Node3D.new()
	_floor.name = "Ground"
	add_child(_floor)
	_ground()
	_scatter("town", plan.town)
	_scatter("woods", plan.woods)
	_parts()
	_roads()
	_water()
	_edges()
	_data = null


func _bytes(n: String) -> PackedByteArray:
	return _data.parts[n]


func _ground() -> void:
	ground = Terrain3D.new()
	ground.name = "Terrain"
	ground.region_size = Terrain3D.SIZE_256
	ground.material = load(KIT + "ground/ground.tres")
	ground.assets = load(KIT + "ground/assets.tres")
	ground.collision_mode = Terrain3DCollision.FULL_GAME
	_floor.add_child(ground)
	var high := Image.create_from_data(SIZE, SIZE, false, Image.FORMAT_RF, _bytes("height"))
	var what := Image.create_from_data(SIZE, SIZE, false, Image.FORMAT_RF, _bytes("control"))
	var tint := Image.create_from_data(SIZE, SIZE, false, Image.FORMAT_RGBA8, _bytes("colour"))
	ground.data.import_images([high, what, tint], CORNER, 0.0, 1.0)
	ground.collision.build()


func _kind(n: String) -> Dictionary:
	if _kinds.has(n):
		return _kinds[n]
	var path := ""
	for dir in ["clusters/", "pieces/", "plants/"]:
		if ResourceLoader.exists(KIT + dir + n + ".tscn"):
			path = KIT + dir + n + ".tscn"
			break
	var one: Node3D = load(path).instantiate()
	var meshes := one.find_children("*", "MeshInstance3D", true, false)
	var k := {"near": meshes[0].mesh, "far": meshes[1].mesh, "plant": "plants/" in path, "solids": [], "shade": 1.0,
		"near_to": meshes[0].visibility_range_end if meshes[0].visibility_range_end > 0.0 else 210.0}
	var box: AABB = k.near.get_aabb()
	k.tall = box.end.y > 6.0
	for s: String in SHADES:
		if n.begins_with(s):
			k.shade = SHADES[s]
	if not k.plant:
		var outline: PackedVector2Array = one.get_meta("footprint", PackedVector2Array())
		if outline.is_empty():
			var solid := one.find_child("Solid", true, false) as CollisionShape3D
			if solid:
				k.solids.append([solid.shape, solid.transform])
		else:
			for part in Geometry2D.decompose_polygon_in_convex(outline):
				var points := PackedVector3Array()
				for p: Vector2 in part:
					points.append(Vector3(p.x, -3.0, p.y))
					points.append(Vector3(p.x, maxf(box.end.y, 4.0), p.y))
				var hull := ConvexPolygonShape3D.new()
				hull.points = points
				k.solids.append([hull, Transform3D()])
	one.free()
	_kinds[n] = k
	return k


## Every point of a list becomes one of its kind, in one MultiMesh a kind and tile.
func _scatter(what: String, names: Array) -> void:
	var f := _bytes(what).to_float32_array()
	var tiles := {}
	var luck := RandomNumberGenerator.new()
	luck.seed = 5
	var stops := StaticBody3D.new()
	stops.name = what.capitalize() + "Solid"
	add_child(stops)
	for i in range(0, f.size(), 6):
		var n: String = names[int(f[i + 5])]
		var k := _kind(n)
		var at := Vector3(f[i], f[i + 1], f[i + 2])
		var b := Basis(Vector3.UP, f[i + 3]).scaled(Vector3.ONE * f[i + 4])
		var t := Vector2i(floori(at.x / TILE), floori(at.z / TILE))
		var s := luck.randf_range(0.90, 1.08)
		var c := Color(s, s * 0.99, s * 0.97)
		if k.plant:
			c = Color(luck.randf_range(0.72, 1.08) * k.shade, luck.randf(), 1.0)
		var list: Dictionary = tiles.get_or_add(t, {})
		if not list.has(n):
			list[n] = PackedFloat32Array()
		var mid := Vector3((t.x + 0.5) * TILE, 0, (t.y + 0.5) * TILE)
		var q := at - mid
		list[n].append_array([b.x.x, b.y.x, b.z.x, q.x, b.x.y, b.y.y, b.z.y, q.y, b.x.z, b.y.z, b.z.z, q.z, c.r, c.g, c.b, 1.0])
		for solid: Array in k.solids:
			var shape := CollisionShape3D.new()
			shape.shape = solid[0]
			shape.transform = Transform3D(b, at) * solid[1]
			stops.add_child(shape)
	for t: Vector2i in tiles:
		var tile := Node3D.new()
		tile.position = Vector3((t.x + 0.5) * TILE, 0, (t.y + 0.5) * TILE)
		add_child(tile)
		for n: String in tiles[t]:
			var k := _kind(n)
			var on := GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			var off := GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var buffer: PackedFloat32Array = tiles[t][n]
			_many(tile, k.near, buffer, 0.0, k.near_to, off if k.plant else on)
			_many(tile, k.far, buffer, k.near_to, 0.0, on if k.tall else off)
			if k.plant and k.tall:
				_many(tile, k.far, buffer, 0.0, k.near_to, GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY)


func _many(tile: Node3D, mesh: Mesh, buffer: PackedFloat32Array, from: float, to: float, shadow: int) -> void:
	var m := MultiMesh.new()
	m.transform_format = MultiMesh.TRANSFORM_3D
	m.use_colors = true
	m.mesh = mesh
	m.instance_count = buffer.size() / 16
	m.buffer = buffer
	var node := MultiMeshInstance3D.new()
	node.multimesh = m
	node.cast_shadow = shadow
	node.visibility_range_begin = from
	node.visibility_range_end = to
	tile.add_child(node)


## Highway, bridges and landmarks: each where Blender has it. One can walk on them, so their own faces are what stops.
func _parts() -> void:
	for p: Array in plan.parts:
		var m: Array = p[1]
		var at := Transform3D(Vector3(m[0][0], m[1][0], m[2][0]), Vector3(m[0][1], m[1][1], m[2][1]),
				Vector3(m[0][2], m[1][2], m[2][2]), Vector3(m[0][3], m[1][3], m[2][3]))
		var name_: String = p[0]
		var mesh: Mesh = _made(name_) if name_ in OWN else _kind(name_).near
		var node := MeshInstance3D.new()
		node.name = name_
		node.mesh = mesh
		node.transform = at
		add_child(node, true)
		if name_ == "Kerbs":
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			continue
		if name_ in ["wrecks_few", "barge", "barge_b"]:
			node.visibility_range_end = 420.0
			continue
		var faces := mesh.get_faces()
		for i in faces.size():
			faces[i] = at * faces[i]
		_stop(faces, 1, name_, _floor if name_ == "Deck" else self)


## Streets, squares, ramps and decks: one asphalt over all of them. A slope beside every edge lets a walker step up.
func _roads() -> void:
	var paint := ShaderMaterial.new()
	paint.shader = load(KIT + "road.gdshader")
	for k: String in ASPHALT:
		paint.set_shader_parameter(k, load(ASPHALT[k]))
	paint.set_shader_parameter("scans", true)
	for k in ["wear_near", "wear_far"]:
		var image := Image.new()
		image.load_png_from_buffer(_bytes(k))
		image.generate_mipmaps()
		paint.set_shader_parameter(k, ImageTexture.create_from_image(image))
	var over: ShaderMaterial = paint.duplicate()
	over.set_shader_parameter("raised", true)
	var solid := PackedVector3Array()
	var skirt := _bytes("skirt").to_float32_array()
	for i in range(0, skirt.size(), 3):
		solid.append(Vector3(skirt[i], skirt[i + 1], skirt[i + 2]))
	for n in ["Roads", "Road_deck"]:
		var f := _bytes(n).to_float32_array()
		var tiles := {}
		for i in range(0, f.size(), 33):
			var t := Vector2i(floori(f[i] / TILE), floori(f[i + 2] / TILE))
			if not tiles.has(t):
				tiles[t] = SurfaceTool.new()
				tiles[t].begin(Mesh.PRIMITIVE_TRIANGLES)
			var tool: SurfaceTool = tiles[t]
			for j in range(i, i + 33, 11):
				var at := Vector3(f[j], f[j + 1], f[j + 2])
				tool.set_normal(Vector3(f[j + 3], f[j + 4], f[j + 5]))
				tool.set_uv(Vector2(f[j + 6], f[j + 7]))
				tool.set_uv2(Vector2(f[j + 8], f[j + 9]))
				tool.set_color(Color(f[j + 10], 0, 0))
				tool.add_vertex(at)
				solid.append(at)
		for t: Vector2i in tiles:
			tiles[t].index()
			tiles[t].set_material(paint if n == "Roads" else over)
			var node := MeshInstance3D.new()
			node.name = n
			node.mesh = tiles[t].commit()
			if n == "Roads":
				node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(node, true)
	_stop(solid, 1, "Roads", _floor)


func _made(n: String) -> ArrayMesh:
	var f := _bytes(n).to_float32_array()
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(0, f.size(), 14):
		var dark := 0.55 if n == "Deck" else 1.0
		tool.set_normal(Vector3(f[i + 3], f[i + 4], f[i + 5]))
		tool.set_uv(Vector2(f[i + 6], f[i + 7]))
		tool.set_uv2(Vector2(f[i + 8], f[i + 9]))
		tool.set_color(Color(f[i + 10] * dark, f[i + 11] * dark, f[i + 12] * dark, f[i + 13] / 255.0))
		tool.add_vertex(Vector3(f[i], f[i + 1], f[i + 2]))
	tool.index()
	tool.set_material(load(KIT + "pieces/city.tres"))
	return tool.commit()


func _stop(faces: PackedVector3Array, layer: int, n: String, under: Node3D) -> void:
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	var hold := CollisionShape3D.new()
	hold.shape = shape
	var body := StaticBody3D.new()
	body.name = n if n == "Edge" else n + "Solid"
	body.collision_layer = layer
	body.add_child(hold)
	under.add_child(body, true)


func _water() -> void:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_color(Color(0.5, 0.5, 0.10))
	tool.set_normal(Vector3.UP)
	for p in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		tool.add_vertex(Vector3(p.x * 900.0 + 128.0, 0.0, p.y * 900.0 + 128.0))
	tool.set_material(load(KIT + "water/river.tres"))
	var sheet := MeshInstance3D.new()
	sheet.name = "River"
	sheet.mesh = tool.commit()
	sheet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(sheet)


## The water's edge up to under the decks, the end of a broken deck, and the edge of the map all the way up.
func _edges() -> void:
	var f := _bytes("shore").to_float32_array()
	var faces := PackedVector3Array()
	for i in range(0, f.size(), 4):
		_wall(faces, Vector2(f[i], f[i + 1]), Vector2(f[i + 2], f[i + 3]), -4.0, 3.0)
	var c := [Vector2(-HALF, -HALF), Vector2(HALF, -HALF), Vector2(HALF, HALF), Vector2(-HALF, HALF)]
	for i in 4:
		_wall(faces, c[i], c[(i + 1) % 4], -20.0, 90.0)
	for w: Array in plan.stops:
		_wall(faces, Vector2(w[0], w[1]), Vector2(w[2], w[3]), w[4], w[5])
	_stop(faces, SHORE, "Edge", self)


func _wall(faces: PackedVector3Array, a: Vector2, b: Vector2, low: float, high: float) -> void:
	var p := Vector3(a.x, low, a.y)
	var q := Vector3(b.x, low, b.y)
	var up := Vector3.UP * (high - low)
	faces.append_array([p, q, q + up, p, q + up, p + up])
