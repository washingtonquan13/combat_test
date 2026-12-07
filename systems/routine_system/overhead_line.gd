class_name OverheadLine
extends Label3D
## The one spoken line floating over a unit's head (BG3's overhead text)
## while the unit's face mouths it. Each unit has at most one (of()), shared
## by everything that makes it speak: banter, barks, warnings. What is said
## is speech, never system text: a roll's result goes to the log.
##
## Who wins when two things want the head (say()):
## - a line of the same or higher Priority replaces the one up; a lower one
##   is dropped, never queued (a late bark makes no sense);
## - barks (REMARK, WARNING) have a per-speaker cooldown, so a unit can't
##   spam them; a higher bark than the last may still cut in, and BANTER and
##   STORY are paced by their own owners.
## Every line up is laid out on screen each frame like a VBoxContainer: a
## label that would overlap one lower on screen is pushed up above it, so
## lines never cover each other, whoever says them. docs/systems/routines.md.

enum Priority { BANTER, REMARK, WARNING, STORY }

## Seconds a line stays up: a floor, plus reading time per character.
const LINE_FLOOR: float = 1.8
const PER_CHARACTER: float = 0.055
## Metres above the head the text floats.
const ABOVE_HEAD: float = 0.45
## Seconds after a unit's bark before it barks again.
const BARK_COOLDOWN: float = 6.0
## Screen pixels kept between stacked lines.
const GAP: float = 4.0
## How fast a line settles back down once room frees (per second); it
## jumps up at once, so it never overlaps on the way.
const SLIDE: float = 14.0

## Every line up now, laid out together.
static var _up: Array[OverheadLine] = []
static var _laid_frame: int = -1
static var _next_token: int = 0

var _speaker: Unit = null
var _said: String = ""
var _priority: int = Priority.BANTER
## Seconds left before the line goes (< 0: up until cleared).
var _left: float = -1.0
## What say() handed out for the line up now (0: none).
var _token: int = 0
## Ticks (msec) of this unit's last bark and its priority.
var _bark_at: int = -1000000
var _bark_priority: int = -1
## Screen pixels this line is pushed up now (slides toward the layout's).
var _lift: float = 0.0


## How long `text` stays up.
static func reading_seconds(text: String) -> float:
	return LINE_FLOOR + PER_CHARACTER * text.length()


## `unit`'s overhead line; made if `create` and it has none.
static func of(unit: Unit, create: bool = true) -> OverheadLine:
	if unit == null or not is_instance_valid(unit):
		return null
	var line := unit.get_node_or_null(^"OverheadLine") as OverheadLine
	if line == null and create:
		line = OverheadLine.new()
		line.name = &"OverheadLine"
		unit.add_child(line)
	return line


## `unit` says `text` at `priority` for reading_seconds (or `seconds` if
## > 0). Returns a token for is_current()/hush(), or 0 if it wasn't said
## (a higher line is up, or the unit barked too recently). `mouth` false:
## the face stays still.
static func say(unit: Unit, text: String, priority: int = Priority.REMARK,
		mouth: bool = true, seconds: float = -1.0) -> int:
	var line := of(unit)
	if line == null or text.is_empty():
		return 0
	return line._offer(text, priority, mouth, seconds if seconds > 0.0 else reading_seconds(text))


## Whether the line `token` names is still up.
static func is_current(unit: Unit, token: int) -> bool:
	var line := of(unit, false)
	return token != 0 and line != null and line.visible and line._token == token


## Takes the line `token` names down, if it is still the one up.
static func hush(unit: Unit, token: int) -> void:
	if is_current(unit, token):
		of(unit, false).clear()


## What `unit` is saying now ("" for nothing).
static func saying(unit: Unit) -> String:
	var line := of(unit, false)
	return line._said if line != null and line.visible else ""


func _init() -> void:
	top_level = true
	billboard = BaseMaterial3D.BILLBOARD_ENABLED
	fixed_size = true
	no_depth_test = true
	pixel_size = 0.0009
	font_size = 20
	outline_size = 6
	outline_modulate = Color(0, 0, 0, 0.85)
	width = 340.0
	autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# Grows up from its anchor, so a taller line never sinks into the head.
	vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	visible = false


