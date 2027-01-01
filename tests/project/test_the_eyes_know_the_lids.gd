extends AiTestCase
## An eye mirrors the face round it and is darker beside the lids, so it has to be told where they are: compiled or in script with the
## same numbers, and again whenever the face has moved.

const Follow := preload("res://systems/unit_system/eye/eye_follow.gd")
const HERO := "res://scenes/character_models/vitruvian_m1_model.tscn"


func run() -> void:
	_both_ways_agree()
	if ResourceLoader.exists("res://assets/characters/vitruvian/m1/eyes.res"): # the people are not in git
		_a_blink_reaches_the_eyes()


func _both_ways_agree() -> void:
	# One box above two, each with a triangle in it. The first shape moves the left one up, the second the right one away.
	var points := PackedVector3Array([Vector3(-1, 0, 0), Vector3(-2, 0, 0), Vector3(-1, 1, 0), Vector3(1, 0, 0), Vector3(2, 0, 0), Vector3(1, 1, 0)])
	var boxes := PackedVector4Array()
	for after in [3, 2, 3]:
		boxes.append_array([Vector4(0, 0, 0, after), Vector4(0, 0, 0, 9)])
	var told := [points, PackedInt32Array([0, 1, 2]), PackedInt32Array([2, 4]), PackedVector3Array([Vector3(0, 2, 0), Vector3(0.5, 0, 3)]),
			boxes, PackedInt32Array([2, 3, 0, 1, 2, 4, 3, 3, 4, 5]), PackedInt32Array([0, 2, 4])]
	var script := Follow.new()
	script.callv("setup", told)
	script.follow(PackedFloat32Array([0.5, 1.0]))
	check("a shape moves its own points, by its weight", script.points()[2] == Vector3(-1, 2, 0) and script.points()[4] == Vector3(2.5, 0, 3))
	var drawn: PackedFloat32Array = script.boxes_picture().to_float32_array()
	check("the box above goes round both", absf(drawn[5] - 2.012) < 0.0001 and absf(drawn[4] - 2.512) < 0.0001 and drawn[3] == 3.0 and drawn[7] == -1.0)
	if ClassDB.class_exists(&"EyeFollow"):
		var compiled: RefCounted = ClassDB.instantiate(&"EyeFollow")
		compiled.callv("setup", told)
		compiled.follow(PackedFloat32Array([0.5, 1.0]))
		check("compiled, the numbers are the same", compiled.points_picture() == script.points_picture()
				and compiled.boxes_picture() == script.boxes_picture())


func _a_blink_reaches_the_eyes() -> void:
	var model: Node3D = (load(HERO) as PackedScene).instantiate()
	_root.add_child(model)
	var body: Node = model.find_children("VitruvianBody", "", true, false)[0]
	var eyes: Node = body._eyes
	check("a face fitted to these eyes wears them", eyes != null and body.glowing_eyes().size() == 2)
	var within: ShaderMaterial = eyes._looks.LeftWithin
	var open: PackedVector3Array = within.get_shader_parameter(&"lid_edge")
	eyes.look_again()
	check("a still face is not told again", eyes._drawn.is_empty())
	model.face.perform({"eyeBlinkLeft": 1.0})
	eyes.look_again()
	var shut: PackedVector3Array = within.get_shader_parameter(&"lid_edge")
	var far := 0.0
	for i in open.size():
		far = maxf(far, open[i].distance_to(shut[i]))
	check("a shut lid is somewhere else", far > 0.3, str(far))
	var colour := LookColours.new()
	colour.eyes = load("res://data/characters/colours/eyes/blue.tres")
	body.wear_colours(colour)
	check("the iris takes another colour", body.glowing_eyes()[0].get_shader_parameter(&"iris_ramp") == colour.eyes.iris)
	body.wear_colours(null)
	check("and gets its own back", body.glowing_eyes()[0].get_shader_parameter(&"iris_ramp") == body.person.eyes.looks.LeftSeen.get_shader_parameter(&"iris_ramp"))
	model.free()
