class_name WakeUpScene
extends DirectedScene
## The opening of a new game: the player character lies on the bed in their
## shelter room, sits up, swings their legs over the edge and steps down.
## Played once, by WakeUpMark, when a character fresh from creation arrives.
##
## The motion is the Kimodo take tools/kimodo/takes/bed_raised_clean (lying
## on a bed 0.34 m high to standing; cleaned against that bed top by
## clean_take.py --surface), carried onto a copy of the leader's own body by
## soma_retarget at play time, so it fits whatever body and clothes the
## player made. The same take as tools/bed_raised_demo.tscn, two shots the
## same: a high three-quarter drifting in while they rest, a cut on the sit-up
## to a low camera that follows them up.
##
## Where it plays: props["mark"], a Transform3D on the bed's near edge, at
## the height of the bed top, -Z pointing off the bed. The take is turned and
## moved so its own edge (just past where the body sits) lands on the mark.
## The real unit is hidden for the scene and stands where the copy stood up.

const Retarget := preload("res://tools/kimodo/soma_retarget.gd")
const TAKE := "res://tools/kimodo/takes/bed_raised_clean"
## Seconds held on the take's first frame: the rest before they stir.
const REST := 1.5
## Take time the clip starts at: before it the body lies still.
const START := 0.9
## Take time the clip ends: settled on their feet.
const END := 5.6
## Seconds held standing before control comes back.
const STAND := 0.5
## Take time of the cut, mid sit-up.
const CUT := 2.6
## Take time they sit on the edge, feet down.
const SEATED := 3.33
## soma_retarget lifts the hips for a standing body; lying, that leaves the
## body this far in the bed. Raised by it while low, gone by sitting height.
const LYING_SINK := 0.09
## The take's bed edge lies this far past the seated hips (as the demo's bed).
const EDGE := 0.2

## Set by CinematicDirector._mount before _ready: "mark" and "unit".
var props: Dictionary = {}

var _unit: Unit
var _original: CharacterModel
var _copy: CharacterModel
var _player: AnimationPlayer
var _skeleton: Skeleton3D
var _base := Transform3D.IDENTITY
var _clock := 0.0
var _length := 0.0
var _running := false
var _high: Camera3D
var _low: Camera3D
var _was_current: Camera3D
## World points, measured from the posed copy once it is placed.
var _head0 := Vector3.ZERO
var _feet0 := Vector3.ZERO
var _seated := Vector3.ZERO
var _exit := Vector3.ZERO


func _ready() -> void:
	var timeline := AnimationPlayer.new()
	timeline.name = "Timeline"
	var library := AnimationLibrary.new()
	var scene := Animation.new()
	scene.length = REST + (END - START) + STAND
	library.add_animation(&"scene", scene)
	timeline.add_animation_library(&"", library)
	add_child(timeline)


func bind(_cast: SceneCast) -> void:
	_unit = props.get("unit") as Unit
	if not is_instance_valid(_unit) or not props.has("mark"):
		return
	_original = _unit.get_node_or_null(^"CharacterModel") as CharacterModel
	if _original == null:
		return
	_copy = StandIn.copy_body(_original, false)
	if _copy == null:
		return
	add_child(_copy)
	_copy.top_level = true
	_copy.global_transform = Transform3D.IDENTITY
	_player = _copy.resolve_animation_player()
	_skeleton = _copy.find_child("GeneralSkeleton", true, false) as Skeleton3D
	if _player == null or _skeleton == null:
		_copy.queue_free()
		_copy = null
		return

	var take := Retarget.new()
	take.read(TAKE)
	var clip: Animation = take.animation(_skeleton, 0, -1, take.squared(0))
	_length = minf(clip.length, END)
	var library := AnimationLibrary.new()
	library.add_animation(&"getup", clip)
	_player.add_animation_library(&"wake_up", library)
	_player.play(&"wake_up/getup")
	_player.pause()

	_fit(props["mark"])
	_pose(START)
	for skeleton: Skeleton3D in _copy.find_children("*", "Skeleton3D", true, false):
		skeleton.notification(Skeleton3D.NOTIFICATION_UPDATE_SKELETON)
	_original.visible = false
	_unit.light_follows(_copy)

	_was_current = get_viewport().get_camera_3d()
	_high = _camera(45.0)
	_low = _camera(62.0)
	_high.make_current()
	_running = true
	_frame()


