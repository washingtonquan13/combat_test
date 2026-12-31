extends GameArea
## One floor of the underground shelter, where a new game begins. The
## shelter is eleven areas, one per floor: Floor 1 at the top (its stairs
## up lead out to the overworld) down to B10, ids `shelter` and
## `shelter_b1`..`shelter_b10` (data/areas/). Each floor has stairs and an
## elevator.
##
## shelter_floor.tscn is the blank floor every floor inherits: a
## box with walls, a Ceiling, the elevator and a FloorSign. Each floor's
## own scene adds its StairsUp and StairsDown, each with an AreaExit to the
## floor above or below (B10 has no stairs down). The exits are authored in
## the floor scenes, not set here, because WorldManager finds a landing by
## the back-link before the area enters the tree. The elevator offers every
## other floor (ElevatorInteraction) and lands at its ElevatorArrival.
##
## Floor 1 (the way out), B5 (school, clinic), B6 (dining hall) and B7 (homes) are not among these:
## they are built from the shelter kit (world/shelter/kit/,
## docs/systems/shelter_kit.md) and share only this script and the node
## names above. Walls and ceilings are in
## WallCutaway.GROUP, so whatever hides the party fades from any yaw.


func _ready() -> void:
	StartingParty.bootstrap(self, $PartySpawnPoint)
