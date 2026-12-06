class_name OverheadLine
extends Label3D
## One spoken line floating over a unit's head (BG3's overhead text) while
## the unit's face mouths it. Banter holds one and reuses it line to line;
## a one-off remark (a neutral warning a sneaker off) is said() and frees
## itself when read. docs/systems/routines.md.

## Seconds a line stays up: a floor, plus reading time per character.
const LINE_FLOOR: float = 1.8
const PER_CHARACTER: float = 0.055
## Metres above the head the text floats.
const ABOVE_HEAD: float = 0.45

var _speaker: Unit = null
var _said: String = ""
## Seconds left before a said() line frees itself (< 0: held by its owner).
var _left: float = -1.0


## How long `text` stays up.
static func reading_seconds(text: String) -> float:
	return LINE_FLOOR + PER_CHARACTER * text.length()


## `unit` says `text` once: shown over its head for reading_seconds, then
## gone. Added under the unit, so it goes when the unit does. `mouth`
## false: a line that isn't speech (a roll's result), the face stays still.
static func say(unit: Unit, text: String, mouth: bool = true) -> OverheadLine:
	var line := OverheadLine.new()
	unit.add_child(line)
	line.show_line(unit, text, mouth)
	line._left = reading_seconds(text)
	return line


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
	visible = false


func _process(delta: float) -> void:
	if not visible:
		return
	if is_instance_valid(_speaker):
		global_position = _speaker.anchor(CharacterModel.Anchor.HEAD) + Vector3.UP * ABOVE_HEAD
	if _left >= 0.0:
		_left -= delta
		if _left < 0.0:
			clear()
			queue_free()


func _exit_tree() -> void:
	clear()


## Shows `text` over `unit` and, if `mouth`, starts its mouth on it.
func show_line(unit: Unit, text: String, mouth: bool = true) -> void:
	clear()
	_speaker = unit
	_said = text
	self.text = text
	global_position = unit.anchor(CharacterModel.Anchor.HEAD) + Vector3.UP * ABOVE_HEAD
	visible = true
	var face: FaceDriver = FaceDriver.of(unit) if mouth else null
	if face:
		face.talk(text)


## Hides the line and closes the speaker's mouth, if it still says this line.
func clear() -> void:
	visible = false
	if is_instance_valid(_speaker):
		var face: FaceDriver = FaceDriver.of(_speaker)
		if face:
			face.hush(_said)
	_speaker = null
	_said = ""
