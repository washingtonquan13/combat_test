class_name SimpleLocomotion
extends LocomotionDriver
## A humanoid's move as the idle, the walk and the run, and nothing else:
## the unit moves on its own curve and the loops' playback follows it. The
## animation serves the game, never the other way round.
##
## Owned by the unit system (docs/systems/unit.md, "Locomotion"). Made by
## UnitAnimator for a body whose LocomotionSet has `simple` on; the
## LocomotionSet's other clips (jog, starts, stops, turns) are not used,
## but for its crouch's start and stop.
## While the unit sneaks it moves by the set's crouch (LocomotionSet.sneak),
## its idle and walk, the walk's own speed the top.
##
## A move: the run fades in over the idle (BLEND_IN) as the unit comes up
## to the run's speed in ACCEL_TIME; it holds that speed, slowed while it
## swings round to face the way; near the end it brakes at BRAKE onto the
## point. What shows is a blend by speed: the walk alone up to its own
## speed, the run alone at the run's, the two mixed in step between (the
## walk a partner under the run, ClipPlayback, matched strike to strike by
## LocomotionClip.phase_at), weighed so the mix's stride covers the ground
## the unit does, its cadence between the two loops'. Below the walk's
## speed the walk plays slower, no slower than SLOWEST_RATE.
## The move is over the moment the unit reaches its point (lands: the point
## itself, not within the arrival tolerance), and the idle (or the unit's own rest, a drawn
## weapon's guard) fades in over BLEND_IDLE: nothing waits on a clip. A new
## order while moving goes on from the speed the unit has.
## Sneaking on or off under way, the other set's loop fades in over
## CROUCH_BLEND (the hips' drop wants longer than a run's start), in step
## (LocomotionClip.phase_at). Only a showing loop is swapped: a climb
## under way keeps on.
##
## Sneaking rests low on one knee and walks taller, so it has a start off
## the knee and a stop back onto it (LocomotionSet.sneak's walk_start,
## walk_stops; `_part`). Under them the unit moves by the clip's own ground
## (LocomotionClip.root_at), from the first tick of the order; the stop's
## ground is stretched or shortened (STOP_SHORTEST to STOP_LONGEST) to end
## on the point. The stop enters on one frame of the walk, so over the last
## strides before it (AIM_CYCLES) the walk's strides are stretched up to
## STRIDE_SHORTEST to STRIDE_LONGEST for that frame to come round where the
## stop must begin. A move too short for them, one that turns off, or one
## that rests in a drawn weapon's guard goes by the walk alone, as before. A
## new order cuts in on either.
##
## Feet: while it moves, the planted foot is held where it came down
## (BodyFootLock), fed each tick by the showing loop's plants
## (LocomotionClip.plant_at; the walk's when it outweighs the run under
## it), and the stride warped by the ground the unit covers over what the
## loop shows (below SLOWEST_RATE's floor the loop would skate). Standing,
## nothing is fed and the pins ease off: the idle shows as authored.
##
## Every number that shapes the feel is a constant here.

## Seconds from rest to the run's speed.
const ACCEL_TIME := 0.25
## How hard the unit brakes for its point, m/s^2 (from the run's 4.3 m/s:
## 0.9 m and 0.43 s).
const BRAKE := 10.0
## The slowest the unit closes the last centimetres at, m/s.
const ARRIVE_SPEED := 0.5
## Below the walk's speed the walk plays at the unit's speed over its own,
## no slower than this.
const SLOWEST_RATE := 0.6
## Crossfades: the idle into the run, the run into the idle.
const BLEND_IN := 0.2
const BLEND_IDLE := 0.25
## Facing further off the way than this slows the unit, down to SLOWEST at
## FROM + SPAN, while it swings round.
const FACING_SLOW_FROM := deg_to_rad(40.0)
const FACING_SLOW_SPAN := deg_to_rad(80.0)
const FACING_SLOWEST := 0.05
## The start plays no slower than this while the unit swings round.
const START_SLOWEST := 0.35
## A start or a stop hands over to the walk, and the walk to a stop, in this.
const PART_BLEND := 0.12
## How much of its own ground a stop may cover.
const STOP_SHORTEST := 0.72
const STOP_LONGEST := 1.38
## How much of its own ground a stride of the walk may cover to meet the
## stop, and from how many cycles before it.
const STRIDE_SHORTEST := 0.8
const STRIDE_LONGEST := 1.25
const AIM_CYCLES := 2.5
## Seconds into a stop, or into going down, from which the unit is low
## enough to get up by the start.
const LOW_AFTER := 0.75

