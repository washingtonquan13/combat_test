class_name BanterGroup
extends Node3D
## Ambient talk between NPCs the party overhears walking by: when the
## party leader comes within radius of this node, the speakers trade their
## lines, each shown over the speaker's head (BG3's overhead text) while
## the speaker's face mouths it. Nothing is chosen and nothing is saved:
## it is the world going on. docs/systems/routines.md.

## The units who talk, numbered from 1 in lines.
@export var speakers: Array[NodePath] = []
## One line each: "<speaker number>: <text>", e.g. "2: Quiet tonight."
@export var lines: PackedStringArray = PackedStringArray()
## The party leader this close to this node starts the exchange.
@export var radius: float = 8.0
## Seconds after an exchange before it can start again (once: never).
@export var cooldown: float = 60.0
@export var once: bool = false
## Talks only once this flag is set / no longer once this one is.
@export var from_flag: StringName = &""
@export var until_flag: StringName = &""

## Seconds a line stays up: a floor, plus reading time per character.
const LINE_FLOOR: float = 1.8
const PER_CHARACTER: float = 0.055
## Metres above the head the text floats.
const ABOVE_HEAD: float = 0.45
const TICK: float = 0.25

var _units: Array[Unit] = []
var _label: Label3D
var _line: int = -1
var _left: float = 0.0
var _rest: float = 0.0
var _since: float = 0.0
var _done: bool = false
var _speaking: Unit = null
var _said: String = ""
## The one each speaker was turned to look at, by this exchange.
var _looking: Dictionary = {}

## Every unit in an exchange now, to the BanterGroup it is in: a routine
## leaves such a unit be (no walk, no glance) until the exchange ends.
static var _in_exchange: Dictionary = {}


## Whether `unit` is in a banter exchange now.
static func holds(unit: Unit) -> bool:
	return _in_exchange.has(unit)


func _ready() -> void:
	for path in speakers:
		var who := get_node_or_null(path) as Unit
		if who == null:
			push_warning("banter_group.gd: %s has no unit at '%s'." % [name, path])
		_units.append(who)
	_label = Label3D.new()
	_label.top_level = true
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.fixed_size = true
	_label.no_depth_test = true
	_label.pixel_size = 0.0009
	_label.font_size = 20
	_label.outline_size = 6
	_label.outline_modulate = Color(0, 0, 0, 0.85)
	_label.width = 340.0
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.visible = false
	add_child(_label)


func _process(delta: float) -> void:
	if _line >= 0:
		_left -= delta
		if is_instance_valid(_speaking):
			_label.global_position = _speaking.anchor(CharacterModel.Anchor.HEAD) + Vector3.UP * ABOVE_HEAD
	_rest -= delta
	_since += delta
	if _since < TICK:
		return
	_since = 0.0
	if _line >= 0:
		if not _all_free():
			_stop(false)
		elif _left <= 0.0:
			_say(_line + 1)
	elif not _done and _rest <= 0.0 and _all_free() and _all_still() and _leader_near():
		_say(0)


func _exit_tree() -> void:
	_release_units()


## Whether the exchange is talking now.
func talking() -> bool:
	return _line >= 0


func _say(index: int) -> void:
	_hush()
	if index >= lines.size():
		_stop(true)
		return
	var parts: PackedStringArray = lines[index].split(":", true, 1)
	var who: int = parts[0].strip_edges().to_int() - 1 if parts.size() == 2 else -1
	if who < 0 or who >= _units.size() or _units[who] == null:
		push_warning("banter_group.gd: %s line %d names no speaker." % [name, index + 1])
		_stop(false)
		return
	var text: String = parts[1].strip_edges()
	if index == 0:
		for other in _units:
			_in_exchange[other] = self
	_line = index
	_speaking = _units[who]
	_said = text
	_left = LINE_FLOOR + PER_CHARACTER * text.length()
	_label.text = text
	_label.global_position = _speaking.anchor(CharacterModel.Anchor.HEAD) + Vector3.UP * ABOVE_HEAD
	_label.visible = true
	var face: FaceDriver = FaceDriver.of(_speaking)
	if face:
		face.talk(text)
	# The one spoken to looks at the speaker.
	var eyes: Node3D = _speaking.gaze_point()
	for other in _units:
		if other != _speaking and is_instance_valid(other) and not other.is_moving() 				and eyes and other.gaze_at(eyes):
			_looking[other] = eyes


## Ends the exchange; `finished` when every line was said (a `once`
## exchange is used up only then).
func _stop(finished: bool) -> void:
	_hush()
	_line = -1
	_rest = cooldown
	if finished:
		_done = once
	# A head is turned back only if it still looks where this exchange
	# turned it: a conversation that has turned it since keeps it.
	for other in _looking:
		if is_instance_valid(other) and other.is_gazing_at(_looking[other]):
			other.stop_gazing(0.6)
	_looking.clear()
	_release_units()


func _release_units() -> void:
	for other in _in_exchange.keys():
		if _in_exchange[other] == self:
			_in_exchange.erase(other)


## Hides the line and closes the speaker's mouth, if it is still saying
## this exchange's line.
func _hush() -> void:
	_label.visible = false
	if is_instance_valid(_speaking):
		var face: FaceDriver = FaceDriver.of(_speaking)
		if face:
			face.hush(_said)
	_speaking = null
	_said = ""


## Every speaker there, alive, out of any fight, and the world in
## exploration (not a conversation or a cutscene).
func _all_free() -> bool:
	if lines.is_empty() or GameMode.current_mode() != GameMode.Mode.EXPLORATION:
		return false
	if from_flag != &"" and not FlagManager.get_flag(String(from_flag)):
		return false
	if until_flag != &"" and FlagManager.get_flag(String(until_flag)):
		return false
	for who in _units:
		if not is_instance_valid(who) or not who.is_inside_tree() or not who.is_alive() \
				or who.is_downed() or who.in_combat() or who.is_player_controlled():
			return false
		var animator: UnitAnimator = who.animator()
		if animator and animator.is_claimed_for_cutscene():
			return false
	return true


## No speaker walking: an exchange starts between units standing.
func _all_still() -> bool:
	for who in _units:
		if who.is_moving():
			return false
	return true


func _leader_near() -> bool:
	var leader: Unit = PartyManager.leader
	return is_instance_valid(leader) and leader.is_inside_tree() \
			and leader.get_world_3d() == get_world_3d() \
			and leader.global_position.distance_to(global_position) <= radius
