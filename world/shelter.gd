extends GameArea
## The underground shelter, where a new game begins. Greybox only: the
## player's room (bed, desk, computer as plain blocks) and a doorway out
## to one empty hallway that stands in for the commons. No ceiling yet,
## like the inn, so the camera's under-a-roof pull-in never applies. Every
## wall stands full height and is in WallCutaway.GROUP: whichever walls
## stand between the camera and the party fade, from any yaw.


func _ready() -> void:
	StartingParty.bootstrap(self, $PartySpawnPoint)
