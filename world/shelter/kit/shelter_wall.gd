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
## bay: length of one bay, high: the wall's height, in metres.
const STYLES := {
	&"home": {"bay": 2.0, "high": 3.0},
	&"hall": {"bay": 4.0, "high": 6.0},
}
## What each kind of doorway leaves free (width, height).
const DOORWAYS := {&"home_door": Vector2(1.3, 2.3), &"section_door": Vector2(2.4, 3.0)}
const FACE := 0.4
## Out from the grid line: the panel, and a doorway's frame.
const PANEL := 0.12
const FRAME := 0.48
const PILLARS := {&"home": 0.22, &"hall": 0.7}
const CORNERS := {&"home": 0.4, &"hall": 0.55}
const CUT := preload("res://assets/level/shelter_kit/cut.tres")

@export_enum("home", "hall") var style: String = "home":
	set(value):
		style = value
		_build()
@export_range(1, 40) var bays: int = 3:
	set(value):
		bays = value
		_build()
## Bay number (from 0) -> "home_door" or "section_door". The door itself is
## a scene of its own (door_home.tscn, door_section.tscn) at the bay's middle.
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


func _ready() -> void:
	_build()


func length() -> float:
	return bays * STYLES[StringName(style)].bay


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
	var bay: float = STYLES[StringName(style)].bay
	var high: float = STYLES[StringName(style)].high
	var pillar: float = PILLARS[StringName(style)]
	var corner: float = CORNERS[StringName(style)]
	_piece("corner", 0.0)
	_foot(0.0, corner, corner)
	var solid_from := 0.0
	for i in bays:
		var middle := (i + 0.5) * bay
		_piece(doorways.get(i, &"wall"), middle)
		if i > 0:
			_piece("pillar", i * bay)
			_foot(i * bay - pillar * 0.5, i * bay + pillar * 0.5, FACE)
		if doorways.has(i):
			var free: Vector2 = DOORWAYS[doorways[i]]
			_solid(solid_from, middle - free.x * 0.5, 0.0, high)
			_solid(middle - free.x * 0.5, middle + free.x * 0.5, free.y, high)
			_foot(solid_from, middle - free.x * 0.5, PANEL)
			var jamb := (minf(1.78, bay) if doorways[i] == &"home_door" else 3.3) * 0.5
			_foot(middle - jamb, middle - free.x * 0.5, FRAME)
			_foot(middle + free.x * 0.5, middle + jamb, FRAME)
			solid_from = middle + free.x * 0.5
	_solid(solid_from, length(), 0.0, high)
	_foot(solid_from, length(), PANEL)


func _piece(piece: StringName, x: float) -> void:
	var mesh := MeshInstance3D.new()
	mesh.mesh = load(KIT % ("%s_%s" % [style, piece]))
	mesh.position.x = x
	_body.add_child(mesh)


func _solid(x0: float, x1: float, y0: float, y1: float) -> void:
	if x1 - x0 < 0.01:
		return
	var box := BoxShape3D.new()
	box.size = Vector3(x1 - x0, y1 - y0, FACE)
	var shape := CollisionShape3D.new()
	shape.shape = box
	shape.position = Vector3((x0 + x1) * 0.5, (y0 + y1) * 0.5, FACE * 0.5)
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
