class_name SummonObjectEffect
extends AbilityEffect
## Puts a summoned OBJECT down at a ground point: a thing with HP anyone
## can attack and break (a Breakable prop), that takes no turns and is
## nobody's to command - the Hydrosphere. SummonEffect is its sibling for
## a summoned creature (a Unit).
##
## The scene's root is a Node3D; when it has them, its `caster` and
## `upkeep_status` are set before it enters the tree, and its dismiss()
## ends it (its own look of going away, then freed).
##
## Maintained (statuses.md, Maintenance): `maintained_by` goes on the
## CASTER, cast by themselves, so it is on their portrait strip and billed
## through the one FpDrainBehavior path (MaintainedSpell). Its
## EndSummonedObjectBehavior dismisses the object when it comes off - ended
## from the portrait, the caster out of FP or Downed at their turn start.
## The object breaking takes the status off (the object's own job).
##
## One per caster: a recast ends the old one first (BG3: one concentration
## spell at a time per spell).

const GROUP: StringName = &"summoned_objects"

@export var scene: PackedScene
@export var maintained_by: StatusEffect


func apply(attacker: Unit, target, _ability: Ability, _is_critical: bool) -> Dictionary:
	if scene == null or not target is Vector3 or attacker == null:
		return {}
	if maintained_by and attacker.has_status(maintained_by):
		attacker.remove_status(maintained_by)
	for old in of_caster(attacker):
		if old.scene_file_path == scene.resource_path and old.has_method("dismiss"):
			old.dismiss()
	var thing: Node3D = scene.instantiate()
	if "caster" in thing:
		thing.caster = attacker
	if "upkeep_status" in thing:
		thing.upkeep_status = maintained_by
	thing.add_to_group(GROUP)
	attacker.get_parent().add_child(thing)
	thing.global_position = target
	Space.enter(thing, Space.of_point(target, attacker))
	if maintained_by:
		attacker.apply_status(maintained_by, attacker)
	SystemLog.print("%s summons %s." % [LogFormat.unit_name(attacker), _name_of(thing)])
	return {"summoned_object": thing}


## The summoned objects caster keeps up, still standing.
static func of_caster(caster: Unit) -> Array[Node3D]:
	var out: Array[Node3D] = []
	if caster == null or not caster.is_inside_tree():
		return out
	for node in caster.get_tree().get_nodes_in_group(GROUP):
		if node is Node3D and "caster" in node and node.caster == caster \
				and not node.is_queued_for_deletion():
			out.append(node)
	return out


static func _name_of(thing: Node) -> String:
	var prop := Breakable.of(thing)
	return prop.display_name if prop else String(thing.name)


func describe() -> String:
	return "Summons an object anyone can attack"