var _unit: Unit
var _playback: BodyAnimationTree
var _set: LocomotionSet
## The set made with; `_set` is its crouch's while the unit sneaks.
var _standing: LocomotionSet
var _loop: LocomotionClip
## Shown under the run below the run's speed; null if unmarked (the run
## alone then, slowed).
var _walk: LocomotionClip
var _moving: bool = false
## The unit's speed, m/s.
var _v: float = 0.0
## The crouch's start or stop under way, and the seconds into it; null on
## the loop.
var _part: LocomotionClip
var _part_at: float = 0.0
## How far a stride of the walk is stretched to meet the stop.
var _stretch: float = 1.0


func _init(unit: Unit, playback: BodyAnimationTree, set: LocomotionSet, body: Node3D = null) -> void:
	_unit = unit
	_playback = playback
	_standing = set
	_use(set)
	if body:
		var skeletons: Array[Node] = body.find_children("*", "Skeleton3D", true, false)
		if not skeletons.is_empty():
			foot_lock = BodyFootLock.attach(skeletons[0] as Skeleton3D)


## Moves by `set`'s loops: its run (or jog), the walk under it; a set with
## a walk only (sneaking's crouch) moves by the walk alone.
func _use(set: LocomotionSet) -> void:
	_set = set
	_loop = set.run if set.run else (set.jog if set.jog else set.walk)
	_walk = null
	if set.walk and set.walk != _loop and set.walk.marked() and _loop and _loop.marked() and set.walk.speed < _loop.speed:
		_walk = set.walk


## Sneaking's crouch (LocomotionSet.sneak) while on, the standing set
## otherwise. Under way, the new loop fades in at once and the unit goes on
## from the speed it has, eased to the new top by travel().
func crouch(on: bool) -> void:
	var want: LocomotionSet = _standing.sneak if on and _standing.sneak else _standing
	if want == _set:
		return
	# Only the loop is swapped: a climb (or anything else) showing under way
	# keeps showing, and the new loop starts when it ends (UnitAnimator calls
	# begin() again).
	var showing: bool = _moving and _loop and _shows_ours()
	# In step: the new loop picks up on the foot the old one was on.
	var phase: float = _loop.phase_at(_playback.current_animation_position) if showing and _part == null and _loop.marked() else -1.0
	_part = null
	_stretch = 1.0
	_use(want)
	if showing and _loop:
		_playback.play(_loop.clip, CROUCH_BLEND, SLOWEST_RATE)
		if phase >= 0.0 and _loop.marked():
			_playback.seek(_loop.time_at(phase))
		_show(_v)


func idle_clip() -> String:
	return String(_set.idle.clip) if _set.idle else ""


func standing_clip() -> String:
	return String(_standing.idle.clip) if _standing.idle else ""


func crouched() -> bool:
	return _set != _standing


func crouch_change(on: bool) -> String:
	var clip: LocomotionClip = null
	if _standing.sneak:
		clip = _standing.sneak.enter if on else _standing.sneak.exit
	return String(clip.clip) if clip else ""


func settling(clip: String) -> bool:
	var sneak: LocomotionSet = _standing.sneak
	if sneak == null or clip == "" or _moving:
		return false
	for c: LocomotionClip in [sneak.enter, sneak.exit] + sneak.walk_stops:
		if c and String(c.clip) == clip:
			return true
	return false


## Whether the body shows this move: the loop, or the start or stop.
func _shows_ours() -> bool:
	return _playback.current_animation == (_part.clip if _part else _loop.clip)


func drives() -> bool:
	return _moving


## Braked onto the point itself: ending at the arrival tolerance stopped
## the unit dead from 1.7 m/s.
func lands() -> bool:
	return _moving


func begin(route: float, _first_leg: Vector3) -> void:
	if _loop == null:
		return
	if _moving and _shows_ours():
		# A stop is taken back if the new order wants it (_go_part).
		return
	_part = null
	_stretch = 1.0
	_v = 0.0
	if _starts(route):
		_moving = true
		_play_part(_set.walk_start, BLEND_IN)
		return
	_playback.play(_loop.clip, BLEND_IN, SLOWEST_RATE)
	_moving = true
	_show(0.0)


func travel(delta: float, left: float) -> float:
	if not _shows_ours():
		# Something else is showing (a climb, a pose): the unit goes at its
		# own speed.
		_moving = false
		_part = null
		return _unit.travel_speed() * delta
	if _part:
		var gone: float = _go_part(delta, left)
		if gone >= 0.0:
			return gone
	elif _meets_stop(left):
		return maxf(_go_part(delta, left), 0.0)
	# A stroll keeps to the walk (Unit.strolling).
	var top: float = _walk.speed if _walk and _unit.is_strolling() else _loop.speed
	var want: float = minf(top * _facing_share(), maxf(sqrt(2.0 * BRAKE * left), ARRIVE_SPEED))
	if _v < want:
		_v = minf(_v + top / ACCEL_TIME * delta, want)
	else:
		_v = maxf(_v - 2.0 * BRAKE * delta, want)
	_show(_v)
	_plant_feet()
	return minf(_v * delta, left)


