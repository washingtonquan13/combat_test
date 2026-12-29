extends SceneTree
## Made bellay_2052.tscn, the 2052 map that is edited by hand, out of what bellay.py calls things. It ran once, on 2026-12-29.
## The scene is the map now, so this refuses to run while it exists: whoever wants a fresh start takes the scene from git.
## The districts, doors, chasers' grounds and the friendly came out of bellay_play.tscn and live in the scene since.
##
## python -I tools/overworld_lab/bellay.py tools/overworld_lab/built 2052 things
## godot --path . --script res://tools/overworld_lab/bellay_to_scene.gd      in a window: without one trees are saved at zero

const FROM := "res://tools/overworld_lab/built/bellay_2052/"
const SCENE := "res://tools/overworld_lab/bellay_2052.tscn"
const HOME := "res://tools/overworld_lab/bellay_2052/"
const PLAY := "res://tools/overworld_lab/bellay_play.tscn"

const N := 1024
const STEP := 2.0
const KINDS: Array[String] = ["Landmarks", "Buildings", "Stalls", "Boats", "Wrecks", "Bridges", "Roads"]
## What the ground carries along when it is sculpted, and what keeps its height over it when moved.
const ON_THE_GROUND: Array[String] = ["Landmarks", "Buildings", "Stalls"]
const FIRST: Array[String] = ["MercyRise", "TheCut", "SouthBank", "RiverGardens", "FerryWard", "BellayExchange"]
## The kinds of tree: how wide and high the mesh is drawn, which every tree of the map is a stretch of.
const TREES := {"Tree": Vector2(8.0, 15.0), "Cypress": Vector2(8.0, 30.0), "Brown cypress": Vector2(8.0, 30.0), "Dead trunk": Vector2(1.2, 12.0)}
const BARK := Color(0.36, 0.30, 0.25)

var _clay: StandardMaterial3D
var _bin: PackedByteArray
var _meshes: Array
var _made := {}
var _root: Node3D


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	if FileAccess.file_exists(SCENE) or DirAccess.dir_exists_absolute(HOME):
		printerr("REFUSED: ", SCENE, " exists. It is edited by hand; nothing may write over it.")
		quit(1)
		return
	for folder in ["ground", "meshes", "roads", "trees"]:
		DirAccess.make_dir_recursive_absolute(HOME + folder)
	DirAccess.copy_absolute(FROM + "route.json", HOME + "route.json")
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(FROM + "things.json"))
	_bin = FileAccess.get_file_as_bytes(FROM + "things.bin")
	_meshes = data.meshes
	_clay = StandardMaterial3D.new()
	_clay.vertex_color_use_as_albedo = true
	_clay.vertex_color_is_srgb = true
	_clay.roughness = 1.0
	_clay.cull_mode = BaseMaterial3D.CULL_DISABLED      # with its back faces left out it is striped with black in the editor
	_keep(_clay, HOME + "clay.tres")

	_root = Node3D.new()
	_root.name = "Bellay2052"
	_root.set_script(load("res://tools/overworld_lab/bellay_2052.gd"))
	_put(await _ground(data.trees), _root)
	_put(_sea(), _root)
	var city := _put(_group("City"), _root)
	var parts: Array[String] = FIRST.duplicate()
	for row: Dictionary in data.things:
		if not row.part in parts:
			parts.append(row.part)
	for part in parts:
		var district := _put(_group(part), city)
		for kind in KINDS:
			var rows: Array = data.things.filter(func(row: Dictionary) -> bool: return row.part == part and row.kind == kind)
			if rows.is_empty():
				continue
			var group := _group(kind)
			if kind in ON_THE_GROUND:
				group.set_script(load("res://addons/terrain_3d/utils/terrain_3d_objects.gd"))
			_put(group, district)
			for row: Dictionary in rows:
				_thing(row, group)
	_shore(data.shore)
	_places()
	_save()

	# The doors stand on what is there, which only the finished scene can say.
	var seen: Node3D = load(SCENE).instantiate()
	root.add_child(seen)
	for i in 4:
		await physics_frame
	for door: Node3D in _root.get_node("Places/Doors").get_children() + [_root.get_node("Places/FerryWardDemon")]:
		var hit := seen.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(
				Vector3(door.position.x, 300, door.position.z), Vector3(door.position.x, -40, door.position.z), 1))
		door.position.y = hit.position.y
	_save()
	print("MADE ", SCENE, " with ", data.things.size(), " things")
	seen.free()
	_root.free()
	quit()


func _save() -> void:
	var packed := PackedScene.new()
	packed.pack(_root)
	assert(ResourceSaver.save(packed, SCENE) == OK)
	packed.take_over_path(SCENE)


func _keep(what: Resource, path: String) -> void:
	assert(ResourceSaver.save(what, path, ResourceSaver.FLAG_COMPRESS if path.ends_with(".res") else 0) == OK)
	what.take_over_path(path)


