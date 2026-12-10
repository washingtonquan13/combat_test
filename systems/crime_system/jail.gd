class_name Jail
extends Node3D
## Where the owners in `owner_ids` send those their guards catch (BG3's
## prison, kept simple). Caught by one of `guard_ids`, or by anyone the
## guards back, the party member can come quietly (crime.dlg "arrested",
## CrimeManager.arrest): behind a fade to black they are put in the Cell,
## what the party holds stolen from those owners goes into the
## EvidenceChest (locked, owned by the first guard: taking it back is
## theft), the cell door (JailDoor) locks, and the owners' warnings and
## searches are forgotten. After SENTENCE_ROUNDS rounds the door unlocks
## and swings open. Picking its lock gets them out sooner, at no cost.
## Nothing here is saved: a load mid-sentence finds the door open.
## docs/systems/crime.md.

const GROUP := &"jails"
## Rounds served (6 s each, RoundClock.ROUND_SECONDS). A placeholder.
const SENTENCE_ROUNDS: int = 10
## How far a guard comes from to deal with a crime they didn't see.
const GUARD_REACH: float = 40.0

## Whose crimes this jail punishes.
@export var owner_ids: Array[StringName] = []
## The units (persistent_id) who keep order for those owners.
@export var guard_ids: Array[StringName] = []

@onready var cell: Marker3D = $Cell
@onready var door: JailDoor = $CellDoor
@onready var evidence: Node = $EvidenceChest

## The one serving a sentence here, and the seconds left.
var prisoner: Unit
var _left: float = 0.0


func _init() -> void:
	add_to_group(GROUP)


## The jail that punishes crimes against owner_id in `near`'s world.
static func for_owner(near: Node, owner_id: StringName) -> Jail:
	if owner_id == &"" or not near.is_inside_tree():
		return null
	for jail in near.get_tree().get_nodes_in_group(GROUP):
		if jail is Jail and owner_id in jail.owner_ids and jail.get_world_3d() == near.get_world_3d():
			return jail
	return null


func is_guard(unit: Unit) -> bool:
	return is_instance_valid(unit) and unit.persistent_id in guard_ids


## The nearest guard free to come to `point` (alive, not fighting, not
## talking), or null.
func guard_near(point: Vector3) -> Unit:
	var best: Unit
	var best_d: float = GUARD_REACH
	for id in guard_ids:
		var guard: Unit = Owned.unit_with_id(get_tree(), id)
		if not is_instance_valid(guard) or not guard.is_alive() or guard.in_combat():
			continue
		var d: float = guard.global_position.distance_to(point)
		if d <= best_d:
			best = guard
			best_d = d
	return best


## Takes `criminal` in, behind a fade to black. False if it can't now.
func imprison(criminal: Unit) -> bool:
	if not is_instance_valid(criminal) or not criminal.is_alive() or is_instance_valid(prisoner):
		return false
	var done: Variant = await WorldManager.behind_black(_lock_up.bind(criminal))
	if done == null:  # Already behind black (a journey): do it plainly.
		_lock_up(criminal)
	return true


## The arrest itself, the screen black: no fade, for tests.
func _lock_up(criminal: Unit) -> bool:
	criminal.stop_moving()
	_put(criminal, cell)
	var chest := StashComponent.find_on(evidence)
	for item in PartyManager.inventory.items():
		if item is ItemInstance and item.stolen_from in owner_ids:
			PartyManager.inventory.remove(item)
			if chest:
				chest.put(item)
	for id in owner_ids:
		CrimeManager.forgive(id)
	door.shut_and_lock()
	prisoner = criminal
	_left = SENTENCE_ROUNDS * RoundClock.ROUND_SECONDS
	SystemLog.print("[b]%s is locked up for %d rounds.[/b] What they stole is kept as evidence." % [
			LogFormat.unit_name(criminal), SENTENCE_ROUNDS])
	return true


func _physics_process(delta: float) -> void:
	if not is_instance_valid(prisoner):
		return
	if not prisoner.is_alive() or door.is_open:
		prisoner = null  # Dead, or out (picked the lock).
		return
	_left -= delta
	if _left <= 0.0:
		serve_out()


## The sentence is over: the door opens.
func serve_out() -> void:
	if not is_instance_valid(prisoner):
		return
	SystemLog.print("%s has served their time. The cell door swings open." % LogFormat.unit_name(prisoner))
	prisoner = null
	door.open()


func seconds_left() -> float:
	return _left if is_instance_valid(prisoner) else 0.0


func _put(unit: Unit, at: Node3D) -> void:
	unit.global_position = at.global_position
	var found: Dictionary = NavigationGrid.nearest_valid_point(get_tree(), at.global_position,
			unit.radius + unit.avoidance_margin, false, unit)
	if found.found:
		unit.global_position = found.point
