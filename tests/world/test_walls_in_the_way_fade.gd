extends AiTestCase
## BG3's wall cutaway: a tagged wall between the camera and a party member
## fades, a wall behind the member does not, and turning the camera round
## swaps which one fades. A wall needs no tag, one too low to hide a
## person stays solid, a faded wall lets the mouse through, the point the camera follows counts as
## well as the party, a camera that is not live fades nothing, a wall the
## unit hugs fades at close zoom while one at its back does not, and a
## cutaway that goes away leaves no wall faded.

const BLOCK := "res://world/proto_block.tscn"


func run() -> void:
	var member: Unit = spawn_brute(0.0)
	PartyManager.add_member(member)
	var south := _wall(Vector3(0, 1.5, 3), true)
	var north := _wall(Vector3(0, 1.5, -3), true)
	var plain := _wall(Vector3(8, 1.5, 3), false, 8.0)
	var low := _wall(Vector3(8, 0.5, 1.5), false, 4.0, 1.0)
	var watcher: Unit = spawn_brute(8.0)
	PartyManager.add_member(watcher)

	var camera := Camera3D.new()
	_root.add_child(camera)
	camera.current = true
	var followed := Vector3(-8, 1, 0)
	var off_party := _wall(Vector3(-5.6, 1.5, 3), true, 3.0)
	var cutaway := WallCutaway.new()
	cutaway.setup(camera, func() -> Vector3: return followed)
	_root.add_child(cutaway)

	camera.global_position = Vector3(0, 7, 10)
	await _settle()
	check("the wall between the camera and the member fades out",
		_drawn(south) == WallCutaway.FADED, "transparency %s" % _drawn(south))
	check("the wall behind the member stays solid", _drawn(north) == 0.0)
	check("a wall in the way fades without a tag", _drawn(plain) == WallCutaway.FADED)
	check("one too low to hide a person stays solid", _drawn(low) == 0.0)
	check("a faded wall lets clicks through, a solid one doesn't",
		south.is_in_group(WallCutaway.SEE_THROUGH) and not north.is_in_group(WallCutaway.SEE_THROUGH))
	check("a wall hiding the followed point fades, party or not",
		_drawn(off_party) == WallCutaway.FADED, "transparency %s" % _drawn(off_party))

	camera.global_position = Vector3(0, 7, -10)
	await _settle()
	check("turned round, the other wall fades and the first comes back",
		_drawn(north) == WallCutaway.FADED and _drawn(south) == 0.0,
		"north %s south %s" % [_drawn(north), _drawn(south)])

	camera.current = false
	await _settle()
	check("with the camera not live, every wall comes back",
		_drawn(north) == 0.0 and not north.is_in_group(WallCutaway.SEE_THROUGH))

	# Close zoom, 30 degrees down: one wall hugs the member's front, one its
	# back. The tilted box's top pokes into the back one.
	camera.current = true
	var hugged := _wall(Vector3(0, 1.5, 0.5), true, 2.0)
	var behind := _wall(Vector3(0, 1.5, -0.5), true, 2.0)
	camera.global_position = Vector3(0, 0.9, 0) + Vector3(0, sin(PI / 6), cos(PI / 6)) * 8.0
	await _settle()
	check("a wall the member stands right behind fades, at 30 degrees",
		_drawn(hugged) == WallCutaway.FADED, "transparency %s" % _drawn(hugged))
	# Steep, the box's top edge reaches past the member into the back wall.
	camera.global_position = Vector3(0, 0.9, 0) + Vector3(0, sin(PI / 2.6), cos(PI / 2.6)) * 8.0
	await _settle()
	check("looking steeply down, a wall right at the member's back stays solid",
		_drawn(behind) == 0.0 and _drawn(hugged) == WallCutaway.FADED,
		"behind %s hugged %s" % [_drawn(behind), _drawn(hugged)])

	cutaway.queue_free()
	await get_tree().process_frame
	check("with the cutaway gone, a faded wall is solid and clickable again",
		_drawn(hugged) == 0.0 and not hugged.is_in_group(WallCutaway.SEE_THROUGH),
		"transparency %s" % _drawn(hugged))

	PartyManager.remove_member(member)
	PartyManager.remove_member(watcher)
	camera.queue_free()


func _wall(at: Vector3, tagged: bool, width: float = 4.0, height: float = 3.0) -> StaticBody3D:
	var wall: StaticBody3D = (load(BLOCK) as PackedScene).instantiate()
	wall.size = Vector3(width, height, 0.3)
	if tagged:
		wall.add_to_group(WallCutaway.GROUP)
	_root.add_child(wall)
	wall.global_position = at
	return wall


## What the screen draws: the wall mesh's own transparency.
func _drawn(wall: StaticBody3D) -> float:
	return (wall.get_node("MeshInstance3D") as GeometryInstance3D).transparency


func _settle() -> void:
	for i in 30:
		await get_tree().physics_frame
