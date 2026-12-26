class_name Routine
extends Node3D
## What one NPC does while nothing else is asking anything of it: walks a
## patrol, stands a post, wanders, sleeps. A node in the area scene that
## points at its unit; the subclasses say what the routine is
## (PatrolRoutine, PostRoutine, WanderRoutine). docs/systems/routines.md.
##
## A routine only ever drives a unit nobody else is driving. It stands
## down (stops the walk it started, lets its activity go) whenever the
## unit is dead or downed, the player's, in a fight, or claimed by a
## cutscene, and resumes from where the unit stands once that is over.
## While a screen holds the game (a conversation, a trade, a lock) it only
## pauses: the walk stops, the activity and the routine's place in it are
## kept, and it carries on where it was. Nothing of it is saved: a loaded
## unit just resumes.

## The unit this routine drives.
@export var unit_path: NodePath
## Runs only once this flag is set (empty: from the start).
@export var from_flag: StringName = &""
## Stops for good once this flag is set (empty: never).
@export var until_flag: StringName = &""
## Walks at the unit's stroll (Unit.strolling) rather than its full pace.
@export var stroll: bool = true
## The unit turns its head to the party leader within this many metres
## while it stands still (0: never).
@export var glance_radius: float = 3.5

## Seconds between looks at the world: a routine is never in a hurry.
const TICK: float = 0.2
## A facing within this many degrees of the wanted one is done turning.
const FACED_DEGREES: float = 4.0

var unit: Unit

enum State { STOPPED, PAUSED, RUNNING }

var _state: State = State.STOPPED
var _since: float = 0.0
var _own_move: bool = false
var _issuing: bool = false
var _exit: String = ""
var _face_dir: Vector3 = Vector3.ZERO
var _glancing: Unit = null
## Whether the routine has taken the unit up since it last stood down: a
## routine stopped, then paused, takes it up when it runs again.
var _taken: bool = false


func _ready() -> void:
	unit = get_node_or_null(unit_path) as Unit
	if unit == null:
		push_warning("routine.gd: %s has no unit at '%s'." % [name, unit_path])
		set_process(false)
		return
	unit.movement_started.connect(_on_movement_started)
	unit.movement_finished.connect(_on_movement_finished)


func _process(delta: float) -> void:
	if _state == State.RUNNING and _face_dir != Vector3.ZERO and is_instance_valid(unit) and not unit.is_moving():
		_turn(delta)
	_since += delta
	if _since < TICK:
		return
	var seconds: float = _since
	_since = 0.0
	var want: State = state_now()
	if want != _state:
		var was: State = _state
		_state = want
		if want == State.STOPPED:
			_stand_down()
		elif want == State.PAUSED:
			_pause()
		elif not _taken:
			_taken = true
			_resume()
		elif was == State.PAUSED:
			_unpaused()
	if _state != State.RUNNING:
		return
	# A unit in a banter exchange is the banter's until it ends.
	if BanterGroup.holds(unit):
		_stop_glancing()
		return
	_step(seconds)
	_glance()


## Whether the routine may drive its unit right now.
func may_run() -> bool:
	return state_now() == State.RUNNING


## STOPPED: the unit is not the routine's (dead, downed, the player's, in
## a fight, a cutscene's, or the routine is over). PAUSED: a screen holds
## the game. RUNNING otherwise.
func state_now() -> State:
	if not is_instance_valid(unit) or not unit.is_inside_tree():
		return State.STOPPED
	if not unit.is_alive() or unit.is_downed() or unit.is_player_controlled() or unit.in_combat():
		return State.STOPPED
	if from_flag != &"" and not FlagManager.get_flag(String(from_flag)):
		return State.STOPPED
	if until_flag != &"" and FlagManager.get_flag(String(until_flag)):
		return State.STOPPED
	var animator: UnitAnimator = unit.animator()
	if animator and animator.is_claimed_for_cutscene():
		return State.STOPPED
	match GameMode.current_mode():
		GameMode.Mode.EXPLORATION:
			return State.RUNNING
		GameMode.Mode.DIALOGUE, GameMode.Mode.NEGOTIATION, GameMode.Mode.LOOTING, \
				GameMode.Mode.TERMINAL, GameMode.Mode.LOCKPICKING, GameMode.Mode.TRADING, \
				GameMode.Mode.PICKPOCKETING:
			return State.PAUSED
	return State.STOPPED


## --- For the subclasses ---

## Taking the unit (back) up, from wherever it stands now.
func _resume() -> void:
	pass


