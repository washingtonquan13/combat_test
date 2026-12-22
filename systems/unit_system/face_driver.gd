class_name FaceDriver
extends Node
## Moves a face that is made of blend shapes: blinks on its own, holds an
## expression, and mouths whatever line it is given.
##
## Belongs to a CharacterModel whose meshes carry face shapes. It speaks
## the ARKit face units (eyeBlinkLeft, jawOpen, mouthSmileLeft...) and the
## Meta visemes (viseme_aa, viseme_PP...). Every mesh under the model that has a shape of
## the right name follows it, so a blink takes the lids AND the lashes and
## an open jaw takes the teeth and tongue along.
##
## A rig that names its shapes otherwise (Character Creator: Eye_Blink_L,
## V_Open...) says so with shape_names; one name may drive several shapes.
##
## A line with a recording is mouthed from the VOICE: its VoicedLine says
## what the mouth does at each moment of the sound, and the sound is the
## clock. A line without one is mouthed from the TEXT, letter by letter,
## which is enough to look spoken rather than mimed.

## Shape weights per expression name. An expression is held until another
## replaces it; "neutral" is all of them at rest.
const EXPRESSIONS: Dictionary = {
	&"neutral": {},
	&"smile": {"mouthSmileLeft": 0.8, "mouthSmileRight": 0.8,
			"cheekSquintLeft": 0.7, "cheekSquintRight": 0.7},
	&"frown": {"mouthFrownLeft": 0.7, "mouthFrownRight": 0.7,
			"browInnerUp": 0.5},
	&"angry": {"browDownLeft": 1.0, "browDownRight": 1.0,
			"noseSneerLeft": 0.5, "noseSneerRight": 0.5,
			"mouthFrownLeft": 0.5, "mouthFrownRight": 0.5},
	&"surprised": {"browInnerUp": 0.7, "browOuterUpLeft": 0.75,
			"browOuterUpRight": 0.75, "eyeWideLeft": 0.7, "eyeWideRight": 0.7,
			"jawOpen": 0.55},
	&"wary": {"eyeSquintLeft": 0.5, "eyeSquintRight": 0.5,
			"browDownLeft": 0.35, "browDownRight": 0.35,
			"mouthPressLeft": 0.4, "mouthPressRight": 0.4},
}

## Letters to the viseme that shapes them. Two-letter sounds are checked
## first. Anything not here (digits, symbols) leaves the mouth where it was.
const DIGRAPHS: Dictionary = {"th": "viseme_TH", "sh": "viseme_CH",
		"ch": "viseme_CH", "ee": "viseme_I", "oo": "viseme_U"}
const LETTERS: Dictionary = {
	"a": "viseme_aa", "e": "viseme_E", "i": "viseme_I", "y": "viseme_I",
	"o": "viseme_O", "u": "viseme_U", "w": "viseme_U",
	"p": "viseme_PP", "b": "viseme_PP", "m": "viseme_PP",
	"f": "viseme_FF", "v": "viseme_FF",
	"t": "viseme_DD", "d": "viseme_DD", "l": "viseme_DD",
	"k": "viseme_kk", "g": "viseme_kk", "c": "viseme_kk", "q": "viseme_kk",
	"s": "viseme_SS", "z": "viseme_SS", "x": "viseme_SS",
	"n": "viseme_nn", "r": "viseme_RR", "j": "viseme_CH", "h": "viseme_sil",
}

## Seconds a letter is held. About fifteen letters a second is how fast
## people talk.
@export_range(0.02, 0.2, 0.005, "suffix:s") var seconds_per_letter: float = 0.065
## How long a comma or full stop closes the mouth for.
@export_range(0.0, 1.0, 0.01, "suffix:s") var pause_seconds: float = 0.22
## How far a viseme goes. Full strength reads as shouting.
@export_range(0.0, 1.0, 0.05) var mouth_strength: float = 0.75
## How fast every shape chases where it is meant to be, per second. Higher
## snaps; lower slurs one sound into the next.
@export_range(1.0, 60.0, 0.5) var follow_rate: float = 22.0
## This rig's names for the shapes above; null for ARKit and Meta names.
@export var shape_names: FaceShapeNames
@export var blinks: bool = true
@export_range(0.5, 10.0, 0.1, "suffix:s") var blink_every_min: float = 2.2
@export_range(0.5, 10.0, 0.1, "suffix:s") var blink_every_max: float = 5.5