func _group(title: String) -> Node3D:
	var node := Node3D.new()
	node.name = title
	return node


func _put(node: Node, under: Node) -> Node:
	under.add_child(node)
	node.owner = _root
	return node


## Mesh number `which` of things.bin, saved by itself the first time it is asked for.
func _mesh(which: int, folder: String, title: String) -> ArrayMesh:
	if _made.has(which):
		return _made[which]
	var at: int = _meshes[which].at
	var n: int = _meshes[which].points
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	for part: Array in [[Mesh.ARRAY_VERTEX, 12], [Mesh.ARRAY_NORMAL, 12], [Mesh.ARRAY_COLOR, 16]]:
		var size: int = 8 + n * int(part[1])
		arrays[part[0]] = bytes_to_var(_bin.slice(at, at + size))
		at += size
	var path := HOME + folder + "/" + title.to_snake_case()
	var number := 2
	var free := path + ".res"
	while FileAccess.file_exists(free):
		free = "%s_%d.res" % [path, number]
		number += 1
	_made[which] = _shape(arrays)
	_keep(_made[which], free)
	return _made[which]


## Corners that are the same are kept once.
func _shape(arrays: Array) -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.create_from_arrays(arrays)
	tool.index()
	tool.set_material(_clay)
	return tool.commit()


func _thing(row: Dictionary, group: Node) -> void:
	var folder := "roads" if row.kind == "Roads" else "meshes"
	var title: String = row.name
	var node := MeshInstance3D.new()
	node.name = title if row.alone else "%s%02d" % [title, row.number]
	node.position = Vector3(row.x, row.y, row.z)
	node.rotation.y = row.turn
	if row.kind == "Roads":
		title = row.part + title
	if row.has("mesh"):
		node.mesh = _mesh(row.mesh, folder, title)
	_put(node, group)
	for extra: Array in [["lines", "Lines", &"no_collision"], ["green", "Green", &"greenery"]]:
		if row.has(extra[0]):
			var child := MeshInstance3D.new()
			child.name = extra[1]
			child.mesh = _mesh(row[extra[0]], folder, title + extra[1])
			child.add_to_group(extra[2], true)
			_put(child, node)
			node.set_meta(&"_edit_group_", true)      # a click on any of it picks the whole


func _sea() -> MeshInstance3D:
	var water := StandardMaterial3D.new()
	water.albedo_color = Color(0.13, 0.22, 0.27)
	water.roughness = 0.7
	var plane := PlaneMesh.new()
	plane.size = Vector2(9000, 9000)
	plane.material = water
	var sea := MeshInstance3D.new()
	sea.name = "Sea"
	sea.mesh = plane
	sea.add_to_group(&"no_collision", true)
	sea.set_meta(&"_edit_lock_", true)
	return sea


# ---- the ground and its trees ----

func _ground(trees: Array) -> Terrain3D:
	var assets := Terrain3DAssets.new()
	for title: String in TREES:
		var asset := Terrain3DMeshAsset.new()
		asset.name = title
		asset.id = TREES.keys().find(title)
		asset.scene_file = _tree(title)
		asset.lod0_range = 6000.0      # seen from anywhere, as the map is
		asset.density = 4.0            # for the brush: a wood in a few strokes
		assets.set_mesh_asset(asset.id, asset)
	_keep(assets, HOME + "trees/trees.tres")
	var look := Terrain3DMaterial.new()
	look.world_background = Terrain3DMaterial.NONE
	look.show_colormap = true
	_keep(look, HOME + "ground/ground.tres")

	var land := _land(assets, look)
	root.add_child(land)
	var high := Image.create_from_data(N, N, false, Image.FORMAT_RF, FileAccess.get_file_as_bytes(FROM + "height.bin"))
	var colour := Image.create_from_data(N, N, false, Image.FORMAT_RGBA8, FileAccess.get_file_as_bytes(FROM + "color.bin"))
	land.data.import_images([high, null, colour], Vector3(-N, 0.0, -N) * STEP / 2.0, 0.0, 1.0)
	for title: String in TREES:
		var spots: Array[Transform3D] = []
		var tints := PackedColorArray()
		var drawn := _tint(title)
		for tree: Array in trees:
			if tree[0] == title:
				var wide: float = tree[4] / TREES[title].x
				spots.append(Transform3D(Basis.from_scale(Vector3(wide, tree[5] / TREES[title].y, wide)), Vector3(tree[1], tree[2], tree[3])))
				tints.append(Color(tree[6] / drawn.r, tree[7] / drawn.g, tree[8] / drawn.b))
		land.instancer.add_transforms(TREES.keys().find(title), spots, tints, true)
	for i in 10:
		await process_frame
	land.data.save_directory(HOME + "ground")
	land.free()
	land = _land(assets, look)
	land.data_directory = HOME + "ground"
	return land


