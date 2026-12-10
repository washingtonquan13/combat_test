class_name Owned
extends Node
## Drop this under a prop (a crate, a chest, a door, a movable prop) or a
## unit (its body once dead) to say whose it is. BG3's model: every owned
## thing has one owner, a character; a group's things are owned by one of
## its people. The owner is named by persistent_id, so it survives a save
## and finds the same person after one.
##
## An item lying on its own (GroundItem) carries its owner on the item
## itself (ItemInstance.owner_id), and an owned container hands its owner
## to whatever spills out of it. owner_of() answers for all of them.
##
## Taking, opening, moving or breaking a thing whose owner is not in the
## party is a crime (CrimeManager). Alt shows such things red
## (InteractableHighlight) and the cursor turns to a red hand over them
## (GroundClickTarget).
##
## Saved through the prop's persistent_id like a Lock is: WorldManager
## records every direct child that has save_state(), keyed by name.

## The owner's persistent_id. Empty: nobody's.
@export var owner_id: StringName = &""


static func find_on(node: Node) -> Owned:
	if node == null:
		return null
	for child in node.get_children():
		if child is Owned:
			return child
	return null


## Whose `node` is: its Owned child's owner, or a ground item's own. Empty
## when it is nobody's.
static func owner_of(node: Node) -> StringName:
	if node == null:
		return &""
	var item: Variant = node.get("instance")
	if item is ItemInstance:
		return (item as ItemInstance).owner_id
	var owned := find_on(node)
	return owned.owner_id if owned else &""


## Gives `node` to `id` (empty: to nobody), adding the component if needed.
static func set_owner_of(node: Node, id: StringName) -> void:
	var item: Variant = node.get("instance")
	if item is ItemInstance:
		(item as ItemInstance).owner_id = id
		return
	var owned := find_on(node)
	if owned == null:
		if id == &"":
			return
		owned = Owned.new()
		owned.name = "Owned"
		node.add_child(owned)
	owned.owner_id = id


## Whether laying hands on `node` is a crime for the party: it has an
## owner and the owner is not one of them.
static func forbidden(node: Node) -> bool:
	# A living unit's Owned names whose its body will be, not the unit.
	if node is Unit:
		return false
	var id := owner_of(node)
	return id != &"" and not is_party_id(id)


## Whether `id` names someone in the party, embodied or travelling.
static func is_party_id(id: StringName) -> bool:
	if id == &"":
		return false
	for member in PartyManager.everyone():
		if member is Unit and (member as Unit).persistent_id == id:
			return true
		if member is Character and StringName((member as Character).body_state.get("id", &"")) == id:
			return true
	return false


## The living owner named `id` in tree, or null when they are not here.
static func unit_with_id(tree: SceneTree, id: StringName) -> Unit:
	if id == &"":
		return null
	for unit in UnitQuery.all_units(tree):
		if unit.persistent_id == id:
			return unit
	return null


func save_state() -> Dictionary:
	return {"owner": owner_id}


func load_state(state: Dictionary) -> void:
	owner_id = StringName(state.get("owner", owner_id))
