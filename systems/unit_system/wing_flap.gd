class_name WingFlap
extends SkeletonModifier3D
## Beats a body's arm-wings while it is aloft: a creature whose wings ARE
## its arms (the harpy: feathers rigged down the arm, talons at the hand),
## so there is no separate wing to animate as WingRig does. Flies on the
## shared humanoid flight clips, which know nothing of wings; this takes the
## arms over on top of them.
##
## Put it as a child of the body's Skeleton3D (see harpy_model.tscn). It
## follows CharacterModel.aloft: going up it fades in over `blend`, coming
## down it fades out and lets the clip have the arms back.
##
## Each beat swings shoulder, upper arm, forearm and hand about the chest's
## forward axis from the rest pose (wings spread level), each joint a little
## behind the one before it, so the tip trails the stroke and the wing bends
## on the way up and whips out straight on the way down. The wings sweep
## forward on the downstroke and back on the upstroke, the hand pitches on
## the upstroke to slip the air, the talons lie straight along the wing,
## and the hips heave up as the wings come down. Angles are in the chest's frame, so a pitched or rolling clip still
## carries the wings with it.

## Beats per second.
@export var beats_per_second: float = 1.4
## Seconds to fade in on taking off and out on landing.
@export var blend: float = 0.35
## Mid-stroke elevation of the whole wing, degrees (up from level).
@export var bias_degrees: float = 20.0
## Half the stroke at the shoulder joint and the upper arm, degrees.
@export var shoulder_stroke_degrees: float = 6.0
@export var upper_arm_stroke_degrees: float = 30.0
## Bend at the elbow and wrist: how far each trails the joint above it.
@export var forearm_stroke_degrees: float = 4.0
@export var hand_stroke_degrees: float = 2.0
## Phase each joint lags the one above it, in fractions of a beat.
@export var lag: float = 0.06
## Forward on the downstroke, back on the upstroke, degrees.
@export var sweep_degrees: float = 16.0
## How far the feathers, which hang from the arm at rest like a curtain,
## swing back toward flat about the span: the wing beats spread, not hanging.
## From the upper arm out; the shoulder stays, so the torso's skin does not twist.
@export var spread_degrees: float = 45.0
## Hand pitch on the upstroke (leading edge up), degrees.
@export var feather_degrees: float = 8.0
## Hips lift at the bottom of the downstroke, metres.
@export var heave: float = 0.05

const CHEST := &"UpperChest"
const HIPS := &"Hips"
const CHAIN: Array[StringName] = [&"Shoulder", &"UpperArm", &"LowerArm", &"Hand"]

var _model: CharacterModel = null
var _phase := 0.0
var _weight := 0.0
var _target := 0.0
var _last_usec := 0
var _chest := -1
var _hips := -1
## Per side ("Left", "Right"): the chain's bone indices and each bone's
## rest basis in the chest's rest frame.
var _bones := {}
var _rest_in_chest := {}
## The talons (every bone under a hand but the feathers), held at rest.
var _talons: Array[int] = []


func _ready() -> void:
	_model = _find_model()
	if _model:
		_model.aloft_changed.connect(_on_aloft_changed)
		_on_aloft_changed(_model.aloft)
		_weight = _target
	influence = _weight
	active = _weight > 0.0


func _on_aloft_changed(aloft: bool) -> void:
	_target = 1.0 if aloft else 0.0
	if aloft:
		active = true


