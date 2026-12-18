class_name AbilityRunner
extends RefCounted
## Runs an authored Ability at a point with nobody casting it: a trap going
## off, an oil barrel's blast. One road for all of them, so what such a
## thing does is authored as an Ability (its targeting, effects, element,
## cast_vfx, cast_sfx) and nowhere else.
##
## run_at does what the ability does; play shows and sounds it. They are
## two calls because a trap has its own look (Trap.vfx) and its ability's
## cast_vfx is the look of a unit casting it.
##
## Only effects that need no caster run (AbilityEffect.can_apply_from),
## each through apply_from: nobody rolls to hit, nobody defends, and it
## picks no sides - everyone in the area is caught.
##
## Blame: `by` is who set it off (null when nobody can be named - a trap's
## own chain, burning ground). It is not the caster; it changes none of
## the numbers. What it does:
## - a harmful ability that catches a unit of another faction is `by`'s
##   hostile act on it (Unit.hostile_act_on), as an attack would be;
## - a fire ability lights the fuse of every explosive prop it reaches
##   (Breakable.light_fuse) in `by`'s name, so a row of barrels is all
##   the act of whoever set off the first.
##
## The ground: an area ability of an element touches what lies in its
## radius (SurfaceManager.touch) as a unit's would (UnitCombat._touch_ground)
## - a Hydrosphere's frost wave freezes the water round it - unless it lays
## a surface of that element itself (lays_own_element: the barrel's fire).

## Runs `ability` at `point`. `source` is the thing it comes from, in the
## tree: its world is the one reached, and it is not caught itself.
## `label` names it in the log ("Spike trap hits ..."); empty logs nothing.
## Returns each effect's result, in the ability's order ({} for one that
## could not run).
static func run_at(ability: Ability, source: Node3D, point: Vector3, by: Unit = null, label: String = "") -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	if ability == null or source == null or not source.is_inside_tree():
		return results
	if not is_instance_valid(by):
		by = null
	var area := ability.targeting as AreaTargeting
	if by and area and harms(ability):
		for unit in area.units_around(source, point):
			if unit != by and unit.faction != by.faction:
				by.hostile_act_on(unit)
	if area and ability.element == Surface.Element.FIRE:
		for prop in area.breakables_around(source, point):
			if prop != source and prop.explosion:
				prop.light_fuse(by)
	for effect in ability.effects:
		if effect == null or not effect.can_apply_from():
			results.append({})
			continue
		var result: Dictionary = effect.apply_from(source, point, ability)
		results.append(result)
		if label.is_empty():
			continue
		for entry in result.get("affected", []):
			if is_instance_valid(entry.unit) and entry.has("damage"):
				SystemLog.print("%s hits %s for %d." % [label, LogFormat.unit_name(entry.unit), entry.damage])
	if area and ability.element != Surface.Element.NONE and not lays_own_element(ability) \
			and source.is_inside_tree():
		SurfaceManager.touch(ability.element, ability, null, point, source)
	return results


## Whether ability lays a surface of its own element - directly, or as
## what its surface leaves behind (Wall of Fire's wall lays fire under
## it) - whose landing already reacts with the ground, so touching it
## again would be twice.
static func lays_own_element(ability: Ability) -> bool:
	for effect in ability.effects:
		if effect is SpawnSurfaceEffect:
			var surface: Surface = effect.surface
			while surface:
				if surface.element == ability.element:
					return true
				surface = surface.leaves_behind
	return false


## Whether `ability` hurts who it catches: the test for a hostile act.
static func harms(ability: Ability) -> bool:
	for effect in ability.effects:
		if effect and (effect is AreaDamageEffect or effect.harms()):
			return true
	return false


## The ability's own look and sound, at `point`, with nobody casting it.
## Not awaited. For an ability whose cast_vfx happens where it lands (a
## burst); a projectile step has nowhere to fly from.
static func play(ability: Ability, source: Node3D, point: Vector3) -> void:
	if ability.cast_sfx:
		ability.cast_sfx.play(source.get_parent(), point)
	if ability.cast_vfx:
		ability.cast_vfx.play(source, point, point, ability, null)
