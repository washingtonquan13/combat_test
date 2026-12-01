class_name ElevatorInteraction
extends InteractionOption
## Right-click "Go to B3" on an elevator: the selected party rides to that
## floor and steps out at its elevator. One .tres per floor
## (data/interactions/elevator/); an elevator carries them all and offers
## every floor but the one it is on.
##
## Not an AreaExit: an exit is found by WorldManager's back-link search,
## and an elevator leads to every floor, so it would be the back-link for
## every trip into a floor, stairs included. It names the landing instead:
## the floor's ElevatorArrival marker (GameArea.get_spawn_point finds it
## inside the elevator's own scene).

## The floor this button takes the party to.
@export var floor_area: StringName = &""

## The marker each elevator scene carries where riders step out.
const ARRIVAL: StringName = &"ElevatorArrival"


func is_available(_actor: Unit, target) -> bool:
	if not (target is Node) or floor_area == &"":
		return false
	var here: AreaDefinition = WorldManager.area_of(target)
	return here == null or here.id != floor_area


func execute(_actor: Unit, _target) -> void:
	# Closed first: WorldManager refuses a trip while the menu is open.
	InteractionMenu.close()
	WorldManager.travel_area.call_deferred(floor_area, ARRIVAL, AreaExit.selected_travellers())