## Time is kept here, from the clock: the skeleton calls this each frame
## it updates while active, and a modifier gets no delta of its own.
func _process_modification() -> void:
	var now := Time.get_ticks_usec()
	var delta := clampf((now - _last_usec) / 1e6, 0.0, 0.1) if _last_usec > 0 else 0.0
	_last_usec = now
	_phase = fmod(_phase + delta * beats_per_second, 1.0)
	_weight = move_toward(_weight, _target, delta / maxf(blend, 0.001))
	influence = _weight
	if _weight <= 0.0 and _target <= 0.0:
		active = false
		_last_usec = 0
		return
	var skeleton := get_skeleton()
	if skeleton == null or not _find_bones(skeleton):
		return
	var chest := skeleton.get_bone_global_pose(_chest)
	for side in _bones:
		_beat(skeleton, chest, side, 1.0 if side == "Left" else -1.0)
	# The clips curl the fingers as hands; on a wing they are talons and lie along it.
	for b in _talons:
		skeleton.set_bone_pose_rotation(b, skeleton.get_bone_rest(b).basis.get_rotation_quaternion())
	if _hips >= 0 and heave != 0.0:
		# Highest just after the bottom of the downstroke (half a beat).
		var up := heave * 0.5 * (1.0 - cos(TAU * (_phase - 0.05)))
		var parent := skeleton.get_bone_parent(_hips)
		var into := skeleton.get_bone_global_pose(parent).basis.inverse() if parent >= 0 else Basis()
		skeleton.set_bone_pose_position(_hips, skeleton.get_bone_pose_position(_hips) + into * (chest.basis.y.normalized() * up))


## One wing. The chest's local axes: x out to the left wing, y up, z
## forward. side mirrors the left wing's angles onto the right.
func _beat(skeleton: Skeleton3D, chest: Transform3D, side: String, s: float) -> void:
	var strokes := [shoulder_stroke_degrees, upper_arm_stroke_degrees, forearm_stroke_degrees, hand_stroke_degrees]
	var parent := chest.basis
	var lift := 0.0
	for i in CHAIN.size():
		var at: float = TAU * (_phase - lag * i)
		# cos: wings up at the start of the beat, down at half.
		lift += deg_to_rad(strokes[i]) * cos(at) + (deg_to_rad(bias_degrees) if i == 1 else 0.0)
		# Downstroke (sin > 0) sweeps forward; z forward, wing along +x: about -y for the left.
		var sweep := deg_to_rad(sweep_degrees) * sin(at)
		var turn := Basis(Vector3.BACK, s * lift) * Basis(Vector3.UP, -s * sweep)
		if i > 0:
			# About the span (chest x), alike on both sides: the hanging feathers (-y) swing back (-z).
			turn = turn * Basis(Vector3.RIGHT, deg_to_rad(spread_degrees))
		if i == CHAIN.size() - 1:
			# Upstroke (sin < 0): the hand pitches about the span (chest x), leading edge up, alike on both sides.
			turn = turn * Basis(Vector3.RIGHT, -deg_to_rad(feather_degrees) * maxf(0.0, -sin(at)))
		var want: Basis = chest.basis * turn * _rest_in_chest[side][i]
		var bone: int = _bones[side][i]
		skeleton.set_bone_pose_rotation(bone, (parent.inverse() * want).get_rotation_quaternion())
		parent = want


func _find_bones(skeleton: Skeleton3D) -> bool:
	if _chest >= 0:
		return true
	_chest = skeleton.find_bone(CHEST)
	if _chest < 0:
		return false
	_hips = skeleton.find_bone(HIPS)
	var chest_rest := skeleton.get_bone_global_rest(_chest).basis.orthonormalized()
	for side in ["Left", "Right"]:
		var bones: Array[int] = []
		var rests: Array[Basis] = []
		for part in CHAIN:
			var b := skeleton.find_bone(side + part)
			if b < 0:
				push_warning("WingFlap: no bone %s%s." % [side, part])
				_chest = -1
				return false
			bones.append(b)
			rests.append(chest_rest.inverse() * skeleton.get_bone_global_rest(b).basis.orthonormalized())
		_bones[side] = bones
		_rest_in_chest[side] = rests
		var stack: Array[int] = []
		stack.append_array(skeleton.get_bone_children(bones[-1]))
		while not stack.is_empty():
			var b: int = stack.pop_back()
			if not skeleton.get_bone_name(b).begins_with("Feather"):
				_talons.append(b)
				stack.append_array(skeleton.get_bone_children(b))
	return true


func _find_model() -> CharacterModel:
	var at := get_parent()
	while at and not at is CharacterModel:
		at = at.get_parent()
	return at as CharacterModel
