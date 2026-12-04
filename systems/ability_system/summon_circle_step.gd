class_name SummonCircleStep
extends VfxStep
## Draws a SummonCircle at the target point and waits until it flares,
## so the next step (an ImpactSignalStep) lands the summon on the flare.
## The circle keeps glowing and fades on its own after this step ends.

## Seal file prefix in assets/vfx/summon_seals/.
@export var seal: String = "mars_7"
@export var radius: float = 1.6
@export var tint: Color = Color(1.0, 0.45, 0.12)
@export var flare_time: float = 1.75


func play(context: Node, _from: Vector3, to: Vector3, _ability: Ability = null, _caster: Unit = null) -> void:
	var circle := SummonCircle.new()
	circle.seal = seal
	circle.radius = radius
	circle.tint = tint
	circle.flare_time = flare_time
	circle.draw_time = flare_time * 0.86
	context.add_child(circle)
	circle.global_position = to
	await circle.flared


func describe() -> String:
	return "Summoning circle (%s)" % seal
