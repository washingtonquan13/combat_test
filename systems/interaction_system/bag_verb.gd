class_name BagVerb
extends InteractionOption
## Base for a verb on an item in the bag: the right-click menu there
## (ContextMenu) is put together from verbs the same way a thing's menu
## in the world is (Item.get_interactions). The target is the Item
## widget; the actor is the shown member's body, null on the overworld,
## where members have none.
##
## A verb that works on an item wherever it is (Read, Throw) is the
## world's own verb and not one of these: it takes either target.


## The item a verb is run on, in the bag (an Item widget) or lying in
## the world (a GroundItem); null for anything else.
static func instance_of(target) -> ItemInstance:
	if not (target is Item or target is GroundItem) or not is_instance_valid(target) \
			or target.is_queued_for_deletion():
		return null
	var instance: ItemInstance = target.instance
	return instance if instance != null and instance.definition != null else null


## The character sheet the bag is open in.
static func sheet() -> PartyOverview:
	return (Engine.get_main_loop() as SceneTree).get_first_node_in_group("party_overview") as PartyOverview


## The member the sheet is showing: whose bag menu this is.
static func member() -> Character:
	var open: PartyOverview = sheet()
	return open._shown if open else null


## That member's body; null on the overworld.
static func user() -> Unit:
	var shown: Character = member()
	return shown.body if shown else null


func springs_traps() -> bool:
	return false
