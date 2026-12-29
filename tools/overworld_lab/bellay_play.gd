extends Node3D
## What makes Bellay roughly playable: district names, doors, chasers, peaceful demons, and the newcomer's task with its log.
## bellay_walk.gd adds it only when a person walks; the self-walking runs never have it. Districts, chasers' grounds, doors and
## the demons' places and paths are laid out in bellay_play.tscn.
##
## Chasers follow the live overworld_encounters.gd where a map without fights can: a roll for every metre walked against the district's
## danger, a red icon that grows out of the ground in plain sight, no chase into a district without danger, and some quiet metres after
## a catch. Different here: there may be two or three, and one strolls about its ground until the party comes near.

const DISTRICT_POLL := 0.2
const DISTRICT_SETTLES := 1.0
const LINE_STAYS := 3.0

## Where the most and the fastest are: the chaser's pace against the party's, and how many at once.
const WORST := &"BellayExchange"
const PACE := 0.85
const PACE_WORST := 0.95
const AT_ONCE := 2
const AT_ONCE_WORST := 3
const STROLL := 0.3
const NOTICES := 95.0
## The live rule's shortest leash, half as far again as they appear; its long one is as wide as this whole map.
const LEASH := greybox.ENEMY_APPEARS * 1.5
const CATCHES := 12.0
const CHASE_LASTS := 20.0
const STROLL_LASTS := 40.0
## The cosine of 30 degrees.
const AHEAD := 0.87
const QUIET_AFTER_CATCH := 150.0
const CAUGHT_FOR := 2.0

## How near counts as there, and how near the way out a step of the way back must be to be the same way.
const THERE := 45.0
## The chimney stands in its yard, back from every road.
const AT_GOAL := 90.0
const SAME_WAY := 30.0

const greybox := preload("res://tools/overworld_lab/greybox_walk.gd")
const walk_script := preload("res://tools/overworld_lab/bellay_walk.gd")
const door_script := preload("res://tools/overworld_lab/bellay_door.gd")
const demon_script := preload("res://tools/overworld_lab/bellay_demon.gd")


class Chaser:
	var body: OverworldAvatar
	var hunts := false
	var time := 0.0
	var aim := Vector2.INF


var walk: walk_script
var newcomer := false
var rng := RandomNumberGenerator.new()

var _year := ""
var _district: OverworldDistrict
var _candidate: OverworldDistrict
var _candidate_time := 0.0
var _poll := 0.0
var _named := false

var _chasers: Array[Chaser] = []
var _last := Vector2.INF
var _quiet := 0.0
var _held := 0.0

var _log: FileAccess
var _time := 0.0
var _next_note := 0.0
var _home: Vector2
var _goal: Vector2
var _way_out: PackedVector2Array
var _steps_back := 0
var _steps_same := 0
var _reached := false
var _done := false
var _line_tween: Tween

@onready var _prompt := $Screen/InteractPrompt
@onready var _area_label := $Screen/AreaLabel
@onready var _line: Label = $Screen/Line
@onready var _task: Label = $Screen/Task


func _ready() -> void:
	rng.randomize()
	_line.hide()
	_task.visible = newcomer
	for door: door_script in $Doors.get_children():
		door.opened.connect(_on_opened)
	if newcomer:
		_home = _party()
		_way_out.append(_home)
		_task.text = "Move: %s   Turn the view: %s   Zoom: mouse wheel\nDoors and the ferry: %s\nFind the tall mill chimney beyond the woods, then come back here another way" % [
				_keys([&"camera_pan_forward", &"camera_pan_left", &"camera_pan_backward", &"camera_pan_right"]),
				_keys([&"camera_rotate_left", &"camera_rotate_right"]), _keys([&"interact"])]
		_log = FileAccess.open("user://bellay_walk_log.txt", FileAccess.WRITE)
		_note("START " + Time.get_datetime_string_from_system(false, true))
	show_year()


func _keys(actions: Array) -> String:
	var names: Array[String] = []
	for action: StringName in actions:
		names.append(GameSettings.key_name(GameSettings.keys_of(action)[0]))
	return " ".join(names)


## Stands the doors of the year the walk shows on its ground, and in 2052 the demons.
func show_year() -> void:
	if walk._style == _year:
		return
	_year = walk._style
	_drop_chasers()
	_prompt.clear()
	for door: door_script in $Doors.get_children():
		door.visible = false
		door.monitoring = false
	_show_demons(false)
	# The new year's ground answers no ray before it has been through the physics a few times.
	for i in 4:
		await get_tree().physics_frame
	for mark: Array in JSON.parse_string(FileAccess.get_file_as_string(greybox.BUILT + _year + "/route.json")).marks:
		if mark[0] == "Mill chimney":
			_goal = Vector2(mark[1], mark[2])
	var then := _year == "bellay_1999"
	for door: door_script in $Doors.get_children():
		if then and door.only_2052:
			continue
		if not door.has_meta(&"spot"):
			door.set_meta(&"spot", Vector2(door.position.x, door.position.z))
		var spot: Vector2 = door.spot_1999 if then and door.spot_1999.is_finite() else door.get_meta(&"spot")
		door.position = Vector3(spot.x, _floor(spot), spot.y)
		door.visible = true
		door.monitoring = true
	_show_demons(not then)


