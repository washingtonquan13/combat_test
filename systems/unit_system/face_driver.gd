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
## clock. A line without one is mouthed from the TEXT, by its SpelledLine.

## Shape weights per expression name. An expression is held until another
## replaces it; "neutral" is all of them at rest.
const EXPRESSIONS: Dictionary = {
	&"neutral": {},
	# Lips shut.
	&"smile": {"smileClosedLeft": 1.0, "smileClosedRight": 1.0,
			"cheekSquintLeft": 0.85, "cheekSquintRight": 0.85,
			"eyeSquintLeft": 0.15, "eyeSquintRight": 0.15},
	# Teeth showing.
	&"happy": {"smileOpenLeft": 1.0, "smileOpenRight": 1.0,
			"cheekSquintLeft": 1.0, "cheekSquintRight": 1.0,
			"eyeSquintLeft": 0.15, "eyeSquintRight": 0.15},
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
	# Teeth bared, for a fight.
	&"snarl": {"mouthUpperUpLeft": 1.0, "mouthUpperUpRight": 1.0,
			"noseSneerLeft": 1.0, "noseSneerRight": 1.0,
			"mouthLowerDownLeft": 0.5, "mouthLowerDownRight": 0.5,
			"smileOpenLeft": 0.4, "smileOpenRight": 0.4,
			"browDownLeft": 1.0, "browDownRight": 1.0,
			"eyeSquintLeft": 0.3, "eyeSquintRight": 0.3,
			"jawOpen": 0.3},
}

## What a face without one of our own smiles shows for it: ARKit's one smile,
## and how much of it.
const PLAIN_SMILE: Dictionary = {
	"smileClosedLeft": ["mouthSmileLeft", 0.6], "smileClosedRight": ["mouthSmileRight", 0.6],
	"smileOpenLeft": ["mouthSmileLeft", 0.9], "smileOpenRight": ["mouthSmileRight", 0.9],
}
const SMILES: PackedStringArray = ["mouthSmileLeft", "mouthSmileRight",
		"smileClosedLeft", "smileClosedRight", "smileOpenLeft", "smileOpenRight"]

## How far a viseme goes. Full strength reads as shouting.
@export_range(0.0, 1.0, 0.05) var mouth_strength: float = 0.75
## How fast every shape chases where it is meant to be, per second. Higher
## snaps; lower lags.
@export_range(1.0, 60.0, 0.5) var follow_rate: float = 22.0
## This rig's names for the shapes above; null for ARKit and Meta names.
@export var shape_names: FaceShapeNames
@export var blinks: bool = true
@export_range(0.5, 10.0, 0.1, "suffix:s") var blink_every_min: float = 2.2
@export_range(0.5, 10.0, 0.1, "suffix:s") var blink_every_max: float = 5.5

## How fast the mouth chases a line said from its spelling, which moves
## smoothly already: only enough to leave no jump when one line cuts off another.
const SPELLED_RATE: float = 45.0
const BLINK_SECONDS: float = 0.16
## The sounds said with the lips drawn together, and how much of a smile's
## stretch they take back.
const ROUNDED: Array[String] = ["viseme_U", "viseme_O", "viseme_CH", "viseme_RR"]
const ROUNDING_TAKES: float = 0.7
## Where on the body a voice comes from, in metres above its feet.
## The creases each shape draws in the skin, as the four groups of the skin
## shader's wrinkle picture: forehead, between the brows, round the eye, smile
## fold. A shape without a side counts for both.
const CREASES: Dictionary = {
	"browInnerUp": Vector4(0.6, 0.0, 0.0, 0.0),
	"browOuterUp": Vector4(0.6, 0.0, 0.0, 0.0),
	"browDown": Vector4(0.0, 0.9, 0.15, 0.0),
	"noseSneer": Vector4(0.0, 0.35, 0.1, 0.5),
	"eyeSquint": Vector4(0.0, 0.0, 0.7, 0.0),
	"cheekSquint": Vector4(0.0, 0.0, 0.7, 0.2),
	"mouthSmile": Vector4(0.0, 0.0, 0.2, 0.9),
	"smileOpen": Vector4(0.0, 0.0, 0.2, 0.9),
	"smileClosed": Vector4(0.0, 0.0, 0.0, 0.45),
	"mouthFrown": Vector4(0.0, 0.0, 0.0, 0.3),
}

const VOICE_HEIGHT: float = 1.6

## mesh -> {shape name: index}
var _shape_index: Dictionary = {}
var _current: Dictionary = {}
## The meshes whose skin has a wrinkle picture.
var _creased: Array[MeshInstance3D] = []
## What "neutral" is for now: how the face looks while nobody asks for an expression (rest_in).
var _resting: StringName = &"neutral"
var _asked: StringName = &"neutral"
var _expression: Dictionary = {}
var _expression_from: Dictionary = {}
var _expression_fade: float = 0.0
var _expression_elapsed: float = 0.0
## The line being said from its spelling, or null.
var _spelled: SpelledLine = null
var _mouth_elapsed: float = 0.0
## The recorded line being said, or null when the text is all there is.
var _voiced: VoicedLine = null
## Plays recordings; made the first time there is one.
var _voice: AudioStreamPlayer3D = null
## The text talk() was last given, until hushed.
var _saying: String = ""
var _blink_in: float = 0.0
var _blink_elapsed: float = -1.0
## True while a captured performance sets the face (perform).
var _performing: bool = false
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
		if _creases(instance):
			_creased.append(instance)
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
	_spelled = SpelledLine.new(text) if voiced == null else null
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
	_spelled = null
	_stop_voice()
	_saying = ""


