extends Node
## The expression somebody wears while they fight (vitruvian_person.gd `fight_expression`): what their face rests in from the moment the
## eyes of a demon would burn for a fight or a power (eye_glow.gd State) until that is over or they go down. Whatever a conversation or a
## cutscene asks of the face goes first. VitruvianBody makes one for a person who has such an expression.

const Glow := preload("res://systems/unit_system/eye_glow.gd")
## Seconds to put it on, and to let go of it.
const EASE := Vector2(0.35, 0.7)

var expression := &"neutral"
var face: FaceDriver
var unit: Unit


## Runs again when the body changes hands: a dead unit's body goes to its Corpse, and the unit is gone.
func _enter_tree() -> void:
	unit = Glow.whose_body(self) as Unit
	var above := get_parent()
	while above and above is not CharacterModel:
		above = above.get_parent()
	face = (above as CharacterModel).face if above else null


func _process(_delta: float) -> void:
	# The copy of a body (StandIn) takes this along without its expression, and makes its own.
	if not face or expression == &"neutral":
		return
	if unit and Glow.state_of(unit) in [Glow.State.FIGHTING, Glow.State.EXERTING]:
		face.rest_in(expression, EASE.x)
	else:
		face.rest_in(&"neutral", EASE.y)
