extends Node3D
## Bellay in 2052, edited by hand in bellay_2052.tscn; docs/plans/bellay.md says how. bellay_walk.gd shows it.
## Nothing in the scene has a collision of its own: when it is played, every mesh one can see is made solid as it stands, so that
## whatever is moved, copied, stretched, hidden or deleted takes its collision with it. Not those in the group `no_collision`;
## those in `greenery`, and the trees, stop only the camera's measuring rays.

const greybox := preload("res://tools/overworld_lab/greybox_walk.gd")
const WALK := "res://tools/overworld_lab/bellay_walk.tscn"
## The unseen wall at the water's edge: from the bed of the river up to here. Under bridges it ends at its own line.
const WALL_FOOT := -12.0
const WALL_TOP := 45.0

@onready var ground: Terrain3D = $Ground


func _ready() -> void:
	if get_tree().current_scene == self:      # F6 on this scene walks it
		get_tree().change_scene_to_file.call_deferred(WALK)
		return
	var solid := PackedVector3Array()
	var green := _trees()
	for thing: MeshInstance3D in find_children("*", "MeshInstance3D", true, false):
		if thing.mesh == null or not thing.is_visible_in_tree() or thing.is_in_group(&"no_collision"):
			continue
		var faces := thing.global_transform * thing.mesh.get_faces()
		if thing.is_in_group(&"greenery"):
			green.append_array(faces)
		else:
			solid.append_array(faces)
	_stand(solid, 1)
	_stand(green, greybox.TREES)
	_stand(_walls(), greybox.SHORE)


func _stand(faces: PackedVector3Array, layer: int) -> void:
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	var holder := CollisionShape3D.new()
	holder.shape = shape
	var body := StaticBody3D.new()
	body.collision_layer = layer
	body.add_child(holder)
	add_child(body)


## Every tree the foliage brush has planted.
func _trees() -> PackedVector3Array:
	var faces := PackedVector3Array()
	for region: Terrain3DRegion in ground.data.get_regions_active():
		var corner := Vector3(region.location.x, 0.0, region.location.y) * region.region_size * ground.vertex_spacing
		for id: int in region.instances:
			var one := ground.assets.get_mesh_asset(id).get_mesh(0).get_faces()
			for cell: Vector2i in region.instances[id]:
				for spot: Transform3D in region.instances[id][cell][0]:
					faces.append_array(Transform3D(spot.basis, spot.origin + corner) * one)
	return faces


func _walls() -> PackedVector3Array:
	var faces := PackedVector3Array()
	for path: Path3D in $Shore.find_children("*", "Path3D"):
		var line := path.global_transform * path.curve.tessellate()
		var open := path.get_parent().name == &"Open"
		for i in line.size() - 1:
			var a := line[i]
			var b := line[i + 1]
			var c := Vector3(b.x, WALL_TOP if open else b.y, b.z)
			var d := Vector3(a.x, WALL_TOP if open else a.y, a.z)
			a.y = WALL_FOOT
			b.y = WALL_FOOT
			faces.append_array([a, b, c, a, c, d, c, b, a, d, c, a])      # stops from either side
	return faces
