class_name ShovePropsEffect
extends AbilityEffect
## Throws back every movable prop the ability's area reaches: a blast
## sends crates and barrels tumbling (a fireball, an oil barrel going up).
## How far each goes is the prop's own answer (MovableProp.shove_from):
## lighter and nearer the middle goes further. Units are left alone.
## Wants an AreaTargeting; put it after the damage, so what the blast
## broke is gone before the rest is thrown.


func apply(attacker: Unit, target, ability: Ability, _is_critical: bool) -> Dictionary:
	if not target is Vector3 or not is_instance_valid(attacker):
		return {}
	return apply_from(attacker, target, ability)


func apply_from(source: Node3D, point: Vector3, ability: Ability) -> Dictionary:
	var area := ability.targeting as AreaTargeting
	if area == null or source == null or not source.is_inside_tree():
		return {}
	var context: WorldContext = WorldManager.context_for(source)
	var at: int = Space.of_point(point, source)
	var shoved: Array[MovableProp] = []
	for node in source.get_tree().get_nodes_in_group(MovableProp.GROUP):
		var prop := node as MovableProp
		if prop == null or prop == source or prop == source.get_parent():
			continue
		if not prop.is_inside_tree() or prop.is_queued_for_deletion() or WorldManager.context_for(prop) != context:
			continue
		if prop.grid_aabb().get_center().distance_to(point) > area.radius:
			continue
		if Space.pieces(point, at, prop.grid_aabb().get_center(), Space.of(prop))[-1][2] != Space.of(prop):
			continue
		prop.shove_from(point, area.radius)
		shoved.append(prop)
	return {"shoved": shoved}


func can_apply_from() -> bool:
	return true


func describe() -> String:
	return "Throws back movable props"
