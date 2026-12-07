extends AiTestCase
## One overhead line per unit (OverheadLine): a lower line never covers a
## higher one, barks have a per-speaker cooldown, a more urgent bark still
## cuts in, and lines from units standing together stack, never overlap.

const P := OverheadLine.Priority


func run() -> void:
	var ada: Unit = spawn_unit(&"player", 10, 10, 30, [melee()], Vector3(0, 0, 0))
	var bob: Unit = spawn_unit(&"player", 10, 10, 30, [melee()], Vector3(0.3, 0, 0))
	var camera := Camera3D.new()
	_root.add_child(camera)
	camera.look_at_from_position(Vector3(0, 3, 8), Vector3(0, 1.5, 0))
	camera.make_current()

	var first: int = OverheadLine.say(ada, "What's that?", P.REMARK)
	check("a remark is said", first != 0 and OverheadLine.saying(ada) == "What's that?")
	check("banter can't cover it", OverheadLine.say(ada, "Nice day.", P.BANTER) == 0)
	check("another remark at once is held back", OverheadLine.say(ada, "Hold on...", P.REMARK) == 0)
	var warn: int = OverheadLine.say(ada, "Careful, a trap.", P.WARNING)
	check("a warning still cuts in", warn != 0 and not OverheadLine.is_current(ada, first))
	check("but not twice", OverheadLine.say(ada, "Wait. Don't move.", P.WARNING) == 0)
	check("a story line always plays", OverheadLine.say(ada, "We go on.", P.STORY) != 0)
	check("one label per unit", ada.find_children("*", "OverheadLine", false, false).size() == 1)

	OverheadLine.say(bob, "Something here, under the dust and the bones.", P.REMARK)
	for i in 4:
		await get_tree().process_frame
	var a: Rect2 = _box(OverheadLine.of(ada), camera)
	var b: Rect2 = _box(OverheadLine.of(bob), camera)
	check("lines of units standing together don't overlap", a.size.y > 0.0 and not a.intersects(b))

	OverheadLine.hush(ada, first)
	check("hushing a line that's gone leaves the new one", OverheadLine.saying(ada) == "We go on.")


## The label's text box on screen: bottom-aligned on its position.
func _box(line: OverheadLine, camera: Camera3D) -> Rect2:
	var at: Vector2 = camera.unproject_position(line.global_position)
	var size: Vector2 = line._screen_size(camera)
	return Rect2(at.x - size.x * 0.5, at.y - size.y, size.x, size.y)
