class_name WakeUpMark
extends Marker3D
## Where a new game opens: on the bed's side the player gets off by. The
## bed and pillow say where the body lies (head at the pillow end). When a character fresh from creation arrives in this area, plays
## WakeUpScene once on the leader. A fresh arrival is told by
## PartyManager.pending_leader still being set: the floor's own _ready (which
## runs after its children's) is what consumes it into the party.

const SCENE := preload("res://world/shelter/wake_up_scene.tscn")
const FLAG := &"shelter.woke_up"

## The bed: a block whose origin is its centre and `size` its extent, or a
## CollisionShape3D holding a box.
@export var bed_path: NodePath = ^"../Bed"
## Which end the head goes.
@export var pillow_path: NodePath = ^"../Pillow"


func _ready() -> void:
	if PartyManager.pending_leader == null or FlagManager.has_flag(FLAG):
		return
	await get_tree().process_frame
	var leader: Unit = PartyManager.leader
	var bed := get_node_or_null(bed_path) as Node3D
	var pillow := get_node_or_null(pillow_path) as Node3D
	if not is_instance_valid(leader) or bed == null or pillow == null:
		return
	FlagManager.set_flag(FLAG)
	CinematicDirector.play(SCENE, null, {
		"side": global_position, "bed": bed.global_transform, "bed_size": (bed.shape as BoxShape3D).size if bed is CollisionShape3D else bed.get("size"),
		"pillow": pillow.global_position, "unit": leader})
