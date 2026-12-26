extends Node
## Eyes that give off light: a steady glow, and in a fight a stronger one that flares in short bursts of hard steps, like
## the few frames of an old demon sprite. Only the iris glows; the pupil and the white stay as they are.
## Works through the paid eye shader's own `glow`, on eye materials that belong to this body alone (vitruvian_body.gd).
## Bursts with rests between them, never a constant strobe: at most three flashes in any second.

enum State { CALM, FIGHTING, OUT }

## Sprite frames a second.
const FRAMES := 12.0
## One burst, frame by frame: 0 is the fighting glow, 1 the full flare.
const BURST: Array[float] = [1.0, 0.0, 1.0, 1.0, 0.0, 0.45, 0.0]
## Seconds of steady glow between two bursts, picked anew each time, so no two demons flare together.
const REST := Vector2(1.4, 3.2)
## The first burst comes up to this many seconds into the fight, for the same reason.
const OPENING := 0.6

## Strength of the glow in each state, as multiples of the iris colour.
var calm := 1.0
var fight := 2.0
var flare := 6.0
var materials: Array[ShaderMaterial] = []
## Whose fight it is. Null in a portrait, a preview or a film: `state` is then set by hand.
var unit: Unit
var state := State.CALM

var _clock := 0.0
var _burst_at := 0.0
var _shown := -1.0


func setup(settings: Dictionary, on: Array[ShaderMaterial]) -> void:
	calm = settings.get("calm", calm)
	fight = settings.get("fight", fight)
	flare = settings.get("flare", flare)
	materials = on
	for m in materials:
		m.set_shader_parameter("glow_sclera", false)
		m.set_shader_parameter("glow_iris", true)
		m.set_shader_parameter("glow_pupil", false)
	advance(0.0)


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
			return
		above = above.get_parent()


func _process(delta: float) -> void:
	advance(delta)


func advance(delta: float) -> void:
	var before := state
	if unit:
		state = State.OUT if not unit.is_alive() or unit.is_downed() else State.FIGHTING if unit.in_combat() else State.CALM
	_clock += delta
	if state == State.FIGHTING and before != State.FIGHTING:
		_burst_at = _clock + randf() * OPENING
	_show(_level())


func _level() -> float:
	match state:
		State.OUT:
			return 0.0
		State.CALM:
			return calm
	var frame := floori((_clock - _burst_at) * FRAMES + 0.001)
	if frame >= BURST.size():
		_burst_at = _clock + randf_range(REST.x, REST.y)
	return lerpf(fight, flare, BURST[frame]) if frame >= 0 and frame < BURST.size() else fight


func _show(level: float) -> void:
	if level == _shown:
		return
	_shown = level
	for m in materials:
		m.set_shader_parameter("glow", level)
