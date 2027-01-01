extends SceneTree
## Builds the collision hulls for the movable boulder props
## (systems/interaction_system/props/boulder.tscn, large_boulder.tscn).
## Each boulder is the quarry's own rock scan (rock_07, baked with the
## quarry rock material, so it matches the stones around it) scaled up;
## its shape is a convex hull of the scaled points. The scale here must
## match the Mesh node's scale in the scene.
##
## Run: godot --headless --path . -s tools/quarry/make_boulders.gd

const MESH := "res://systems/interaction_system/props/boulder_mesh.res"
const OUT := "res://systems/interaction_system/props/"

## [file, scale]
const HULLS := [["boulder_shape.res", 4.0], ["large_boulder_shape.res", 6.0]]


func _init() -> void:
	var mesh: Mesh = load(MESH)
	for row in HULLS:
		var scale: float = row[1]
		var points := PackedVector3Array()
		for p in mesh.get_faces():
			points.append(p * scale)
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = points
		var temp := ArrayMesh.new()
		temp.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		# Simplified: a coarse hull is enough to stand on and tumble.
		var hull: ConvexPolygonShape3D = temp.create_convex_shape(true, true)
		var err := ResourceSaver.save(hull, OUT + row[0])
		print("boulder hull ", row[0], " err ", err, " points ", hull.points.size(), " size ", mesh.get_aabb().size * scale)
	quit()