## Whether a move of `route` metres is begun by the crouch's start: up off
## the knee, with room to walk and stop.
func _starts(route: float) -> bool:
	if _set == _standing or _set.walk_start == null or _set.idle == null:
		return false
	if route < _set.walk_start.travel + 0.5:
		return false
	var showing: StringName = _playback.current_animation
	if showing == _set.idle.clip:
		return true
	return settling(String(showing)) and (_set.exit == null or showing != _set.exit.clip) \
		and _playback.current_animation_position >= LOW_AFTER


func _play_part(clip: LocomotionClip, blend: float) -> void:
	_part = clip
	_part_at = 0.0
	_stretch = 1.0
	_playback.play(clip.clip, blend)


## Back on the loop at `seconds` into it, the unit at its own speed.
func _to_loop(seconds: float, blend: float) -> void:
	_part = null
	_v = minf(_v, _loop.speed)
	_playback.play(_loop.clip, blend, SLOWEST_RATE)
	_playback.seek(fposmod(seconds, _loop.length))
	_show(_v)


## A tick of the start or the stop: how far the unit goes, by the clip's own
## ground. -1 when it is over, or no longer fits the way left, and the loop
## has taken over.
func _go_part(delta: float, left: float) -> float:
	var stops: bool = _part != _set.walk_start
	var rate: float = 1.0 if stops else maxf(_facing_share(), START_SLOWEST)
	var from: float = _part.root_at(_part_at).origin.z
	var scale: float = 1.0
	if stops:
		var to_go: float = _part.travel - from
		if to_go < 0.002:
			if left < 0.1:
				_v = 0.0
				return left
			scale = INF
		else:
			scale = left / to_go
		if scale > STOP_LONGEST * 1.15 or scale < STOP_SHORTEST * 0.5:
			# Ordered on, or somewhere nearer: from where the stop's legs are.
			_to_loop(_part.enters_at + _part_at, BLEND_IN if _part_at < LOW_AFTER else CROUCH_BLEND)
			return -1.0
	elif _part_at >= _part.length - PART_BLEND:
		_v = _loop.speed
		_to_loop(_part.leaves_at - (_part.length - _part_at), PART_BLEND)
		return -1.0
	elif sqrt(2.0 * BRAKE * left) < _v:
		_to_loop(_part.leaves_at - (_part.length - _part_at), BLEND_IN)
		return -1.0
	_playback.set_clip_speed(rate)
	_part_at = minf(_part_at + delta * rate, _part.length)
	var step: float = maxf(_part.root_at(_part_at).origin.z - from, 0.0) * scale
	_v = step / delta if delta > 0.0 else _v
	_plant(_part, _part_at, scale)
	return minf(step, left)


## Whether the stop begins this tick, `left` metres from the end. Until then
## the walk's strides are stretched so that the frame it enters on comes
## round its own ground short of the end.
func _meets_stop(left: float) -> bool:
	var stretched: float = _stretch
	_stretch = 1.0
	if _set == _standing or _set.walk_stops.is_empty() or _v < _loop.speed * 0.85 or _facing_share() < 1.0:
		return false
	if rests_in_own.is_valid() and bool(rests_in_own.call()):
		return false
	var at: float = _playback.current_animation_position
	var next: Array = LocomotionSet.next_stop(_set.walk_stops, _loop, at)
	var stop: LocomotionClip = next[0]
	# Just past its frame counts as on it.
	var late: float = _loop.length - float(next[1])
	var due: bool = float(next[1]) < 0.02 or late < 0.05
	if due and left >= stop.travel * STOP_SHORTEST and left <= stop.travel * STOP_LONGEST:
		_play_part(stop, PART_BLEND)
		return true
	var walked: float = left - stop.travel
	if walked > 0.0 and walked < 0.05 and float(next[1]) * _loop.speed < 0.05:
		# All but on it: this stride keeps its stretch to the end.
		_stretch = stretched
		return false
	if walked <= 0.0 or walked > AIM_CYCLES * _loop.travel:
		return false
	var best: float = INF
	for n in ceili(AIM_CYCLES) + 2:
		var ground: float = float(next[1]) * _loop.speed + n * _loop.travel
		if ground < 0.05:
			continue
		var k: float = walked / ground
		if absf(log(k)) < absf(log(best)):
			best = k
	_stretch = clampf(best, STRIDE_SHORTEST, STRIDE_LONGEST)
	return false