## Turns and moves the take so its bed edge lands on the mark. Measured in
## the take's own space (the copy at the origin), then the copy is put there.
func _fit(mark: Transform3D) -> void:
	_pose(0.0)
	var hips0: Vector3 = _bone("Hips")
	var head0: Vector3 = _bone("Head")
	var feet0: Vector3 = (_bone("LeftFoot") + _bone("RightFoot")) / 2.0
	_pose(SEATED)
	var seated: Vector3 = _bone("Hips")
	var exit: Vector3 = ((seated - hips0) * Vector3(1, 0, 1)).normalized()
	var edge: Vector3 = (seated + exit * EDGE) * Vector3(1, 0, 1)
	# The take's bed top: just under the lying back, as clean_take measured.
	edge.y = hips0.y - 0.07

	var wanted: Vector3 = -mark.basis.z
	wanted = (wanted * Vector3(1, 0, 1)).normalized()
	var turn: float = atan2(exit.x, exit.z)
	var to: float = atan2(wanted.x, wanted.z)
	var basis := Basis(Vector3.UP, to - turn)
	_base = Transform3D(basis, mark.origin - basis * edge)

	_head0 = _base * head0
	_feet0 = _base * feet0
	_seated = _base * seated
	_exit = basis * exit


func _process(delta: float) -> void:
	if not _running:
		return
	_clock += delta
	_frame()
	if _clock >= REST + (_length - START) + STAND:
		_running = false


func _take_time() -> float:
	return clampf(_clock - REST + START, START, _length)


func _frame() -> void:
	var t: float = _take_time()
	_pose(t)
	var middle: Vector3 = (_head0 + _feet0) / 2.0
	var along: Vector3 = (_head0 - _feet0).normalized()
	if t < CUT:
		if not _high.current:
			_high.make_current()
		var push: float = smoothstep(0.0, 1.0, clampf(_clock / (REST + CUT - START), 0.0, 1.0))
		var at: Vector3 = middle + _exit * lerpf(2.1, 1.7, push) - along * 0.9 \
			+ Vector3.UP * lerpf(2.3, 2.0, push)
		_high.look_at_from_position(at, middle + along * 0.15 + Vector3.UP * 0.15)
	else:
		if not _low.current:
			_low.make_current()
		var hips: Vector3 = _bone("Hips")
		var head: Vector3 = _bone("Head")
		var at: Vector3 = Vector3(_seated.x, 0.0, _seated.z) \
			+ _exit * 2.4 - along * 0.6
		at.y = _floor_y() + 1.05
		_low.look_at_from_position(at, Vector3(hips.x, lerpf(hips.y, head.y, 0.35), hips.z))


## The floor under the bed: the take's floor is its y = 0.
func _floor_y() -> float:
	return _base.origin.y


func _pose(t: float) -> void:
	_copy.global_transform = _base
	_player.seek(t, true)
	var height: float = _bone("Hips").y - _base.origin.y
	_copy.global_transform = _base.translated(Vector3.UP * LYING_SINK * (1.0 - smoothstep(0.1, 0.45, height)))


func _bone(bone: String) -> Vector3:
	return _skeleton.global_transform * _skeleton.get_bone_global_pose(_skeleton.find_bone(bone)).origin


func _camera(fov: float) -> Camera3D:
	var camera := Camera3D.new()
	camera.fov = fov
	camera.near = 0.05
	add_child(camera)
	return camera


func is_running() -> bool:
	return _running


func skip_to_end() -> void:
	if _copy == null:
		return
	_clock = REST + (_length - START) + STAND
	_pose(_length)
	_running = false


## The unit stands where the copy stood up, facing off the bed.
func commit_stand_ins() -> void:
	if not is_instance_valid(_unit) or _copy == null:
		return
	var hips: Vector3 = _bone("Hips")
	var at := Vector3(hips.x, _floor_y(), hips.z)
	var snap: Dictionary = NavigationGrid.nearest_valid_point(
			get_tree(), at, _unit.radius, _unit.is_flying(), _unit, 4, _unit)
	if snap.found:
		at.x = snap.point.x
		at.z = snap.point.z
	_unit.global_position = at
	_unit.snap_face_point(at + _exit)


func unbind() -> void:
	_running = false
	if is_instance_valid(_original):
		_original.visible = true
	if is_instance_valid(_unit):
		_unit.light_follows(null)
	if is_instance_valid(_copy):
		_copy.queue_free()
	_copy = null
	if is_instance_valid(_was_current):
		_was_current.make_current()
