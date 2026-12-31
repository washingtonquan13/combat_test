@tool
class_name ShelterWall
extends Node3D
## A straight run of shelter wall, put together from the kit's pieces
## (assets/level/shelter_kit/, built by tools/kits/shelter_kit.py).
##
## Its origin stands on the grid at the corner the run starts from; it runs
## along +x and looks towards +z, into its room. It is one FACE: a wall
## between two rooms is two runs back to back, each in its own style, with a
## hollow between that a door's leaves slide into. Walk round a room with it
## on the right hand and each run starts where the last one ended, with the
## corner post at its start.
##
## style picks the skin: the pieces named <style>_wall, _pillar, _corner,
## _home_door, _section_door. A new skin is a new set of meshes and a line in
## STYLES; nothing in a level changes but the word.
##
## One body for the whole run ($Body), so it fades as one when it hides the
## party (WallCutaway). Collision is boxes as deep as the pillars stand out.
## Its footprint ($Footprint) is no part of that body: a faded wall leaves a
## clean dark cut on the floor.

const KIT := "res://assets/level/shelter_kit/meshes/%s.res"
## In metres. bay: length of one bay, high: the wall's height, pillar: how wide
## what stands between two bays is, corner: how far the corner post reaches
## along the wall, deep: how far the wall itself stands out at the floor,
## face: how far its pillars do, and so its collision. A home's is less, so
## that a doorway in the bay beside a corner keeps its whole width.
const STYLES := {
	&"home": {"bay": 2.0, "high": 3.0, "pillar": 0.22, "corner": 0.335, "deep": 0.12, "face": 0.33},
	&"hall": {"bay": 4.0, "high": 6.0, "pillar": 0.7, "corner": 0.55, "deep": 0.12, "face": 0.4},
	&"cast": {"bay": 4.0, "high": 6.0, "pillar": 0.02, "corner": 0.4, "deep": 0.4, "face": 0.4},
}
## What each kind of doorway leaves free (width, height).
const DOORWAYS := {&"home_door": Vector2(1.3, 2.3), &"section_door": Vector2(2.4, 3.0), &"outer_door": Vector2(2.7, 3.1)}
## How wide each one's frame is.
const JAMBS := {&"home_door": 1.78, &"section_door": 3.3, &"outer_door": 3.7}
## How far a doorway's frame stands out from the grid line.
const FRAME := 0.48
const CUT := preload("res://assets/level/shelter_kit/cut.tres")
## What a wall shows from above: its own paint, dim, as BuriedEdge goes on
## with behind an outer wall.
const TOP := preload("res://world/shelter/kit/wall_top.tres")

@export_enum("home", "hall", "cast") var style: String = "home":
	set(value):
		style = value
		_build()
@export_range(1, 40) var bays: int = 3:
	set(value):
		bays = value
		_build()
## Bay number (from 0) -> "home_door", "section_door" or, in cast metal only,
## "outer_door". The door itself is a scene of its own (door_home.tscn,
## door_section.tscn, door_outer.tscn) at the bay's middle.
@export var doorways: Dictionary[int, StringName] = {}:
	set(value):
		doorways = value
		_build()
## Closes the back of a wall with no room behind it.
@export var backed: bool = false:
	set(value):
		backed = value
		_build()

var _body: StaticBody3D
var _footprint: Node3D
## What stands on this run's grid line behind it, worked out once: the
## faces of the rooms there, and the doors in it.
var _behind: Array[ShelterWall] = []
var _doors: Array[SlidingDoor] = []
var _looked := false


func _ready() -> void:
	_build()


func length() -> float:
	return bays * STYLES[StringName(style)].bay


## The bodies that fade with this run's own: the faces of the rooms behind
## it, and the leaves of a door that stands open, which are inside the wall.
## A shut leaf stays, and so do a door's panels: they are what the player
## looks for and clicks.
func goes_with() -> Array[Node3D]:
	if not _looked:
		_looked = true
		for node in get_tree().get_nodes_in_group(WallCutaway.GROUP):
			var other := node.get_parent() as Node3D
			if other == self or other == null or other.get_world_3d() != get_world_3d():
				continue
			var at := to_local(other.global_position)
			if absf(at.z) > 0.1 or absf(at.y) > 0.1:
				continue
			if other is ShelterWall and global_basis.z.dot(other.global_basis.z) < -0.99:
				# It runs the other way: from at.x down.
				if at.x > 0.1 and at.x - other.length() < length() - 0.1:
					_behind.append(other)
			elif other is SlidingDoor and at.x > 0.0 and at.x < length() and not _doors.has(other):
				if absf(global_basis.z.dot(other.global_basis.z)) > 0.99:
					_doors.append(other)
	var bodies: Array[Node3D] = []
	for wall in _behind:
		if is_instance_valid(wall):
			bodies.append(wall._body)
	for door in _doors:
		if is_instance_valid(door) and door.is_open:
			for leaf in ["LowerLeaf", "UpperLeaf"]:
				if door.has_node(leaf):
					bodies.append(door.get_node(leaf))
	return bodies