const BLINK_SECONDS: float = 0.16
## The sounds said with the lips drawn together, and how much of a smile's
## stretch they take back.
const ROUNDED: Array[String] = ["viseme_U", "viseme_O", "viseme_CH", "viseme_RR"]
const ROUNDING_TAKES: float = 0.7
## Where on the body a voice comes from, in metres above its feet.
const VOICE_HEIGHT: float = 1.6

## mesh -> {shape name: index}
var _shape_index: Dictionary = {}
var _current: Dictionary = {}
var _expression: Dictionary = {}
var _expression_from: Dictionary = {}
var _expression_fade: float = 0.0
var _expression_elapsed: float = 0.0
## Each entry is [viseme name or "", seconds held].
var _mouth_track: Array = []
var _mouth_elapsed: float = 0.0
## The recorded line being said, or null when the text is all there is.
var _voiced: VoicedLine = null
## Plays recordings; made the first time there is one.
var _voice: AudioStreamPlayer3D = null
## The text talk() was last given, until hushed.
var _saying: String = ""
var _blink_in: float = 0.0
var _blink_elapsed: float = -1.0
## How far shut the blink now holds the lids, 0 to 1.
var _lid: float = 0.0
## Turns the jaw bone for a rig whose shapes carry a jaw turn; null for one
## whose shapes open the mouth themselves.
var _jaw: FaceJaw = null


## The face [param unit]'s body declares, or null if it has none.
static func of(unit: Node) -> FaceDriver:
	if unit == null:
		return null
	# The face on screen: a unit shown by a stand-in talks with the copy's.
	var body: CharacterModel = StandIn.body_of(unit)
	return body.face if body and is_instance_valid(body.face) else null


func _ready() -> void:
	var body: Node = get_parent()
	for mesh in body.find_children("*", "MeshInstance3D", true, false):
		var instance := mesh as MeshInstance3D
		# Only an ArrayMesh carries blend shapes; a primitive (the highlight
		# disc) has none to ask about.
		var array_mesh := instance.mesh as ArrayMesh
		if array_mesh == null or array_mesh.get_blend_shape_count() == 0:
			continue
		# Name -> the shape indices it drives.
		var shapes: Dictionary = {}
		for i in array_mesh.get_blend_shape_count():
			shapes[String(array_mesh.get_blend_shape_name(i))] = [i]
		if shape_names:
			for name in shape_names.names:
				var indices: Array = []
				for own in shape_names.names[name]:
					indices.append_array(shapes.get(own, []))
				if not indices.is_empty():
					shapes[name] = indices
		_shape_index[instance] = shapes
	if shape_names and not shape_names.jaw_degrees.is_empty():
		for skeleton: Skeleton3D in body.find_children("*", "Skeleton3D", true, false):
			if skeleton.find_bone(shape_names.jaw_bone) != -1:
				_jaw = FaceJaw.attach(skeleton, shape_names.jaw_bone)
				break
	_blink_in = randf_range(blink_every_min, blink_every_max)
	set_process(not _shape_index.is_empty())


## Says [param text] from now: aloud when there is a recording of it,
## otherwise mouthed for as long as it takes to say.
func talk(text: String, voiced: VoicedLine = null) -> void:
	_stop_voice()
	_voiced = voiced
	_mouth_track = _track_for(text.to_lower()) if voiced == null else []
	if voiced and voiced.audio:
		_play(voiced.audio)
	_mouth_elapsed = 0.0
	_saying = text


## Closes the mouth now, mid-word or not. Given [param text], only if that
## is still what it is saying: a caller ends its own line, never one a
## conversation has started since.
func hush(text: String = "") -> void:
	if text != "" and text != _saying:
		return
	_mouth_track.clear()
	_stop_voice()
	_saying = ""


