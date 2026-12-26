extends Node
## Eyes that give off light: a steady glow, and in a fight one that swells and fades between strong and weak, like the
## glowing eyes of an old demon sprite. Only the iris glows; the pupil and the white stay as they are.
## Works through the paid eye shader's own `glow`, on eye materials that belong to this body alone (vitruvian_body.gd).

enum State { CALM, FIGHTING, OUT }

## Seconds from one strong glow to the next. Each body has its own, so a group drifts apart instead of pulsing as one.
const PULSE := Vector2(1.5, 2.1)
## Seconds to go from the calm glow to the pulse, or back.
const TURN := 0.5
## Seconds for the light to leave the eyes of somebody who goes down.
const FADE := 0.8

## Strength of the glow, as multiples of the iris colour.
var calm := 1.5
var weak := 1.0
var strong := 8.0
var materials: Array[ShaderMaterial] = []
## Whose fight it is. Null in a portrait, a preview or a film: `state` is then set by hand.
var unit: Unit
var state := State.CALM

var _pulse := randf_range(PULSE.x, PULSE.y)
## Where in the pulse it is, 0 to 1, weakest at 0.
var _at := 0.0
## How far it has gone from calm to pulsing, and how much light is left in the eyes.
var _stirred := 0.0
var _lit := 1.0
var _shown := -1.0


func setup(settings: Dictionary, on: Array[ShaderMaterial]) -> void:
	calm = settings.get("calm", calm)
	weak = settings.get("weak", weak)
	strong = settings.get("strong", strong)
	materials = on
	for m in materials:
		m.set_shader_parameter("glow_sclera", false)
		m.set_shader_parameter("glow_iris", true)
		m.set_shader_parameter("glow_pupil", false)
	_show(_level())


## Runs again when the body changes hands: a dead unit's body goes to its Corpse, and the unit is gone.
func _enter_tree() -> void:
	unit = null
	var above := get_parent()
	while above:
		if above is Unit:
			unit = above
			return
		if above is Corpse:
			state = State.OUT
			_lit = 0.0
			_show(_level())
			return
		above = above.get_parent()


func _process(delta: float) -> void:
	advance(delta)


func advance(delta: float) -> void:
	if unit:
		state = State.OUT if not unit.is_alive() or unit.is_downed() else State.FIGHTING if unit.in_combat() else State.CALM
	if state == State.FIGHTING and _stirred == 0.0:
		_at = 0.0 # a fight begins with the glow swelling
	_at = fposmod(_at + delta / _pulse, 1.0)
	_stirred = move_toward(_stirred, 1.0 if state == State.FIGHTING else 0.0, delta / TURN)
	_lit = move_toward(_lit, 0.0 if state == State.OUT else 1.0, delta / FADE)
	_show(_level())


## Mixed as ratios, not amounts: the eye sees brightness that way, and the fade would otherwise seem to hang near strong.
func _level() -> float:
	var swell := 0.5 - 0.5 * cos(_at * TAU)
	var pulsing := weak * pow(strong / weak, swell)
	return calm * pow(pulsing / calm, _stirred) * _lit


func _show(level: float) -> void:
	if level == _shown:
		return
	_shown = level
	for m in materials:
		m.set_shader_parameter("glow", level)
