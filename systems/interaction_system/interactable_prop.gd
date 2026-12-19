class_name InteractableProp
extends StaticBody3D
## Minimal non-Unit interactable — proves get_interactions() works for
## something that isn't a Unit before any real content (a chest, a door)
## gets built on top of it. No inventory/loot wiring yet, deliberately —
## see interactions below, which just carries Examine for now.
##
## Scene setup: a StaticBody3D with a CollisionShape3D (any shape) and
## your own mesh — same physics layer as everything else in this project
## (Unit and GroundClickTarget both run on Godot's plain default
## layer/mask; there's no separate "interactable" layer to opt into, see
## ClickRouter.resolve_cursor()).

## Right-click verbs this prop can ever offer — same authored/reusable
## .tres list convention as Unit.interactions.
@export var interactions: Array[InteractionOption] = []

## Stable authored identity for area persistence — see AreaState. Empty
## means "not persistent" (the correct default for ordinary scenery);
## set this on anything WorldManager's reconciliation pass needs to be
## able to remove or restore state on (a lootable chest, a future door).
@export var persistent_id: StringName = &""

## Sight looks past it (SightTags.mark_see_through): an enemy's eye and
## the sneak cones see over a chest, while shots and movement still stop
## at it. BG3: chests and crates never block sight. A subclass with its
## own _ready (MovableProp) tags itself.
@export var see_through: bool = false


func _init() -> void:
	add_to_group(InteractableHighlight.GROUP)


func _ready() -> void:
	if see_through:
		SightTags.mark_see_through(self)


## Whether ground surfaces and clouds treat it as part of the level:
## false for a prop (a barrel, a table, a bed), which a fire, a spill or
## fog lies under and around as if it weren't there, and true for a door,
## which stands in a wall (JailDoor). See SurfaceManager.ignored_props.
func blocks_surfaces() -> bool:
	return false


## Identical in shape to Unit.get_interactions() — deliberately duplicated
## rather than shared, see interaction_option.gd's own header for why two
## call sites isn't worth abstracting yet.
## A prop under a Hidden the party hasn't found offers nothing.
func get_interactions(actor: Unit) -> Array[InteractionOption]:
	var result: Array[InteractionOption] = []
	if Hidden.conceals(self):
		return result
	for option in interactions:
		if option.is_available(actor, self):
			result.append(option)
	return result