func is_talking() -> bool:
	return _voiced != null or not _mouth_track.is_empty()


## Moves to a named expression over [param fade_seconds], at [param weight]
## of its full strength. An unknown name is warned about and changes nothing.
func express(expression: StringName, weight: float = 1.0, fade_seconds: float = 0.25) -> void:
	if not EXPRESSIONS.has(expression):
		push_warning("FaceDriver: no expression called '%s'." % expression)
		return
	_expression_from = _expression_now()
	_expression = {}
	for shape in EXPRESSIONS[expression]:
		_expression[shape] = EXPRESSIONS[expression][shape] * weight
	_expression_fade = maxf(fade_seconds, 0.0)
	_expression_elapsed = 0.0


func _process(delta: float) -> void:
	var target: Dictionary = _expression_now()
	_expression_elapsed += delta

	var mouth: Dictionary = _mouth_now(delta)
	var spoken: float = 0.0
	var rounded: float = 0.0
	for viseme: String in mouth:
		target[viseme] = maxf(target.get(viseme, 0.0), mouth[viseme])
		spoken += mouth[viseme]
		if viseme in ROUNDED:
			rounded += mouth[viseme]
	# An expression that hangs the mouth open would keep the lips from
	# meeting, so the jaw belongs to the words while there are any.
	if target.has("jawOpen"):
		target["jawOpen"] *= 1.0 - minf(spoken, 1.0)
	# Nor can stretched lips round.
	for side: String in ["mouthSmileLeft", "mouthSmileRight"]:
		if target.has(side):
			target[side] *= 1.0 - ROUNDING_TAKES * minf(rounded, 1.0)

	_lid = _blink_now(delta)
	if _lid > 0.0:
		for shape in ["eyeBlinkLeft", "eyeBlinkRight"]:
			target[shape] = maxf(target.get(shape, 0.0), _lid)

	var step: float = clampf(follow_rate * delta, 0.0, 1.0)
	for shape in target.keys() + _current.keys():
		var to: float = target.get(shape, 0.0)
		var now: float = lerpf(_current.get(shape, 0.0), to, step)
		# A blink is too quick to chase; it is set where it should be. So is
		# a recorded mouth, which is smooth already and would fall behind.
		if shape.begins_with("eyeBlink") or (_voiced and shape.begins_with("viseme_")):
			now = to
		if absf(now) < 0.001 and to == 0.0:
			_current.erase(shape)
			now = 0.0
		else:
			_current[shape] = now
		_apply(shape, now)
	if _jaw:
		_jaw.degrees = _jaw_degrees()


func _apply(shape: String, weight: float) -> void:
	for mesh in _shape_index:
		if not is_instance_valid(mesh):
			continue
		_set_shape(mesh, shape, weight)


## A lid rolls over the eyeball, but a blend shape moves in a straight line,
## which cuts through it. A rig with an eyeHalfLeft/Right shape is taken to
## half shut first and from there to shut; any other goes straight.
func _set_shape(mesh: MeshInstance3D, shape: String, weight: float) -> void:
	var shapes: Dictionary = _shape_index[mesh]
	if shape.begins_with("eye"):
		var half: String = "eyeHalf" + ("Left" if shape.ends_with("Left") else "Right")
		if shapes.has(half):
			if shape.begins_with("eyeBlink"):
				for index: int in shapes[half]:
					mesh.set_blend_shape_value(index, 1.0 - absf(2.0 * weight - 1.0))
				weight = maxf(2.0 * weight - 1.0, 0.0)
			elif shape.begins_with("eyeSquint") or shape.begins_with("eyeWide"):
				# These are measured from the open eye; a shut lid has no room for them.
				weight *= 1.0 - _lid
	for index: int in shapes.get(shape, []):
		mesh.set_blend_shape_value(index, weight)


