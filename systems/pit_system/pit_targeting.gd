class_name PitTargeting
extends AreaTargeting
## Aims a Pit: an area on ground that can be opened (Pit.fits). Everyone on
## the mouth is caught, whatever their side.


func check(attacker: Unit, target) -> Reach:
	var reach := super(attacker, target)
	if reach == Reach.OK and not Pit.fits(attacker, target):
		return Reach.INVALID
	return reach


func units_caught(attacker: Unit, target, _affects_hostiles: bool, _affects_allies: bool) -> Array[Unit]:
	return Pit.over(attacker, target) if target is Vector3 else [] as Array[Unit]


func breakables_caught(_attacker: Unit, _target) -> Array[Breakable]:
	return [] as Array[Breakable]
