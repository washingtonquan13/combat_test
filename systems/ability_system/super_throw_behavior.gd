class_name SuperThrowBehavior
extends StatusBehavior
## Throws go further. Distance only: a throw deals what the thrower's
## strength makes it, however far it goes.

## How many times over one level multiplies a throw. Each level multiplies
## again: 2, 4, 8.
@export var distance_multiplier: float = 2.0


func at_level(level: int) -> StatusBehavior:
	if level == 1:
		return self
	var scaled: SuperThrowBehavior = duplicate()
	scaled.distance_multiplier = pow(distance_multiplier, level)
	return scaled


func throw_distance_multiplier() -> float:
	return distance_multiplier


func describe() -> String:
	return "Throw x%s" % String.num(distance_multiplier)