## One look at the world, every TICK while running.
func _step(_seconds: float) -> void:
	pass


## Forget any state of the routine's own; the unit is let go.
func _halted() -> void:
	pass


## A screen that held the game has closed: carry on where it was (a walk
## or a turn the pause stopped is taken up again).
func _unpaused() -> void:
	pass


## Walks the unit to `point`; false when it won't go (busy, rooted).
func walk_to(point: Vector3) -> bool:
	_face_dir = Vector3.ZERO
	unit.strolling = stroll
	_issuing = true
	var going: bool = unit.move_to(point)
	_issuing = false
	if not going:
		unit.strolling = false
	return going


## Whether a walk this routine started is still under way.
func walking() -> bool:
	return _own_move


## Turns the unit, standing, to look along `direction`.
func face(direction: Vector3) -> void:
	direction.y = 0.0
	_face_dir = direction.normalized() if direction.length() > 1e-3 else Vector3.ZERO


## Whether a turn face() asked for is still under way.
func turning() -> bool:
	return _face_dir != Vector3.ZERO


## Holds the activity loop `clip` as the unit's idle, after `enter`;
## `exit` is what letting it go plays; `asleep`: the unit sees nothing
## while it holds it. Already holding it, nothing replays.
func hold(clip: String, enter: String = "", exit: String = "", asleep: bool = false) -> void:
	var animator: UnitAnimator = unit.animator()
	if animator == null or clip == "":
		return
	if animator.activity() == clip:
		_exit = exit
		return
	if animator.play_activity(clip, enter, asleep):
		_exit = exit


## Whether the unit holds the activity `clip` now.
func holding(clip: String) -> bool:
	var animator: UnitAnimator = unit.animator()
	return clip != "" and animator != null and animator.activity() == clip


## Lets the activity go; the seconds until the unit stands free.
func release() -> float:
	var animator: UnitAnimator = unit.animator()
	if animator == null or animator.activity() == "":
		return 0.0
	var exit: String = _exit
	_exit = ""
	return animator.end_activity(exit)


## --- Inside ---

func _stand_down() -> void:
	_taken = false
	_face_dir = Vector3.ZERO
	_stop_glancing()
	if is_instance_valid(unit):
		_stop_walk()
		# Dead too: the animator ends the loop without playing anything, so
		# nothing of it outlives the routine.
		release()
	_halted()


## A screen holds the game: the routine's own walk stops, everything else
## (the activity, where it is in its round) is kept. The head is the
## screen's now (a conversation turns it), so it is let go, not turned back.
func _pause() -> void:
	_face_dir = Vector3.ZERO
	_glancing = null
	if is_instance_valid(unit):
		_stop_walk()


func _stop_walk() -> void:
	if _own_move and unit.is_moving():
		unit.stop_moving()
	unit.strolling = false
	_own_move = false


func _turn(delta: float) -> void:
	var forward: Vector3 = unit.visual_forward()
	forward.y = 0.0
	if forward.length() > 1e-3 and rad_to_deg(forward.normalized().angle_to(_face_dir)) <= FACED_DEGREES:
		_face_dir = Vector3.ZERO
		return
	unit.face_direction(_face_dir, delta)


## A head turned to the party leader passing close, and back when they go.
func _glance() -> void:
	var leader: Unit = PartyManager.leader
	var near: bool = glance_radius > 0.0 and not unit.is_moving() and is_instance_valid(leader) \
			and leader.is_inside_tree() and leader.get_world_3d() == unit.get_world_3d() \
			and leader.global_position.distance_to(unit.global_position) <= glance_radius \
			and Space.joined(leader, unit)
	if near and _glancing != leader:
		_stop_glancing()
		var eyes: Node3D = leader.gaze_point()
		if eyes and unit.gaze_at(eyes):
			_glancing = leader
	elif not near and _glancing != null:
		_stop_glancing()


## Turns the head back, if it is still on the leader: anything that has
## turned it elsewhere since owns it now.
func _stop_glancing() -> void:
	if _glancing != null and is_instance_valid(unit) and is_instance_valid(_glancing) \
			and unit.is_gazing_at(_glancing.gaze_point()):
		unit.stop_gazing(0.6)
	_glancing = null


## Any other order (a cutscene's, a fight's) makes the walk not ours, and
## not a stroll.
func _on_movement_started(_u: Unit) -> void:
	_own_move = _issuing
	if not _issuing and is_instance_valid(unit):
		unit.strolling = false


func _on_movement_finished(_u: Unit) -> void:
	_own_move = false
	if is_instance_valid(unit):
		unit.strolling = false
