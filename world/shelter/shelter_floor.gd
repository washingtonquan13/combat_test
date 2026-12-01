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
## B7, the residential floor, overrides the box to be wider and puts two
## rows of rooms either side of a corridor: four two-bedroom family homes
## (shelter_family_unit.tscn), the player's ShelterRoom with a
## PersonalComputer (room_pc.tscn), B7-05 east of it with a locked one
## (neighbour_pc.tscn), and the stairs inside a ShelterStairwell behind a
## door (interaction.md). Every wall stands full height in
## WallCutaway.GROUP, and so does the ceiling, so whatever hides the party
## fades from any yaw.


func _ready() -> void:
	StartingParty.bootstrap(self, $PartySpawnPoint)