## The highest ground under a marker, so a slope does not bury its ring; trees and what is a wall's height above do not count.
func _floor(at: Vector2) -> float:
	var middle := _drop(at)
	var top := middle
	for i in 8:
		var y := _drop(at + Vector2.from_angle(i * TAU / 8.0) * 3.6)
		if y < middle + 1.5:
			top = maxf(top, y)
	return top


func _drop(at: Vector2) -> float:
	var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(
			Vector3(at.x, 300, at.y), Vector3(at.x, -40, at.y), 1, [walk._avatar.get_rid()]))
	return hit.position.y if hit else 0.0


func _party() -> Vector2:
	return Vector2(walk._avatar.global_position.x, walk._avatar.global_position.z)


## The district or ground of `among` that holds this place; they do not overlap.
func _holding(among: Node, at: Vector2) -> OverworldDistrict:
	for district: OverworldDistrict in among.get_children():
		if district.has_point(Vector3(at.x, 0.0, at.y)):
			return district
	return null


func _physics_process(delta: float) -> void:
	_name_district(delta)
	_walk_demons(delta)
	if newcomer:
		_follow_task(delta)
	if _held > 0.0:
		_held -= delta
		if _held <= 0.0:
			walk._avatar.active = true
		return
	if walk._aboard >= 0.0:
		_drop_chasers()
		_last = Vector2.INF
		return
	_drive(delta)
	if _year == "bellay_2052":
		_roll()


## The name as overworld.gd shows it: the first quietly, a new one with the banner once the party has really crossed.
func _name_district(delta: float) -> void:
	_poll += delta
	if _poll < DISTRICT_POLL:
		return
	var step := _poll
	_poll = 0.0
	var here := _holding($Districts, _party())
	if here != null and here.display_name.is_empty():
		here = null
	if here == _district:
		_candidate = null
		_candidate_time = 0.0
		return
	if _named:
		if here != _candidate:
			_candidate = here
			_candidate_time = 0.0
		_candidate_time += step
		if _candidate_time < DISTRICT_SETTLES:
			return
	_district = here
	_candidate = null
	_candidate_time = 0.0
	if here == null:
		_area_label.leave()
		_note("OUTSIDE")
		return
	_area_label.show_area(here.display_name, _named)
	_named = true
	_note("DISTRICT " + here.display_name)


func _on_opened(place: String) -> void:
	_say("%s (not built yet)" % place)
	_note("DOOR " + place)


func _say(words: String, stays := LINE_STAYS) -> void:
	_line.text = words
	_line.show()
	if _line_tween:
		_line_tween.kill()
	_line_tween = create_tween()
	_line_tween.tween_interval(stays)
	_line_tween.tween_callback(_line.hide)


# ---- peaceful demons ----

func _show_demons(here: bool) -> void:
	for demon: demon_script in get_tree().get_nodes_in_group(OverworldNpc.GROUP):
		demon.visible = here
		demon.monitoring = here


## Along their paths, always on the ground, so a path can be moved by hand without minding its height.
func _walk_demons(delta: float) -> void:
	for demon: demon_script in get_tree().get_nodes_in_group(OverworldNpc.GROUP):
		if demon.visible:
			demon.stroll(delta)
			demon.global_position.y = _drop(Vector2(demon.global_position.x, demon.global_position.z))


# ---- chasers ----

func _is_safe(district: OverworldDistrict) -> bool:
	return district != null and district.danger <= 0.0


## One roll for every metre walked in a district with danger.
func _roll() -> void:
	var here := _party()
	var walked := here.distance_to(_last) if _last.is_finite() else 0.0
	_last = here
	if walked > 20.0:      # put down somewhere else, not walked
		return
	if _quiet > 0.0:
		_quiet -= walked
		return
	var district := _holding($Districts, here)
	if district == null or district.danger <= 0.0 or rng.randf() >= district.danger * walked:
		return
	var worst := district.name == WORST
	if _chasers.size() < (AT_ONCE_WORST if worst else AT_ONCE):
		_send(PACE_WORST if worst else PACE)


