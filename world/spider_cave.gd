extends GameArea
## The spider cave under the quarry's south cliff: a sinkhole. The tunnel
## comes out on a balcony over a deep round chamber, the Well, with daylight
## through its broken roof on a mound of fallen rock. The nest is across it.
## See docs/systems/spider_cave.md.


func _ready() -> void:
	StartingParty.bootstrap(self, $PartySpawnPoint)
