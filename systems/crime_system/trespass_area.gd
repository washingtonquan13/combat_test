class_name TrespassArea
extends Node3D
## A place the party is not allowed (BG3's restricted areas): a box of
## `size` centred on this node, belonging to `owner_id`. A party member
## inside whom the owner's people see (CrimeManager.witnesses_of: the
## same sight, Stealth and "who cares" rules as a crime) is warned off
## once (bark "trespass"); still inside and seen GRACE_ROUNDS rounds
## later, the witness attacks (CrimeManager.fight). Leaving forgets the
## warning. Nothing is saved: a load starts it over. docs/systems/crime.md.

## Rounds after the warning before they attack (BG3 gives a few seconds).
const GRACE_ROUNDS: int = 2
## How often the area looks for trespassers.
const LOOK_SECONDS: float = 0.5

@export var owner_id: StringName = &""
## The box, in this node's own axes, centred on it.
@export var size: Vector3 = Vector3(6.0, 4.0, 6.0)

## Party member -> seconds since they were warned, while inside.
var _warned: Dictionary = {}
var _look: float = 0.0


func _physics_process(delta: float) -> void:
	if owner_id == &"" or Owned.is_party_id(owner_id):
		return
	for unit in _warned.keys():
		_warned[unit] += delta
	_look += delta
	if _look < LOOK_SECONDS:
		return
	_look = 0.0
	look()


## One look over the party: warns the newly seen, attacks the stayers,
## forgets those who left.
func look() -> void:
	for unit in _warned.keys():
		if not is_instance_valid(unit) or not unit.is_alive() or not contains(unit.global_position):
			_warned.erase(unit)
	for unit in PartyManager.everyone():
		if not (unit is Unit) or not unit.is_alive() or not unit.is_inside_tree():
			continue
		if unit.get_world_3d() != get_world_3d() or unit.in_combat():
			continue
		if not contains(unit.global_position):
			continue
		var seen: Array[Unit] = CrimeManager.witnesses_of(unit, owner_id)
		if seen.is_empty():
			continue
		var witness: Unit = seen[0]
		if not _warned.has(unit):
			_warned[unit] = 0.0
			Barks.say(witness, &"trespass")
			DetectionManager.notices(witness, unit)
			SystemLog.print("%s warns %s off: they shouldn't be here." % [LogFormat.unit_name(witness), LogFormat.unit_name(unit)])
		elif _warned[unit] >= GRACE_ROUNDS * RoundClock.ROUND_SECONDS:
			_warned.erase(unit)
			SystemLog.print("[b]%s told %s to leave.[/b]" % [LogFormat.unit_name(witness), LogFormat.unit_name(unit)])
			CrimeManager.fight(witness, unit)
			return


func contains(point: Vector3) -> bool:
	var local: Vector3 = global_transform.affine_inverse() * point
	return absf(local.x) <= size.x * 0.5 and absf(local.y) <= size.y * 0.5 and absf(local.z) <= size.z * 0.5


## The party member was warned here and is still inside.
func has_warned(unit: Unit) -> bool:
	return _warned.has(unit)