func _offer(text: String, priority: int, mouth: bool, seconds: float) -> int:
	if visible and priority < _priority:
		return 0
	var bark: bool = priority == Priority.REMARK or priority == Priority.WARNING
	var now: int = Time.get_ticks_msec()
	if bark and now - _bark_at < BARK_COOLDOWN * 1000.0 and priority <= _bark_priority:
		return 0
	if bark:
		_bark_at = now
		_bark_priority = priority
	_show(get_parent() as Unit, text, priority, mouth)
	_left = seconds
	_next_token += 1
	_token = _next_token
	return _token


func _process(delta: float) -> void:
	if not visible:
		return
	if not is_instance_valid(_speaker):
		clear()
		return
	if _left >= 0.0:
		_left -= delta
		if _left < 0.0:
			clear()
			return
	_layout(delta)


func _exit_tree() -> void:
	clear()


func _show(unit: Unit, text: String, priority: int, mouth: bool) -> void:
	clear()
	_speaker = unit
	_said = text
	_priority = priority
	self.text = text
	_lift = 0.0
	global_position = _head()
	visible = true
	if not _up.has(self):
		_up.append(self)
	var face: FaceDriver = FaceDriver.of(unit) if mouth else null
	if face:
		face.talk(text)


## Takes the line down and closes the speaker's mouth, if it still says it.
func clear() -> void:
	visible = false
	_up.erase(self)
	_token = 0
	if is_instance_valid(_speaker):
		var face: FaceDriver = FaceDriver.of(_speaker)
		if face:
			face.hush(_said)
	_speaker = null
	_said = ""


func _head() -> Vector3:
	return _speaker.anchor(CharacterModel.Anchor.HEAD) + Vector3.UP * ABOVE_HEAD


## Screen pixels one text pixel covers: a fixed_size label is drawn at the
## size it would have one metre from a perspective camera.
func _screen_scale(camera: Camera3D) -> float:
	var height: float = camera.get_viewport().get_visible_rect().size.y
	if camera.projection == Camera3D.PROJECTION_ORTHOGONAL:
		return pixel_size * height / maxf(camera.size, 0.001)
	return pixel_size * height / (2.0 * tan(deg_to_rad(camera.fov) * 0.5))


## This line's text box in screen pixels (outline included).
func _screen_size(camera: Camera3D) -> Vector2:
	var f: Font = font if font != null else ThemeDB.fallback_font
	var box: Vector2 = f.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, width,
			font_size, -1, TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND)
	box += Vector2.ONE * outline_size * 2.0
	return box * _screen_scale(camera)


## Lays out every line up, once a frame, like a VBoxContainer across
## speakers: lowest on screen first, each pushed up clear of every line
## already placed that it would overlap.
static func _layout(delta: float) -> void:
	var frame: int = Engine.get_process_frames()
	if frame == _laid_frame:
		return
	_laid_frame = frame
	var lines: Array[OverheadLine] = []
	for line in _up:
		if is_instance_valid(line) and line.visible and is_instance_valid(line._speaker):
			lines.append(line)
	if lines.is_empty():
		return
	var camera: Camera3D = lines[0].get_viewport().get_camera_3d()
	if camera == null:
		for line in lines:
			line.global_position = line._head()
		return
	var boxes: Dictionary = {}
	var visible_lines: Array[OverheadLine] = []
	for line in lines:
		var head: Vector3 = line._head()
		if camera.is_position_behind(head):
			line.global_position = head
			continue
		var at: Vector2 = camera.unproject_position(head)
		var size: Vector2 = line._screen_size(camera)
		boxes[line] = Rect2(at.x - size.x * 0.5, at.y - size.y, size.x, size.y)
		visible_lines.append(line)
	visible_lines.sort_custom(func(a, b): return boxes[a].end.y > boxes[b].end.y)
	var placed: Array[Rect2] = []
	for line in visible_lines:
		var box: Rect2 = boxes[line]
		var moved := true
		while moved:
			moved = false
			for other in placed:
				if box.intersects(other.grow(GAP * 0.5)):
					box.position.y = other.position.y - GAP - box.size.y
					moved = true
		placed.append(box)
		var want: float = boxes[line].position.y - box.position.y
		line._lift = want if line._lift < want else lerpf(line._lift, want, minf(1.0, SLIDE * delta))
		var head: Vector3 = line._head()
		var metres_per_pixel: float = line.pixel_size / line._screen_scale(camera)
		if camera.projection != Camera3D.PROJECTION_ORTHOGONAL:
			metres_per_pixel *= -(camera.global_transform.affine_inverse() * head).z
		line.global_position = head + camera.global_basis.y * line._lift * metres_per_pixel