## Takes a mesh that stands behind this run, to fade with it.
func back_with(mesh: MeshInstance3D) -> void:
	_body.add_child(mesh)


func _build() -> void:
	if not is_node_ready():
		return
	for old: Node in [_body, _footprint]:
		if old:
			remove_child(old)
			old.queue_free()
	_body = StaticBody3D.new()
	_body.name = "Body"
	_body.add_to_group(WallCutaway.GROUP)
	_footprint = Node3D.new()
	_footprint.name = "Footprint"
	# Not owned by the scene: a level saves the run's settings, not its pieces.
	add_child(_body)
	add_child(_footprint)
	var sizes: Dictionary = STYLES[StringName(style)]
	var bay: float = sizes.bay
	var high: float = sizes.high
	var pillar: float = sizes.pillar
	var corner: float = sizes.corner
	var deep: float = sizes.deep
	_piece("corner", 0.0)
	_foot(0.0, corner, corner)
	var solid_from := 0.0
	for i in bays:
		var middle := (i + 0.5) * bay
		_piece(doorways.get(i, &"wall"), middle)
		if i > 0:
			_piece("pillar", i * bay)
			_foot(i * bay - pillar * 0.5, i * bay + pillar * 0.5, sizes.face)
		if doorways.has(i):
			var free: Vector2 = DOORWAYS[doorways[i]]
			_solid(solid_from, middle - free.x * 0.5, 0.0, high)
			_solid(middle - free.x * 0.5, middle + free.x * 0.5, free.y, high)
			_foot(solid_from, middle - free.x * 0.5, deep)
			var jamb := minf(JAMBS[doorways[i]], bay) * 0.5
			_foot(middle - jamb, middle - free.x * 0.5, FRAME)
			_foot(middle + free.x * 0.5, middle + jamb, FRAME)
			solid_from = middle + free.x * 0.5
	_solid(solid_from, length(), 0.0, high)
	_foot(solid_from, length(), deep)
	var lid := BoxMesh.new()
	lid.size = Vector3(length(), 0.004, sizes.face)
	lid.material = TOP
	var top := MeshInstance3D.new()
	top.mesh = lid
	# Just over the pieces' own black tops.
	top.position = Vector3(length() * 0.5, high + 0.022, sizes.face * 0.5)
	top.set_instance_shader_parameter("room_side", sizes.face * 0.5)
	top.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_body.add_child(top)


func _piece(piece: StringName, x: float) -> void:
	var mesh := MeshInstance3D.new()
	mesh.mesh = load(KIT % ("%s_%s" % [style, piece]))
	mesh.position.x = x
	_body.add_child(mesh)


func _solid(x0: float, x1: float, y0: float, y1: float) -> void:
	if x1 - x0 < 0.01:
		return
	var face: float = STYLES[StringName(style)].face
	var box := BoxShape3D.new()
	box.size = Vector3(x1 - x0, y1 - y0, face)
	var shape := CollisionShape3D.new()
	shape.shape = box
	shape.position = Vector3((x0 + x1) * 0.5, (y0 + y1) * 0.5, face * 0.5)
	_body.add_child(shape)
	if backed:
		var mesh := BoxMesh.new()
		mesh.size = Vector3(x1 - x0, y1 - y0, 0.01)
		mesh.material = CUT
		var back := MeshInstance3D.new()
		back.mesh = mesh
		# Behind the panel, clear of a door's leaf.
		back.position = Vector3(shape.position.x, shape.position.y, 0.072)
		_body.add_child(back)


## A sliver on the floor under a part that stands out by depth.
func _foot(x0: float, x1: float, depth: float) -> void:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(x1 - x0, 0.006, depth)
	mesh.material = CUT
	var foot := MeshInstance3D.new()
	foot.mesh = mesh
	foot.position = Vector3((x0 + x1) * 0.5, 0.003, depth * 0.5)
	foot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_footprint.add_child(foot)
