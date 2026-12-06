class_name ActiveStatus
extends RefCounted
## Runtime instance of a StatusEffect currently applied to a unit — NOT
## a Resource. A Resource is shared, reusable DATA (the StatusEffect
## itself, e.g. "Bleeding" as a concept, same object potentially applied
## to many units); this is per-application instance state (THIS unit's
## Bleeding specifically, with THIS many turns left, stacked THIS many
## times) and has no business being shared or saved as an asset.

var effect: StatusEffect
var turns_remaining: int
var stacks: int = 1
## A stopped timer never runs down — Downed, whose own rolls decide
## how it ends (DeathRollsBehavior).
var stopped: bool = false
## Part of what the unit is, not something happening to it (see
## StatusManager.add_permanent): hidden, unannounced, never saved, never
## runs out.
var permanent: bool = false
## Counts a behavior keeps for this one application — Downed's marks
## toward stable and toward death.
var tally: Dictionary = {}
## Who put it on (the caster of the spell that gave it), or null for one
## the rules put on. A maintained status (FpDrainBehavior) bills them.
## Saved by its node path (caster_path), found again on first use.
var caster: Unit
var caster_path: NodePath
## Whether someone put it on, even once they are gone.
var cast: bool = false


## The caster, found again from its saved path after a load if need be;
## null once it is gone.
func find_caster(from: Node) -> Unit:
	if not is_instance_valid(caster):
		caster = null
		if not caster_path.is_empty() and from.is_inside_tree():
			caster = from.get_tree().root.get_node_or_null(caster_path) as Unit
			caster_path = NodePath()
	return caster


func _init(p_effect: StatusEffect, p_turns_remaining: int) -> void:
	effect = p_effect
	turns_remaining = p_turns_remaining
