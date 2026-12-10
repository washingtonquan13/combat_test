extends Node
## Autoload "CrimeManager". The party laying hands on what belongs to
## someone outside it (Owned) is a crime, and this is where every one is
## reported: commit(). docs/systems/crime.md.
##
## BG3's rule: a crime only counts if someone who cares saw it. Who cares
## is the owner and the owner's own people (the owner's faction). Each of
## them who is awake, not fighting, not downed, and spots the criminal by
## DetectionManager's own sight rule (cone, range, line of sight,
## darkness, and the Stealth contest for a sneaker) is a witness.
##
## The callers, one per verb:
## - taking a loose item (PickUpInteraction), a prop or a body whole
##   (the same, through Carried): THEFT, or DESECRATE for a body;
## - taking from an owned container or body's stash (watched here,
##   _on_stash_opened): THEFT, or DESECRATE for a body;
## - picking an owned lock (PickLockInteraction): LOCKPICK;
## - dragging or throwing an owned thing (PropDrag.drop,
##   ThrowAbility.launched): MOVE;
## - breaking one (Breakable.break_apart, blamed on whoever last hit or
##   set fire to it): BREAK.

const THEFT := &"theft"
const DESECRATE := &"desecrate"
const LOCKPICK := &"lockpick"
const MOVE := &"move"
const BREAK := &"break"

## A crime happened. crime: {kind, criminal (Unit), owner_id, what (a
## label), witnesses (Array[Unit], empty when nobody saw)}.
signal crime_committed(crime: Dictionary)

var _watched: ItemContainer
var _watched_by: Unit
var _watched_owner: Node


func _ready() -> void:
	StashManager.stash_opened.connect(_on_stash_opened)
	StashManager.stash_closed.connect(_on_stash_closed)


## criminal laid hands on `thing` (a prop, door, container, body, or a
## ground item): a crime of `kind` when the thing is forbidden to the
## party (Owned.forbidden) and criminal is in it. Returns the crime, or
## an empty dictionary when it was no crime.
func laid_hands(kind: StringName, criminal: Unit, thing: Node) -> Dictionary:
	if thing == null or not Owned.forbidden(thing):
		return {}
	return commit(kind, criminal, Owned.owner_of(thing), _label_of(thing))


## The crime itself: kind by criminal against owner_id's property, `what`
## naming it in the log. Finds the witnesses and says so. Empty, and
## nothing happens, when it is no crime (no owner, the owner is in the
## party, or the criminal is not).
func commit(kind: StringName, criminal: Unit, owner_id: StringName, what: String) -> Dictionary:
	if not is_instance_valid(criminal) or owner_id == &"" or Owned.is_party_id(owner_id):
		return {}
	if not PartyManager.is_member(criminal):
		return {}
	var seen: Array[Unit] = witnesses_of(criminal, owner_id)
	var crime: Dictionary = {
		"kind": kind,
		"criminal": criminal,
		"owner_id": owner_id,
		"what": what,
		"witnesses": seen,
	}
	if seen.is_empty():
		SystemLog.print("Nobody saw %s %s." % [LogFormat.unit_name(criminal), _verb(kind, what)])
	else:
		SystemLog.print("[b]%s sees %s %s.[/b]" % [LogFormat.unit_name(seen[0]), LogFormat.unit_name(criminal), _verb(kind, what)])
		for witness in seen:
			DetectionManager.notices(witness, criminal)
	crime_committed.emit(crime)
	return crime


## Everyone who cares about owner_id's things (the owner, and the owner's
## faction) and sees criminal now. Sleepers, the downed, anyone fighting
## and the party don't count.
func witnesses_of(criminal: Unit, owner_id: StringName) -> Array[Unit]:
	var seen: Array[Unit] = []
	var owner: Unit = Owned.unit_with_id(get_tree(), owner_id)
	for unit in UnitQuery.living_units(get_tree()):
		if unit == criminal or PartyManager.is_member(unit) or unit.is_player_controlled():
			continue
		if unit.is_downed() or unit.is_asleep() or unit.in_combat():
			continue
		if not unit.is_inside_tree() or unit.get_world_3d() != criminal.get_world_3d():
			continue
		if unit != owner and (owner == null or unit.faction != owner.faction):
			continue
		if DetectionManager.sees(unit, criminal):
			seen.append(unit)
	return seen


## item has been taken from owner_id: it is stolen, and nobody's now.
static func mark_stolen(item: ItemInstance, owner_id: StringName) -> void:
	if item == null or owner_id == &"":
		return
	item.stolen_from = owner_id
	item.owner_id = &""


## A loose item went into the bag: a theft if it was someone's.
func took_item(criminal: Unit, item: ItemInstance, owner_id: StringName) -> Dictionary:
	if owner_id == &"" or Owned.is_party_id(owner_id):
		return {}
	mark_stolen(item, owner_id)
	return commit(THEFT, criminal, owner_id, item.display_name())


# --- Taking from an owned stash ---------------------------------------

func _on_stash_opened(stash: StashComponent, actor: Unit) -> void:
	_on_stash_closed()
	var container: ItemContainer = stash._get_inventory().get_container() if stash else null
	if container == null:
		return
	_watched = container
	_watched_by = actor
	_watched_owner = stash.get_parent()
	_watched.item_removed.connect(_on_stash_item_removed)


func _on_stash_closed() -> void:
	if _watched and _watched.item_removed.is_connected(_on_stash_item_removed):
		_watched.item_removed.disconnect(_on_stash_item_removed)
	_watched = null
	_watched_by = null
	_watched_owner = null


## Each item out of the open stash: the item's own owner, else the
## stash's.
func _on_stash_item_removed(item: ItemInstance) -> void:
	var whose: StringName = item.owner_id
	if whose == &"" and is_instance_valid(_watched_owner):
		whose = Owned.owner_of(_watched_owner)
	if whose == &"" or Owned.is_party_id(whose):
		return
	mark_stolen(item, whose)
	var kind: StringName = DESECRATE if _watched_owner is Corpse else THEFT
	commit(kind, _watched_by, whose, item.display_name())


# --- Wording ------------------------------------------------------------

static func _verb(kind: StringName, what: String) -> String:
	match kind:
		THEFT:
			return "take the %s" % what
		DESECRATE:
			return "rob %s" % what if what != "" else "rob the dead"
		LOCKPICK:
			return "pick the lock of the %s" % what
		MOVE:
			return "move the %s" % what
		BREAK:
			return "break the %s" % what
	return "meddle with the %s" % what


static func _label_of(thing: Node) -> String:
	var item: Variant = thing.get("instance")
	if item is ItemInstance:
		return (item as ItemInstance).display_name()
	var label: Variant = thing.get("display_name")
	if label is String and label != "":
		return label
	return String(thing.name).to_lower()
