extends Node
## The eyes a body wears (Vitruvian's own, ported: tools/body_lab/eye/README.md). Gives each its materials, and tells them where the lids
## and the rest of the face are whenever those have moved. VitruvianBody makes one for every person whose face has such eyes.

const Unit_ := preload("res://systems/unit_system/eye/eye_unit.gd")
const Follow := preload("res://systems/unit_system/eye/eye_follow.gd")
const SIDES: Array[String] = ["Left", "Right"]
## Farther than this the eyes are left as they were: metres through the game's lens of 50 degrees, as much farther as another one enlarges.
## An eye is then six points high at 1080 lines.
const WITHIN := 5.0
## Our eye colours were chosen on the eye we had before. Each to this power and times this looks as it did there, and the dark brown as it was
## approved on this one: measured over the whole iris, all eight on both eyes (docs/systems/unit.md).
const COLOUR_BEND := Vector3(0.84, 0.96, 1.235)
const COLOUR_TINT := Vector3(0.996, 1.262, 1.944)

var unit: Unit_
var eyes := {}
var _looks := {}
var _followers := {}
var _from: Array[Array] = [] # for each shape, the mesh that has it and its number there
var _last := PackedFloat32Array()
var _drawn := {}


## `lids` has one surface for the wet strip of each side, left first.
func setup(of: Unit_, left: Node3D, right: Node3D, skin: MeshInstance3D, lids: MeshInstance3D) -> void:
	unit = of
	eyes = {"Left": left, "Right": right}
	process_priority = 100 # after the face's own driver
	for i in SIDES.size():
		var side := SIDES[i]
		for piece: MeshInstance3D in eyes[side].get_children():
			_looks[side + piece.name] = unit.looks[side + piece.name].duplicate()
			piece.material_override = _looks[side + piece.name]
		_looks[side + "Tear"] = unit.looks[side + "Tear"].duplicate()
		lids.set_surface_override_material(i, _looks[side + "Tear"])
		var face: Dictionary = unit.faces[side]
		var follower: RefCounted = ClassDB.instantiate(&"EyeFollow") if ClassDB.class_exists(&"EyeFollow") else Follow.new()
		follower.setup(face.points, face.starts, face.moved, face.moves, face.boxes, face.ends, face.above)
		_followers[side] = follower
	for shape in unit.shapes:
		var on := skin if skin.find_blend_shape_by_name(shape) >= 0 else lids
		_from.append([on, on.find_blend_shape_by_name(shape)])
	_last.resize(unit.shapes.size())


## The materials the iris shines from, for eye_glow.gd.
func glowing() -> Array[ShaderMaterial]:
	return [_looks.LeftSeen, _looks.RightSeen]


## Null is this person's own colour.
func wear_colour(colour: EyeColour) -> void:
	for side in SIDES:
		var on: ShaderMaterial = _looks[side + "Seen"]
		if colour:
			put_colour(on, colour.iris, colour.boost)
		else:
			for setting: StringName in [&"iris_ramp", &"iris_own", &"iris_boost", &"iris_bend", &"iris_tint"]:
				on.set_shader_parameter(setting, unit.looks[side + "Seen"].get_shader_parameter(setting))


static func put_colour(on: ShaderMaterial, ramp: Texture2D, boost: float) -> void:
	on.set_shader_parameter(&"iris_ramp", ramp)
	on.set_shader_parameter(&"iris_own", 1.0)
	on.set_shader_parameter(&"iris_boost", 1.0)
	on.set_shader_parameter(&"iris_bend", COLOUR_BEND)
	var much := 1.0 + boost
	on.set_shader_parameter(&"iris_tint", COLOUR_TINT * Vector3(pow(much, COLOUR_BEND.x), pow(much, COLOUR_BEND.y), pow(much, COLOUR_BEND.z)))


## A copy of a body takes this along without what setup() gave it, and its own VitruvianBody makes another.
func _ready() -> void:
	set_process(unit != null)


func _process(_delta: float) -> void:
	if not _too_small():
		look_again()


func _too_small() -> bool:
	if not eyes.Left.is_visible_in_tree():
		return true
	var camera := get_viewport().get_camera_3d()
	if not camera or camera.projection != Camera3D.PROJECTION_PERSPECTIVE:
		return false
	var away := camera.global_position.distance_to(eyes.Left.global_position)
	return away * tan(deg_to_rad(camera.fov) / 2.0) > WITHIN * tan(deg_to_rad(25.0))


## Tells each eye where the face is, if it has moved since.
func look_again() -> void:
	var weights := PackedFloat32Array()
	for from in _from:
		weights.append((from[0] as MeshInstance3D).get_blend_shape_value(from[1]))
	if weights == _last:
		return
	_last = weights
	for side in SIDES:
		var follower: RefCounted = _followers[side]
		follower.follow(weights)
		_draw(side, "face_points", follower.points_picture(), 12, Image.FORMAT_RGBF)
		_draw(side, "face_boxes", follower.boxes_picture(), 16, Image.FORMAT_RGBAF)
		var points: PackedVector3Array = follower.points()
		var edge := PackedVector3Array()
		for i: int in unit.faces[side].edge:
			edge.append(points[i])
		_looks[side + "White"].set_shader_parameter(&"lid_edge", edge)
		_looks[side + "Within"].set_shader_parameter(&"lid_edge", edge)
		_looks[side + "Seen"].set_shader_parameter(&"lid_edge", edge)


func _draw(side: String, what: String, bytes: PackedByteArray, each: int, format: Image.Format) -> void:
	var image := Image.create_from_data(Follow.WIDE, bytes.size() / (each * Follow.WIDE), false, format, bytes)
	if _drawn.has(side + what):
		_drawn[side + what].update(image)
		return
	# Until the first move this face's picture at rest does for everybody.
	_drawn[side + what] = ImageTexture.create_from_image(image)
	for piece: String in ["White", "Tear"]:
		_looks[side + piece].set_shader_parameter(what, _drawn[side + what])
