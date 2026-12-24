extends AiTestCase
## A line with no recording is mouthed as speech is: shapes flow into each
## other, the lips meet when the words need them to, and spelling that is not
## said is not mouthed.


func run() -> void:
	var line := SpelledLine.new("Maybe you should have thought about that before.")
	var biggest: float = 0.0
	var fullest: float = 0.0
	var before: Dictionary = {}
	for i in ceili(line.length() * 240.0) + 1:
		var mouth: Dictionary = line.mouth_at(i / 240.0)
		var total: float = 0.0
		for shape: String in mouth.keys() + before.keys():
			biggest = maxf(biggest, absf(mouth.get(shape, 0.0) - before.get(shape, 0.0)))
		for shape: String in mouth:
			total += mouth[shape]
		fullest = maxf(fullest, total)
		before = mouth
	# A shape takes 120 ms to form at the least: 29 steps, twice as fast at
	# the middle of its curve.
	check("no shape snaps into place", biggest < 0.1, str(biggest))
	check("shapes never pile up", fullest <= 1.0001, str(fullest))
	check("it starts and ends at rest", line.mouth_at(0.0).is_empty() and line.mouth_at(line.length()).is_empty())

	var met: float = 0.0
	var between: float = 1.0
	line = SpelledLine.new("mama")
	for i in int(line.length() * 240.0):
		var lips: float = line.mouth_at(i / 240.0).get("viseme_PP", 0.0)
		met = maxf(met, lips)
		if i / 240.0 > 0.15 and i / 240.0 < 0.55:
			between = minf(between, lips)
	check("the lips meet on m", met > 0.95, str(met))
	check("and part between", between < 0.2, str(between))

	check("a silent e is not said", _says("met", "viseme_E") and not _says("make", "viseme_E"))
	check("a doubled letter is said once", is_equal_approx(SpelledLine.new("sunny").length(), SpelledLine.new("suny").length()))
	check("a full stop is a pause", SpelledLine.new("go. go").length() > SpelledLine.new("go go").length() + 0.3)
	check("nothing to say takes no time", SpelledLine.new("...").mouth_at(0.3).is_empty() and SpelledLine.new("").length() == 0.0)

	# The same moment looks the same at any frame rate.
	var slow := FaceDriver.new()
	var quick := FaceDriver.new()
	for driver: FaceDriver in [slow, quick]:
		driver.blinks = false
		driver.talk("Follow me home")
	for i in 15:
		slow._process(1.0 / 30.0)
	for i in 60:
		quick._process(1.0 / 120.0)
	var apart: float = 0.0
	for shape: String in slow._current:
		apart = maxf(apart, absf(slow._current[shape] - quick._current.get(shape, 0.0)))
	check("30 and 120 frames a second agree", apart < 0.12, str(apart))
	slow.free()
	quick.free()


func _says(word: String, viseme: String) -> bool:
	var line := SpelledLine.new(word)
	for i in int(line.length() * 60.0):
		if line.mouth_at(i / 60.0).has(viseme):
			return true
	return false