## A chaser on one of their grounds, where the player sees it grow.
func _send(pace: float) -> void:
	var at: Vector3 = walk._enemy_spot(greybox.ENEMY_APPEARS)
	if not at.is_finite() or _holding($Grounds, Vector2(at.x, at.z)) == null:
		return
	# Never straight ahead: running at one another the two meet in a second, before a player can turn.
	if walk._avatar.velocity.normalized().dot(walk._avatar.global_position.direction_to(at)) > AHEAD:
		return
	var chaser := Chaser.new()
	chaser.body = walk._make_enemy(at)
	chaser.body.move_speed = walk._avatar.move_speed * pace
	chaser.body.add_collision_exception_with(walk._avatar)
	walk._avatar.add_collision_exception_with(chaser.body)
	chaser.body.appear()
	_chasers.append(chaser)


func _drive(delta: float) -> void:
	var safe := _is_safe(_holding($Districts, _party()))
	for chaser: Chaser in _chasers.duplicate():
		if chaser.body.is_entering():
			continue
		chaser.time += delta
		var at := Vector2(chaser.body.global_position.x, chaser.body.global_position.z)
		var to := _party() - at
		if to.length() < CATCHES and not safe:
			_catch()
			return
		if safe or to.length() > LEASH or chaser.time > (CHASE_LASTS if chaser.hunts else STROLL_LASTS):
			_let_go(chaser, "the party is safe" if safe else "too far" if to.length() > LEASH else "tired")
			continue
		if not chaser.hunts and to.length() < NOTICES:
			chaser.hunts = true
			chaser.time = 0.0
			_note("CHASE begins at %d, %d" % [at.x, at.y])
		var way := to.normalized()
		if not chaser.hunts:
			if not chaser.aim.is_finite() or at.distance_to(chaser.aim) < 4.0 or fmod(chaser.time, 4.0) < delta:
				chaser.aim = at + Vector2.from_angle(rng.randf() * TAU) * 40.0
			if _holding($Grounds, chaser.aim) == null:
				chaser.aim = at
			way = (chaser.aim - at).normalized() * STROLL
		# It is not led into a safe district by a party walking along the edge of one.
		elif _is_safe(_holding($Districts, at + way * 6.0)):
			_let_go(chaser, "a safe district is in the way")
			continue
		chaser.body.steer = Vector3(way.x, 0.0, way.y)


func _let_go(chaser: Chaser, why: String) -> void:
	_chasers.erase(chaser)
	if chaser.hunts:
		_note("CHASE ends, " + why)
	chaser.body.vanish(chaser.body.queue_free)


func _drop_chasers() -> void:
	for chaser: Chaser in _chasers:
		if chaser.hunts:
			_note("CHASE ends, the party is gone")
		chaser.body.queue_free()
	_chasers.clear()


## Where the live game would load a battle: the party stands still a moment, every chaser goes, and the walk goes on.
func _catch() -> void:
	_note("CAUGHT at %d, %d" % [_party().x, _party().y])
	_say("A fight would start here", CAUGHT_FOR)
	for chaser: Chaser in _chasers:
		chaser.body.steer = Vector3.ZERO
		chaser.body.vanish(chaser.body.queue_free)
	_chasers.clear()
	walk._avatar.active = false
	_held = CAUGHT_FOR
	_quiet = QUIET_AFTER_CATCH


# ---- the newcomer ----

func _follow_task(delta: float) -> void:
	_time += delta
	var here := _party()
	var step := _time >= _next_note
	if step:
		_next_note += 1.0
		_note("AT %d, %d" % [here.x, here.y])
	if _done:
		return
	if not _reached:
		if step:
			_way_out.append(here)
		if here.distance_to(_goal) < AT_GOAL:
			_way_out.append(here)
			_reached = true
			_note("CHIMNEY reached")
	elif here.distance_to(_home) < THERE:
		if _steps_back == 0:
			return
		var same := 100 * _steps_same / _steps_back
		if same <= 50:
			_done = true
			_task.text = "Done"
			_note("DONE, back another way: %d %% of it was the way out" % same)
		else:
			_note("BACK the same way, not done: %d %% of it was the way out" % same)
		_steps_back = 0
		_steps_same = 0
	elif step and here.distance_to(_goal) > AT_GOAL:
		_steps_back += 1
		_steps_same += int(_on_way_out(here))


func _on_way_out(at: Vector2) -> bool:
	for i in _way_out.size() - 1:
		if Geometry2D.get_closest_point_to_segment(at, _way_out[i], _way_out[i + 1]).distance_to(at) < SAME_WAY:
			return true
	return false


func _note(words: String) -> void:
	if not newcomer:
		return
	var line := "%7.1f  %s" % [_time, words]
	print("BELLAY ", line)
	_log.store_line(line)
	_log.flush()      # so a window closed in the middle loses nothing
