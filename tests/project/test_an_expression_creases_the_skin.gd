extends AiTestCase
## A face creases as far as its expression goes, on the side that moves, and a
## resting face not at all.


func run() -> void:
	var skin := MeshInstance3D.new()
	var driver := FaceDriver.new()
	driver._creased = [skin] as Array[MeshInstance3D]
	var show := func(shapes: Dictionary) -> Array[Vector4]:
		driver._current = shapes
		driver._crease()
		return [skin.get_instance_shader_parameter(&"wrinkles_left"),
				skin.get_instance_shader_parameter(&"wrinkles_right")]

	var scowl: Array[Vector4] = show.call({"browDownLeft": 1.0, "browDownRight": 0.5})
	check("a scowl creases between the brows", scowl[0].y > 0.8, str(scowl))
	check("the side that moves less creases less", is_equal_approx(scowl[1].y, scowl[0].y * 0.5), str(scowl))
	var raised: Array[Vector4] = show.call({"browInnerUp": 1.0})
	check("a shape without a side creases both", raised[0].x > 0.0 and raised[0] == raised[1], str(raised))
	check("no group is drawn further than all the way",
		(show.call({"mouthSmileLeft": 1.0, "noseSneerLeft": 1.0}) as Array[Vector4])[0].w == 1.0)
	check("a resting face has no creases", show.call({}) == ([Vector4.ZERO, Vector4.ZERO] as Array[Vector4]))
	driver.perform({"browDownLeft": 1.0})
	driver._process(1.0)
	check("a captured face creases, and its own life leaves it alone",
		(skin.get_instance_shader_parameter(&"wrinkles_left") as Vector4).y > 0.8)
	driver.perform({})
	check("a captured face that lets go is smooth again",
		skin.get_instance_shader_parameter(&"wrinkles_left") == Vector4.ZERO)
	driver.free()
	skin.free()
