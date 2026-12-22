extends AiTestCase
## A blend shape moves in a straight line, which cuts a closing lid through
## the eyeball. A rig with a half-shut shape goes through it on the way;
## a rig without one blinks as it always did.


func run() -> void:
	var rolling: MeshInstance3D = _face(["eyeBlinkLeft", "eyeSquintLeft", "eyeHalfLeft"])
	var plain: MeshInstance3D = _face(["eyeBlinkLeft", "eyeSquintLeft"])
	var driver := FaceDriver.new()
	for mesh: MeshInstance3D in [rolling, plain]:
		var shapes: Dictionary = {}
		for index in mesh.get_blend_shape_count():
			shapes[str(mesh.mesh.get_blend_shape_name(index))] = [index]
		driver._shape_index[mesh] = shapes
	for row: Array in [[0.0, 0.0, 0.0], [0.25, 0.5, 0.0], [0.5, 1.0, 0.0], [0.75, 0.5, 0.5], [1.0, 0.0, 1.0]]:
		var lid: float = row[0]
		driver._lid = lid
		driver._apply("eyeBlinkLeft", lid)
		driver._apply("eyeSquintLeft", 0.4)
		var got: Array = [0, 1, 2].map(func(i: int) -> float: return rolling.get_blend_shape_value(i))
		check("a lid %.2f shut goes by the half-shut shape" % lid,
			is_equal_approx(got[2], row[1]) and is_equal_approx(got[0], row[2]), str(got))
		check("a squint gives way to a lid %.2f shut" % lid, is_equal_approx(got[1], 0.4 * (1.0 - lid)), str(got))
		check("a rig with no half-shut shape is left alone at %.2f" % lid,
			is_equal_approx(plain.get_blend_shape_value(0), lid) and is_equal_approx(plain.get_blend_shape_value(1), 0.4))
	driver.free()
	rolling.free()
	plain.free()


func _face(names: Array) -> MeshInstance3D:
	var mesh := ArrayMesh.new()
	for shape: String in names:
		mesh.add_blend_shape(shape)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP])
	var targets: Array = []
	for shape: String in names:
		var target: Array = []
		target.resize(3)
		target[0] = arrays[Mesh.ARRAY_VERTEX]
		targets.append(target)
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, targets)
	var face := MeshInstance3D.new()
	face.mesh = mesh
	return face
