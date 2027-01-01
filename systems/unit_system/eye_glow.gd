extends Node
## Eyes that give off light, for demons. They glow steadily and now and then swell, hold and fade; how often says what the demon
## is doing: rarely when idle, more often in talk, without a rest in a fight, and held bright while it works a power.
## Only the iris glows, in its own colour; the pupil and the white stay as they are.
## Works on any eye material with the paid eye shader's glow settings that belongs to this body alone (vitruvian_body.gd).
## Every number under "Look" can be set for a species or a person (vitruvian_person.gd `eye_glow`).

enum State { CALM, TALKING, FIGHTING, EXERTING, OUT }

## Seconds for the light to leave the eyes of somebody who goes down.
const FADE := 0.8
## Seconds to rise to the exerting glow, and to fall back from it.
const SURGE := Vector2(0.3, 0.9)

# --- Look. Strengths are multiples of the iris colour, times are ranges in seconds.
var calm := 1.5
var strong := 8.0
## Held while a power is being worked.
var exert := 12.0
var rise := Vector2(0.6, 0.8)
## Kept at its brightest before it fades.
var hold := Vector2(0.6, 1.0)
var fall := Vector2(0.9, 1.2)
## How much of `strong` a swell reaches.
var peak := Vector2(0.9, 1.0)
## Rest between two swells, by what the demon is doing.
var rest_calm := Vector2(1.0, 3.0)
var rest_talking := Vector2(0.4, 1.2)
var rest_fighting := Vector2.ZERO

var materials: Array[ShaderMaterial] = []
## Whose eyes they are. Null in a portrait, a preview or a film: `state` is then set by hand.
var unit: Unit
var state := State.CALM

## The swell under way: seconds into it (below 0 while resting), and its own rise, hold, fall and peak.
var _at := 0.0
var _rise := 1.0
var _hold := 1.0
var _fall := 1.0
var _peak := 1.0
var _exerting := 0.0
var _lit := 1.0
var _shown := -1.0


func setup(settings: Dictionary, on: Array[ShaderMaterial]) -> void:
	for setting: String in settings:
		var value: Variant = settings[setting]
		set(setting, Vector2(value[0], value[1]) if value is Array else value)
	materials = on
	for m in materials:
		m.set_shader_parameter("glow_sclera", false)
		m.set_shader_parameter("glow_iris", true)
		m.set_shader_parameter("glow_pupil", false)
	_next_swell()
	_show(_level())


## Runs again when the body changes hands: a dead unit's body goes to its Corpse, and the unit is gone.
func _enter_tree() -> void:
	var whose := whose_body(self)
	unit = whose as Unit
	if whose is Corpse:
		state = State.OUT
		_lit = 0.0
		_show(_level())


## The Unit or Corpse a part of a body belongs to, or null.
static func whose_body(part: Node) -> Node:
	var above := part.get_parent()
	while above and not (above is Unit or above is Corpse):
		above = above.get_parent()
	return above


func _process(delta: float) -> void:
	advance(delta)


func advance(delta: float) -> void:
	if unit:
		state = state_of(unit)
	_at += delta
	# Stirred while resting: the rest left is no longer than the new state would give.
	_at = maxf(_at, -_rest().y)
	if _at >= _rise + _hold + _fall:
		_next_swell()
	var exerting := state == State.EXERTING
	_exerting = move_toward(_exerting, 1.0 if exerting else 0.0, delta / (SURGE.x if exerting else SURGE.y))
	_lit = move_toward(_lit, 0.0 if state == State.OUT else 1.0, delta / FADE)
	_show(_level())


## Talking comes before fighting: a demon is negotiated with in the middle of a fight.
static func state_of(whose: Unit) -> State:
	if not whose.is_alive() or whose.is_downed():
		return State.OUT
	if whose.current_action and not whose.current_action.ability.is_attack():
		return State.EXERTING
	if Conversations.current and whose in Conversations.current.cast.values():
		return State.TALKING
	return State.FIGHTING if whose.in_combat() else State.CALM


func _rest() -> Vector2:
	match state:
		State.TALKING:
			return rest_talking
		State.FIGHTING, State.EXERTING:
			return rest_fighting
	return rest_calm


func _next_swell() -> void:
	var rest := _rest()
	_at = -randf_range(rest.x, rest.y)
	_rise = randf_range(rise.x, rise.y)
	_hold = randf_range(hold.x, hold.y)
	_fall = randf_range(fall.x, fall.y)
	_peak = randf_range(peak.x, peak.y)


## Mixed as ratios, not amounts: the eye sees brightness that way, and the fade would otherwise seem to hang near strong.
func _level() -> float:
	var fading := _rise + _hold
	var swell := smoothstep(0.0, _rise, _at) * (1.0 - smoothstep(fading, fading + _fall, _at))
	var level := calm * pow(strong * _peak / calm, swell)
	return level * pow(exert / level, smoothstep(0.0, 1.0, _exerting)) * _lit


func _show(level: float) -> void:
	if level == _shown:
		return
	_shown = level
	for m in materials:
		m.set_shader_parameter("glow", level)
