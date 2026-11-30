class_name Camp
extends BattleField
## Where the party makes camp away from an inn (Rest.make_camp). Arriving
## takes no rest: the night is slept at a bedroll (a Bed, right-click
## Sleep; Rest.sleep). If the camp was found (Rest.CAMP_FLAG's "ambush",
## rolled by the world it was made from), the fight comes in that night
## (ambush_now) and walks in from the treeline at the EnemySpawns markers.
## Won, the party stays: R breaks camp (Rest.break_camp). Owned by the
## rest system (see docs/systems/rest.md); the fight itself is
## BattleField's.

## Seconds between the night's end and the ambush walking in.
@export var ambush_delay: float = 1.5


func _on_world_focused(world: Node) -> void:
	if world == self and _encounter == null:
		_arrive.call_deferred()


func _arrive() -> void:
	# A fight already pending here is a Retry, or a save made mid-ambush.
	if not OverworldEncounters.pending().is_empty():
		_start_pending()
		return
	if Rest.camp().get("rested", false):
		SystemLog.print("The night is spent. Press R to break camp.")
	else:
		SystemLog.print("Right-click a bedroll and Sleep to turn in for the night, or press R to break camp.")


## The camp's ambush comes in, the night slept (Rest.sleep). Pending from
## here on, so a save or a Retry comes back to the fight.
func ambush_now(ambush: Dictionary) -> void:
	FlagManager.set_flag(OverworldEncounters.PENDING_FLAG, ambush)
	SystemLog.print("Something moves at the edge of the firelight.")
	await get_tree().create_timer(ambush_delay).timeout
	if is_inside_tree() and WorldManager.current_world() == self and _encounter == null:
		if not _start_pending():
			FlagManager.clear_flag(OverworldEncounters.PENDING_FLAG)


func _won() -> void:
	if Rest.camp().get("rested", false):
		SystemLog.print("The camp is quiet again. Press R to break camp.")
	else:
		SystemLog.print("The camp is quiet again. Turn in at a bedroll, or press R to break camp.")
