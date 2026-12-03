class_name WakeUpMark
extends Marker3D
## Where a new game opens: on the bed's near edge, at the bed top, -Z off the
## bed. When a character fresh from creation arrives in this area, plays
## WakeUpScene once on the leader. A fresh arrival is told by
## PartyManager.pending_leader still being set: the floor's own _ready (which
## runs after its children's) is what consumes it into the party.

const SCENE := preload("res://world/shelter/wake_up_scene.tscn")
const FLAG := &"shelter.woke_up"


func _ready() -> void:
	if PartyManager.pending_leader == null or FlagManager.has_flag(FLAG):
		return
	await get_tree().process_frame
	var leader: Unit = PartyManager.leader
	if not is_instance_valid(leader):
		return
	FlagManager.set_flag(FLAG)
	CinematicDirector.play(SCENE, null, {"mark": global_transform, "unit": leader})
