class_name PullLeverInteraction
extends InteractionOption
## Right-click "Pull" on a prop carrying a Lever that hasn't been pulled.


func is_available(_actor: Unit, target) -> bool:
	var lever := Lever.find_on(target as Node) if target is Node else null
	return lever != null and not lever.pulled


func execute(actor: Unit, target) -> void:
	var lever := Lever.find_on(target as Node)
	if lever:
		lever.pull(actor)
