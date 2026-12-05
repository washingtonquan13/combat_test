class_name HiddenBehavior
extends StatusBehavior
## What makes Hidden hidden (BG3's Hidden, from the Hide action, see
## HideEffect): the unit sneaks, and it stays Hidden only while it does.
## No timer: the countdown stops the moment it goes on, as Downed's does,
## and it comes off by rule, not by turns:
##   - standing up (X, toggle_sneak) takes it off, through sneaking_changed;
##   - an attack or a cast takes it off and stands the unit up
##     (DetectionManager.reveal, from UnitCombat._finish);
##   - a hostile spotting the unit takes it off the same way (the sweep's
##     in-fight check, DetectionManager._check_hidden);
##   - dying takes it off; going Downed takes it off and stands the unit (DetectionManager.reveal):
##     a fallen unit is in the open, to be finished or picked up;
##   - the fight ending takes it off and leaves the unit sneaking.
## A save brings it back sneaking and wired (on_restore).
## While on, no hostile can single the unit out (Unit.is_hidden).
##
## Owned by the detection system (docs/systems/detection.md, "Hide").


func on_apply(unit: Unit, active: ActiveStatus) -> void:
	active.stopped = true
	on_restore(unit, active)


func on_restore(unit: Unit, _active: ActiveStatus) -> void:
	unit.sneaking = true
	if not unit.sneaking_changed.is_connected(_on_sneaking_changed):
		unit.sneaking_changed.connect(_on_sneaking_changed)
	if not unit.downed_changed.is_connected(_on_downed_changed):
		unit.downed_changed.connect(_on_downed_changed)
	if not unit.died.is_connected(_on_died):
		unit.died.connect(_on_died)


## Does not stand the unit up: only the ways that reveal it do.
func on_remove(unit: Unit, _active: ActiveStatus, _voluntary: bool = false) -> void:
	if unit.sneaking_changed.is_connected(_on_sneaking_changed):
		unit.sneaking_changed.disconnect(_on_sneaking_changed)
	if unit.downed_changed.is_connected(_on_downed_changed):
		unit.downed_changed.disconnect(_on_downed_changed)
	if unit.died.is_connected(_on_died):
		unit.died.disconnect(_on_died)


func _on_sneaking_changed(unit: Unit) -> void:
	if not unit.is_sneaking():
		unit.remove_status(DetectionManager.hidden_status())


func _on_downed_changed(unit: Unit) -> void:
	if unit.is_downed():
		DetectionManager.reveal(unit)


## Killed outright, never Downed: the corpse is no one's hidden.
func _on_died(unit: Unit) -> void:
	unit.remove_status(DetectionManager.hidden_status())


func describe() -> String:
	return "Hidden: hostiles can't target you; attacking or casting reveals you"