func _land(assets: Terrain3DAssets, look: Terrain3DMaterial) -> Terrain3D:
	var land := Terrain3D.new()
	land.name = "Ground"
	land.vertex_spacing = STEP
	land.material = look
	land.assets = assets
	land.collision_mode = Terrain3DCollision.FULL_GAME
	return land


## The brightest of its kind; the others are this, darkened, as the foliage brush does it.
func _tint(title: String) -> Color:
	match title:
		"Tree": return Color(0.25, 0.375, 0.25)
		"Cypress": return Color(0.325, 0.4125, 0.25)
		"Brown cypress": return Color(0.45, 0.32, 0.20)
	return Color(0.33, 0.32, 0.26)


func _tree(title: String) -> PackedScene:
	var size: Vector2 = TREES[title]
	var points := PackedVector3Array()
	var tints := PackedColorArray()
	var tint := _tint(title)
	match title:
		"Tree":
			_dome(points, size.x, -1.0, size.y)
		"Dead trunk":
			_round(points, size.x, -2.0, size.y, 5, 0.3)
		_:
			_round(points, 2.6, -2.0, 3.0, 6, 0.4)
			_round(points, 1.1, 2.0, size.y * 0.8, 5, 0.7)
			tints.resize(points.size())
			tints.fill(BARK)
			_dome(points, size.x, size.y * 0.62, size.y * 0.38)
	for i in range(tints.size(), points.size()):
		tints.append(tint)
	var normals := PackedVector3Array()
	for i in range(0, points.size(), 3):
		var out := (points[i + 2] - points[i]).cross(points[i + 1] - points[i]).normalized()
		normals.append_array([out, out, out])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = tints
	var node := MeshInstance3D.new()
	node.name = title.to_pascal_case()
	var path := HOME + "trees/" + title.to_snake_case().replace(" ", "_")
	node.mesh = _shape(arrays)
	_keep(node.mesh, path + ".res")
	var packed := PackedScene.new()
	packed.pack(node)
	node.free()
	_keep(packed, path + ".tscn")
	return packed


## greybox.py's round() and dome().
func _round(points: PackedVector3Array, r: float, y0: float, y1: float, n: int, taper: float) -> void:
	for i in n:
		var a := Vector3.RIGHT.rotated(Vector3.DOWN, i * TAU / n) * r
		var b := Vector3.RIGHT.rotated(Vector3.DOWN, (i + 1) * TAU / n) * r
		var low := Vector3(0, y0, 0)
		var top := Vector3(0, y1, 0)
		points.append_array([a + low, b * taper + top, a * taper + top, a + low, b + low, b * taper + top, top, a * taper + top, b * taper + top])


func _dome(points: PackedVector3Array, r: float, y0: float, h: float) -> void:
	for k in 2:
		var a := k * PI / 4.0
		var b := (k + 1) * PI / 4.0
		_round(points, r * cos(a), y0 + h * sin(a), y0 + h * sin(b), 8, maxf(cos(b) / cos(a), 0.02))


# ---- the water's edge, and who lives where ----

func _shore(stretches: Array) -> void:
	var shore := _put(_group("Shore"), _root)
	var count := {}
	for where: String in ["Open", "UnderBridges"]:
		var group := _put(_group(where), shore)
		for stretch: Dictionary in stretches:
			if stretch.where != where:
				continue
			var path := Path3D.new()
			path.curve = Curve3D.new()
			path.curve.bake_interval = 4.0
			for p: Array in stretch.line:
				path.curve.add_point(Vector3(p[0], p[1], p[2]))
			count[where + stretch.part] = count.get(where + stretch.part, 0) + 1
			path.name = "%s%02d" % [stretch.part, count[where + stretch.part]]
			_put(path, group)


func _places() -> void:
	var places := _put(_group("Places"), _root)
	var play := (load(PLAY) as PackedScene).instantiate(PackedScene.GEN_EDIT_STATE_MAIN)
	for title in ["Districts", "Grounds", "Doors", "FerryWardDemon"]:
		var node := play.get_node(title)
		play.remove_child(node)
		node.owner = null
		_put(node, places)
		for below in node.find_children("*", "", true, false):
			if below.owner == null or below.owner == play:
				below.owner = _root
	for piece: CollisionPolygon3D in places.find_children("Piece*", "CollisionPolygon3D", true, false):
		# A fence round it, for the editor; whoever asks whether a place is inside looks from above.
		piece.depth = 24.0
		piece.position.y = 12.0
		piece.debug_fill = false
		piece.debug_color = Color(1.0, 0.6, 0.1) if piece.get_parent().get_parent().name == "Grounds" \
				else Color(1.0, 0.2, 0.2) if piece.get_parent().danger > 0.0 else Color(0.3, 0.9, 0.5)
	play.free()
