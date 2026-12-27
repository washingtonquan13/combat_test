extends AiTestCase
## A recorded line moves the mouth by the times baked from its sound, not by
## its spelling, and an open-mouthed expression lets the lips meet.


func run() -> void:
	var line := VoicedLine.new()
	line.seconds = [0.5, 0.6, 0.8, 1.0]
	line.shapes = ["", "viseme_PP", "viseme_aa", ""]
	line.weights = [0.0, 1.2, 1.0, 0.0]
	check("a line starts with the mouth at rest", line.mouth_at(0.2).is_empty())
	check("a sound is at its height on its key", is_equal_approx(line.mouth_at(0.6).get("viseme_PP", 0.0), 1.2),
		str(line.mouth_at(0.6)))
	var between: Dictionary = line.mouth_at(0.7)
	check("one sound melts into the next", is_equal_approx(between["viseme_PP"], 0.6)
		and is_equal_approx(between["viseme_aa"], 0.5), str(between))
	check("a line ends with the mouth at rest", line.mouth_at(2.0).is_empty())
	check("a line with no keys is silent", VoicedLine.new().mouth_at(0.0).is_empty())

	var driver := FaceDriver.new()
	driver.blinks = false
	driver.express(&"surprised", 1.0, 0.0)
	for i in 30:
		driver._process(1.0 / 30.0)
	var dropped: float = driver._current["jawOpen"]
	check("a surprised jaw drops", dropped > 0.4, str(dropped))
	# The words would open on "aa" at once; the voice waits half a second.
	driver.talk("aaaa", line)
	driver._process(0.3)
	check("the mouth waits for the voice, not the spelling", driver._current.get("viseme_aa", 0.0) == 0.0)
	driver._process(0.28)
	# One short frame later: a mouth that chased its shapes would be late.
	driver._process(0.02)
	check("the lips meet when the voice says so",
		is_equal_approx(driver._current.get("viseme_PP", 0.0), 1.2 * driver.mouth_strength), str(driver._current))
	check("they meet through an open-mouthed expression", driver._current["jawOpen"] < dropped * 0.5,
		str(driver._current["jawOpen"]))
	check("it is talking until the line is over", driver.is_talking())
	driver._process(0.5)
	check("then it stops", not driver.is_talking())
	driver.talk("aaaa", line)
	driver.hush()
	check("hushing ends a recorded line", not driver.is_talking())
	driver.talk("aaaa")
	for i in 10:
		driver._process(0.02)
	check("a line with no recording is still spelled", driver._current.get("viseme_aa", 0.0) > 0.0)

	line.shapes[2] = "viseme_U"
	driver.express(&"smile", 1.0, 0.0)
	driver.talk("", line)
	driver._process(0.6)
	var stretched: float = driver._current["mouthSmileLeft"]
	driver._process(0.2)
	check("a smile gives way to rounded lips", driver._current["mouthSmileLeft"] < stretched * 0.6,
		"%s then %s" % [stretched, driver._current["mouthSmileLeft"]])
	driver.free()

	# The same for a face with smiles of its own, which it uses instead.
	var ours := FaceDriver.new()
	ours.blinks = false
	ours._shape_index = {null: {"smileClosedLeft": [], "smileOpenLeft": []}}
	for expression: Array in [[&"smile", "smileClosedLeft"], [&"happy", "smileOpenLeft"]]:
		ours.hush()
		ours.express(&"neutral", 1.0, 0.0)
		ours._process(5.0)
		ours.express(expression[0], 1.0, 0.0)
		ours.talk("", line)
		ours._process(0.6)
		var wide: float = ours._current.get(expression[1], 0.0)
		check("a face with a %s of its own uses it" % expression[0], wide > 0.9
			and not ours._current.has("mouthSmileLeft"), str(ours._current))
		ours._process(0.2)
		check("and it gives way to rounded lips", ours._current[expression[1]] < wide * 0.6, str(ours._current))
	ours.free()

	var other := FaceDriver.new()
	other.shape_names = load("res://data/face_shapes/character_creator.tres")
	other.express(&"surprised", 1.0, 0.0)
	var reduced: float = other._expression_now()["jawOpen"]
	check("a rig whose jaw goes further drops it less", is_equal_approx(reduced, dropped * 0.5), str(reduced))
	other.express(&"surprised", 1.0, 1.0)
	check("a new fade starts from the face as it is", is_equal_approx(other._expression_now()["jawOpen"], reduced),
		str(other._expression_now()["jawOpen"]))
	other.free()
