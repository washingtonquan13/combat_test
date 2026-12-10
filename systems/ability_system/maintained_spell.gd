class_name MaintainedSpell
extends RefCounted
## One spell someone is paying upkeep for: a maintained status on a unit
## (StatusEffect.upkeep, an FpDrainBehavior), or a maintained cloud on
## the ground (Surface.upkeep). Read off the live statuses and clouds
## each time it is asked for and never kept, so it cannot drift from
## them: the portrait strips (ui/maintained_strip.gd) build their icons
## from of_unit() and throw them away again.
##
## Ending one is free and takes no action, in or out of a fight, on or off
## the payer's turn: it goes the way the caster running out of FP does
## (Unit.remove_status, SurfaceManager.end_maintained), so a flier still
## comes down and takes the fall.

## The status, and the unit it is on; or the cloud.
var status: ActiveStatus
var holder: Unit
var patch: CloudPatch
## Who pays for it: the caster, or the holder of a status the rules put
## on with no caster (FpDrainBehavior). Null once they are gone.
var payer: Unit


## What unit's portrait shows: the maintained statuses on unit, then
## what unit pays for on others, then the clouds unit keeps up. A spell
## unit cast on itself is there once.
static func of_unit(unit: Unit) -> Array[MaintainedSpell]:
	var out: Array[MaintainedSpell] = []
	if not is_instance_valid(unit) or not unit.is_inside_tree():
		return out
	for active in unit.maintained_statuses():
		out.append(_of_status(unit, active))
	for other in UnitQuery.all_units(unit.get_tree()):
		if other == unit:
			continue
		for active in other.maintained_statuses():
			if active.cast and active.find_caster(other) == unit:
				out.append(_of_status(other, active))
	for cloud in SurfaceManager.maintained_by(unit):
		var spell := MaintainedSpell.new()
		spell.patch = cloud
		spell.payer = unit
		out.append(spell)
	return out


static func _of_status(holder: Unit, active: ActiveStatus) -> MaintainedSpell:
	var spell := MaintainedSpell.new()
	spell.status = active
	spell.holder = holder
	spell.payer = active.find_caster(holder) if active.cast else holder
	return spell


func spell_name() -> String:
	return status.effect.status_name if status else patch.surface.surface_name


func icon() -> Texture2D:
	return status.effect.icon if status else patch.surface.icon


func upkeep() -> FpDrainBehavior:
	return status.effect.upkeep() if status else patch.surface.upkeep


## Whether it is still up: a status still on its holder, a cloud still
## holding cubes.
func is_live() -> bool:
	if status:
		return is_instance_valid(holder) and holder.maintained_statuses().has(status)
	return patch.maintained() and not patch.cells.is_empty()


## The player may end it when they command whoever pays for it: one of
## the party, whoever it is on. Not Unit.is_commandable, which is false
## off the payer's turn in a fight, and ending one is never bound to a
## turn.
func can_end() -> bool:
	return is_instance_valid(payer) and payer.is_alive() and payer.is_player_controlled()


## Ends it, as its caster no longer paying would.
func end() -> void:
	if not is_live():
		return
	SystemLog.print("%s ends %s." % [LogFormat.unit_name(payer), spell_name()])
	if status:
		holder.remove_status(status.effect)
	else:
		SurfaceManager.end_maintained(patch)


## The tooltip: what it is, on whom or by whom, and what it costs.
func describe(seen_from: Unit) -> String:
	var lines: PackedStringArray = [spell_name()]
	if status and holder != seen_from:
		lines.append("On %s" % holder.get_display_name())
	elif is_instance_valid(payer) and payer != seen_from:
		lines.append("Cast by %s" % payer.get_display_name())
	lines.append(upkeep().describe())
	if can_end():
		lines.append("Right-click to end")
	return "\n".join(lines)
