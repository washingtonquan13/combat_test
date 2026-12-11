extends Terrain3D
## The quarry's ground. Its region files (terrain3d_*.res beside this script)
## are the ground: heights and paint, edited with Terrain3D's own tools. Two
## things are added at game time.
##
## The camera. Terrain3D centres its mesh on a camera it looks for only when it
## has none, so at load it takes whichever camera is current then (a
## cutscene's, before the game camera is made current) and keeps it, and with
## none at all (headless tests) it logs an error and stops. This hands it the
## camera the viewport draws with whenever that changes, and until there is one
## a stand-in that is never current, at the terrain's origin.
##
## The collider. GroundBody (a StaticBody3D, layer 1) gets HeightMapShape3D
## tiles built from the region data when the node enters the tree, so the
## collider is always the data as saved, with no file of its own to go stale.
## Terrain3D's own collision stays off (collision_mode 0): it puts its bodies
## on the physics server, not in the scene tree, and the nav grid
## (collect_static_shapes) and sight (sight_mask.gd: a StaticBody3D blocks)
## only see nodes. Each tile is turned a quarter as Terrain3D turns its own
## shapes, which puts Jolt's split of every cell on the (x, z)-(x+1, z+1)
## diagonal the mesh draws (Jolt splits a height map's cells on the other
## diagonal of its own frame). See tools/quarry/build_terrain3d.gd --check.

## The ground that collides: the old bake's collision rect.
@export var collision_rect := Rect2(-52.0, -100.0, 162.0, 172.0)
## Largest tile, in cells (Jolt keeps a square height map as a height field;
## a non-square one becomes a mesh).
const MAX_TILE := 256

var _stand_in: Camera3D


func _enter_tree() -> void:
	if get_camera() == null and get_viewport().get_camera_3d() == null:
		if _stand_in == null:
			_stand_in = Camera3D.new()
			add_child(_stand_in, false, Node.INTERNAL_MODE_BACK)
		set_camera(_stand_in)
	if not Engine.is_editor_hint():
		build_collision()


func _process(_delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam != null and cam != get_camera():
		set_camera(cam)


## (Re)builds GroundBody's tiles from the region data. Returns the tile count.
func build_collision() -> int:
	var body := get_node_or_null("GroundBody") as StaticBody3D
	if body == null or data == null:
		push_error("QuarryTerrain3D: no GroundBody or no data")
		return 0
	for c in body.get_children():
		body.remove_child(c)
		c.queue_free()
	var s := vertex_spacing
	var gx0 := floori(collision_rect.position.x / s)
	var gz0 := floori(collision_rect.position.y / s)
	var cx := ceili(collision_rect.end.x / s) - gx0
	var cz := ceili(collision_rect.end.y / s) - gz0
	# Square tiles of n cells, as few as fit under MAX_TILE.
	var k := ceili(float(maxi(cx, cz)) / MAX_TILE)
	var n := ceili(float(maxi(cx, cz)) / k)
	var count := 0
	for tz in ceili(float(cz) / n):
		for tx in ceili(float(cx) / n):
			# The last row and column pulled back to end on the rect's edge
			# (overlapping their neighbours), so the collider ends where the
			# rect does and the nav grid's bounds don't grow.
			var ox := mini(gx0 + tx * n, gx0 + cx - n)
			var oz := mini(gz0 + tz * n, gz0 + cz - n)
			var img := _heights(ox, oz, n + 1)
			# Height map sample (i, j) is local (i, j) - n/2; turned a quarter
			# (local x -> world -z, local z -> world x) it must hold the vertex
			# at (ox + j, oz + n - i): the image (row z, column x) turned
			# clockwise.
			img.rotate_90(CLOCKWISE)
			var shape := HeightMapShape3D.new()
			shape.map_width = n + 1
			shape.map_depth = n + 1
			shape.map_data = img.get_data().to_float32_array()
			var col := CollisionShape3D.new()
			col.name = "Tile_%d_%d" % [tx, tz]
			col.shape = shape
			col.transform = Transform3D(Basis(Vector3(0, 0, -s), Vector3(0, 1, 0), Vector3(s, 0, 0)),
				Vector3((ox + n * 0.5) * s, 0.0, (oz + n * 0.5) * s))
			body.add_child(col)
			count += 1
	return count


func _heights(ox: int, oz: int, size: int) -> Image:
	# Vertices (ox, oz) .. (ox + size - 1, oz + size - 1) as an RF image, from
	# every region they fall in. A vertex outside every region would be 0.
	var img := Image.create_empty(size, size, false, Image.FORMAT_RF)
	var r := region_size
	for rz in range(floori(float(oz) / r), floori(float(oz + size - 1) / r) + 1):
		for rx in range(floori(float(ox) / r), floori(float(ox + size - 1) / r) + 1):
			var reg := data.get_region(Vector2i(rx, rz))
			if reg == null:
				continue
			var src := Rect2i(Vector2i(ox, oz) - Vector2i(rx, rz) * r, Vector2i(size, size)).intersection(Rect2i(0, 0, r, r))
			img.blit_rect(reg.height_map, src, src.position + Vector2i(rx, rz) * r - Vector2i(ox, oz))
	return img
