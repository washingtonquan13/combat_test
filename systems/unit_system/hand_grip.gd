class_name HandGrip
extends SkeletonModifier3D
## Closes the fingers round whatever hangs in a hand, under a clip made with
## empty hands. The flight clips (CharacterModel's Flight Animation group)
## are one set for armed and unarmed fliers alike: with a sword drawn, the
## fingers are the weapon stance's instead of the clip's.
##
## Owned by the unit system (docs/systems/unit.md, "Flight"). UnitAnimator
## says each tick whose fingers to show (hold), or nothing; a hand with
## nothing in it (CharacterModel.main_hand_grip, off_hand_grip) keeps the
## clip's.

const NODE_NAME: StringName = &"HandGrip"
const FINGERS: Array[String] = ["Thumb", "Index", "Middle", "Ring", "Little"]
## Seconds to close and to open.
const EASE: float = 0.2

var _model: CharacterModel = null
var _clip: Animation = null
var _on: bool = false
## Per hand (main, off): how closed it is, and [bone, rotation] per finger bone.
var _weight: Array[float] = [0.0, 0.0]
var _fingers: Array[Array] = [[], []]


static func attach(skeleton: Skeleton3D, model: CharacterModel) -> HandGrip:
	var there := skeleton.get_node_or_null(NodePath(NODE_NAME)) as HandGrip
	if there == null:
		there = HandGrip.new()
		there.name = NODE_NAME
		skeleton.add_child(there)
	there._model = model
	there.active = false
	return there


## Shows the fingers `stance` holds a weapon with; null lets go.
func hold(stance: Animation) -> void:
	_on = stance != null
	if _on:
		active = true
	if not _on or stance == _clip:
		return
	_clip = stance
	_fingers = [[], []]
	var skeleton := get_parent() as Skeleton3D
	for track in stance.get_track_count():
		if stance.track_get_type(track) != Animation.TYPE_ROTATION_3D:
			continue
		var bone_name := String(stance.track_get_path(track).get_concatenated_subnames())
		var bone: int = skeleton.find_bone(bone_name)
		if bone != -1 and FINGERS.any(func(finger: String) -> bool: return bone_name.contains(finger)):
			_fingers[0 if bone_name.begins_with("Right") else 1].append([bone, stance.rotation_track_interpolate(track, 0.0)])


func _process(delta: float) -> void:
	if not active or not is_instance_valid(_model):
		return
	for hand in 2:
		var held: bool = _on and _holds(_model.main_hand_grip if hand == 0 else _model.off_hand_grip)
		_weight[hand] = move_toward(_weight[hand], 1.0 if held else 0.0, delta / EASE)
	if not _on and _weight[0] <= 0.0 and _weight[1] <= 0.0:
		active = false


func _process_modification() -> void:
	var skeleton: Skeleton3D = get_skeleton()
	for hand in 2:
		if skeleton == null or _weight[hand] <= 0.0:
			continue
		for finger: Array in _fingers[hand]:
			skeleton.set_bone_pose_rotation(finger[0], skeleton.get_bone_pose_rotation(finger[0]).slerp(finger[1], _weight[hand]))


static func _holds(grip: Node3D) -> bool:
	if not is_instance_valid(grip):
		return false
	for child in grip.get_children():
		if child is Node3D and child.visible:
			return true
	return false
