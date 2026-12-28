extends Terrain3D
## The spider cave's floor. Its region files (terrain3d_*.res beside this
## script) are the floor: heights, paint, holes under the rock. They come from
## tools/cave/bake_spider_cave.gd and can be edited with Terrain3D's own tools
## after it.
##
## Two things are added at game time, for the reasons quarry_terrain3d.gd
## gives: the viewport's camera, and a collider that is nodes in the tree.
## The collider is the floor's own triangles, not a height map: a height map
## shape has no holes, and the nav grid would find floor inside the rock.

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


## (Re)builds GroundBody from the region data. Returns its triangle count.
func build_collision() -> int:
	var body := get_node_or_null("GroundBody") as StaticBody3D
	if body == null or data == null:
		push_error("CaveGround: no GroundBody or no data")
		return 0
	for c in body.get_children():
		body.remove_child(c)
		c.queue_free()
	var faces := PackedVector3Array()
	for loc: Vector2i in data.get_region_locations():
		faces.append_array(_faces(loc))
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	var col := CollisionShape3D.new()
	col.name = "Collision"
	col.shape = shape
	body.add_child(col)
	return faces.size() / 3


# A region's triangles, split as Terrain3D draws them. A cell with a hole at
# any corner has none. The last row and column belong to the next region.
func _faces(loc: Vector2i) -> PackedVector3Array:
	var r := region_size
	var s := vertex_spacing
	var high := PackedFloat32Array()
	var open := PackedByteArray()
	high.resize((r + 1) * (r + 1))
	open.resize((r + 1) * (r + 1))
	for part in 4:
		var step := Vector2i(part & 1, part >> 1)
		var region := data.get_region(loc + step)
		if region == null:
			continue
		var heights := region.height_map.get_data().to_float32_array()
		var control := region.control_map.get_data().to_int32_array()
		for z: int in (range(r, r + 1) if step.y else range(r)):
			for x: int in (range(r, r + 1) if step.x else range(r)):
				var from: int = (z - step.y * r) * r + x - step.x * r
				high[z * (r + 1) + x] = heights[from]
				open[z * (r + 1) + x] = 0 if control[from] & 4 else 1
	var faces := PackedVector3Array()
	var origin := Vector3(loc.x * r * s, 0.0, loc.y * r * s)
	for z in r:
		for x in r:
			var k := z * (r + 1) + x
			if not (open[k] and open[k + 1] and open[k + r + 1] and open[k + r + 2]):
				continue
			var a := origin + Vector3(x * s, high[k], z * s)
			var b := origin + Vector3((x + 1) * s, high[k + 1], z * s)
			var c := origin + Vector3(x * s, high[k + r + 1], (z + 1) * s)
			var d := origin + Vector3((x + 1) * s, high[k + r + 2], (z + 1) * s)
			faces.append_array([a, b, d, a, d, c])
	return faces
