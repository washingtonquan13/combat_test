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

	# Under one roof of two, seen from so low that neither is in the way.
	var over: Ceiling = _ceiling(Vector3(0, 6, 0))
	var next_door: Ceiling = _ceiling(Vector3(0, 6, -12))
	camera.global_position = Vector3(0, 1.5, 4)
	await _settle()
	check("under a roof, it and the roof next door fade",
		_drawn(over) == WallCutaway.FADED and _drawn(next_door) == WallCutaway.FADED,
		"over %s next door %s" % [_drawn(over), _drawn(next_door)])
	over.free()
	await _settle()
	check("with no roof over the party, the one next door is solid", _drawn(next_door) == 0.0)

	# Two rooms' faces back to back, the far one too low to be in the way.
	var near_face := _face("hall", Vector3(4, 0, 3), 180, 2)
	var far_face := _face("home", Vector3(-2, 0, 3), 0, 2)
	var elsewhere := _face("home", Vector3(20, 0, 3), 0, 2)
	var door: SlidingDoor = (load("res://world/shelter/kit/door_home.tscn") as PackedScene).instantiate()
	_root.add_child(door)
	door.global_position = Vector3(2.5, 0, 3) # clear of the view
	camera.global_position = Vector3(0, 9, 6)
	await _settle()
	check("a wall takes the face of the room behind with it, and nothing further along",
		_faded(near_face._body) and _faded(far_face._body) and not _faded(elsewhere._body))
	check("a shut door stays", not _faded(door.get_node("LowerLeaf")))
	door.load_state({"open": true})
	await _settle()
	check("an open door's leaf goes with the wall it is in, its panel stays",
		_faded(door.get_node("LowerLeaf")) and not _faded(door.get_node("PanelFront")))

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


func _ceiling(at: Vector3) -> Ceiling:
	var roof: Ceiling = (load("res://world/ceiling.tscn") as PackedScene).instantiate()
	roof.size = Vector3(10, 0.2, 10)
	_root.add_child(roof)
	roof.global_position = at
	return roof


func _face(style: String, at: Vector3, yaw: float, bays: int) -> ShelterWall:
	var face := ShelterWall.new()
	face.style = style
	face.bays = bays
	_root.add_child(face)
	face.global_position = at
	face.rotation_degrees.y = yaw
	return face


func _faded(body: Node3D) -> bool:
	return (body.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).transparency == WallCutaway.FADED


## What the screen draws: the wall mesh's own transparency.
func _drawn(wall: Node3D) -> float:
	return (wall.get_node("MeshInstance3D") as GeometryInstance3D).transparency


func _settle() -> void:
	for i in 30:
		await get_tree().physics_frame