func is_talking() -> bool:
	return _voiced != null or _spelled != null


## Moves to a named expression over [param fade_seconds], at [param weight]
## of its full strength. An unknown name is warned about and changes nothing.
func express(expression: StringName, weight: float = 1.0, fade_seconds: float = 0.25) -> void:
	if not EXPRESSIONS.has(expression):
		push_warning("FaceDriver: no expression called '%s'." % expression)
		return
	_asked = expression
	if expression == &"neutral":
		_ease_to(_resting, 1.0, fade_seconds)
	else:
		_ease_to(expression, weight, fade_seconds)


## What the face goes back to when it is told to be neutral, from now on. An
## expression somebody has asked for stays until they let go of it.
func rest_in(expression: StringName, fade_seconds: float) -> void:
	if expression == _resting:
		return
	_resting = expression
	if _asked == &"neutral":
		_ease_to(expression, 1.0, fade_seconds)


func _ease_to(expression: StringName, weight: float, fade_seconds: float) -> void:
	_expression_from = _expression_now()
	_expression = {}
	for shape: String in EXPRESSIONS[expression]:
		var amount: float = EXPRESSIONS[expression][shape] * weight
		if PLAIN_SMILE.has(shape) and not _has_shape(shape):
			amount *= PLAIN_SMILE[shape][1]
			shape = PLAIN_SMILE[shape][0]
		_expression[shape] = amount
	_expression_fade = maxf(fade_seconds, 0.0)
	_expression_elapsed = 0.0


## Shows exactly these face shapes, as a captured performance gives them for
## this moment, and leaves the face there: no blink, expression or line of its
## own until end_performance.
func perform(shapes: Dictionary) -> void:
	_performing = true
	_lid = maxf(shapes.get("eyeBlinkLeft", 0.0), shapes.get("eyeBlinkRight", 0.0))
	for shape: String in _current:
		if not shapes.has(shape):
			_apply(shape, 0.0)
	_current = shapes.duplicate()
	for shape: String in _current:
		_apply(shape, _current[shape])
	_settle()


## Gives the face back to its own expression, which it eases into.
func end_performance() -> void:
	_performing = false


func _process(delta: float) -> void:
	if _performing:
		return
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
	for smile: String in SMILES:
		if target.has(smile):
			target[smile] *= 1.0 - ROUNDING_TAKES * minf(rounded, 1.0)

	_lid = _blink_now(delta)
	if _lid > 0.0:
		for shape in ["eyeBlinkLeft", "eyeBlinkRight"]:
			target[shape] = maxf(target.get(shape, 0.0), _lid)

	var step: float = 1.0 - exp(-follow_rate * delta)
	var mouth_step: float = 1.0 - exp(-SPELLED_RATE * delta) if _spelled else step
	for shape in target.keys() + _current.keys():
		var to: float = target.get(shape, 0.0)
		var now: float = lerpf(_current.get(shape, 0.0), to,
				mouth_step if shape.begins_with("viseme_") else step)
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
	_settle()


## What follows from the shapes now showing, whoever set them.
func _settle() -> void:
	if _jaw:
		_jaw.degrees = _jaw_degrees()
	_crease()


## Tells the skin how far each group of creases is drawn on either side.
func _crease() -> void:
	var left := Vector4.ZERO
	var right := Vector4.ZERO
	for shape: String in _current:
		var weight: float = _current[shape]
		if shape.ends_with("Left"):
			left += CREASES.get(shape.trim_suffix("Left"), Vector4.ZERO) * weight
		elif shape.ends_with("Right"):
			right += CREASES.get(shape.trim_suffix("Right"), Vector4.ZERO) * weight
		elif CREASES.has(shape):
			left += CREASES[shape] * weight
			right += CREASES[shape] * weight
	left = left.clamp(Vector4.ZERO, Vector4.ONE)
	right = right.clamp(Vector4.ZERO, Vector4.ONE)
	for mesh: MeshInstance3D in _creased:
		if is_instance_valid(mesh):
			mesh.set_instance_shader_parameter(&"wrinkles_left", left)
			mesh.set_instance_shader_parameter(&"wrinkles_right", right)


static func _creases(mesh: MeshInstance3D) -> bool:
	for surface in mesh.mesh.get_surface_count():
		var material := mesh.get_active_material(surface) as ShaderMaterial
		if material and material.get_shader_parameter(&"texture_wrinkles"):
			return true
	return false


func _has_shape(shape: String) -> bool:
	for mesh in _shape_index:
		if _shape_index[mesh].has(shape):
			return true
	return false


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
			elif shape.begins_with("eyeSquint") or shape.begins_with("eyeWide") \
					or shape.begins_with("eyeLook"):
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
	if _spelled:
		_mouth_elapsed += delta
		mouth = _spelled.mouth_at(_mouth_elapsed)
		for viseme: String in mouth:
			mouth[viseme] *= mouth_strength
		if _mouth_elapsed >= _spelled.length():
			_spelled = null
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