## How far open the shapes now showing hold the jaw: each of the rig's
## own shapes at its heaviest weight, times the turn it carries.
func _jaw_degrees() -> float:
	var heaviest: Dictionary = {}
	for shape: String in _current:
		var own: PackedStringArray = shape_names.names.get(shape, PackedStringArray([shape]))
		for name in own:
			heaviest[name] = maxf(heaviest.get(name, 0.0), _current[shape])
	var total: float = 0.0
	for name: String in heaviest:
		total += shape_names.jaw_degrees.get(name, 0.0) * heaviest[name]
	return total


func _expression_now() -> Dictionary:
	var t: float = 1.0 if _expression_fade <= 0.0 else clampf(_expression_elapsed / _expression_fade, 0.0, 1.0)
	var blended: Dictionary = {}
	for shape in _expression_from.keys() + _expression.keys():
		var goal: float = _expression.get(shape, 0.0)
		if shape_names:
			goal *= shape_names.expression_scale.get(shape, 1.0)
		blended[shape] = lerpf(_expression_from.get(shape, 0.0), goal, t)
	return blended


func _blink_now(delta: float) -> float:
	if _blink_elapsed >= 0.0:
		_blink_elapsed += delta
		if _blink_elapsed >= BLINK_SECONDS:
			_blink_elapsed = -1.0
			return 0.0
		# Down fast, up a little slower, the way lids move.
		var half: float = BLINK_SECONDS * 0.4
		return _blink_elapsed / half if _blink_elapsed < half \
				else 1.0 - (_blink_elapsed - half) / (BLINK_SECONDS - half)
	if not blinks:
		return 0.0
	_blink_in -= delta
	if _blink_in <= 0.0:
		_blink_in = randf_range(blink_every_min, blink_every_max)
		_blink_elapsed = 0.0
	return 0.0


## The visemes of this moment and how far each goes; moves the line on.
func _mouth_now(delta: float) -> Dictionary:
	var mouth: Dictionary = {}
	if _voiced:
		_mouth_elapsed += delta
		if _voice and _voice.playing:
			_mouth_elapsed = _heard_seconds()
		mouth = _voiced.mouth_at(_mouth_elapsed)
		for viseme: String in mouth:
			mouth[viseme] *= mouth_strength
		if _mouth_elapsed >= _voiced.length():
			_stop_voice()
		return mouth
	var viseme: String = _viseme_now()
	_mouth_elapsed += delta
	if not _mouth_track.is_empty() and _mouth_elapsed >= _track_length():
		_mouth_track.clear()
	if viseme != "":
		mouth[viseme] = mouth_strength
	return mouth


## How much of the recording has reached the player's ears. The playback
## position alone moves in steps and runs ahead of the speakers.
func _heard_seconds() -> float:
	return maxf(_voice.get_playback_position() + AudioServer.get_time_since_last_mix()
			- AudioServer.get_output_latency(), 0.0)


func _play(audio: AudioStream) -> void:
	if _voice == null:
		_voice = AudioStreamPlayer3D.new()
		_voice.position = Vector3.UP * VOICE_HEIGHT
		# A child of the body, not of this node, so that it moves with it.
		get_parent().add_child(_voice)
	_voice.stream = audio
	_voice.play()


func _stop_voice() -> void:
	_voiced = null
	if _voice:
		_voice.stop()


func _viseme_now() -> String:
	var at: float = 0.0
	for entry in _mouth_track:
		at += entry[1]
		if _mouth_elapsed < at:
			return entry[0]
	return ""


func _track_length() -> float:
	var total: float = 0.0
	for entry in _mouth_track:
		total += entry[1]
	return total


func _track_for(text: String) -> Array:
	var track: Array = []
	var i: int = 0
	while i < text.length():
		var pair: String = text.substr(i, 2)
		var letter: String = text[i]
		if DIGRAPHS.has(pair):
			track.append([DIGRAPHS[pair], seconds_per_letter * 1.5])
			i += 2
			continue
		if LETTERS.has(letter):
			track.append([LETTERS[letter], seconds_per_letter])
		elif letter in ",.;:!?—-":
			track.append(["", pause_seconds])
		elif letter == " ":
			track.append(["", seconds_per_letter * 0.5])
		i += 1
	return track
