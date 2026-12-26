extends SkeletonModifier3D
## What the beat of a pair of wings (WingRig) does to the body that wears them: each downstroke lifts it, the chest and
## shoulders give, the arms and legs trail. Laid over whatever flight clip plays, and timed by the wings themselves.
## Put it under the body's skeleton, and name the wings.

## Moments a second in `beat`.
const FPS := 30.0
## Seconds for it to come and go.
const EASE := 0.3

@export var wings: WingRig
## One entry for each moment of the flutter clip: "y" metres up, the rest degrees.
@export var beat: JSON

var _weight := 0.0


func _process(delta: float) -> void:
	_weight = move_toward(_weight, 1.0 if wings and wings.beat_time() >= 0.0 else 0.0, delta / EASE)
	active = _weight > 0.0


func _process_modification() -> void:
	var at := wings.beat_time() * FPS
	if at < 0.0:
		return
	var moments: Array = beat.data
	var now: Dictionary = moments[int(at) % moments.size()]
	var next: Dictionary = moments[(int(at) + 1) % moments.size()]
	var b := {}
	for key: String in now:
		b[key] = lerpf(now[key], next[key], fmod(at, 1.0)) * _weight
	var skeleton := get_skeleton()
	var hips := skeleton.find_bone("Hips")
	var over := skeleton.get_bone_parent(hips)
	var up := Vector3(0.0, b.y, 0.0)
	skeleton.set_bone_pose_position(hips, skeleton.get_bone_pose_position(hips)
			+ (skeleton.get_bone_global_pose(over).basis.inverse() * up if over >= 0 else up))
	_give("Spine", Vector3(b.chest * 0.35, 0, 0))
	_give("UpperChest", Vector3(b.chest * 0.65, 0, 0))
	_give("Neck", Vector3(-b.chest * 0.4, 0, 0))
	_give("Head", Vector3(-b.chest * 0.4, 0, 0))
	for side: String in ["Left", "Right"]:
		var out := 1.0 if side == "Left" else -1.0
		_give(side + "Shoulder", Vector3(0, out * b.shoulder * 0.7, out * b.shoulder))
		_give(side + "UpperArm", Vector3(-b.arm, 0, out * b.arm))
		_give(side + "LowerArm", Vector3(-b.arm, 0, 0))
		_give(side + "UpperLeg", Vector3(-b.leg, 0, 0))
		_give(side + "LowerLeg", Vector3(b.knee, 0, 0))


## Turns a bone, and all it carries, by these degrees about the body's own right, up and forward.
func _give(bone: String, by: Vector3) -> void:
	var skeleton := get_skeleton()
	var i := skeleton.find_bone(bone)
	var turn := Basis.from_euler(by * PI / 180.0)
	var up := skeleton.get_bone_global_pose(skeleton.get_bone_parent(i)).basis.orthonormalized()
	skeleton.set_bone_pose_rotation(i, (up.inverse() * turn * up * Basis(skeleton.get_bone_pose_rotation(i))).get_rotation_quaternion())
