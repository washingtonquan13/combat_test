class_name InteractionOption
extends Resource
## Base for one composable right-click verb ("Attack", "Examine", "Open",
## ...). Same discipline as this project's AbilityTargeting/AbilityEffect/
## PrerequisiteRule: the data (a subclass's own @export fields) and the
## logic that interprets it live together on the same resource, instead of
## a data resource with the evaluation logic living somewhere else.
##
## Composed onto anything interactable via that node's own `interactions:
## Array[InteractionOption]` export (see Unit.interactions,
## InteractableProp.interactions) — reused as-is across every instance
## that wants the same verb, same convention as Unit.abilities.
##
## Not every subclass needs both target's actual type checked the same
## way — target's real type depends on what interactable it came from
## (a Unit for AttackInteraction, potentially any Node for a generic verb
## like ExamineInteraction) — same "callers already filtered the obvious
## stuff" contract AbilityTargeting.is_valid_target documents.

@export var label: String
@export var icon: Texture2D
## How close (metres, body to body) the actor has to be for this verb to
## run. Picked from further away, out of combat, the actor walks into it
## first (see InteractionApproach). 0: from anywhere.
@export var reach: float = 0.0
## Whether a plain left click on the thing runs this verb (IdleIntent, a
## click on its Alt label). The one place that is decided: see on_click_of.
@export var on_click: bool = false


## THE verb a plain left click on `target` runs for `actor`: the first of
## its verbs, as its menu would list them now, that is marked on_click.
## Null: a left click does nothing to it (its menu is on right click).
static func on_click_of(target, actor: Unit) -> InteractionOption:
	if actor == null or not (target is Object) or not is_instance_valid(target) \
			or not target.has_method(&"get_interactions"):
		return null
	for option in target.get_interactions(actor):
		if option.on_click:
			return option
	return null


## The verbs of `options` that apply to `target` for `actor` right now,
## in order, each once: the one way a thing's menu is put together
## (every get_interactions).
static func available(options: Array, actor: Unit, target) -> Array[InteractionOption]:
	var result: Array[InteractionOption] = []
	for option: InteractionOption in options:
		if option != null and not result.has(option) and option.is_available(actor, target):
			result.append(option)
	return result


## Whether this verb should appear in actor's context menu for target
## right now. Called fresh every time the menu opens (see
## InteractionMenu.open_for) — never cached, so it can't go stale between
## two clicks (hostility, HP, distance, whatever a subclass cares about
## may have changed in between).
func is_available(_actor: Unit, _target) -> bool:
	push_error("%s doesn't implement is_available() yet" % get_script().resource_path)
	return false


## Why the verb is shown but can't be run right now, for a menu that
## greys it with the reason (the bag's, ContextMenu); "" when it can.
func refusal(_actor: Unit, _target) -> String:
	return ""


## What the menu calls the verb for this target: `label`, unless it
## changes with the target (Pin to hotbar / Unpin).
func label_for(_actor: Unit, _target) -> String:
	return label


## Whether actor stands close enough to target to run this verb: the gap
## between their bodies against a unit (Unit.edge_distance_to), the gap
## from the actor's body to the thing's origin otherwise. One in another
## space (a pit) is reached only through the mouth (Space.hand_to).
func in_reach(actor: Unit, target) -> bool:
	if reach <= 0.0:
		return true
	if target is Unit:
		return actor.edge_distance_to(target) <= reach and Space.hand_to(actor, target, reach)
	if target is Node3D:
		var gap: Vector3 = (target as Node3D).global_position - actor.global_position
		return Vector2(gap.x, gap.z).length() - actor.radius <= reach and Space.hand_to(actor, target, reach)
	return true


## Whether running this verb on a prop sets off an ON_USE trap on it
## (Trap.sprung_by_use): opening, pulling, picking a lock do. Looking at
## it, or disarming the trap, don't.
func springs_traps() -> bool:
	return true


## Runs the verb once the player picks it from the menu, in reach (see
## InteractionApproach.run, the way it is called).
func execute(_actor: Unit, _target) -> void:
	push_error("%s doesn't implement execute() yet" % get_script().resource_path)