## The walk and run mixed for speed v: the run's share where their speeds
## blended give v, the run's playback at the blend's cadence.
func _show(v: float) -> void:
	if _walk == null:
		_playback.set_clip_speed(clampf(v / _loop.speed, SLOWEST_RATE, 1.0) / _stretch)
		return
	var share: float = clampf((v - _walk.speed) / (_loop.speed - _walk.speed), 0.0, 1.0)
	var natural: float = lerpf(_walk.speed, _loop.speed, share)
	var cadence: float = lerpf(1.0 / _walk.length, 1.0 / _loop.length, share) * clampf(v / natural, SLOWEST_RATE, 1.0)
	_playback.set_clip_speed(cadence * _loop.length)
	_playback.set_partner(_walk.clip, 1.0 - share, _in_step)


## Tells the foot lock how planted each foot is in the loop showing, and
## how far its stride is to be stretched to the unit's speed.
func _plant_feet() -> void:
	if foot_lock == null:
		return
	var at: float = _playback.current_animation_position
	var clip: LocomotionClip = _loop
	var natural: float = _loop.speed
	if _walk:
		var share: float = clampf((_v - _walk.speed) / (_loop.speed - _walk.speed), 0.0, 1.0)
		natural = lerpf(_walk.speed, _loop.speed, share)
		if share < 0.5:
			clip = _walk
			at = _in_step(at)
	# What the loop covers at the rate it plays (floored at SLOWEST_RATE).
	var shown: float = natural * clampf(_v / maxf(natural, 0.01), SLOWEST_RATE, 1.0)
	_plant(clip, at, (_v / shown if shown > 0.01 else 1.0) * _stretch)


func _plant(clip: LocomotionClip, at: float, stride: float, holds: bool = true) -> void:
	if foot_lock == null:
		return
	foot_lock.holds = holds
	foot_lock.ground_y = _unit.global_position.y
	var way: Vector3 = _unit.first_leg()
	way.y = 0.0
	foot_lock.forward = way.normalized() if way.length_squared() > 1e-6 else _unit.visual_forward()
	foot_lock.stride = stride
	foot_lock.left_plant = clip.plant_at(true, at)
	foot_lock.right_plant = clip.plant_at(false, at)


## The walk's time in step with the run at `run_time`.
func _in_step(run_time: float) -> float:
	return _walk.time_at(_loop.phase_at(run_time))


func tick(_delta: float) -> void:
	# Still under way with the unit stood still: the move ended without a
	# word (Unit.force_stop_movement).
	if _moving:
		finish()
	_settle_feet()


## Down on a knee (or going down, or getting up) the feet and that knee keep
## to the ground too, not pinned: it may be turned on the spot.
func _settle_feet() -> void:
	var sneak: LocomotionSet = _standing.sneak
	if foot_lock == null or sneak == null:
		return
	for clip: LocomotionClip in [sneak.idle, sneak.enter, sneak.exit] + sneak.walk_stops:
		if clip and _playback.current_animation == clip.clip:
			_plant(clip, _playback.current_animation_position, 1.0, false)
			return


func finish() -> bool:
	if not _moving:
		return false
	var stop: LocomotionClip = _part if _part and _part != _set.walk_start else null
	_moving = false
	_v = 0.0
	_part = null
	_stretch = 1.0
	# On the point, the knee still going down: the stop plays out, and rests
	# in the idle it ends on (UnitAnimator._on_animation_finished).
	if stop and _playback.current_animation == stop.clip and _playback.current_animation_position > LOW_AFTER \
			and not (rests_in_own.is_valid() and bool(rests_in_own.call())):
		return true
	if not (rest.is_valid() and bool(rest.call(BLEND_IDLE))) and _set.idle:
		_playback.play(_set.idle.clip, BLEND_IDLE if _set == _standing else CROUCH_BLEND)
	return true


func abandon() -> void:
	_moving = false
	_v = 0.0
	_part = null
	_stretch = 1.0


func relax(_delta: float) -> void:
	abandon()


## How much of its speed the unit may have while it swings round to the way.
func _facing_share() -> float:
	var way: Vector3 = _unit.first_leg()
	way.y = 0.0
	if way.length_squared() < 1e-6:
		return 1.0
	var facing: Vector3 = _unit.visual_forward()
	facing.y = 0.0
	if facing.length_squared() < 1e-6:
		return 1.0
	var off: float = facing.normalized().angle_to(way.normalized())
	return clampf(1.0 - (off - FACING_SLOW_FROM) / FACING_SLOW_SPAN, FACING_SLOWEST, 1.0)
