class_name DoorPanelInteraction
extends InteractionOption
## Right-click "Open" / "Close" on a SlidingDoor's control panel: the actor
## walks up to the panel (reach) and the door starts moving. One .tres per
## verb (open_door.tres, close_door.tres); a panel carries both and shows
## whichever the door can do now, to an actor on its side of the wall.

## True for the verb that opens the door, false for the one that shuts it.
@export var opens: bool = true


func is_available(actor: Unit, target) -> bool:
	var door := door_of(target)
	return door != null and door.is_open != opens and not door.is_moving() 		and faces(actor, target)


func execute(_actor: Unit, target) -> void:
	var door := door_of(target)
	if door:
		door.set_open(opens)


## Whether actor is on the side of the wall the panel faces (its +Z): the
## other side has its own panel, and this one can't be reached through the
## wall.
static func faces(actor: Unit, panel: Node3D) -> bool:
	return (actor.global_position - panel.global_position).dot(panel.global_basis.z) > 0.0


## The door a panel works: the SlidingDoor it is a child of.
static func door_of(target) -> SlidingDoor:
	if target is Node and (target as Node).get_parent() is SlidingDoor:
		return (target as Node).get_parent() as SlidingDoor
	return null
